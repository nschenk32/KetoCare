import SwiftUI
import UIKit

/// Colors are stored as "#RRGGBB" strings so they sync and export cleanly.
enum HexColor {
    static func color(_ hex: String?) -> Color? {
        guard let ui = uiColor(hex) else { return nil }
        return Color(uiColor: ui)
    }

    static func uiColor(_ hex: String?) -> UIColor? {
        guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    static func string(from color: Color) -> String {
        string(from: UIColor(color).cgColor) ?? "#888888"
    }

    static func string(from cg: CGColor) -> String? {
        guard let rgb = cg.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let c = rgb.components, c.count >= 3 else { return nil }
        let r = Int((c[0] * 255).rounded()), g = Int((c[1] * 255).rounded()), b = Int((c[2] * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    /// A palette offered when picking colors (people can also pick any color).
    static let palette = ["#E5484D", "#F76B15", "#FFC53D", "#46A758", "#12A594", "#0090FF",
                          "#3E63DD", "#8E4EC6", "#D6409F", "#8D8D8D", "#AD7F58", "#1C2024"]
}

/// A small colored dot used next to item and metric names.
struct ColorDot: View {
    let hex: String?
    var size: CGFloat = 12
    var body: some View {
        if let color = HexColor.color(hex) {
            Circle().fill(color).frame(width: size, height: size)
                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
                .accessibilityHidden(true)
        }
    }
}

/// Swatches + system color picker, bound to a hex string.
struct HexColorPicker: View {
    let title: String
    @Binding var hex: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                Spacer()
                if hex != nil { Button("Clear") { hex = nil }.font(.callout) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(HexColor.palette, id: \.self) { h in
                    Button { hex = h } label: {
                        Circle().fill(HexColor.color(h) ?? .gray).frame(height: 30)
                            .overlay(Circle().strokeBorder(.primary, lineWidth: hex == h ? 2.5 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(h)
                }
            }
            ColorPicker("Custom color", selection: Binding(
                get: { HexColor.color(hex) ?? .gray },
                set: { hex = HexColor.string(from: $0) }), supportsOpacity: false)
        }
        .padding(.vertical, 4)
    }
}
