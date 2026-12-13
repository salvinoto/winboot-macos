import SwiftUI

/// A soft band of folded light behind the drive, fading into the system surface.
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .top) {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(colors: dark
                ? [Color(red: 0.08, green: 0.15, blue: 0.25), .clear]
                : [Color(red: 0.83, green: 0.92, blue: 1), Color(red: 0.962, green: 0.977, blue: 1), .white.opacity(0.4)],
                           startPoint: .top, endPoint: .bottom)
            if !reduceTransparency {
                ZStack {
                    RadialGradient(colors: [.white.opacity(dark ? 0.10 : 0.85), .clear],
                                   center: UnitPoint(x: 0.44, y: 0.36), startRadius: 24, endRadius: 285)
                    Ribbon(left: 53, right: 144, dip: 143, rise: 68)
                        .fill(LinearGradient(colors: [.cyan.opacity(0.23), .blue.opacity(0.04), .indigo.opacity(0.12)],
                                             startPoint: .topLeading, endPoint: .trailing))
                        .overlay(Ribbon(left: 53, right: 144, dip: 143, rise: 68)
                            .stroke(.white.opacity(dark ? 0.15 : 0.5), lineWidth: 1.2))
                        .blur(radius: 1.5)
                    Ribbon(left: 110, right: 36, dip: 205, rise: 172)
                        .fill(LinearGradient(colors: [.blue.opacity(0.22), .cyan.opacity(0.06), .blue.opacity(0.21)],
                                             startPoint: .leading, endPoint: .trailing))
                        .blur(radius: 5)
                    Ribbon(left: 145, right: 74, dip: 194, rise: 191)
                        .fill(LinearGradient(colors: [.white.opacity(dark ? 0.1 : 0.64), .cyan.opacity(0.12)],
                                             startPoint: .leading, endPoint: .trailing))
                        .overlay(Ribbon(left: 145, right: 74, dip: 194, rise: 191)
                            .stroke(.white.opacity(dark ? 0.19 : 0.8), lineWidth: 1.2))
                    Ribbon(left: 169, right: 119, dip: 72, rise: 259)
                        .fill(LinearGradient(colors: [.white.opacity(dark ? 0.07 : 0.7), .blue.opacity(0.15)],
                                             startPoint: .leading, endPoint: .trailing))
                        .blur(radius: 2.6)
                }
                .frame(height: 292)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.37), .init(color: .clear, location: 0.91)],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct Ribbon: Shape {
    let left, right, dip, rise: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        var path = Path()
        path.move(to: CGPoint(x: -10, y: left))
        path.addCurve(to: CGPoint(x: w + 10, y: right),
                      control1: CGPoint(x: 0.33 * w, y: dip),
                      control2: CGPoint(x: 0.64 * w, y: rise))
        path.addLine(to: CGPoint(x: w + 10, y: rect.height))
        path.addLine(to: CGPoint(x: -10, y: rect.height))
        path.closeSubpath()
        return path
    }
}

struct DriveArtwork: View {
    let screen: Wizard.Screen
    private static let drive = NSImage(named: "Drive") ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()

    var body: some View {
        Image(nsImage: Self.drive)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .shadow(color: .blue.opacity(0.21), radius: 12, y: 8)
            .shadow(color: .black.opacity(0.09), radius: 3, y: 3)
            .frame(width: 138, height: 138)
            .overlay(alignment: .bottomTrailing) {
                if screen == .done || screen == .review {
                    let done = screen == .done
                    Image(systemName: done ? "checkmark" : "exclamationmark")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .glassEffect(.regular.tint(done ? .green : .orange), in: .circle)
                        .offset(x: -2, y: -5)
                }
            }
            .accessibilityHidden(true)
    }
}
