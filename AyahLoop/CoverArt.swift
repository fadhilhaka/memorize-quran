import SwiftUI
import UIKit

/// The picture on the lock screen and in the car: strapwork around a medallion with the surah's name.
@MainActor
enum CoverArt {
    private static var last: (surah: Surah, image: UIImage)?

    static func image(for surah: Surah) -> UIImage? {
        if let last, last.surah == surah { return last.image }
        let side: CGFloat = 600
        var image: UIImage?
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // Drawn by the processor, because the phone may be locked, when apps can't use its graphics chip.
        ImageRenderer(content: Canvas { context, _ in Ornament.medallion(context, side: side, name: InkFont.kufi.word(surah.info.arabic)) }
            .frame(width: side, height: side)).render { size, draw in
            image = UIGraphicsImageRenderer(size: size, format: format).image { target in
                target.cgContext.translateBy(x: 0, y: size.height)
                target.cgContext.scaleBy(x: 1, y: -1)
                draw(target.cgContext)
            }
        }
        if let image { last = (surah, image) }
        return image
    }
}
