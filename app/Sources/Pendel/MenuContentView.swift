import SwiftUI
import AppKit

private let amsterdamTZ = TimeZone(identifier: "Europe/Amsterdam") ?? .current

private let clockFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "nl_NL")
    f.timeZone = amsterdamTZ
    f.dateFormat = "HH:mm"
    return f
}()

/// "1u 16m" / "1h 16m", "47 min" — compact human duration from a minute count.
private func durationLabel(_ minutes: Int, _ lang: Lang) -> String {
    let h = minutes / 60, m = minutes % 60
    let hour = L("u", "h", lang)
    if h > 0 { return m > 0 ? "\(h)\(hour) \(m)m" : "\(h)\(hour)" }
    return "\(m) min"
}

struct MenuContentView: View {
    @ObservedObject var store: DeparturesStore

    private var lang: Lang { store.lang }
    private let disruptionsURL = URL(string: "https://www.ret.nl/home/reizen/omleidingen-verstoringen.html")!

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            Divider()

            departureList

            Divider()

            disruptions

            Divider()

            HStack {
                Button {
                    store.onOpenSettings?()
                } label: {
                    Label(L("Instellingen", "Settings", lang), systemImage: "gearshape")
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    store.triggerFetch()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help(L("Ververs", "Refresh", lang))

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.plain)
                .help(L("Afsluiten", "Quit", lang))
            }
            .font(.callout)
        }
        .padding(12)
        .frame(width: 300)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "tram.fill")
                Text(store.routeTitle)
                    .fontWeight(.semibold)
                Spacer()
                if store.routes.count > 1 {
                    routeSwitcher
                }
            }
            Text(statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Lets the user temporarily show another route, or return to automatic selection.
    private var routeSwitcher: some View {
        Menu {
            Button {
                store.setManualOverride(nil)
            } label: {
                Label(L("Automatisch", "Automatic", lang), systemImage: store.manualOverrideId == nil ? "checkmark" : "")
            }
            Divider()
            ForEach(store.routes) { route in
                Button {
                    store.setManualOverride(route.id)
                } label: {
                    Label(
                        store.displayName(for: route),
                        systemImage: store.manualOverrideId == route.id ? "checkmark" : ""
                    )
                }
            }
        } label: {
            Image(systemName: "arrow.triangle.swap")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("Traject wisselen", "Switch route", lang))
    }

    private var statusText: String {
        if let error = store.lastError {
            return L("Geen verbinding · \(error)", "No connection · \(error)", lang)
        }
        if let updated = store.lastUpdated {
            return L("Bijgewerkt om \(clockFormatter.string(from: updated))", "Updated at \(clockFormatter.string(from: updated))", lang)
        }
        return L("Laden…", "Loading…", lang)
    }

    @ViewBuilder
    private var departureList: some View {
        if store.isJourneyMode {
            let items = Array(store.upcomingJourneys.prefix(store.departuresToShow))
            if items.isEmpty {
                Text(store.plannerReturnedOptions
                     ? L("Geen reizen die met dit vervoer beginnen. Vanaf deze halte is de eerste rit een ander type — pas ‘Vervoer’ aan in dit traject.",
                         "No journeys that start with this transport. From this stop the first leg is a different type — adjust ‘Transport’ for this route.", lang)
                     : L("Geen reizen gevonden", "No journeys found", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(items) { JourneyRow(journey: $0, now: store.now, lang: lang) }
            }
        } else {
            let items = Array(store.upcoming.prefix(store.departuresToShow))
            if items.isEmpty {
                Text(L("Geen vertrektijden gevonden", "No departures found", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items) { DepartureRow(departure: $0, now: store.now, lang: lang) }
            }
        }
    }

    @ViewBuilder
    private var disruptions: some View {
        if store.alerts.isEmpty {
            Button {
                NSWorkspace.shared.open(disruptionsURL)
            } label: {
                Label(L("Geen storingen · bekijk RET-omleidingen", "No disruptions · view RET diversions", lang), systemImage: "checkmark.circle")
            }
            .buttonStyle(.plain)
            .font(.callout)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(store.alerts) { alert in
                    AlertRow(alert: alert)
                }
            }
        }
    }
}

private struct DepartureRow: View {
    let departure: Departure
    let now: Date
    let lang: Lang

    var body: some View {
        HStack(spacing: 8) {
            Text(departure.line.isEmpty ? "•" : departure.line)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .frame(minWidth: 18)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.secondary.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))

            Text(minutesLabel)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .frame(width: 52, alignment: .leading)

            Text(clockFormatter.string(from: departure.effective))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .strikethrough(departure.cancelled)

            Spacer()

            status
        }
    }

    @ViewBuilder
    private var status: some View {
        if departure.cancelled {
            Label(L("vervallen", "cancelled", lang), systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.red)
        } else if departure.delayMinutes > 0 {
            Label("+\(departure.delayMinutes)", systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.orange)
                .help(L("Vertraagd", "Delayed", lang))
        } else if departure.isRealtime {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.caption)
                .foregroundStyle(.green)
                .help(L("Live tijd", "Live time", lang))
        }
    }

    private var minutesLabel: String {
        if departure.cancelled { return "—" }
        let m = departure.minutes(from: now)
        return m == 0 ? L("nu", "now", lang) : "\(m) min"
    }
}

