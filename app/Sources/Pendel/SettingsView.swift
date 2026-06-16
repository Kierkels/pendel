import SwiftUI
import AppKit
import CoreLocation
import ServiceManagement

/// Standalone settings window content — a Thaw-style sidebar with category tabs.
struct SettingsView: View {
    @ObservedObject var store: DeparturesStore

    @State private var selection: Tab? = .general
    @State private var launchAtLogin = false
    @State private var editingRoute: Route?

    /// Resolved UI language (override or system); drives every `L(_:_:_:)` call.
    private var lang: Lang { store.lang }

    enum Tab: String, CaseIterable, Identifiable {
        case general, routes, display, active
        var id: String { rawValue }
        func title(_ lang: Lang) -> String {
            switch self {
            case .routes:  return L("Trajecten", "Routes", lang)
            case .display: return L("Weergave", "Display", lang)
            case .active:  return L("Zichtbaarheid", "Visibility", lang)
            case .general: return L("Algemeen", "General", lang)
            }
        }
        var icon: String {
            switch self {
            case .routes:  return "list.bullet"
            case .display: return "list.bullet.rectangle"
            case .active:  return "clock"
            case .general: return "gearshape"
            }
        }
    }

    // Calendar weekday numbers: Monday = 2 … Sunday = 1, in week order.
    nonisolated static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    nonisolated static func weekdayLabel(_ weekday: Int, _ lang: Lang) -> String {
        let nl = [2: "Ma", 3: "Di", 4: "Wo", 5: "Do", 6: "Vr", 7: "Za", 1: "Zo"]
        let en = [2: "Mon", 3: "Tue", 4: "Wed", 5: "Thu", 6: "Fri", 7: "Sat", 1: "Sun"]
        return (lang == .en ? en : nl)[weekday] ?? ""
    }

