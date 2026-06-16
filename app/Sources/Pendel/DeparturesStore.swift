import Foundation
import SwiftUI
import AppKit
import CoreLocation

@MainActor
final class DeparturesStore: ObservableObject {

    // MARK: Published state

    /// Departures of the active route's mode at its origin stop (sorted). Used for
    /// routes WITHOUT a destination (the simple departures board).
    @Published private(set) var departures: [Departure] = []
    /// Planned journeys for a route WITH a destination (planner mode): the journey
    /// planner determines transfers; the first leg is the vehicle to catch.
    @Published private(set) var journeys: [Journey] = []
    /// True when the last plan returned travel options, even if the mode filter then
    /// removed them all — lets the popover explain an empty list ("wrong mode").
    @Published private(set) var plannerReturnedOptions: Bool = false
    @Published private(set) var alerts: [AlertInfo] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var now: Date = Date()

    /// Whether the countdown is active (inside the global window/days). The menu-bar
    /// icon itself is always shown; when inactive only the icon shows, no time.
    @Published var countdownActive: Bool = true
    @Published private(set) var withinWindow: Bool = true

    // MARK: Routes (trajecten)

    /// User-configured routes, in priority order (top wins ties).
    @Published private(set) var routes: [Route] = []
    /// The auto-selected route id (based on day + location conditions).
    @Published private(set) var activeRouteId: Route.ID?
    /// Manual override set from the popover; nil = follow auto-selection.
    @Published private(set) var manualOverrideId: Route.ID?

    /// The route currently displayed: manual override if set, else auto-selection.
    var activeRoute: Route? {
        let id = manualOverrideId ?? activeRouteId
        return routes.first { $0.id == id }
    }

    /// Whether we need location access: any route has a location condition, or the
    /// highlight uses an automatic (walk/bike) travel-time threshold.
    var needsLocation: Bool { routes.contains { $0.location != nil } || highlightMode != "manual" }

    // MARK: Settings — visibility window (global)

    @Published var windowEnabled: Bool { didSet { defaults.set(windowEnabled, forKey: "windowEnabled"); refreshVisibility() } }
    @Published var windowStart: Int { didSet { defaults.set(windowStart, forKey: "windowStart"); refreshVisibility() } }
    @Published var windowEnd: Int { didSet { defaults.set(windowEnd, forKey: "windowEnd"); refreshVisibility() } }
    /// Weekdays the countdown is active (Calendar weekday numbers: 1=Sun … 7=Sat).
    @Published var activeDays: Set<Int> {
        didSet { defaults.set(Array(activeDays).sorted(), forKey: "activeDays"); refreshVisibility() }
    }

    // MARK: Settings — highlight

    @Published var highlightEnabled: Bool { didSet { defaults.set(highlightEnabled, forKey: "highlightEnabled") } }
    @Published var highlightThreshold: Int { didSet { defaults.set(highlightThreshold, forKey: "highlightThreshold") } }
    /// Extra minutes added on top of the estimated walk/cycle time before the
    /// warning fires (walk/bike modes only). E.g. walk 3 min + margin 5 → warns at 8.
    @Published var highlightOffset: Int { didSet { defaults.set(highlightOffset, forKey: "highlightOffset") } }
    /// How the highlight threshold is determined: "manual" (fixed minutes) or
    /// "walk"/"bike" (estimated travel time from your location to the origin stop).
    @Published var highlightMode: String {
        didSet {
            defaults.set(highlightMode, forKey: "highlightMode")
            if highlightMode != "manual", locationAuthorization == .notDetermined {
                onNeedsLocationAuthorization?()
            }
        }
    }
    @Published var highlightRed: Double { didSet { defaults.set(highlightRed, forKey: "hlRed") } }
    @Published var highlightGreen: Double { didSet { defaults.set(highlightGreen, forKey: "hlGreen") } }
    @Published var highlightBlue: Double { didSet { defaults.set(highlightBlue, forKey: "hlBlue") } }

