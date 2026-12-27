import Foundation

/// The sky changes through the day, and so do the five prayers. The app's
/// colors follow that sky (an idea taken from Tide Guide's sky-matched palette).
public enum SkyPhase: String, CaseIterable, Codable, Sendable {
    case fajr, day, asr, maghrib, night

    /// Approximate phase from the local hour. A later version can use real
    /// prayer times for the listener's location.
    public static func phase(forHour hour: Int) -> SkyPhase {
        switch ((hour % 24) + 24) % 24 {
        case 4..<6: return .fajr
        case 6..<15: return .day
        case 15..<18: return .asr
        case 18..<19: return .maghrib
        default: return .night
        }
    }

    public static func phase(for date: Date, calendar: Calendar = .current) -> SkyPhase {
        phase(forHour: calendar.component(.hour, from: date))
    }

    public var displayName: String {
        switch self {
        case .fajr: return "Fajr"
        case .day: return "Duha"
        case .asr: return "Asr"
        case .maghrib: return "Maghrib"
        case .night: return "Isha"
        }
    }
}

public struct RGB: Hashable, Sendable {
    public let r: Double, g: Double, b: Double

    public init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    /// WCAG relative luminance.
    public var luminance: Double {
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    public static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let (l1, l2) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
        return (l1 + 0.05) / (l2 + 0.05)
    }
}

public struct SkyColors: Hashable, Sendable {
    public let top: RGB
    public let bottom: RGB
    public let accent: RGB
    public let text: RGB
}

public enum SkyPalette {
    public static func colors(for phase: SkyPhase) -> SkyColors {
        switch phase {
        case .fajr:
            return SkyColors(top: RGB(0x1B2A4A), bottom: RGB(0x7E5E7C), accent: RGB(0xF2C38B), text: RGB(0xFFFFFF))
        case .day:
            return SkyColors(top: RGB(0x8EC5E8), bottom: RGB(0xEAF4FA), accent: RGB(0x084A63), text: RGB(0x0E2433))
        case .asr:
            return SkyColors(top: RGB(0xE9B872), bottom: RGB(0xF7E6C4), accent: RGB(0x7A3E12), text: RGB(0x2B1A0B))
        case .maghrib:
            return SkyColors(top: RGB(0x3B2A5C), bottom: RGB(0x9C4A5A), accent: RGB(0xFFD6A5), text: RGB(0xFFFFFF))
        case .night:
            return SkyColors(top: RGB(0x05070F), bottom: RGB(0x18213A), accent: RGB(0xC9B27C), text: RGB(0xF4F1E8))
        }
    }
}
