#if canImport(ImageIO) && canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Scene {
    /// Renders the scene to a bitmap at `scale` pixels per point, or fewer
    /// if it would otherwise exceed `maxPixels`.
    public func cgImage(scale: Double = 2, maxPixels: Int = CoreGraphicsRenderer.defaultMaxPixels) -> CGImage? {
        CoreGraphicsRenderer.makeImage(self, scale: scale, maxPixels: maxPixels)
    }

    /// Encodes the rendered scene as PNG. Its resolution records the scale
    /// used, so the image keeps the scene's size in points.
    public func pngData(scale: Double = 2, maxPixels: Int = CoreGraphicsRenderer.defaultMaxPixels) -> Data? {
        let scale = CoreGraphicsRenderer.fittingScale(scale, for: size, maxPixels: maxPixels)
        guard let image = cgImage(scale: scale, maxPixels: maxPixels) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        let dpi = 72 * scale
        let properties = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
#endif

extension Scene {
    /// The scene as a standalone SVG document.
    public var svg: String { SVGRenderer.render(self) }
}
