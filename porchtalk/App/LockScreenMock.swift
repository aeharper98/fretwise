import SwiftUI

/// A Lock Screen for App Store screenshots only (launch argument -lock <saying id>): a wallpaper,
/// the clock, and the real widget tile at the bottom where iOS 26 lets you put it.
struct LockScreenMock: View {
    let saying: Saying
    let label: String

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.27),
                                    Color(red: 0.42, green: 0.25, blue: 0.30),
                                    Color(red: 0.86, green: 0.52, blue: 0.29),
                                    Color(red: 0.97, green: 0.78, blue: 0.48)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.top, 64)
                Text("9:41")
                    .font(.system(size: 112, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                VStack(spacing: 10) {
                    Text("Sayings from where you are")
                        .font(.system(size: 30, weight: .bold, design: .serif))
                    Text("A new one every hour, right on your Lock Screen.")
                        .font(.system(size: 17, weight: .medium))
                        .opacity(0.85)
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .padding(.horizontal, 32)
                Spacer()
                SayingTile(saying: saying, label: label, style: .rectangular)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                    .frame(width: 170, height: 76)
                    .environment(\.colorScheme, .dark)
                HStack {
                    circleButton("flashlight.off.fill")
                    Spacer()
                    circleButton("camera.fill")
                }
                .padding(.horizontal, 46)
                .padding(.top, 26)
                .padding(.bottom, 30)
            }
        }
        .statusBarHidden(false)
    }

    private func circleButton(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 22, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(.ultraThinMaterial.opacity(0.6), in: Circle())
            .environment(\.colorScheme, .dark)
    }
}
