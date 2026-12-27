import UIKit
import QuranCore

/// Now-playing artwork: the current sky with the surah's Arabic name. This is
/// how the app's look reaches the car, where templates allow no custom drawing.
enum ArtworkRenderer {
    static func image(surah: Int, phase: SkyPhase, size: CGFloat = 600) -> UIImage {
        let colors = SkyPalette.colors(for: phase)
        let info = SurahCatalog.surah(surah)
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { ctx in
            let cg = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let stops = [uiColor(colors.top).cgColor, uiColor(colors.bottom).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: stops, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size), options: [])
            }

            // A thin crescent ring, echoing the lunar calendar.
            let ring = UIBezierPath(ovalIn: bounds.insetBy(dx: size * 0.16, dy: size * 0.16))
            uiColor(colors.accent).withAlphaComponent(0.55).setStroke()
            ring.lineWidth = size * 0.012
            ring.stroke()

            let text = uiColor(colors.text)
            let center = NSMutableParagraphStyle()
            center.alignment = .center

            let arabic = NSAttributedString(string: info?.arabicName ?? "", attributes: [
                .font: UIFont.systemFont(ofSize: size * 0.17, weight: .semibold),
                .foregroundColor: text,
                .paragraphStyle: center,
            ])
            let arabicHeight = arabic.boundingRect(with: CGSize(width: size, height: size), options: .usesLineFragmentOrigin, context: nil).height
            arabic.draw(in: CGRect(x: 0, y: (size - arabicHeight) / 2 - size * 0.04, width: size, height: arabicHeight))

            let caption = NSAttributedString(string: "\(surah) · \(info?.transliteration ?? "")", attributes: [
                .font: UIFont.systemFont(ofSize: size * 0.05, weight: .medium),
                .foregroundColor: text.withAlphaComponent(0.8),
                .paragraphStyle: center,
            ])
            caption.draw(in: CGRect(x: 0, y: size * 0.64, width: size, height: size * 0.08))
        }
    }

    private static func uiColor(_ rgb: RGB) -> UIColor {
        UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
}
