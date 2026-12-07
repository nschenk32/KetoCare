import Charts
import SwiftUI

/// One chart for any numeric metric. Everything it shows (title, unit, target band, alert lines,
/// style) comes from the metric's definition, so new metrics chart without code changes.
struct MetricChart: View {
    let metric: MetricDefinition
    let entries: [LogEntry]
    let from: Date
    let to: Date
    var sessions: [ModeSession] = []

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    private var tint: Color { HexColor.color(metric.colorHex) ?? .accentColor }

    private var points: [Point] {
        if metric.chartStyle == .dailyBars {
            let cal = Calendar.current
            var out: [Point] = []
            var day = cal.startOfDay(for: from)
            var i = 0
            while day <= to {
                if let v = metric.aggregate(on: day) { out.append(Point(id: i, date: day, value: v)) }
                day = cal.date(byAdding: .day, value: 1, to: day) ?? to.addingTimeInterval(1)
                i += 1
            }
            return out
        }
        return entries.enumerated().compactMap { i, e in
            guard let t = e.timestamp, let v = e.value?.doubleValue else { return nil }
            return Point(id: i, date: t, value: v)
        }
    }

    var body: some View {
        let pts = points
        Chart {
            if let range = metric.targetRange {
                RectangleMark(xStart: .value("From", from), xEnd: .value("To", to),
                              yStart: .value("Low", range.lowerBound), yEnd: .value("High", range.upperBound))
                    .foregroundStyle(tint.opacity(0.12))
            }
            ForEach(sessions.filter { s in (s.startedAt ?? .distantFuture) <= to && (s.endedAt ?? .distantFuture) >= from }, id: \.objectID) { s in
                RectangleMark(xStart: .value("Start", max(s.startedAt ?? from, from)),
                              xEnd: .value("End", min(s.endedAt ?? to, to)))
                    .foregroundStyle((HexColor.color(s.mode?.colorHex) ?? .orange).opacity(0.12))
            }
            if let lo = metric.alertLow?.doubleValue {
                RuleMark(y: .value("Alert low", lo)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.red.opacity(0.7))
            }
            if let hi = metric.alertHigh?.doubleValue {
                RuleMark(y: .value("Alert high", hi)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.red.opacity(0.7))
            }
            if let goal = metric.dailyGoal?.doubleValue, metric.chartStyle == .dailyBars {
                RuleMark(y: .value("Goal", goal)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(.secondary)
            }
            ForEach(pts) { p in
                if metric.chartStyle == .dailyBars {
                    BarMark(x: .value("Day", p.date, unit: .day), y: .value(metric.displayName, p.value))
                        .foregroundStyle(tint)
                } else if metric.chartStyle == .points {
                    PointMark(x: .value("Time", p.date), y: .value(metric.displayName, p.value))
                        .foregroundStyle(metric.isOutOfAlertRange(p.value) ? Color.red : tint)
                } else {
                    LineMark(x: .value("Time", p.date), y: .value(metric.displayName, p.value))
                        .foregroundStyle(tint)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Time", p.date), y: .value(metric.displayName, p.value))
                        .foregroundStyle(metric.isOutOfAlertRange(p.value) ? Color.red : tint)
                        .symbolSize(pts.count > 60 ? 8 : 24)
                }
            }
        }
        .chartXScale(domain: from...to)
        .chartYAxisLabel(metric.unit ?? "")
        .accessibilityLabel("\(metric.displayName) chart")
    }
}

enum ChartRange: String, CaseIterable, Identifiable {
    case week = "7D", twoWeeks = "14D", month = "30D", quarter = "90D", year = "1Y"
    var id: String { rawValue }
    var days: Int {
        switch self {
        case .week: return 7
        case .twoWeeks: return 14
        case .month: return 30
        case .quarter: return 90
        case .year: return 365
        }
    }
    var from: Date { Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date() }
}
