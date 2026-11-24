import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Makes a QR code image (black on white) for a piece of text, e.g. the web remote's URL.
enum QRCode {
    static func image(for text: String, moduleSize: CGFloat = 10) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?
            .transformed(by: CGAffineTransform(scaleX: moduleSize, y: moduleSize)) else { return nil }
        // Normal rendering first; the software renderer is a fallback.
        let contexts = [CIContext(), CIContext(options: [.useSoftwareRenderer: true])]
        guard let cgImage = contexts.lazy.compactMap({ $0.createCGImage(output, from: output.extent) }).first else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: output.extent.width, height: output.extent.height))
    }
}

extension QRCode {
    static func png(for text: String) -> Data? {
        guard let image = image(for: text), let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    /// The URL the web remote is reachable at from other devices (first LAN address).
    static func remoteURL(port: Int) -> String? {
        RemoteServer.localIPv4Addresses().first.map { "http://\($0):\(port)/" }
    }
}
