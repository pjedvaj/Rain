import Cocoa
import ScreenSaver
import UniformTypeIdentifiers
import ImageIO

final class RainSettings: NSObject, @unchecked Sendable {
    static let shared = RainSettings()
    
    var density: Float = 0.50
    var speed: Float = 1.00
    var blur: Float = 0.018
    var customImageName: String?
    var customImageData: Data?
    
    private var defaults: ScreenSaverDefaults? {
        let bundleID = Bundle(for: RainSettings.self).bundleIdentifier ?? "com.pjedvaj.Rain"
        return ScreenSaverDefaults(forModuleWithName: bundleID)
    }
    
    private override init() {
        super.init()
        reloadFromDisk()
    }
    
    func reloadFromDisk() {
        guard let defs = defaults else { return }
        defs.synchronize()
        
        if defs.object(forKey: "density") != nil {
            self.density = defs.float(forKey: "density")
        }
        if defs.object(forKey: "speed") != nil {
            self.speed = defs.float(forKey: "speed")
        }
        if defs.object(forKey: "blur") != nil {
            self.blur = defs.float(forKey: "blur")
        }
        self.customImageName = defs.string(forKey: "customImageName")
        self.customImageData = defs.data(forKey: "customImageData")
    }
    
    func saveValues() {
        guard let defs = defaults else { return }
        defs.set(density, forKey: "density")
        defs.set(speed, forKey: "speed")
        defs.set(blur, forKey: "blur")
        
        if let name = customImageName, let data = customImageData {
            defs.set(name, forKey: "customImageName")
            defs.set(data, forKey: "customImageData")
        } else {
            defs.removeObject(forKey: "customImageName")
            defs.removeObject(forKey: "customImageData")
        }
        defs.synchronize()
    }
    
    func setCustomImage(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let originalCG = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return
        }
        
        let maxDim = 2560
        var width = originalCG.width
        var height = originalCG.height
        if width <= 0 || height <= 0 { return }
        
        if width > maxDim || height > maxDim {
            let ratio = min(Double(maxDim) / Double(width), Double(maxDim) / Double(height))
            width = max(1, Int(Double(width) * ratio))
            height = max(1, Int(Double(height) * ratio))
        }
        
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return
        }
        
        context.interpolationQuality = .high
        context.draw(originalCG, in: CGRect(x: 0, y: 0, width: width, height: height))
        
        let mutableData = NSMutableData()
        guard let scaledCG = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(mutableData as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return
        }
        
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.80
        ]
        CGImageDestinationAddImage(destination, scaledCG, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        
        self.customImageName = url.lastPathComponent
        self.customImageData = mutableData as Data
        saveValues()
    }
    
    func clearCustomImage() {
        self.customImageName = nil
        self.customImageData = nil
        saveValues()
    }
    
    func resetToDefaults() {
        density = 0.50
        speed = 1.00
        blur = 0.018
        self.customImageName = nil
        self.customImageData = nil
        saveValues()
    }
}