    var body: some View {
        NavigationSplitView {
            List(Tab.allCases, selection: $selection) { tab in
                Label(tab.title(lang), systemImage: tab.icon).tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 175, max: 200)
        } detail: {
            detail
                .navigationTitle((selection ?? .general).title(lang))
        }
        .frame(width: 700, height: 600)
        .onAppear { launchAtLogin = (SMAppService.mainApp.status == .enabled) }
        .sheet(item: $editingRoute) { route in
            RouteEditorView(store: store, route: route)
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .general {
        case .routes:
            routesTab
        default:
            Form {
                switch selection ?? .general {
                case .display: displayTab
                case .active:  activeTab
                case .general: generalTab
                case .routes:  EmptyView()
                }
            }
            .formStyle(.grouped)
        }
    }

    // MARK: Trajecten

    private var routesTab: some View {
        List {
            Section {
                ForEach(store.routes) { route in
                    Button { editingRoute = route } label: { routeRow(route) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                store.removeRoute(id: route.id)
                            } label: { Label(L("Verwijderen", "Delete", lang), systemImage: "trash") }
                        }
                }
                .onMove { store.moveRoutes(from: $0, to: $1) }
                .onDelete { idx in idx.map { store.routes[$0].id }.forEach { store.removeRoute(id: $0) } }
            } header: {
                Text(L("Trajecten", "Routes", lang))
            }

            // Plain row instead of a Section footer: macOS truncates List footers
            // to a single line, this wraps properly.
            Section {
                Text(L("Trajecten met voorwaarde die nu van toepassing zijn krijgen voorrang; bij meerdere wint de bovenste. Een traject zonder voorwaarde geldt altijd als terugval. Sleep om te ordenen.",
                       "Routes whose conditions currently apply take priority; with several, the topmost wins. A route without conditions is always the fallback. Drag to reorder.", lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowSeparator(.hidden)
            }

            Section {
                Button {
                    editingRoute = Route.new()
                } label: {
                    Label(L("Traject toevoegen", "Add route", lang), systemImage: "plus")
                }
                .listRowSeparator(.hidden)
            }

            if store.needsLocation {
                Section(L("Locatietoegang", "Location access", lang)) {
                    HStack(spacing: 8) {
                        Image(systemName: locationIcon).foregroundStyle(locationTint)
                        Text(locationStatusText).font(.callout)
                        Spacer()
                        if store.locationAuthorization == .notDetermined {
                            Button(L("Inschakelen", "Enable", lang)) { store.requestLocationPermission() }
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .listRowSeparator(.hidden)
        .listSectionSeparator(.hidden)
    }

    private func routeRow(_ route: Route) -> some View {
        HStack(spacing: 10) {
            Image(systemName: modeIcon(route.modeFilter))
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(store.displayName(for: route)).fontWeight(.medium)
                    if store.activeRoute?.id == route.id {
                        Text(L("actief", "active", lang))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    if needsCoordsWarning(route) {
                        Image(systemName: "location.slash")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .help(L("Vertrekhalte heeft geen coördinaten — automatische loop-/fietstijd valt terug op de handmatige drempel. Kies de halte opnieuw via ‘Zoek halte’.",
                                    "Departure stop has no coordinates — automatic walk/bike time falls back to the manual threshold. Pick the stop again via ‘Search stop’.", lang))
                    }
                }
                Text(conditionSummary(route, lang))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }

    /// Whether to flag a route's origin as missing coordinates — only when that
    /// actually degrades something: automatic walk/bike highlight, or a
    /// "near departure stop" location condition.
    private func needsCoordsWarning(_ route: Route) -> Bool {
        guard route.originLat == nil || route.originLon == nil else { return false }
        return store.highlightMode != "manual" || route.location?.kind == .nearOrigin
    }

    private var locationIcon: String {
        switch store.locationAuthorization {
        case .authorizedAlways, .authorizedWhenInUse: return "location.fill"
        case .denied, .restricted: return "location.slash"
        default: return "location"
        }
    }
    private var locationTint: Color {
        switch store.locationAuthorization {
        case .authorizedAlways, .authorizedWhenInUse: return .green
        case .denied, .restricted: return .orange
        default: return .secondary
        }
    }
    private var locationStatusText: String {
        switch store.locationAuthorization {
        case .authorizedAlways, .authorizedWhenInUse:
            return L("Locatie ingeschakeld", "Location enabled", lang)
        case .denied, .restricted:
            return L("Locatie geweigerd — zet aan in Systeeminstellingen › Privacy › Locatie",
                     "Location denied — enable it in System Settings › Privacy › Location", lang)
        default:
            return L("Locatietoestemming nog niet gegeven", "Location permission not yet granted", lang)
        }
    }

    // MARK: Weergave

    @ViewBuilder private var displayTab: some View {
        Section(L("Vertrektijden", "Departures", lang)) {
            Stepper(value: $store.departuresToShow, in: 1...10) {
                Text(L("Aantal tonen: \(store.departuresToShow)", "Show: \(store.departuresToShow)", lang))
            }
            Text(L("Hoeveel eerstvolgende vertrektijden de lijst in het menu toont.",
                   "How many upcoming departures the menu list shows.", lang))
                .font(.caption).foregroundStyle(.secondary)
        }

        Section(L("Actieve achtergrond", "Active background", lang)) {
            Toggle(L("Achtergrond tonen", "Show background", lang), isOn: $store.activeBackgroundEnabled)
            ColorPicker(L("Kleur", "Colour", lang), selection: colorBinding(\.activeRed, \.activeGreen, \.activeBlue), supportsOpacity: false)
                .disabled(!store.activeBackgroundEnabled)
            Text(store.activeBackgroundEnabled
                 ? L("Achtergrond achter de afteltijd zodra actief. De tekst is wit, kies dus een wat donkerdere kleur.",
                     "A background behind the countdown while active. The text is white, so pick a darker colour.", lang)
                 : L("Geen achtergrond — alleen icoon + afteltijd in de standaard menubalk-kleur.",
                     "No background — just icon + countdown in the default menu-bar colour.", lang))
                .font(.caption).foregroundStyle(.secondary)
        }

        Section(L("Markeren bij naderend vertrek", "Highlight on approaching departure", lang)) {
            Toggle(L("Achtergrondkleur tonen", "Show background colour", lang), isOn: $store.highlightEnabled)

            Picker(L("Drempel", "Threshold", lang), selection: $store.highlightMode) {
                Text(L("Handmatig", "Manual", lang)).tag("manual")
                Text(L("Looptijd", "Walking time", lang)).tag("walk")
                Text(L("Fietstijd", "Cycling time", lang)).tag("bike")
            }
            .disabled(!store.highlightEnabled)

            if store.highlightMode == "manual" {
                Stepper(value: $store.highlightThreshold, in: 1...30) {
                    Text(L("Waarschuwen bij \(store.highlightThreshold) min", "Warn at \(store.highlightThreshold) min", lang))
                }
                .disabled(!store.highlightEnabled)
                Text(L("De menubalk waarschuwt alleen tijdens deze minuut; zodra de teller eronder zakt, weer de standaard actieve achtergrond.",
                       "The menu bar warns only during this minute; once the countdown drops below it, the standard active background returns.", lang))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Stepper(value: $store.highlightOffset, in: 0...30) {
                    Text(L("Marge: +\(store.highlightOffset) min", "Margin: +\(store.highlightOffset) min", lang))
                }
                .disabled(!store.highlightEnabled)
                Text(store.autoThresholdDescription)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ColorPicker(L("Kleur", "Colour", lang), selection: colorBinding(\.highlightRed, \.highlightGreen, \.highlightBlue), supportsOpacity: false)
                .disabled(!store.highlightEnabled)
        }
    }

    // MARK: Actief (globaal tijdvenster)

    @ViewBuilder private var activeTab: some View {
        Section(L("Tijdvenster", "Time window", lang)) {
            Toggle(L("Inschakelen", "Enable", lang), isOn: $store.windowEnabled)
            HStack {
                DatePicker(L("Toon vanaf", "Show from", lang), selection: timeBinding(\.windowStart), displayedComponents: .hourAndMinute)
                DatePicker(L("tot", "to", lang), selection: timeBinding(\.windowEnd), displayedComponents: .hourAndMinute)
            }
            .disabled(!store.windowEnabled)

            field(L("Op deze dagen", "On these days", lang)) {
                HStack(spacing: 4) {
                    ForEach(Self.weekdayOrder, id: \.self) { weekday in
                        DayChip(
                            label: Self.weekdayLabel(weekday, lang),
                            selected: store.activeDays.contains(weekday)
                        ) { toggleGlobalDay(weekday) }
                    }
                }
            }
            .disabled(!store.windowEnabled)

            if store.windowEnabled {
                Text(L("Buiten dit venster of op niet-geselecteerde dagen toont de menubalk alleen het icoon, zonder afteltijd. Dit staat los van de dag-voorwaarden per traject.",
                       "Outside this window or on unselected days the menu bar shows only the icon, no countdown. This is separate from the per-route day conditions.", lang))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Algemeen

    @ViewBuilder private var generalTab: some View {
        Section {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 96, height: 96)
                Text(Self.appName).font(.title2.weight(.semibold))
                Text(L("Versie \(Self.appVersion)", "Version \(Self.appVersion)", lang)).font(.caption).foregroundStyle(.secondary)
                Text(Self.copyright).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .listRowBackground(Color.clear)

        Section(L("Algemeen", "General", lang)) {
            Picker(L("Taal", "Language", lang), selection: $store.languageOverride) {
                Text(L("Systeem", "System", lang)).tag("system")
                Text("Nederlands").tag("nl")
                Text("English").tag("en")
            }
            Picker(L("Weergave", "Appearance", lang), selection: $store.appearanceOverride) {
                Text(L("Systeem", "System", lang)).tag("system")
                Text(L("Licht", "Light", lang)).tag("light")
                Text(L("Donker", "Dark", lang)).tag("dark")
            }
            Toggle(L("Start bij inloggen", "Launch at login", lang), isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, newValue in setLaunchAtLogin(newValue) }
        }

        Section(L("Steun", "Support", lang)) {
            Button {
                if let url = URL(string: "https://www.buymeacoffee.com/kierkels") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                BuyMeACoffeeLabel()
            }
            .buttonStyle(.plain)
            .padding(.vertical, 2)
        }
    }

    // MARK: Actions

    private func toggleGlobalDay(_ weekday: Int) {
        if store.activeDays.contains(weekday) {
            store.activeDays.remove(weekday)
        } else {
            store.activeDays.insert(weekday)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            }
        } catch {
            NSLog("Pendel login item error: \(error)")
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    // MARK: Helpers

    /// "1.0 (build 1)", read live from the bundle's Info.plist — single source of
    /// truth is build.sh. Falls back gracefully when run without a bundle.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (build \(build))"
    }

    /// App name, read from the bundle's Info.plist (set in build.sh).
    static var appName: String {
        Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.infoDictionary?["CFBundleName"] as? String
            ?? "Pendel"
    }

    /// Copyright string, read from the bundle's Info.plist (set in build.sh).
    static var copyright: String {
        Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? "© 2026 Roland Kierkels"
    }

    @ViewBuilder
    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }

    private func timeBinding(_ keyPath: ReferenceWritableKeyPath<DeparturesStore, Int>) -> Binding<Date> {
        Binding(
            get: { Self.date(fromMinutes: store[keyPath: keyPath]) },
            set: { store[keyPath: keyPath] = Self.minutes(from: $0) }
        )
    }

    private func colorBinding(
        _ r: ReferenceWritableKeyPath<DeparturesStore, Double>,
        _ g: ReferenceWritableKeyPath<DeparturesStore, Double>,
        _ b: ReferenceWritableKeyPath<DeparturesStore, Double>
    ) -> Binding<Color> {
        Binding(
            get: { Color(.sRGB, red: store[keyPath: r], green: store[keyPath: g], blue: store[keyPath: b]) },
            set: { newColor in
                let ns = NSColor(newColor).usingColorSpace(.sRGB) ?? .white
                store[keyPath: r] = Double(ns.redComponent)
                store[keyPath: g] = Double(ns.greenComponent)
                store[keyPath: b] = Double(ns.blueComponent)
            }
        )
    }

    private static func date(fromMinutes minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private static func minutes(from date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

// MARK: - Condition summary helpers

/// "Ma Di Wo · nabij vertrekhalte ≤ 1,5 km" — one-line summary for a route row.
func conditionSummary(_ route: Route, _ lang: Lang) -> String {
    var parts: [String] = []
    if !route.days.isEmpty {
        parts.append(SettingsView.weekdayOrder
            .filter { route.days.contains($0) }
            .map { SettingsView.weekdayLabel($0, lang) }
            .joined(separator: " "))
    }
    if let loc = route.location {
        let place = loc.kind == .nearOrigin
            ? L("nabij vertrekhalte", "near departure stop", lang)
            : L("bij \(DeparturesStore.shortStopName(loc.label))", "at \(DeparturesStore.shortStopName(loc.label))", lang)
        parts.append("\(place) ≤ \(radiusLabel(loc.radiusMeters, lang))")
    }
    return parts.isEmpty ? L("Geen voorwaarde — terugval", "No condition — fallback", lang) : parts.joined(separator: " · ")
}

func radiusLabel(_ meters: Double, _ lang: Lang) -> String {
    let s = String(format: "%.1f km", meters / 1000)
    return lang == .en ? s : s.replacingOccurrences(of: ".", with: ",")
}

// MARK: - Route editor

/// Editor sheet for a single route: stops, mode, day + location conditions.
private struct RouteEditorView: View {
    @ObservedObject var store: DeparturesStore
    @State private var draft: Route
    @Environment(\.dismiss) private var dismiss

    init(store: DeparturesStore, route: Route) {
        self.store = store
        _draft = State(initialValue: route)
    }

    private var lang: Lang { store.lang }

    private var modes: [(label: String, value: String)] {
        [
            (L("Alles", "All", lang), "ALL"),
            (L("Metro", "Metro", lang), "SUBWAY"),
            (L("Tram", "Tram", lang), "TRAM"),
            (L("Bus", "Bus", lang), "BUS"),
            (L("Trein", "Train", lang), "RAIL"),
        ]
    }

    private var isExisting: Bool { store.routes.contains { $0.id == draft.id } }
    private var canSave: Bool { !draft.originStopId.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(L("Traject", "Route", lang)) {
                    field(L("Naam (optioneel)", "Name (optional)", lang)) {
                        TextField(L("Naam", "Name", lang), text: $draft.name, prompt: Text(L("Leeg = automatisch", "Empty = automatic", lang)))
                            .textFieldStyle(.roundedBorder).labelsHidden()
                    }
                    field(L("Vertrekhalte", "Departure stop", lang)) {
                        HStack {
                            Text(draft.originStopName.isEmpty ? L("Niet gekozen", "Not chosen", lang) : draft.originStopName)
                                .foregroundStyle(draft.originStopName.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                            Spacer()
                            StopSearchButton(store: store) { hit in
                                draft.originStopId = hit.id
                                draft.originStopName = hit.name
                                draft.originLat = hit.lat
                                draft.originLon = hit.lon
                            }
                        }
                    }
                    Picker(L("Vervoer", "Transport", lang), selection: $draft.modeFilter) {
                        ForEach(modes, id: \.value) { Text($0.label).tag($0.value) }
                    }
                    if !draft.destinationStopId.isEmpty {
                        Text(L("Met een bestemming bepaalt dit het vervoer van de eerste rit; eventuele overstappen worden automatisch berekend.",
                               "With a destination this sets the transport of the first leg; any transfers are computed automatically.", lang))
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    field(L("Bestemming", "Destination", lang)) {
                        HStack {
                            Text(draft.destinationStopId.isEmpty ? L("Alle richtingen", "All directions", lang) : draft.destinationName)
                                .foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            if !draft.destinationStopId.isEmpty {
                                Button {
                                    draft.destinationStopId = ""; draft.destinationName = ""
                                } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).help(L("Bestemming wissen", "Clear destination", lang))
                            }
                            StopSearchButton(store: store) { hit in
                                draft.destinationStopId = hit.id
                                draft.destinationName = hit.name
                            }
                        }
                    }
                }

                Section {
                    field(L("Op deze dagen (leeg = elke dag)", "On these days (empty = every day)", lang)) {
                        HStack(spacing: 4) {
                            ForEach(SettingsView.weekdayOrder, id: \.self) { weekday in
                                DayChip(label: SettingsView.weekdayLabel(weekday, lang), selected: draft.days.contains(weekday)) {
                                    if draft.days.contains(weekday) { draft.days.remove(weekday) }
                                    else { draft.days.insert(weekday) }
                                }
                            }
                        }
                    }
                } header: {
                    Text(L("Voorwaarde: dag", "Condition: day", lang))
                }

                Section {
                    Toggle(L("Alleen nabij een locatie", "Only near a location", lang), isOn: locationEnabledBinding)
                    if draft.location != nil {
                        Picker(L("Locatie", "Location", lang), selection: kindBinding) {
                            Text(L("Vertrekhalte", "Departure stop", lang)).tag(RouteLocation.Kind.nearOrigin)
                            Text(L("Eigen plek", "Custom place", lang)).tag(RouteLocation.Kind.custom)
                        }
                        .pickerStyle(.segmented)

                        if kindBinding.wrappedValue == .custom {
                            field(L("Plek", "Place", lang)) {
                                HStack {
                                    Text(draft.location?.label.isEmpty == false ? draft.location!.label : L("Niet gekozen", "Not chosen", lang))
                                        .foregroundStyle(.secondary).lineLimit(1)
                                    Spacer()
                                    StopSearchButton(store: store) { hit in
                                        draft.location?.lat = hit.lat ?? 0
                                        draft.location?.lon = hit.lon ?? 0
                                        draft.location?.label = hit.name
                                    }
                                }
                            }
                        }

                        field(L("Straal: \(radiusLabel(radiusBinding.wrappedValue, lang))", "Radius: \(radiusLabel(radiusBinding.wrappedValue, lang))", lang)) {
                            Slider(value: radiusBinding, in: 300...10000, step: 100)
                        }
                    }
                } header: {
                    Text(L("Voorwaarde: locatie", "Condition: location", lang))
                } footer: {
                    Text(L("Het traject is alleen actief als je binnen de straal van de gekozen plek bent. Vereist locatietoegang.",
                           "The route is only active when you're within the radius of the chosen place. Requires location access.", lang))
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if isExisting {
                    Button(role: .destructive) {
                        store.removeRoute(id: draft.id); dismiss()
                    } label: { Label(L("Verwijderen", "Delete", lang), systemImage: "trash") }
                }
                Spacer()
                Button(L("Annuleer", "Cancel", lang)) { dismiss() }
                Button(L("Bewaar", "Save", lang)) { save(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(12)
        }
        .frame(width: 460, height: 580)
    }

    private func save() {
        if isExisting { store.updateRoute(draft) } else { store.addRoute(draft) }
    }

    @ViewBuilder
    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }

    // Optional-nested bindings for the location condition.

    private var locationEnabledBinding: Binding<Bool> {
        Binding(
            get: { draft.location != nil },
            set: { on in
                if on {
                    draft.location = RouteLocation(
                        kind: .nearOrigin,
                        lat: draft.originLat ?? 0, lon: draft.originLon ?? 0,
                        label: draft.originStopName, radiusMeters: 1500
                    )
                } else {
                    draft.location = nil
                }
            }
        )
    }

    private var kindBinding: Binding<RouteLocation.Kind> {
        Binding(
            get: { draft.location?.kind ?? .nearOrigin },
            set: { if draft.location != nil { draft.location!.kind = $0 } }
        )
    }

    private var radiusBinding: Binding<Double> {
        Binding(
            get: { draft.location?.radiusMeters ?? 1500 },
            set: { if draft.location != nil { draft.location!.radiusMeters = $0 } }
        )
    }
}

/// A "Zoek halte" button that opens a popup with live search results.
private struct StopSearchButton: View {
    let store: DeparturesStore
    let onSelect: (StopHit) -> Void

    private var lang: Lang { store.lang }

    @State private var query = ""
    @State private var results: [StopHit] = []
    @State private var searching = false
    @State private var showPopup = false

    var body: some View {
        Button {
            showPopup = true
        } label: {
            Label(L("Zoek halte", "Search stop", lang), systemImage: "magnifyingglass")
        }
        .popover(isPresented: $showPopup, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField(L("Zoek halte", "Search stop", lang), text: $query, prompt: Text(L("Zoek halte…", "Search stop…", lang)))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit(runSearch)
                    Button(L("Zoek", "Search", lang), action: runSearch)
                        .disabled(query.trimmingCharacters(in: .whitespaces).count < 2)
                }

                Group {
                    if searching {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if results.isEmpty {
                        Text(L("Typ minstens 2 letters en klik Zoek.", "Type at least 2 letters and click Search.", lang))
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(results) { hit in
                                    Button {
                                        onSelect(hit)
                                        showPopup = false
                                        query = ""; results = []
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(hit.name)
                                                .foregroundStyle(.primary)
                                            HStack(spacing: 10) {
                                                ForEach(transportBadges(hit.modes, lang), id: \.label) { badge in
                                                    Label(badge.label, systemImage: badge.symbol)
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 6)
                                    Divider()
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(12)
            .frame(width: 320, height: 360)
        }
    }

    private func runSearch() {
        let q = query
        searching = true
        Task {
            let r = await store.searchStops(q)
            await MainActor.run {
                results = Array(r.prefix(15))
                searching = false
            }
        }
    }
}

/// The official Buy Me a Coffee button image, bundled as a resource so it stays
/// pixel-perfect on Retina and needs no network. Falls back to a native
/// rendition if the asset is somehow missing.
private struct BuyMeACoffeeLabel: View {
    @State private var hovering = false

    var body: some View {
        Group {
            if let img = Self.buttonImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 44)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Buy me a coffee")
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(.black.opacity(0.85))
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Color(red: 1.0, green: 0.86, blue: 0.0), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .shadow(color: .black.opacity(hovering ? 0.18 : 0.10), radius: hovering ? 7 : 4, y: hovering ? 3 : 2)
        .scaleEffect(hovering ? 1.02 : 1.0)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help("buymeacoffee.com/kierkels")
    }

    private static let buttonImage: NSImage? = {
        guard let url = Bundle.module.url(forResource: "bmc-button", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()
}

/// A small toggleable day button (Ma, Di, …).
private struct DayChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .frame(width: 30, height: 26)
                .background(
                    selected ? Color.accentColor : Color.secondary.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

/// SF Symbol for a route's chosen transport-mode filter (ALL/SUBWAY/TRAM/BUS/RAIL).
func modeIcon(_ modeFilter: String) -> String {
    switch modeFilter.uppercased() {
    case "SUBWAY", "METRO":     return "tram.tunnel.fill"
    case "TRAM":                return "tram.fill"
    case "BUS", "COACH":        return "bus.fill"
    case "RAIL", "LONG_DISTANCE": return "train.side.front.car"
    default:                    return "point.3.connected.trianglepath.dotted"  // Alles / onbekend
    }
}

/// Maps MOTIS transport modes to deduped (icon, label) badges, in a fixed order.
func transportBadges(_ modes: [String], _ lang: Lang) -> [(symbol: String, label: String)] {
    let categories: [(symbol: String, label: String)] = [
        ("train.side.front.car", L("Trein", "Train", lang)),
        ("tram.tunnel.fill", "Metro"),
        ("tram.fill", "Tram"),
        ("bus.fill", "Bus"),
        ("ferry.fill", L("Veerboot", "Ferry", lang)),
    ]
    func category(for mode: String) -> Int? {
        switch mode.uppercased() {
        case "SUBWAY", "METRO": return 1
        case "TRAM": return 2
        case "BUS", "COACH": return 3
        case "FERRY": return 4
        case let m where m.contains("RAIL") || m == "LONG_DISTANCE": return 0
        default: return nil
        }
    }
    var present = Set<Int>()
    for mode in modes { if let i = category(for: mode) { present.insert(i) } }
    return present.sorted().map { categories[$0] }
}
