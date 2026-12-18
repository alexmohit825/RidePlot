import SwiftUI
import Charts
import CoreLocation

struct ElevationClimbChart: View {
    let samples: [ElevationSample]
    let climbs: [ClimbSegment]
    let units: UnitSystem
    @Binding var selectedSample: ElevationSample?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Elevation Profile (Drag to Inspect)", systemImage: "chart.xyaxis.line")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                if let sel = selectedSample {
                    Text("\(units.formatDistance(sel.cumDist)) · \(units.formatElevation(sel.ele)) · \(String(format: "%.1f%%", sel.gradePct))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.cyan)
                }
            }

            if samples.count >= 2 {
                Chart {
                    ForEach(Array(samples.enumerated()), id: \.offset) { _, pt in
                        AreaMark(
                            x: .value("Distance", units == .imperial ? pt.cumDist / 1609.344 : pt.cumDist / 1000.0),
                            y: .value("Elevation", units == .imperial ? pt.ele * 3.28084 : pt.ele)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.orange.opacity(0.55), Color.orange.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        LineMark(
                            x: .value("Distance", units == .imperial ? pt.cumDist / 1609.344 : pt.cumDist / 1000.0),
                            y: .value("Elevation", units == .imperial ? pt.ele * 3.28084 : pt.ele)
                        )
                        .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.12))
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    }

                    if let sel = selectedSample {
                        RuleMark(x: .value("Selected", units == .imperial ? sel.cumDist / 1609.344 : sel.cumDist / 1000.0))
                            .foregroundStyle(.cyan)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4]))
                    }
                }
                .frame(height: 145)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard let plotFrame = proxy.plotFrame else { return }
                                        let xPos = value.location.x - geo[plotFrame].origin.x
                                        if let distVal: Double = proxy.value(atX: xPos) {
                                            let meters = units == .imperial ? distVal * 1609.344 : distVal * 1000.0
                                            selectedSample = samples.min(by: { abs($0.cumDist - meters) < abs($1.cumDist - meters) })
                                        }
                                    }
                                    .onEnded { _ in
                                        selectedSample = nil
                                    }
                            )
                    }
                }
            }

            if !climbs.isEmpty {
                Text("Detected Climbs (\(climbs.count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                ForEach(climbs) { climb in
                    ClimbProCard(climb: climb, units: units, progressFraction: nil)
                }
            }
        }
    }
}

struct ClimbProCard: View {
    let climb: ClimbSegment
    let units: UnitSystem
    let progressFraction: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(climb.category)
                    .font(.caption2.weight(.black))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.red.opacity(0.85), in: Capsule())
                    .foregroundStyle(.white)
                Text(climb.name)
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text("\(units.formatDistance(climb.lengthMeters)) · +\(units.formatElevation(climb.elevationGainMeters))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Label(String(format: "Avg %.1f%%", climb.avgGradePct), systemImage: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Label(String(format: "Max %.1f%%", climb.maxGradePct), systemImage: "flame.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                Spacer()
                Text("Starts @ \(units.formatDistance(climb.startDistMeters))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    HStack(alignment: .bottom, spacing: 2) {
                        let minE = climb.profileSlices.map { $0.elevationMeters }.min() ?? 0
                        let maxE = max(minE + 1, climb.profileSlices.map { $0.elevationMeters }.max() ?? 1)
                        ForEach(climb.profileSlices) { slice in
                            let hNorm = max(0.18, (slice.elevationMeters - minE) / (maxE - minE))
                            RoundedRectangle(cornerRadius: 2)
                                .fill(slice.gradeColor)
                                .frame(height: max(8, geo.size.height * hNorm))
                        }
                    }
                    if let prog = progressFraction {
                        Rectangle()
                            .fill(.cyan)
                            .frame(width: 3, height: geo.size.height)
                            .offset(x: geo.size.width * max(0, min(1, prog)))
                    }
                }
            }
            .frame(height: 44)
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