/// A line/route label chip (e.g. "E", "Intercity"), reused across rows.
private struct LineBadge: View {
    let line: String

    var body: some View {
        Text(line.isEmpty ? "•" : line)
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .frame(minWidth: 18)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.secondary.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
    }
}

/// A planned journey: compact one-liner (first vehicle's departure), tappable to
/// expand into the full transit-leg chain. Walking legs are never shown.
private struct JourneyRow: View {
    let journey: Journey
    let now: Date
    let lang: Lang
    @State private var expanded = false

    private var canExpand: Bool { journey.legs.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if canExpand { expanded.toggle() }
            } label: {
                compact
            }
            .buttonStyle(.plain)

            if expanded { expandedLegs }
        }
    }

    private var compact: some View {
        HStack(spacing: 10) {
            LineBadge(line: journey.first.line)

            // Hero: the countdown is the thing you glance at.
            Text(minutesLabel)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .frame(width: 70, alignment: .leading)

            Text(metaLine)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .strikethrough(journey.cancelled)

            Spacer(minLength: 4)

            status

            if canExpand {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }

    private var expandedLegs: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(journey.legs) { leg in
                HStack(spacing: 6) {
                    Text(clockFormatter.string(from: leg.departure))
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .leading)
                    LineBadge(line: leg.line)
                    Text("\(leg.fromName) → \(leg.toName)")
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }

    /// "09:29 → 09:48 · 19m" (direct) or "… · 1× overstap · 1u 16m" (with transfers).
    private var metaLine: String {
        var parts = ["\(clockFormatter.string(from: journey.firstDeparture)) → \(clockFormatter.string(from: journey.arrival))"]
        if journey.transfers > 0 {
            parts.append(L("\(journey.transfers)× overstap", "\(journey.transfers) transfer\(journey.transfers == 1 ? "" : "s")", lang))
        }
        parts.append(durationLabel(journey.travelMinutes, lang))
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var status: some View {
        if journey.cancelled {
            Label(L("vervallen", "cancelled", lang), systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.red)
        } else if journey.first.delayMinutes > 0 {
            Label("+\(journey.first.delayMinutes)", systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.orange)
                .help(L("Vertraagd", "Delayed", lang))
        } else if journey.firstIsRealtime {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.caption)
                .foregroundStyle(.green)
                .help(L("Live tijd", "Live time", lang))
        }
    }

    private var minutesLabel: String {
        if journey.cancelled { return "—" }
        let m = journey.minutes(from: now)
        return m == 0 ? L("nu", "now", lang) : "\(m) min"
    }
}

private struct AlertRow: View {
    let alert: AlertInfo

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.header)
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = alert.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if let urlString = alert.url, let url = URL(string: urlString) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
            }
        }
    }
}
