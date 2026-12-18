import SwiftUI

struct SurfaceWaytypeBar: View {
    let title: String
    let slices: [BreakdownSlice]
    let units: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(slices) { slice in
                        let frac = max(0.03, slice.percentage / 100.0)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(slice.color)
                            .frame(width: max(8, geo.size.width * frac - 2))
                    }
                }
            }
            .frame(height: 12)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                ForEach(slices) { slice in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(slice.color)
                            .frame(width: 8, height: 8)
                        Text(slice.displayLabel)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        Text("\(Int(slice.percentage.rounded()))% · \(units.formatDistance(slice.distanceMeters))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct WeatherRibbonCard: View {
    let weather: WeatherTimeline
    let units: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Time-Warped Wind & Weather", systemImage: "wind")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Text("Max \(Int(weather.summary.maxWindMph.rounded())) mph · Rain \(Int(weather.summary.maxRainProb))%")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.cyan)
            }

            HStack(spacing: 8) {
                windBadge(label: "Headwind", pct: weather.summary.headwindPct, color: .red)
                windBadge(label: "Crosswind", pct: weather.summary.crosswindPct, color: .orange)
                windBadge(label: "Tailwind", pct: weather.summary.tailwindPct, color: .green)
            }

            if !weather.samples.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(weather.samples) { sample in
                            VStack(spacing: 4) {
                                Text(units.formatDistance(sample.distanceMeters))
                                    .font(.caption2.weight(.bold))
                                Image(systemName: "arrow.up.circle.fill")
                                    .foregroundStyle(sample.effectColor)
                                    .rotationEffect(.degrees(sample.windFromDeg - sample.legBearingDeg + 180))
                                Text("\(Int(sample.windSpeedMph.rounded())) mph")
                                    .font(.caption2.weight(.semibold))
                                Text("\(Int(sample.tempF))°F · \(Int(sample.precipProbPct))%")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func windBadge(label: String, pct: Double, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(Int(pct.rounded()))%")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}
