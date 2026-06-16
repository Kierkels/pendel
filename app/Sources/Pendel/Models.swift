import Foundation

// MARK: - transitous (MOTIS) /api/v6/stoptimes response

struct StopTimesResponse: Decodable {
    let stopTimes: [StopTimeEntry]
    let place: Place?          // the queried stop; may carry station-wide alerts
}

struct StopTimeEntry: Decodable {
    let place: Place
    let mode: String?
    let realTime: Bool?
    let headsign: String?
    let routeShortName: String?
    let tripId: String?
    let cancelled: Bool?
    let tripCancelled: Bool?
    let alerts: [AlertDTO]?
}

struct Place: Decodable {
    let departure: Date?
    let scheduledDeparture: Date?
    let cancelled: Bool?
    let alerts: [AlertDTO]?
}

struct AlertDTO: Decodable {
    let headerText: String
    let descriptionText: String?
    let url: String?
    let effect: String?
}

// MARK: - transitous (MOTIS) /api/v6/plan response

struct PlanResponse: Decodable {
    let itineraries: [PlanItinerary]
}

struct PlanItinerary: Decodable {
    let startTime: Date?
    let endTime: Date?
    let transfers: Int?
    let legs: [PlanLeg]
}

struct PlanLeg: Decodable {
    let mode: String
    let from: PlanPlace
    let to: PlanPlace
    let startTime: Date?
    let endTime: Date?
    let scheduledStartTime: Date?
    let scheduledEndTime: Date?
    let realTime: Bool?
    let cancelled: Bool?
    let headsign: String?
    let routeShortName: String?
}

struct PlanPlace: Decodable {
    let name: String?
}

// MARK: - transitous (MOTIS) /api/v1/geocode response

struct GeocodeHit: Decodable {
    let type: String
    let name: String
    let id: String
    let modes: [String]?
    let lat: Double?
    let lon: Double?
}

// MARK: - Domain models

struct Departure: Identifiable {
    let id: String
    let tripId: String          // for looking up the trip's stop sequence
    let line: String            // routeShortName, e.g. "E"
    let headsign: String        // terminus, e.g. "Den Haag Centraal"
    /// Effective departure time (realtime when available, otherwise scheduled).
    let effective: Date
    let scheduled: Date
    let isRealtime: Bool
    let cancelled: Bool

    /// Whole minutes from `reference` until departure (floored, never negative).
    func minutes(from reference: Date) -> Int {
        max(0, Int(effective.timeIntervalSince(reference) / 60.0))
    }

    /// Seconds from `reference` until departure (may be negative once it has left).
    func seconds(from reference: Date) -> TimeInterval {
        effective.timeIntervalSince(reference)
    }

    /// Minutes the realtime departure runs behind schedule (0 if on time / unknown).
    var delayMinutes: Int {
        guard isRealtime else { return 0 }
        return max(0, Int((effective.timeIntervalSince(scheduled) / 60.0).rounded()))
    }
}

/// One transit leg of a planned journey (WALK legs are dropped before this is built).
struct JourneyLeg: Identifiable {
    let id: String
    let mode: String            // SUBWAY, REGIONAL_RAIL, TRAM, BUS, …
    let line: String            // routeShortName, e.g. "E" or "Intercity"
    let headsign: String        // terminus of this leg
    let fromName: String
    let toName: String
    /// Effective departure (realtime when available, otherwise scheduled).
    let departure: Date
    let scheduledDeparture: Date
    let arrival: Date
    let isRealtime: Bool
    let cancelled: Bool

    /// Minutes this leg's realtime departure runs behind schedule (0 if on time).
    var delayMinutes: Int {
        guard isRealtime else { return 0 }
        return max(0, Int((departure.timeIntervalSince(scheduledDeparture) / 60.0).rounded()))
    }
}

/// A planned door-to-door journey reduced to its transit legs. The first leg's
/// departure is what the menu bar counts down to (e.g. the metro you must catch).
struct Journey: Identifiable {
    let id: String
    let legs: [JourneyLeg]      // transit-only, in order; never empty

    var first: JourneyLeg { legs[0] }
    var firstDeparture: Date { legs[0].departure }
    var firstScheduled: Date { legs[0].scheduledDeparture }
    var firstIsRealtime: Bool { legs[0].isRealtime }
    var arrival: Date { legs[legs.count - 1].arrival }
    var transfers: Int { legs.count - 1 }
    var cancelled: Bool { legs.contains { $0.cancelled } }

    /// Total travel time from the first departure to the final arrival, in minutes.
    var travelMinutes: Int { max(0, Int(arrival.timeIntervalSince(firstDeparture) / 60.0)) }

    /// Whole minutes from `reference` until the first leg departs (floored, ≥ 0).
    func minutes(from reference: Date) -> Int {
        max(0, Int(firstDeparture.timeIntervalSince(reference) / 60.0))
    }

    /// Seconds from `reference` until the first leg departs (may go negative).
    func seconds(from reference: Date) -> TimeInterval {
        firstDeparture.timeIntervalSince(reference)
    }
}

struct AlertInfo: Identifiable {
    let id: String              // header used as dedup key
    let header: String
    let detail: String?
    let url: String?
}

struct StopHit: Identifiable {
    let id: String              // stopId for the API
    let name: String
    let modes: [String]
    let lat: Double?
    let lon: Double?
}

// MARK: - Routes (trajecten) with optional conditions

/// A configured route plus the optional conditions under which it should be the
/// active one. No conditions = always applicable (a fallback). Routes with
/// conditions that currently match take priority; list order breaks ties.
struct Route: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String                  // empty = derive "Origin → Dest"
    var originStopId: String
    var originStopName: String
    var originLat: Double?             // for the "near departure stop" location rule
    var originLon: Double?
    var destinationStopId: String
    var destinationName: String
    var modeFilter: String            // "SUBWAY", "ALL", …
    var days: Set<Int>                // Calendar weekday numbers; empty = any day
    var location: RouteLocation?      // nil = any location

    /// A route has conditions when it restricts by day and/or location.
    var isConditional: Bool { !days.isEmpty || location != nil }

    static func new() -> Route {
        Route(
            id: UUID(), name: "",
            originStopId: "", originStopName: "",
            originLat: nil, originLon: nil,
            destinationStopId: "", destinationName: "",
            modeFilter: "SUBWAY", days: [], location: nil
        )
    }
}

/// Location condition for a route: active only when the user is within `radiusMeters`
/// of either the route's departure stop (`.nearOrigin`) or a custom point (`.custom`).
struct RouteLocation: Codable, Equatable {
    enum Kind: String, Codable { case nearOrigin, custom }
    var kind: Kind
    var lat: Double                   // used for .custom (and as cache for .nearOrigin)
    var lon: Double
    var label: String                 // human label, e.g. "Nootdorp, Nootdorp"
    var radiusMeters: Double
}
