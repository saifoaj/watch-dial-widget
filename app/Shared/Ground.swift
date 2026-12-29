import CoreGraphics
import SwiftUI

/// The tile behind the watch: a night blue between the moon disc and Apple's weather widget after dark.
enum Ground {
    static let top = SIMD3<Double>(29, 31, 54) / 255, bottom = SIMD3<Double>(38, 51, 88) / 255
    /// The watch's share of the tile's width.
    static let watch = 0.907
    static func cg(_ c: SIMD3<Double>) -> CGColor { CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: 1) }
    static func color(_ c: SIMD3<Double>) -> Color { Color(.sRGB, red: c.x, green: c.y, blue: c.z) }
    static var midnight: LinearGradient { LinearGradient(colors: [color(top), color(bottom)], startPoint: .top, endPoint: .bottom) }
}
