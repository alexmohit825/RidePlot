import SwiftUI

struct QuickStartGuideCard: View {
    @AppStorage("rideplot_hide_quickstart") private var hideOnLaunch: Bool = false
    @Binding var isPresented: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.2)) { isPresented = false }
                }

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "bicycle.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("How RidePlot Works")
                                .font(.headline.weight(.black))
                            Text("4 simple steps to plan & ride")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { isPresented = false }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Close guide")
                }

                VStack(alignment: .leading, spacing: 12) {
                    guideRow(
                        icon: "hand.tap.fill",
                        color: .orange,
                        title: "1. Tap the Map to Plot",
                        detail: "Tap Start, then tap where you want to go. Choose Road, Gravel, MTB, or Quiet at the top."
                    )
                    guideRow(
                        icon: "location.fill",
                        color: .cyan,
                        title: "2. Find Yourself in One Tap",
                        detail: "Tap the orange GPS button on the right anytime to center the map on your location."
                    )
                    guideRow(
                        icon: "play.circle.fill",
                        color: .green,
                        title: "3. Tap Ride for Live Cockpit",
                        detail: "Get voice turn-by-turn, live ClimbPro hills, wind alerts, and Garmin Varia radar."
                    )
                    guideRow(
                        icon: "heart.fill",
                        color: .red,
                        title: "4. Sync & Share",
                        detail: "Auto-save rides to Apple Health & Strava in Settings, or export GPX to Garmin & Wahoo."
                    )
                }

                Divider()

                Toggle(isOn: $hideOnLaunch) {
                    Text("Don't show this again")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(Color.accentColor)

                Button {
                    withAnimation(.easeOut(duration: 0.2)) { isPresented = false }
                } label: {
                    Text("Got It — Let's Ride")
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
            }
            .padding(20)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
            .padding(.horizontal, 20)
        }
    }

    private func guideRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
