#if os(iOS)
import SwiftUI
import UIKit

/// The dial's pictures, no larger than the screen needs: a widget may use only 30 MB.
enum Pictures {
    private static let full = 1092.0
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String, watch side: Double = full) -> Image {
        let k = min(1, side / full), key = "\(name)@\(Int(k * 1000))" as NSString
        if let hit = cache.object(forKey: key) { return Image(uiImage: hit) }
        guard let i = load(name, k) else { return Image(uiImage: UIImage()) }
        cache.setObject(i, forKey: key); return Image(uiImage: i)
    }
    private static func load(_ name: String, _ k: Double) -> UIImage? {
        if name.hasPrefix("plate-"), let q = Int(name.dropFirst(6)), let c = file("plate")?.cgImage {
            return c.cropping(to: Layer.cut(q, of: Double(c.width))).flatMap { fit(UIImage(cgImage: $0), k) }
        }
        return file(name).flatMap { fit($0, k) }
    }
    private static func file(_ name: String) -> UIImage? { Bundle.main.path(forResource: name, ofType: "png").flatMap(UIImage.init(contentsOfFile:)) }
    private static func fit(_ i: UIImage, _ k: Double) -> UIImage? {
        guard k < 0.98, let c = i.cgImage else { return i }
        let size = CGSize(width: (Double(c.width) * k).rounded(.up), height: (Double(c.height) * k).rounded(.up)), f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        return UIGraphicsImageRenderer(size: size, format: f).image { $0.cgContext.interpolationQuality = .high; i.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
#endif
