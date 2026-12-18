import SwiftUI

struct VariaRadarStrip: View {
    let isConnected: Bool
    let threats: [RadarThreat]

    var body: some View {
        if isConnected {
            let maxThreat = threats.map { $0.threatLevel }.max() ?? 0
            let railColor: Color = maxThreat >= 2 ? .red : (maxThreat == 1 ? .orange : .green)

            VStack(spacing: 4) {
                Image(systemName: threats.isEmpty ? "checkmark.shield.fill" : "car.rear.waves.up.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(railColor, in: Circle())

                GeometryReader { geo in
                    ZStack(alignment: .top) {
                        Capsule()
                            .fill(railColor.opacity(0.28))
                            .frame(width: 14)
                            .frame(maxWidth: .infinity)

                        ForEach(threats) { threat in
                            let norm = max(0.0, min(1.0, Double(threat.distanceMeters) / 140.0))
                            VStack(spacing: 1) {
                                Circle()
                                    .fill(threat.color)
                                    .frame(width: 16, height: 16)
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                                Text("\(threat.distanceMeters)m")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 3)
                                    .background(.black.opacity(0.7), in: Capsule())
                            }
                            .offset(y: norm * max(20, geo.size.height - 28))
                        }
                    }
                }
            }
            .frame(width: 34)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
        }
    }
}
