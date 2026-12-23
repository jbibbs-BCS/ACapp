import SwiftUI
import WidgetKit

@main
struct NetworkWidgetBundle: WidgetBundle {
    var body: some Widget { NetworkStatusWidget() }
}

struct NetworkStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NetworkStatus", provider: StatusProvider()) { entry in
            StatusView(entry: entry)
                .containerBackground(for: .widget) { Color("WidgetBackground") }
        }
        .configurationDisplayName("Network Status")
        .description("Devices down, critical alerts and the sites that need attention.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct StatusEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has signed in and loaded once.
    let snapshot: StatusSnapshot?

    /// Old enough that the numbers may well be wrong.
    var isStale: Bool {
        guard let snapshot else { return false }
        return date.timeIntervalSince(snapshot.date) > 2 * 3_600
    }
}

struct StatusProvider: TimelineProvider {
    /// iOS allows a widget a few dozen refreshes a day, so asking much more often would only use
    /// them up by midday.
    private static let interval: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> StatusEntry { StatusEntry(date: Date(), snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(StatusEntry(date: Date(), snapshot: StatusStore.load() ?? (context.isPreview ? .sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        Task { @MainActor in
            let now = Date()
            var snapshot = StatusStore.load()
            // Numbers the app just loaded are used as they are, without asking Central again.
            let isFresh = snapshot.map { now.timeIntervalSince($0.date) < Self.interval - 60 } ?? false
            if !isFresh, let fetched = try? await StatusFeed(baseURL: StatusStore.region.baseURL).fetch() {
                StatusStore.save(fetched)
                snapshot = fetched
            }
            var entries = [StatusEntry(date: now, snapshot: snapshot)]
            // Marks the numbers as old on time, even if iOS holds back the next refresh.
            if let snapshot {
                let staleAt = snapshot.date.addingTimeInterval(2 * 3_600 + 1)
                if staleAt > now { entries.append(StatusEntry(date: staleAt, snapshot: snapshot)) }
            }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.interval))))
        }
    }
}

// MARK: - Views

struct StatusView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 8) {
                header(snapshot)
                if family == .systemSmall { small(snapshot) } else { medium(snapshot) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 8) {
                Image("BrandMark").resizable().scaledToFit().frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("Open the app once to start")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func header(_ snapshot: StatusSnapshot) -> some View {
        HStack(spacing: 6) {
            Image("BrandMark").resizable().scaledToFit().frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .accessibilityHidden(true)
            HStack(spacing: 3) {
                if entry.isStale { Image(systemName: "exclamationmark.triangle.fill") }
                Text(snapshot.date, format: .dateTime.hour().minute())
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(entry.isStale ? Color("StatusWarning") : Color.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(entry.isStale ? "Old numbers, updated" : "Updated") \(snapshot.date.formatted(date: .omitted, time: .shortened))")
            Spacer(minLength: 0)
            if family == .systemMedium, snapshot.needAttention > 3 {
                Text("\(snapshot.needAttention) sites affected").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func small(_ snapshot: StatusSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                number(snapshot.down, "Down")
                number(snapshot.critical, "Critical")
            }
            Spacer(minLength: 0)
            tally("APs up", snapshot.accessPoints)
            tally("Switches up", snapshot.switches)
        }
    }

    private func medium(_ snapshot: StatusSnapshot) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    number(snapshot.down, "Down")
                    number(snapshot.critical, "Critical")
                }
                Spacer(minLength: 0)
                tally("APs up", snapshot.accessPoints)
                tally("Switches up", snapshot.switches)
            }
            .frame(width: 128, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                if snapshot.worst.isEmpty {
                    allHealthy(snapshot)
                } else {
                    ForEach(snapshot.worst.prefix(3)) { line($0) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "APs up  412/415", in red when one is down.
    private func tally(_ label: String, _ tally: StatusSnapshot.Tally) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text(verbatim: "\(tally.up)/\(tally.total)")
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(tally.down > 0 ? Color("StatusCritical") : Color.primary)
        }
        .font(.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(tally.up) of \(tally.total), \(tally.down) down")
    }

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)")
                .font(.title.bold())
                .monospacedDigit()
                .foregroundStyle(value > 0 ? Color("StatusCritical") : Color.primary)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }

    private func line(_ site: StatusSnapshot.SiteLine) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(site.name).font(.footnote.weight(.semibold))
                Spacer(minLength: 2)
                Text("\(site.healthPct)%")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(healthColor(site.healthPct))
            }
            if let down = site.downText { Text(down).font(.caption2).foregroundStyle(Color("StatusCritical")) }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(site.name), health \(site.healthPct) percent, \(site.downText ?? "nothing down")")
    }

    private func healthColor(_ percent: Int) -> Color {
        percent < 50 ? Color("StatusCritical") : percent < 80 ? Color("StatusWarning") : Color("StatusGood")
    }

    private func allHealthy(_ snapshot: StatusSnapshot) -> some View {
        Label("\(snapshot.siteCount) sites healthy", systemImage: "checkmark.circle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color("StatusGood"))
    }
}

extension StatusSnapshot {
    /// Made-up sites for the widget gallery.
    static let sample = StatusSnapshot(date: Date(), sites: [
        SiteLine(name: "Oakridge High", healthPct: 46, accessPoints: Tally(up: 45, down: 3, total: 48),
                 switches: Tally(up: 7, down: 1, total: 8)),
        SiteLine(name: "Cedar Middle", healthPct: 68, accessPoints: Tally(up: 30, down: 2, total: 32),
                 switches: Tally(up: 5, down: 0, total: 5)),
        SiteLine(name: "Elm Primary", healthPct: 97, accessPoints: Tally(up: 24, down: 0, total: 24),
                 switches: Tally(up: 4, down: 0, total: 4)),
    ], clients: 2_104, critical: 2)
}

#Preview(as: .systemMedium) {
    NetworkStatusWidget()
} timeline: {
    StatusEntry(date: Date(), snapshot: .sample)
}