    /// Whether to show a background colour behind the countdown while active.
    @Published var activeBackgroundEnabled: Bool { didSet { defaults.set(activeBackgroundEnabled, forKey: "acEnabled") } }
    /// Background colour shown behind the countdown while active (text is white).
    @Published var activeRed: Double { didSet { defaults.set(activeRed, forKey: "acRed") } }
    @Published var activeGreen: Double { didSet { defaults.set(activeGreen, forKey: "acGreen") } }
    @Published var activeBlue: Double { didSet { defaults.set(activeBlue, forKey: "acBlue") } }

    // MARK: Settings — display

    /// How many upcoming departures to list in the popover (1...10).
    @Published var departuresToShow: Int { didSet { defaults.set(departuresToShow, forKey: "departuresToShow") } }

    // MARK: Settings — appearance & language

    /// "system" | "light" | "dark". Applied to all windows via NSApp.appearance.
    @Published var appearanceOverride: String {
        didSet { defaults.set(appearanceOverride, forKey: "appearanceOverride"); applyAppearance() }
    }
    /// "system" | "nl" | "en". Drives `lang`; the UI reads strings via `L(_:_:_:)`.
    @Published var languageOverride: String {
        didSet { defaults.set(languageOverride, forKey: "languageOverride") }
    }

    /// Resolved UI language: the override, or the Mac's preferred language (en → English,
    /// anything else → Dutch).
    var lang: Lang {
        switch languageOverride {
        case "nl": return .nl
        case "en": return .en
        default:
            let pref = Locale.preferredLanguages.first?.lowercased() ?? "nl"
            return pref.hasPrefix("en") ? .en : .nl
        }
    }

    /// Apply the appearance override to the whole app (nil = follow the system).
    func applyAppearance() {
        switch appearanceOverride {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark":  NSApp.appearance = NSAppearance(named: .darkAqua)
        default:      NSApp.appearance = nil
        }
    }

    // MARK: Location

    @Published private(set) var locationAuthorization: CLAuthorizationStatus = .notDetermined
    private var currentLocation: CLLocation?

    /// Set by AppDelegate so the popover can open the separate Settings window.
    var onOpenSettings: (() -> Void)?
    /// Set by AppDelegate to prompt for location permission.
    var onNeedsLocationAuthorization: (() -> Void)?

    // MARK: Private

    private let defaults = UserDefaults.standard
    private var fetchTask: Task<Void, Never>?
    private var secondsSinceFetch = 0
    private let fetchIntervalSeconds = 60
    private var lastFetchKey: String?   // origin|mode|dest of the last fetch

    init() {
        if defaults.object(forKey: "windowStart") == nil {
            defaults.set(16 * 60, forKey: "windowStart")
            defaults.set(19 * 60, forKey: "windowEnd")
        }
        if defaults.object(forKey: "activeDays") == nil {
            defaults.set([1, 2, 3, 4, 5, 6, 7], forKey: "activeDays")
        }
        if defaults.object(forKey: "highlightEnabled") == nil {
            defaults.set(true, forKey: "highlightEnabled")
            defaults.set(5, forKey: "highlightThreshold")
            defaults.set(0.859, forKey: "hlRed")     // golden yellow
            defaults.set(0.760, forKey: "hlGreen")
            defaults.set(0.0, forKey: "hlBlue")
        }
        if defaults.object(forKey: "acRed") == nil {
            defaults.set(true, forKey: "acEnabled")
            defaults.set(0.16, forKey: "acRed")      // dark slate (white text reads)
            defaults.set(0.17, forKey: "acGreen")
            defaults.set(0.21, forKey: "acBlue")
        }
        windowEnabled = defaults.bool(forKey: "windowEnabled")   // default false = always visible
        windowStart = defaults.integer(forKey: "windowStart")
        windowEnd = defaults.integer(forKey: "windowEnd")
        activeDays = Set((defaults.array(forKey: "activeDays") as? [Int]) ?? [1, 2, 3, 4, 5, 6, 7])
        highlightEnabled = defaults.bool(forKey: "highlightEnabled")
        highlightThreshold = defaults.integer(forKey: "highlightThreshold")
        highlightOffset = defaults.integer(forKey: "highlightOffset")   // default 0
        highlightMode = defaults.string(forKey: "highlightMode") ?? "manual"
        highlightRed = defaults.double(forKey: "hlRed")
        highlightGreen = defaults.double(forKey: "hlGreen")
        highlightBlue = defaults.double(forKey: "hlBlue")
        activeBackgroundEnabled = defaults.bool(forKey: "acEnabled")
        activeRed = defaults.double(forKey: "acRed")
        activeGreen = defaults.double(forKey: "acGreen")
        activeBlue = defaults.double(forKey: "acBlue")
        departuresToShow = max(1, (defaults.object(forKey: "departuresToShow") as? Int) ?? 5)
        appearanceOverride = defaults.string(forKey: "appearanceOverride") ?? "system"
        languageOverride = defaults.string(forKey: "languageOverride") ?? "system"

        let (loaded, migrated) = Self.loadOrMigrateRoutes(from: defaults)
        routes = loaded
        if migrated { persistRoutes() }

        refreshVisibility()
        applyActiveRoute()
    }

