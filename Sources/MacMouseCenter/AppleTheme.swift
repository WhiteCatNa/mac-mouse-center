import SwiftUI
import AppKit

/// Native macOS frosted glass vibrancy backing (adapts automatically to Light / Dark Mode).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .windowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// Apple System Settings style grouped inset container with continuous squircle corners & hairline border.
struct AppleGroupedCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(padding: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark
                          ? Color.white.opacity(0.065)
                          : Color.white.opacity(0.76))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(0.11)
                            : Color.black.opacity(0.075),
                        lineWidth: 0.6
                    )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.045),
                radius: colorScheme == .dark ? 6 : 8,
                x: 0,
                y: 2
            )
    }
}

/// Authentic macOS System Settings rounded-square colored SF Symbol badge.
struct AppleSettingsIcon: View {
    let symbol: String
    let topColor: Color
    let bottomColor: Color
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [topColor, bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            Image(systemName: symbol)
                .font(.system(size: size * 0.50, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: bottomColor.opacity(0.28), radius: 2, x: 0, y: 1)
    }
}

/// Apple Batteries Widget circular progress ring (gracefully switches to an Apple hardware ring for wired/no-battery mice).
struct AppleBatteryRing: View {
    @Environment(\.colorScheme) private var colorScheme
    let percent: Int?
    let isCharging: Bool
    var isWired: Bool = false
    var symbol: String = "computermouse.fill"
    var diameter: CGFloat = 78

    private var progress: Double {
        guard let percent else { return 0 }
        return min(max(Double(percent) / 100.0, 0), 1)
    }

    private var ringColor: Color {
        if isCharging {
            return Color(red: 0.20, green: 0.78, blue: 0.35) // Apple System Green
        }
        guard let percent else {
            return Color(red: 0.00, green: 0.48, blue: 1.00) // Apple System Blue
        }
        if percent <= 20 {
            return Color(red: 1.00, green: 0.23, blue: 0.19) // Apple System Red
        }
        if percent <= 35 {
            return Color(red: 1.00, green: 0.62, blue: 0.04) // Apple System Orange
        }
        return Color(red: 0.20, green: 0.78, blue: 0.35) // Apple System Green
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08),
                    style: StrokeStyle(lineWidth: 7.5, lineCap: .round)
                )

            if percent != nil {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        ringColor,
                        style: StrokeStyle(lineWidth: 7.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.55, dampingFraction: 0.85), value: progress)
            } else {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(red: 0.28, green: 0.64, blue: 1.00).opacity(0.65),
                                Color(red: 0.42, green: 0.38, blue: 0.96).opacity(0.55)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                    )
            }

            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: symbol == "keyboard.fill" ? 20 : 22, weight: .medium))
                    .foregroundColor(.primary.opacity(0.88))
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(ringColor)
                } else if percent == nil {
                    Image(systemName: isWired ? "cable.connector" : "antenna.radiowaves.left.and.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.accentColor)
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Hairline inset divider matching macOS System Settings row rhythm.
struct AppleInsetDivider: View {
    @Environment(\.colorScheme) private var colorScheme
    var leadingInset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
    }
}

/// Refined section heading for grouped System Settings panels.
struct AppleSectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 6)
            .padding(.top, 2)
    }
}

/// Clean Apple-style pill badge.
struct AppleStatusPill: View {
    let icon: String?
    let text: String
    let tint: Color

    init(icon: String? = nil, text: String, tint: Color = .accentColor) {
        self.icon = icon
        self.text = text
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.13))
        )
        .foregroundColor(tint)
    }
}

/// Warning-free `onChange` bridge supporting macOS 13.0+ cleanly on macOS 14–26 SDKs.
extension View {
    @ViewBuilder
    func onValueChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        if #available(macOS 14.0, *) {
            self.onChange(of: value) { _, newValue in
                action(newValue)
            }
        } else {
            self.modifier(LegacyValueChangeModifier(value: value, action: action))
        }
    }
}

private struct LegacyValueChangeModifier<V: Equatable>: ViewModifier {
    let value: V
    let action: (V) -> Void
    @State private var previous: V?

    func body(content: Content) -> some View {
        content
            .onAppear { previous = value }
            .task(id: value) {
                if let prev = previous, prev != value {
                    action(value)
                }
                previous = value
            }
    }
}
