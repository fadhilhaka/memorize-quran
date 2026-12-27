import SwiftUI
import UIKit

/// A plain color that can be mixed. Letters are mixed with the paper instead of being made see-through, so that
/// joined letters never show their seams.
struct Tone: Equatable {
    let red: Double, green: Double, blue: Double

    init(_ hex: Int) {
        red = Double(hex >> 16 & 255) / 255
        green = Double(hex >> 8 & 255) / 255
        blue = Double(hex & 255) / 255
    }

    private init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }

    func mixed(with other: Tone, _ part: Double) -> Tone {
        let t = clamp(part)
        return Tone(red: mix(red, other.red, t), green: mix(green, other.green, t), blue: mix(blue, other.blue, t))
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
}

/// Warm paper, black ink, gold and lapis, as in the illuminated Qurans of Cairo; at night, ivory ink on deep blue.
/// Gold belongs to the reciter, blue to the person reciting back.
struct Theme: Equatable {
    let isDark: Bool
    /// `waiting` is the color of words the voice has not reached yet, `dots` that of the small signs above the page.
    let paper, sheet, ink, soft, faint, dots, waiting, gold, leaf, paleLeaf, lapis, deepLapis, red, you: Tone

    static let light = Theme(isDark: false, paper: Tone(0xFBF5E9), sheet: Tone(0xFFFDF6), ink: Tone(0x221B13), soft: Tone(0x6E6250), faint: Tone(0xE6DAC2), dots: Tone(0xC2AF86), waiting: Tone(0xA98A56),
                             gold: Tone(0x9A6B1F), leaf: Tone(0xD3A84E), paleLeaf: Tone(0xF0D79A), lapis: Tone(0x1F3D70), deepLapis: Tone(0x172F59),
                             red: Tone(0xA93A22), you: Tone(0x1F3D70))
    static let dark = Theme(isDark: true, paper: Tone(0x0F1420), sheet: Tone(0x161C2B), ink: Tone(0xF2E9D8), soft: Tone(0xA9A392), faint: Tone(0x2A3142), dots: Tone(0x57617A), waiting: Tone(0x8C7B57),
                            gold: Tone(0xD9B469), leaf: Tone(0xD9B469), paleLeaf: Tone(0xF3DDA6), lapis: Tone(0x22437A), deepLapis: Tone(0x182F59),
                            red: Tone(0xE0705A), you: Tone(0x8DB4FF))

    init(_ scheme: ColorScheme) { self = scheme == .dark ? .dark : .light }

    private init(isDark: Bool, paper: Tone, sheet: Tone, ink: Tone, soft: Tone, faint: Tone, dots: Tone, waiting: Tone, gold: Tone, leaf: Tone, paleLeaf: Tone,
                 lapis: Tone, deepLapis: Tone, red: Tone, you: Tone) {
        self.isDark = isDark; self.paper = paper; self.sheet = sheet; self.ink = ink; self.soft = soft; self.faint = faint; self.dots = dots; self.waiting = waiting
        self.gold = gold; self.leaf = leaf; self.paleLeaf = paleLeaf; self.lapis = lapis; self.deepLapis = deepLapis; self.red = red; self.you = you
    }

    /// Ink of a given strength on this paper.
    func ink(_ tone: Tone, _ strength: Double) -> Color { (strength >= 1 ? tone : paper.mixed(with: tone, strength)).color }
}

enum TajwidFamily: CaseIterable {
    case link, shortMadd, madd, longMadd, echo, nasal, soften, merge, join, iqlab, silent

    func tone(_ theme: Theme) -> Tone {
        let dark = theme.isDark
        switch self {
        case .link: return Tone(dark ? 0xA3A8B0 : 0x6B6A66)
        // The longer the vowel, the deeper the blue.
        case .shortMadd: return Tone(dark ? 0xA6D4F5 : 0x2F7DB8)
        case .madd: return Tone(dark ? 0x7FA8FF : 0x1D4BA6)
        case .longMadd: return Tone(dark ? 0x6E7BFF : 0x15235F)
        case .echo: return Tone(dark ? 0xFF8E86 : 0xB0281F)
        case .nasal: return Tone(dark ? 0xF2AE62 : 0xA15A00)
        case .soften: return Tone(dark ? 0xDDA0EA : 0x7B3A8C)
        case .merge: return Tone(dark ? 0x9AD271 : 0x3D7A24)
        case .join: return Tone(dark ? 0x5FCFC4 : 0x0C7772)
        case .iqlab: return Tone(dark ? 0xDCC85E : 0x77670A)
        case .silent: return Tone(dark ? 0x8C93A0 : 0x8A857B)
        }
    }
}

extension TajwidRule {
    var family: TajwidFamily {
        switch self {
        case .wasl, .sunLam: return .link
        case .natural, .stopping: return .shortMadd
        case .joined, .separate: return .madd
        case .necessary: return .longMadd
        case .qalqalah: return .echo
        case .ghunnah: return .nasal
        case .ikhfa, .lipIkhfa: return .soften
        case .nasalMerge, .lipMerge: return .merge
        case .merge, .sameOrigin, .nearOrigin: return .join
        case .iqlab: return .iqlab
        case .silent: return .silent
        }
    }
}

extension Font {
    /// The serif of the titles, cut from Source Serif 4.
    static func title(_ size: CGFloat, relativeTo style: Font.TextStyle = .title3) -> Font { .custom("AyahLoopSerif-Semibold", size: size, relativeTo: style) }
}
