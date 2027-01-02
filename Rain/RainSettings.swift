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
    
    private var defaults: ScreenSaverDefaults? {
        let bundleID = Bundle(for: RainSettings.self).bundleIdentifier ?? "com.pjedvaj.Rain"
        return ScreenSaverDefaults(forModuleWithName: bundleID)
    }
    
    private var customImageFileURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("com.pjedvaj.Rain", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("custom_bg.jpg")
    }
    
    var customImageData: Data? {
        guard customImageName != nil, let fileURL = customImageFileURL else { return nil }
        return try? Data(contentsOf: fileURL)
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
        
        // Očisti stari veliki blob iz defaults ako je ostao od ranije
        if defs.object(forKey: "customImageData") != nil {
            defs.removeObject(forKey: "customImageData")
            defs.synchronize()
        }
    }
    
    func saveValues() {
        guard let defs = defaults else { return }
        defs.set(density, forKey: "density")
        defs.set(speed, forKey: "speed")
        defs.set(blur, forKey: "blur")
        
        if let name = customImageName {
            defs.set(name, forKey: "customImageName")
        } else {
            defs.removeObject(forKey: "customImageName")
        }
        defs.removeObject(forKey: "customImageData")
        defs.synchronize()
    }
    
    func setCustomImage(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let originalCG = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let destURL = customImageFileURL else {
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
        
        guard let scaledCG = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(destURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            return
        }
        
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.80
        ]
        CGImageDestinationAddImage(destination, scaledCG, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        
        self.customImageName = url.lastPathComponent
        saveValues()
    }
    
    func clearCustomImage() {
        self.customImageName = nil
        if let fileURL = customImageFileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        saveValues()
    }
    
    func resetToDefaults() {
        density = 0.50
        speed = 1.00
        blur = 0.018
        clearCustomImage()
    }
}