    // MARK: Route management

    func addRoute(_ route: Route) {
        routes.append(route)
        persistRoutes(); routesChanged()
    }

    func updateRoute(_ route: Route) {
        guard let i = routes.firstIndex(where: { $0.id == route.id }) else { return }
        routes[i] = route
        persistRoutes(); routesChanged()
    }

    func removeRoute(id: Route.ID) {
        routes.removeAll { $0.id == id }
        if manualOverrideId == id { manualOverrideId = nil }
        persistRoutes(); routesChanged()
    }

    func moveRoutes(from: IndexSet, to: Int) {
        routes.move(fromOffsets: from, toOffset: to)
        persistRoutes(); routesChanged()
    }

    func setManualOverride(_ id: Route.ID?) {
        manualOverrideId = id
        applyActiveRoute()
    }

    private func routesChanged() {
        applyActiveRoute()
        // Prompt for location permission the moment a location-conditioned route exists.
        if needsLocation, locationAuthorization == .notDetermined {
            onNeedsLocationAuthorization?()
        }
    }

    private func persistRoutes() {
        if let data = try? JSONEncoder().encode(routes) {
            defaults.set(data, forKey: "routes")
        }
    }

    private static func loadOrMigrateRoutes(from defaults: UserDefaults) -> (routes: [Route], migrated: Bool) {
        if let data = defaults.data(forKey: "routes"),
           let decoded = try? JSONDecoder().decode([Route].self, from: data),
           !decoded.isEmpty {
            return (decoded, false)
        }
        // Migrate from the old single-route keys, or fall back to a sensible default.
        let route = Route(
            id: UUID(), name: "",
            originStopId: defaults.string(forKey: "originStopId") ?? "nl-OpenOV_NL:S:31008000",
            originStopName: defaults.string(forKey: "originStopName") ?? "Rotterdam, Rotterdam Centraal",
            originLat: nil, originLon: nil,
            destinationStopId: defaults.string(forKey: "destinationStopId") ?? "nl-OpenOV_NL:S:31008731",
            destinationName: defaults.string(forKey: "destinationName") ?? "'s-Gravenhage, Den Haag Centraal",
            modeFilter: defaults.string(forKey: "modeFilter") ?? "SUBWAY",
            days: [], location: nil
        )
        return ([route], true)
    }

    // MARK: Active-route selection

    /// Re-evaluate which route should be active and (re)fetch when it changes.
    /// Cheap enough to call every tick.
    private func applyActiveRoute() {
        let auto = computeAutoRouteId()
        if auto != activeRouteId { activeRouteId = auto }

        let route = activeRoute
        let fetchKey = "\(route?.originStopId ?? "")|\(route?.modeFilter ?? "")|\(route?.destinationStopId ?? "")"

        if fetchKey != lastFetchKey {
            lastFetchKey = fetchKey
            triggerFetch()
        }
    }

