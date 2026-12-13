import SwiftUI
import UIKit
import ConstellateCore

/// Warm paper, clay and candlelight. Liquid Glass sits on top of a softly glowing background.
enum Theme {
    static let paper = Color(hex: 0xF7EEE2)
    static let paperDeep = Color(hex: 0xEFDCC6)
    static let card = Color(hex: 0xFFF9F1)
    static let ink = Color(hex: 0x2B1F18)
    static let muted = Color(hex: 0x6F5F53)
    static let accent = Color(hex: 0xA4532B)
    static let ember = Color(hex: 0xE9A35F)
    static let rose = Color(hex: 0xD98C7A)
    static let night = Color(hex: 0x2A1E26)
    static let nightDeep = Color(hex: 0x1C141A)
    static let starlight = Color(hex: 0xF6E7CF)
    static let gold = Color(hex: 0xE8B865)

    struct FacetColors {
        let tint: Color
        let text: Color
    }

    static func colors(for facet: Facet) -> FacetColors {
        switch facet {
        case .genre: return FacetColors(tint: Color(hex: 0xF0D9B5), text: Color(hex: 0x5E4210))
        case .form: return FacetColors(tint: Color(hex: 0xE6DCCF), text: Color(hex: 0x4F4338))
        case .trope: return FacetColors(tint: Color(hex: 0xF2C7B0), text: Color(hex: 0x7F3517))
        case .theme: return FacetColors(tint: Color(hex: 0xE9CFC9), text: Color(hex: 0x6E2F2A))
        case .mood: return FacetColors(tint: Color(hex: 0xD6E3C4), text: Color(hex: 0x34522A))
        case .pace: return FacetColors(tint: Color(hex: 0xDCE3C0), text: Color(hex: 0x45522A))
        case .style: return FacetColors(tint: Color(hex: 0xE2D3EA), text: Color(hex: 0x553A6E))
        case .setting: return FacetColors(tint: Color(hex: 0xF3E0A9), text: Color(hex: 0x5E4A0E))
        case .contentWarning: return FacetColors(tint: Color(hex: 0xE8D5D5), text: Color(hex: 0x6B2C2C))
        case .custom: return FacetColors(tint: Color(hex: 0xE4DAD0), text: Color(hex: 0x4F4338))
        }
    }

    static func serif(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    static func configureAppearance() {
        let ink = UIColor(red: 0x2B / 255, green: 0x1F / 255, blue: 0x18 / 255, alpha: 1)
        let appearance = UINavigationBar.appearance()
        if let large = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle)
            .withDesign(.serif)?.withSymbolicTraits(.traitBold) {
            appearance.largeTitleTextAttributes = [.font: UIFont(descriptor: large, size: 0), .foregroundColor: ink]
        }
        if let inline = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .headline).withDesign(.serif) {
            appearance.titleTextAttributes = [.font: UIFont(descriptor: inline, size: 0), .foregroundColor: ink]
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Paper with two soft glows behind it, like lamplight, so the glass has something warm to bend.
struct WarmBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.paper, Theme.paperDeep], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(Theme.ember.opacity(0.30))
                .frame(width: 380, height: 380)
                .blur(radius: 90)
                .offset(x: 150, y: -280)
            Circle()
                .fill(Theme.rose.opacity(0.22))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: -160, y: 240)
        }
        .ignoresSafeArea()
    }
}

/// A rounded card of warm glass.
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .padding(14)
            .glassEffect(.regular.tint(Theme.card.opacity(0.5)), in: .rect(cornerRadius: cornerRadius))
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 22) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius))
    }

    func sectionTitleStyle() -> some View {
        font(Theme.serif(.title3)).foregroundStyle(Theme.ink)
    }
}
