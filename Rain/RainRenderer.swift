
import MetalKit
import ImageIO

struct Uniforms {
    var time: Float
    var padding1: Float = 0
    var resolution: SIMD2<Float>
    var density: Float
    var speed: Float
    var blur: Float
    var padding2: Float = 0
}

@objc(RainRenderer)
class RainRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private var cityTexture: MTLTexture?
    private var startTime: CFAbsoluteTime
    private let bundle: Bundle

    @objc init?(metalKitView: MTKView, bundle: Bundle) {
        guard let device = metalKitView.device,
              let commandQueue = device.makeCommandQueue() else { return nil }
        
        self.device = device
        self.commandQueue = commandQueue
        self.bundle = bundle
        self.startTime = CFAbsoluteTimeGetCurrent()
        
        guard let library = try? device.makeDefaultLibrary(bundle: bundle),
              let vertexFunction = library.makeFunction(name: "vertex_main"),
              let fragmentFunction = library.makeFunction(name: "fragment_main") else {
            return nil
        }
        
        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = metalKitView.colorPixelFormat
        
        guard let pipelineState = try? device.makeRenderPipelineState(descriptor: pipelineDescriptor) else {
            return nil
        }
        self.pipelineState = pipelineState
        
        super.init()
        RainSettings.shared.reloadFromDisk()
        loadTexture()
    }
    
    @objc func reloadSettings() {
        RainSettings.shared.reloadFromDisk()
        loadTexture()
    }

    private func makeTexture(from data: Data) -> MTLTexture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let originalCG = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        
        let maxDim = 3840
        var width = originalCG.width
        var height = originalCG.height
        if width <= 0 || height <= 0 { return nil }
        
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
            return nil
        }
        
        context.interpolationQuality = .high
        context.draw(originalCG, in: CGRect(x: 0, y: 0, width: width, height: height))
        
        guard let finalCG = context.makeImage() else { return nil }
        let textureLoader = MTKTextureLoader(device: device)
        return try? textureLoader.newTexture(cgImage: finalCG, options: [.SRGB: false])
    }

    private func loadTexture() {
        // 1. Korisnička slika ako je odabrana i postoji na disku
        if RainSettings.shared.customImageName != nil,
           FileManager.default.fileExists(atPath: RainSettings.customImageURL.path),
           let customData = try? Data(contentsOf: RainSettings.customImageURL),
           let texture = makeTexture(from: customData) {
            self.cityTexture = texture
            return
        }
        
        // 2. Zadana slika iz resursa screen savera (panorama Tokija)
        let extensions = ["jpg", "jpeg", "png", "JPG", "JPEG", "PNG"]
        for ext in extensions {
            if let url = bundle.url(forResource: "city_bg", withExtension: ext),
               let defaultData = try? Data(contentsOf: url),
               let texture = makeTexture(from: defaultData) {
                self.cityTexture = texture
                return
            }
        }
        
        for ext in extensions {
            if let urls = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
               let firstURL = urls.first,
               let defaultData = try? Data(contentsOf: firstURL),
               let texture = makeTexture(from: defaultData) {
                self.cityTexture = texture
                return
            }
        }
        
        // 3. Rezervna tamnoplava tekstura samo ako već nemamo nijednu učitanu teksturu
        if self.cityTexture == nil {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
            if let fallbackTexture = device.makeTexture(descriptor: descriptor) {
                var pixel: [UInt8] = [45, 30, 20, 255]
                fallbackTexture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
                self.cityTexture = fallbackTexture
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard view.drawableSize.width > 0,
              view.drawableSize.height > 0,
              let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }
        
        let settings = RainSettings.shared
        var uniforms = Uniforms(
            time: Float(CFAbsoluteTimeGetCurrent() - startTime),
            resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            density: settings.density,
            speed: settings.speed,
            blur: settings.blur
        )
        
        renderEncoder.setRenderPipelineState(pipelineState)
        renderEncoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        
        if let texture = cityTexture {
            renderEncoder.setFragmentTexture(texture, index: 0)
        }
        
        renderEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        renderEncoder.endEncoding()
        
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