    /// The id of the route that should be active right now: a matching conditional
    /// route (top of the list wins), else a matching unconditional fallback.
    private func computeAutoRouteId() -> Route.ID? {
        let weekday = Calendar.current.component(.weekday, from: now)
        let matching = routes.filter { route in
            (route.days.isEmpty || route.days.contains(weekday)) && locationMatches(route)
        }
        return matching.first(where: { $0.isConditional })?.id
            ?? matching.first(where: { !$0.isConditional })?.id
    }

    private func locationMatches(_ route: Route) -> Bool {
        guard let condition = route.location else { return true }
        guard let here = currentLocation else { return false }   // no fix yet → can't match
        let lat: Double, lon: Double
        switch condition.kind {
        case .nearOrigin:
            guard let olat = route.originLat, let olon = route.originLon else { return false }
            (lat, lon) = (olat, olon)
        case .custom:
            (lat, lon) = (condition.lat, condition.lon)
        }
        return here.distance(from: CLLocation(latitude: lat, longitude: lon)) <= condition.radiusMeters
    }

    // MARK: Location input (from LocationProvider)

    func updateLocation(_ loc: CLLocation) {
        currentLocation = loc
        applyActiveRoute()
    }

    func updateLocationAuthorization(_ status: CLAuthorizationStatus) {
        locationAuthorization = status
        applyActiveRoute()
    }

    func requestLocationPermission() {
        onNeedsLocationAuthorization?()
    }

    // MARK: Derived values

    /// Whether the active route plans a journey (has a destination) rather than
    /// showing a plain departures board.
    var isJourneyMode: Bool { !(activeRoute?.destinationStopId.isEmpty ?? true) }

    /// The next relevant departure time the menu bar counts down to: the first
    /// leg of the next journey (planner mode) or the next board departure.
    var nextDepartureDate: Date? {
        if isJourneyMode {
            return journeys.first { !$0.cancelled && $0.seconds(from: now) > -30 }?.firstDeparture
        }
        return departures.first { !$0.cancelled && $0.seconds(from: now) > -30 }?.effective
    }

    var menuBarMinutes: Int? {
        guard let date = nextDepartureDate else { return nil }
        return max(0, Int(date.timeIntervalSince(now) / 60.0))
    }

    var menuBarText: String {
        guard let minutes = menuBarMinutes else { return "–" }
        return minutes == 0 ? L("Nu", "Now", lang) : "\(minutes) min"
    }

    var highlightActive: Bool {
        guard highlightEnabled, let minutes = menuBarMinutes else { return false }
        // Warn only *during* the threshold minute — once the countdown ticks
        // below it, fall back to the standard active background.
        return minutes == effectiveHighlightThreshold
    }

    /// The minute the warning fires at: a fixed value (manual) or the estimated
    /// travel time to the origin stop plus the chosen margin (walk/bike). Falls
    /// back to the manual value when an automatic estimate isn't available yet.
    var effectiveHighlightThreshold: Int {
        if highlightMode == "manual" { return highlightThreshold }
        if let auto = autoThresholdMinutes { return auto + highlightOffset }
        return highlightThreshold
    }

    /// Estimated minutes to reach the active route's origin stop from the current
    /// location by walking or cycling, or nil when not applicable. Straight-line
    /// distance with a detour factor and a mode speed — recomputed live, so it
    /// shrinks as you approach the stop. (~4.8 km/h walking, ~15 km/h cycling.)
    var autoThresholdMinutes: Int? {
        guard highlightMode != "manual",
              let here = currentLocation,
              let lat = activeRoute?.originLat,
              let lon = activeRoute?.originLon else { return nil }
        let meters = here.distance(from: CLLocation(latitude: lat, longitude: lon))
        let metersPerMin = highlightMode == "bike" ? 250.0 : 80.0
        let detourFactor = 1.3
        return max(1, Int((meters * detourFactor / metersPerMin).rounded(.up)))
    }

