import SwiftUI

/// Visual language for the Drops app.
///
/// Deliberately calmer than the lab screens: a soft gradient ground, one accent that
/// never competes with itself, and generous spacing. The rule applied throughout is
/// that a person should understand a screen in one glance — status is a colour and a
/// number, control is one obvious button, and everything technical is behind a tap.
enum Theme {

    // MARK: Colours

    /// Accent pair. Used as a gradient on primary controls only.
    static let accent = Color(red: 0.42, green: 0.36, blue: 0.95)
    static let accentSoft = Color(red: 0.58, green: 0.47, blue: 1.00)

    /// Background wash, top to bottom. Kept low-contrast so cards float without a border.
    static let backgroundTop = Color(red: 0.97, green: 0.96, blue: 1.00)
    static let backgroundBottom = Color(red: 0.93, green: 0.94, blue: 0.99)

    static let card = Color.white
    static let ink = Color(red: 0.11, green: 0.10, blue: 0.16)
    static let inkSoft = Color(red: 0.45, green: 0.44, blue: 0.52)

    /// Semantic states.
    static let good = Color(red: 0.16, green: 0.68, blue: 0.44)
    static let warn = Color(red: 0.95, green: 0.60, blue: 0.18)
    static let bad = Color(red: 0.90, green: 0.30, blue: 0.34)

    // MARK: Metrics

    static let cardRadius: CGFloat = 24
    static let innerRadius: CGFloat = 16
    static let pagePadding: CGFloat = 20

    // MARK: Gradients

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentSoft],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var pageGradient: LinearGradient {
        LinearGradient(colors: [backgroundTop, backgroundBottom],
                       startPoint: .top, endPoint: .bottom)
    }

    /// Colour for a charge level. Thresholds match how people actually think about
    /// battery: fine, getting low, put them away.
    static func chargeColor(_ percent: Int) -> Color {
        if percent <= 15 { return bad }
        if percent <= 35 { return warn }
        return good
    }
}

// MARK: - Building blocks

/// A soft white card. One shadow, no border, so stacking them stays quiet.
struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.06), radius: 16, x: 0, y: 8)
    }
}

/// Page title block: a large line and a quiet subtitle.
struct PageHeader: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A labelled row used inside cards.
struct InfoRow: View {
    let icon: String
    let title: String
    let value: String
    var tint: Color = Theme.inkSoft

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Primary action button: full width, gradient, generous height.
struct PrimaryButton: View {
    let title: String
    var icon: String?
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .foregroundStyle(.white)
            // `background(_:in:)` needs one concrete ShapeStyle, so the conditional
            // resolves to AnyShapeStyle first rather than a Group of two view types.
            .background(
                AnyShapeStyle(enabled ? AnyShapeStyle(Theme.accentGradient)
                                      : AnyShapeStyle(Color.gray.opacity(0.35))),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .shadow(color: enabled ? Theme.accent.opacity(0.35) : .clear,
                    radius: 14, x: 0, y: 8)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
