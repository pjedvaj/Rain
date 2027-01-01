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
    
    // Zajednička mapa dostupna i System Settings i legacyScreenSaver procesu bez XPC blokada
    private static var storageDir: URL {
        let url = URL(fileURLWithPath: "/Users/Shared/RainScreenSaver", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    
    private static var configFileURL: URL {
        return storageDir.appendingPathComponent("config.plist")
    }
    
    static var customImageURL: URL {
        return storageDir.appendingPathComponent("custom_bg.jpg")
    }
    
    private override init() {
        super.init()
        reloadFromDisk()
    }
    
    func reloadFromDisk() {
        guard let dict = NSDictionary(contentsOf: RainSettings.configFileURL) else { return }
        if let d = dict["density"] as? Float { self.density = d }
        if let s = dict["speed"] as? Float { self.speed = s }
        if let b = dict["blur"] as? Float { self.blur = b }
        self.customImageName = dict["customImageName"] as? String
    }
    
    func saveValues() {
        var dict: [String: Any] = [
            "density": density,
            "speed": speed,
            "blur": blur
        ]
        if let name = customImageName {
            dict["customImageName"] = name
        }
        (dict as NSDictionary).write(to: RainSettings.configFileURL, atomically: true)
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
        
        guard let scaledCG = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(RainSettings.customImageURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            return
        }
        
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.85
        ]
        CGImageDestinationAddImage(destination, scaledCG, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        
        self.customImageName = url.lastPathComponent
        saveValues()
    }
    
    func clearCustomImage() {
        try? FileManager.default.removeItem(at: RainSettings.customImageURL)
        self.customImageName = nil
        saveValues()
    }
    
    func resetToDefaults() {
        density = 0.50
        speed = 1.00
        blur = 0.018
        try? FileManager.default.removeItem(at: RainSettings.customImageURL)
        self.customImageName = nil
        saveValues()
    }
}


@MainActor
@objc(RainConfigureController)
final class RainConfigureController: NSObject {
    private static var activeController: RainConfigureController?
    
    private let window: NSWindow
    private let densitySlider = NSSlider(value: 0.5, minValue: 0.1, maxValue: 1.0, target: nil, action: nil)
    private let densityValueLabel = NSTextField(labelWithString: "50%")
    private let speedSlider = NSSlider(value: 1.0, minValue: 0.3, maxValue: 2.2, target: nil, action: nil)
    private let speedValueLabel = NSTextField(labelWithString: "1.0x")
    private let blurSlider = NSSlider(value: 0.018, minValue: 0.0, maxValue: 0.035, target: nil, action: nil)
    private let blurValueLabel = NSTextField(labelWithString: "51%")
    private let imageLabel = NSTextField(labelWithString: "Zadana slika (city_bg.jpg)")
    private let resetImageButton = NSButton(title: "Vrati zadanu", target: nil, action: nil)
    
    private override init() {
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 310),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        self.window.title = "Rain Postavke"
        super.init()
        RainSettings.shared.reloadFromDisk()
        setupUI()
        syncFromSettings()
    }
    
    @objc static func createSheetWindow() -> NSWindow {
        let controller = RainConfigureController()
        activeController = controller
        return controller.window
    }
    
    private func setupUI() {
        guard let contentView = window.contentView else { return }
        
        let titleLabel = NSTextField(labelWithString: "Rain Postavke")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        
        densitySlider.target = self
        densitySlider.action = #selector(densityChanged)
        speedSlider.target = self
        speedSlider.action = #selector(speedChanged)
        blurSlider.target = self
        blurSlider.action = #selector(blurChanged)
        
        let chooseImageButton = NSButton(title: "Odaberi sliku...", target: self, action: #selector(selectImage))
        resetImageButton.target = self
        resetImageButton.action = #selector(resetImage)
        
        let defaultsButton = NSButton(title: "Zadane postavke", target: self, action: #selector(resetAll))
        let closeButton = NSButton(title: "Spremi i zatvori", target: self, action: #selector(closeSheet))
        closeButton.keyEquivalent = "\r"
        
        imageLabel.lineBreakMode = .byTruncatingMiddle
        
        let mainStack = NSStackView(views: [
            titleLabel,
            makeSliderRow(title: "Gustoća kiše", valueLabel: densityValueLabel, slider: densitySlider),
            makeSliderRow(title: "Brzina klizanja", valueLabel: speedValueLabel, slider: speedSlider),
            makeSliderRow(title: "Zamagljenost stakla", valueLabel: blurValueLabel, slider: blurSlider),
            makeImageSection(chooseButton: chooseImageButton),
            makeBottomRow(defaultsButton: defaultsButton, closeButton: closeButton)
        ])
        
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 14
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        
        contentView.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            mainStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            mainStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            mainStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20)
        ])
    }
    
    private func makeSliderRow(title: String, valueLabel: NSTextField, slider: NSSlider) -> NSView {
        let titleField = NSTextField(labelWithString: title)
        valueLabel.alignment = .right
        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        
        let topRow = NSStackView(views: [titleField, valueLabel])
        topRow.orientation = .horizontal
        topRow.distribution = .fill
        
        let stack = NSStackView(views: [topRow, slider])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        slider.widthAnchor.constraint(equalToConstant: 380).isActive = true
        topRow.widthAnchor.constraint(equalToConstant: 380).isActive = true
        return stack
    }
    
    private func makeImageSection(chooseButton: NSButton) -> NSView {
        let header = NSTextField(labelWithString: "Pozadinska slika")
        header.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        header.textColor = .secondaryLabelColor
        
        let row = NSStackView(views: [imageLabel, chooseButton, resetImageButton])
        row.orientation = .horizontal
        row.spacing = 8
        row.widthAnchor.constraint(equalToConstant: 380).isActive = true
        
        let stack = NSStackView(views: [header, row])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
    }
    
    private func makeBottomRow(defaultsButton: NSButton, closeButton: NSButton) -> NSView {
        let spacer = NSView()
        let row = NSStackView(views: [defaultsButton, spacer, closeButton])
        row.orientation = .horizontal
        row.widthAnchor.constraint(equalToConstant: 380).isActive = true
        return row
    }
    
    private func syncFromSettings() {
        let s = RainSettings.shared
        densitySlider.floatValue = s.density
        densityValueLabel.stringValue = "\(Int(s.density * 100))%"
        speedSlider.floatValue = s.speed
        speedValueLabel.stringValue = String(format: "%.1fx", s.speed)
        blurSlider.floatValue = s.blur
        blurValueLabel.stringValue = "\(Int((s.blur / 0.035) * 100))%"
        imageLabel.stringValue = s.customImageName ?? "Zadana slika (city_bg.jpg)"
        resetImageButton.isHidden = (s.customImageName == nil)
    }
    
    @objc private func densityChanged() {
        RainSettings.shared.density = densitySlider.floatValue
        RainSettings.shared.saveValues()
        densityValueLabel.stringValue = "\(Int(densitySlider.floatValue * 100))%"
    }
    
    @objc private func speedChanged() {
        RainSettings.shared.speed = speedSlider.floatValue
        RainSettings.shared.saveValues()
        speedValueLabel.stringValue = String(format: "%.1fx", speedSlider.floatValue)
    }
    
    @objc private func blurChanged() {
        RainSettings.shared.blur = blurSlider.floatValue
        RainSettings.shared.saveValues()
        blurValueLabel.stringValue = "\(Int((blurSlider.floatValue / 0.035) * 100))%"
    }
    
    @objc private func selectImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        
        if panel.runModal() == .OK, let url = panel.url {
            RainSettings.shared.setCustomImage(url: url)
            syncFromSettings()
        }
    }
    
    @objc private func resetImage() {
        RainSettings.shared.clearCustomImage()
        syncFromSettings()
    }
    
    @objc private func resetAll() {
        RainSettings.shared.resetToDefaults()
        syncFromSettings()
    }
    
    @objc private func closeSheet() {
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.close()
        }
        RainConfigureController.activeController = nil
    }
}