    /// Human description of the automatic-threshold state, for the settings pane.
    var autoThresholdDescription: String {
        let kind = highlightMode == "bike" ? L("fietstijd", "cycling time", lang) : L("looptijd", "walking time", lang)
        switch locationAuthorization {
        case .denied, .restricted:
            return L("Locatie geweigerd — zet aan in Systeeminstellingen om de \(kind) te gebruiken.",
                     "Location denied — enable it in System Settings to use the \(kind).", lang)
        case .notDetermined:
            return L("Locatietoegang nodig om de \(kind) te berekenen.",
                     "Location access needed to compute the \(kind).", lang)
        default:
            if let m = autoThresholdMinutes {
                let total = m + highlightOffset
                return L("Waarschuwt bij ~\(total) min: geschatte \(kind) van \(m) min + \(highlightOffset) min marge. Past zich aan je locatie aan.",
                         "Warns at ~\(total) min: estimated \(kind) of \(m) min + \(highlightOffset) min margin. Adapts to your location.", lang)
            }
            return L("Wachten op locatie (of de vertrekhalte heeft geen coördinaten).",
                     "Waiting for location (or the departure stop has no coordinates).", lang)
        }
    }

    var highlightColor: NSColor {
        NSColor(srgbRed: highlightRed, green: highlightGreen, blue: highlightBlue, alpha: 1.0)
    }

    var activeColor: NSColor {
        NSColor(srgbRed: activeRed, green: activeGreen, blue: activeBlue, alpha: 1.0)
    }

    /// Upcoming board departures (routes without a destination).
    var upcoming: [Departure] {
        departures.filter { $0.seconds(from: now) > -30 }
    }

    /// Upcoming planned journeys (routes with a destination).
    var upcomingJourneys: [Journey] {
        journeys.filter { $0.seconds(from: now) > -30 }
    }

    /// Human label for the active route, e.g. "Rotterdam Centraal → Nootdorp".
    var routeTitle: String {
        guard let route = activeRoute else { return L("Geen actief traject", "No active route", lang) }
        return displayName(for: route)
    }

    /// Display label for a route: its custom name, else "Origin → Dest".
    func displayName(for route: Route) -> String {
        if !route.name.isEmpty { return route.name }
        let from = Self.shortStopName(route.originStopName)
        if route.destinationStopId.isEmpty {
            return from.isEmpty ? L("Nieuw traject", "New route", lang) : from
        }
        return "\(from) → \(Self.shortStopName(route.destinationName))"
    }

    /// "Pijnacker, Pijnacker Zuid" -> "Pijnacker Zuid" (drop the town prefix).
    nonisolated static func shortStopName(_ name: String) -> String {
        if let comma = name.range(of: ", ") { return String(name[comma.upperBound...]) }
        return name
    }

    // MARK: Tick (driven once per second by AppDelegate)

    func tick() {
        now = Date()
        refreshVisibility()
        applyActiveRoute()   // day may have rolled over; cheap re-evaluation
        // Periodic background refresh, only while the countdown is active.
        if countdownActive {
            secondsSinceFetch += 1
            if secondsSinceFetch >= fetchIntervalSeconds {
                triggerFetch()
            }
        }
    }

    private func refreshVisibility() {
        // Only assign when the value actually changes — these are @Published and
        // are evaluated every second, so an unconditional assignment would emit a
        // spurious objectWillChange (and SwiftUI re-render) once per second.
        let inside = isWithinWindow(now)
        if inside != withinWindow { withinWindow = inside }
        if inside != countdownActive { countdownActive = inside }
    }

    private func isWithinWindow(_ date: Date) -> Bool {
        guard windowEnabled else { return true }
        let cal = Calendar.current
        if !activeDays.contains(cal.component(.weekday, from: date)) { return false }
        let comps = cal.dateComponents([.hour, .minute], from: date)
        let minutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if windowStart == windowEnd { return true }
        if windowStart < windowEnd { return minutes >= windowStart && minutes < windowEnd }
        return minutes >= windowStart || minutes < windowEnd
    }

