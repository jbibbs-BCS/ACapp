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
                TrendLines(trend: trend)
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

    var body: some View {
        Chart {
            ForEach(trend.series) { series in
                ForEach(series.points) { point in
                    LineMark(x: .value("Time", point.date), y: .value("Value", point.value),
                             series: .value("Series", series.name))
                }
                .foregroundStyle(by: .value("Series", series.name))
            }
        }
        .chartForegroundStyleScale(range: [Color.brandAccent, Color.healthWarning, Color.healthGood, Color.statusNeutral])
        .chartYAxis {
            AxisMarks { mark in
                AxisGridLine()
                AxisValueLabel {
                    if let value = mark.as(Double.self) { Text(trend.unit.text(value)) }
                }
            }
        }
        .frame(height: 230)
        .accessibilityLabel("Graph of \(trend.series.map(\.name).joined(separator: " and "))")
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
