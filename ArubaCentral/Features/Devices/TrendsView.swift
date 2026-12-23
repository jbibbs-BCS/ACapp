import Charts
import Combine
import SwiftUI

@MainActor
final class TrendsViewModel: ObservableObject {
    @Published private(set) var state: LoadState<Trend> = .idle

    private let source: TrendSource
    private let apiClient: CentralAPIClientProtocol

    init(source: TrendSource, apiClient: CentralAPIClientProtocol) {
        self.source = source
        self.apiClient = apiClient
    }

    func load(_ chart: TrendChart, _ period: TrendPeriod) async {
        state = .loading
        do {
            let trend = try await apiClient.fetchTrend(chart, from: source, period: period)
            if !Task.isCancelled { state = .loaded(trend) }
        } catch {
            if !Task.isCancelled { state = .error(error as? APIError ?? .networkError) }
        }
    }
}

/// Graphs for one device, port or site. Each graph is one call, made when it is shown.
struct TrendsView: View {
    @StateObject private var viewModel: TrendsViewModel
    @State private var chart: TrendChart
    @State private var period = TrendPeriod.day
    private let charts: [TrendChart]
    private let name: String

    init(source: TrendSource, charts: [TrendChart], name: String, apiClient: CentralAPIClientProtocol) {
        self.charts = charts
        self.name = name
        _chart = State(initialValue: charts[0])
        _viewModel = StateObject(wrappedValue: TrendsViewModel(source: source, apiClient: apiClient))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if charts.count > 1 { chartPicker }
                LoadStateView(state: viewModel.state, content: { card($0) }, retry: { Task { await load() } })
                    .frame(minHeight: 320)
            }
            .frame(maxWidth: 900)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground)
        .navigationTitle("Trends")
        .navigationSubtitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("Period", selection: $period) {
                    ForEach(TrendPeriod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
        .task(id: "\(chart.rawValue)-\(period.rawValue)") { await load() }
    }

    private func load() async { await viewModel.load(chart, period) }

    private var chartPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(charts) { option in
                    FilterChip(label: option.rawValue, isSelected: option == chart) { chart = option }
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ trend: Trend) -> some View {
        if trend.series.isEmpty {
            ContentUnavailableView("Nothing to graph", systemImage: "chart.xyaxis.line",
                                   description: Text("Central has no \(chart.rawValue.lowercased()) readings for this period."))
        } else {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chart.rawValue).font(.title3.bold())
                    Text(chart.explanation).font(.subheadline).foregroundStyle(.secondary)
                }
                TrendLines(trend: trend, period: period)
                Divider()
                ForEach(trend.series) { series in summary(series, trend.unit) }
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(18)
            .cardStyle(cornerRadius: 24)
        }
    }

    private func summary(_ series: TrendSeries, _ unit: TrendUnit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(series.name).font(.subheadline.weight(.semibold))
            HStack(spacing: 12) {
                StatText(value: unit.text(series.points.last?.value ?? 0), label: "Latest")
                StatText(value: unit.text(series.points.map(\.value).max() ?? 0), label: "Highest")
                StatText(value: unit.text(series.points.map(\.value).min() ?? 0), label: "Lowest")
            }
        }
    }

    private var note: String? {
        guard chart == .traffic, viewModel.state.value?.unit == .bytes else { return nil }
        return "Data moved per sample, as Central reports it."
    }
}

private struct TrendLines: View {
    let trend: Trend
    let period: TrendPeriod
    /// The moment under the finger.
    @State private var touched: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            readout
            Chart {
                lines
                if let touched {
                    RuleMark(x: .value("Time", touched))
                        .foregroundStyle(Color.statusNeutral.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartForegroundStyleScale(range: [Color.brandAccent, Color.healthWarning, Color.healthGood, Color.statusNeutral])
            .chartLegend(position: .top, alignment: .leading, spacing: 12)
            .chartYScale(domain: trend.valueRange)
            .chartYAxis { valueAxis }
            .chartXAxis { timeAxis }
            .chartYAxisLabel(trend.unit.axisTitle, position: .topLeading)
            .chartXAxisLabel(period == .week ? "Day" : "Time of day", alignment: .center)
            .chartXSelection(value: $touched)
            .frame(height: 300)
            .accessibilityLabel("Graph of \(trend.series.map(\.name).joined(separator: " and "))")
        }
    }

    /// Always takes the same room, so the graph doesn't jump when touched.
    private var readout: some View {
        Group {
            if let touched, let first = trend.readings(near: touched).first {
                let values = trend.readings(near: touched).map { "\($0.name) \(trend.unit.text($0.point.value))" }
                Text("\(time(first.point.date)): \(values.joined(separator: ", "))").fontWeight(.semibold)
            } else {
                Text("Touch the graph to read any moment.").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .lineLimit(2, reservesSpace: true)
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    @ChartContentBuilder
    private var lines: some ChartContent {
        ForEach(trend.series) { series in
            ForEach(series.points) { point in
                LineMark(x: .value("Time", point.date), y: .value(trend.unit.axisTitle, point.value),
                         series: .value("Line", series.name))
            }
            .foregroundStyle(by: .value("Line", series.name))
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }

    private var valueAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { mark in
            AxisGridLine()
            AxisValueLabel {
                if let value = mark.as(Double.self) { Text(trend.unit.text(value)).font(.footnote) }
            }
        }
    }

    @AxisContentBuilder
    private var timeAxis: some AxisContent {
        switch period {
        case .threeHours:
            AxisMarks(values: .stride(by: .minute, count: 30)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.footnote)
            }
        case .day:
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour()).font(.footnote)
            }
        case .week:
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.weekday(.abbreviated)).font(.footnote)
            }
        }
    }
}

/// The way from a device or site to its graphs.
struct TrendsLinkCard: View {
    let source: TrendSource
    var hasPortReadings = true
    let name: String
    let apiClient: CentralAPIClientProtocol

    private var charts: [TrendChart] {
        hasPortReadings ? source.charts : source.charts.filter { $0 != .traffic && $0 != .errors }
    }

    var body: some View {
        PageLink(id: "trends-\(name)") {
            TrendsView(source: source, charts: charts, name: name, apiClient: apiClient)
        } label: {
            CardRow {
                HStack(spacing: 12) {
                    IconTile(systemImage: "chart.xyaxis.line", color: .brandAccent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Trends").font(.body.weight(.semibold))
                        Text(charts.map(\.rawValue).joined(separator: ", "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
    }
}