    // MARK: Networking — departures

    func triggerFetch() {
        secondsSinceFetch = 0
        fetchTask?.cancel()
        guard let route = activeRoute else {
            departures = []
            journeys = []
            plannerReturnedOptions = false
            alerts = []
            return
        }
        let mode = route.modeFilter
        if route.destinationStopId.isEmpty {
            // Departures board: live departures of one mode at the origin stop.
            journeys = []
            plannerReturnedOptions = false
            let stop = route.originStopId
            fetchTask = Task { await fetch(stopId: stop, mode: mode) }
        } else {
            // Planner: journeys (possibly with transfers) to the destination.
            departures = []
            alerts = []   // alerts are board-mode only for now
            let from = route.originStopId
            let to = route.destinationStopId
            fetchTask = Task { await fetchPlan(from: from, to: to, mode: mode) }
        }
    }

    private func fetch(stopId: String, mode: String) async {
        guard !stopId.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        var comps = URLComponents(string: "https://api.transitous.org/api/v6/stoptimes")!
        var query = [
            URLQueryItem(name: "stopId", value: stopId),
            URLQueryItem(name: "n", value: "60"),
            URLQueryItem(name: "withAlerts", value: "true"),
        ]
        if !mode.isEmpty, mode != "ALL" {
            query.append(URLQueryItem(name: "mode", value: mode))
        }
        comps.queryItems = query
        guard let url = comps.url else { return }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw URLError(.badServerResponse)
            }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode(StopTimesResponse.self, from: data)

            departures = decoded.stopTimes.compactMap { entry -> Departure? in
                guard let effective = entry.place.departure ?? entry.place.scheduledDeparture else { return nil }
                let scheduled = entry.place.scheduledDeparture ?? effective
                let cancelled = (entry.place.cancelled ?? false)
                    || (entry.cancelled ?? false)
                    || (entry.tripCancelled ?? false)
                return Departure(
                    id: "\(effective.timeIntervalSince1970)-\(entry.routeShortName ?? "")-\(entry.tripId ?? "")",
                    tripId: entry.tripId ?? "",
                    line: entry.routeShortName ?? "",
                    headsign: entry.headsign ?? "",
                    effective: effective,
                    scheduled: scheduled,
                    isRealtime: entry.realTime ?? false,
                    cancelled: cancelled
                )
            }
            .sorted { $0.effective < $1.effective }

