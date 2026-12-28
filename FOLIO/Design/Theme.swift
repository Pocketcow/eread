import SwiftUI

extension ColorToken {
    var color: Color { Color(hex: rawValue) }
}

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

/// Sleek dark app chrome; warm paper inside the reader. No gradients-for-decoration,
/// no blue system defaults: accent amber, hairline separators, serif titles.
enum Palette {
    static let background = Color(hex: "#0B0B10")
    static let surface    = Color(hex: "#14141B")
    static let surface2   = Color(hex: "#1C1C25")
    static let hairline   = Color.white.opacity(0.08)
    static let accent     = Color(hex: "#D9A441")
    static let accentDim  = Color(hex: "#8A6A2A")
    static let text       = Color(hex: "#EDEDEA")
    static let secondary  = Color(hex: "#9A9AA3")
    static let danger     = Color(hex: "#E05C5C")
}

enum FolioFont {
    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    static func title(_ size: CGFloat) -> Font { .custom("Georgia", size: size) } // falls back gracefully
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FolioFont.ui(15, weight: .semibold))
            .foregroundStyle(Palette.background)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Palette.accent.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FolioFont.ui(15, weight: .medium))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(Palette.surface2)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    func folioCard() -> some View {
        self.padding(14)
            .background(Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Palette.hairline, lineWidth: 0.5))
    }
}
