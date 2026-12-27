import SwiftUI
import UIKit

enum CoverArt {
    static let image: UIImage? = Bundle.main.url(forResource: "Cover", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path) }
}