            alerts = collectAlerts(from: decoded)
            lastUpdated = Date()
            lastError = nil
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            lastError = error.localizedDescription
        }
    }

    private func collectAlerts(from response: StopTimesResponse) -> [AlertInfo] {
        var dtos: [AlertDTO] = response.place?.alerts ?? []
        for entry in response.stopTimes {
            dtos.append(contentsOf: entry.alerts ?? [])
            dtos.append(contentsOf: entry.place.alerts ?? [])
        }
        var seen = Set<String>()
        var result: [AlertInfo] = []
        for dto in dtos where seen.insert(dto.headerText).inserted {
            result.append(AlertInfo(id: dto.headerText, header: dto.headerText, detail: dto.descriptionText, url: dto.url))
        }
        return result
    }

    // MARK: Networking — journey planner (routes with a destination)

    /// Plan journeys from origin to destination. The planner figures out transfers;
    /// we keep only journeys whose first vehicle matches the chosen mode and surface
    /// that leg's departure as the time to catch.
    private func fetchPlan(from: String, to: String, mode: String) async {
        guard !from.isEmpty, !to.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        var comps = URLComponents(string: "https://api.transitous.org/api/v6/plan")!
        comps.queryItems = [
            URLQueryItem(name: "fromPlace", value: from),
            URLQueryItem(name: "toPlace", value: to),
            URLQueryItem(name: "numItineraries", value: String(departuresToShow + 4)),
        ]
        guard let url = comps.url else { return }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw URLError(.badServerResponse)
            }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode(PlanResponse.self, from: data)
            if Task.isCancelled { return }

            plannerReturnedOptions = decoded.itineraries.contains { it in it.legs.contains { $0.mode != "WALK" } }
            journeys = Self.buildJourneys(from: decoded, mode: mode)
            lastUpdated = Date()
            lastError = nil
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            lastError = error.localizedDescription
        }
    }

    /// Build sorted, de-duplicated journeys from a plan response: drop WALK legs,
    /// require the first transit leg to match `mode` (unless "ALL"), and keep one
    /// journey per first-leg departure (fewest transfers, then earliest arrival).
    private nonisolated static func buildJourneys(from response: PlanResponse, mode: String) -> [Journey] {
        var byDeparture: [Date: Journey] = [:]

        for itinerary in response.itineraries {
            let legs: [JourneyLeg] = itinerary.legs.compactMap { leg in
                guard leg.mode != "WALK" else { return nil }
                guard let dep = leg.startTime ?? leg.scheduledStartTime,
                      let arr = leg.endTime ?? leg.scheduledEndTime else { return nil }
                return JourneyLeg(
                    id: "\(dep.timeIntervalSince1970)-\(leg.routeShortName ?? "")-\(leg.from.name ?? "")",
                    mode: leg.mode,
                    line: leg.routeShortName ?? "",
                    headsign: leg.headsign ?? "",
                    fromName: shortStopName(leg.from.name ?? ""),
                    toName: shortStopName(leg.to.name ?? ""),
                    departure: dep,
                    scheduledDeparture: leg.scheduledStartTime ?? dep,
                    arrival: arr,
                    isRealtime: leg.realTime ?? false,
                    cancelled: leg.cancelled ?? false
                )
            }
            guard let firstLeg = legs.first else { continue }
            if mode != "ALL", !mode.isEmpty, !modeMatches(filter: mode, legMode: firstLeg.mode) { continue }

            let journey = Journey(id: firstLeg.id, legs: legs)
            if let existing = byDeparture[journey.firstDeparture] {
                let better = journey.transfers < existing.transfers
                    || (journey.transfers == existing.transfers && journey.arrival < existing.arrival)
                if better { byDeparture[journey.firstDeparture] = journey }
            } else {
                byDeparture[journey.firstDeparture] = journey
            }
        }

        return byDeparture.values.sorted { $0.firstDeparture < $1.firstDeparture }
    }

    /// Whether a leg's MOTIS mode satisfies a route's mode filter
    /// (ALL/SUBWAY/TRAM/BUS/RAIL). Mirrors the categories in `transportBadges`.
    private nonisolated static func modeMatches(filter: String, legMode: String) -> Bool {
        func category(_ mode: String) -> Int? {
            switch mode.uppercased() {
            case "SUBWAY", "METRO": return 1
            case "TRAM":            return 2
            case "BUS", "COACH":    return 3
            case "FERRY":           return 4
            case let m where m.contains("RAIL") || m == "LONG_DISTANCE": return 0
            default:                return nil
            }
        }
        let wanted: Int?
        switch filter.uppercased() {
        case "SUBWAY", "METRO": wanted = 1
        case "TRAM":            wanted = 2
        case "BUS":             wanted = 3
        case "RAIL":            wanted = 0
        default:                return true   // unknown filter → don't exclude
        }
        return category(legMode) == wanted
    }

    // MARK: Networking — stop search (for route configuration)

    func searchStops(_ query: String) async -> [StopHit] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return [] }

        var comps = URLComponents(string: "https://api.transitous.org/api/v1/geocode")!
        comps.queryItems = [URLQueryItem(name: "text", value: trimmed)]
        guard let url = comps.url else { return [] }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let hits = try JSONDecoder().decode([GeocodeHit].self, from: data)
            return hits
                .filter { $0.type == "STOP" }
                .map { StopHit(id: $0.id, name: $0.name, modes: $0.modes ?? [], lat: $0.lat, lon: $0.lon) }
        } catch {
            return []
        }
    }
}
