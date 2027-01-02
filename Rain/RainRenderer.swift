import MetalKit
import ImageIO

struct Uniforms {
    var time: Float
    var monitorSeed: Float
    var resolution: SIMD2<Float>
    var density: Float
    var speed: Float
    var blur: Float
    var imageAspect: Float
}

@objc(RainRenderer)
class RainRenderer: NSObject, MTKViewDelegate {
    private nonisolated(unsafe) static var cachedTexture: MTLTexture?
    private nonisolated(unsafe) static var cachedKey: String?
    
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private var cityTexture: MTLTexture
    private var startTime: CFAbsoluteTime
    private let bundle: Bundle
    private let isPreview: Bool
    private let monitorSeed: Float

    @objc init?(metalKitView: MTKView, bundle: Bundle, isPreview: Bool) {
        guard let device = metalKitView.device,
              let commandQueue = device.makeCommandQueue(),
              let fallback = RainRenderer.makeFallbackTexture(device: device) else {
            return nil
        }
        
        self.device = device
        self.commandQueue = commandQueue
        self.bundle = bundle
        self.isPreview = isPreview
        self.cityTexture = fallback
        self.startTime = CFAbsoluteTimeGetCurrent()
        self.monitorSeed = Float.random(in: 0.0...100.0)
        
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
    
    private static func makeFallbackTexture(device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var pixel: [UInt8] = [45, 30, 20, 255]
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        return texture
    }

    private func makeTexture(from data: Data) -> MTLTexture? {
        let maxDim = isPreview ? 800 : 2560
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDim
        ]
        
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbCG = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        
        let width = thumbCG.width
        let height = thumbCG.height
        if width <= 0 || height <= 0 { return nil }
        
        // Eksplicitna konverzija u RGBA8 sRGB kako R i B kanali nikad ne bi bili zamijenjeni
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
        
        context.draw(thumbCG, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let normalizedCG = context.makeImage() else { return nil }
        
        let textureLoader = MTKTextureLoader(device: device)
        return try? textureLoader.newTexture(cgImage: normalizedCG, options: [
            .SRGB: false,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
        ])
    }

    private func loadTexture() {
        let currentKey = "\(RainSettings.shared.customImageName ?? "default")_\(isPreview)"
        
        if RainRenderer.cachedKey == currentKey,
           let cached = RainRenderer.cachedTexture,
           cached.device === self.device {
            self.cityTexture = cached
            return
        }
        
        // 1. Korisnička slika s diska
        if let customData = RainSettings.shared.customImageData,
           let texture = makeTexture(from: customData) {
            self.cityTexture = texture
            RainRenderer.cachedTexture = texture
            RainRenderer.cachedKey = currentKey
            return
        }
        
        // 2. Zadana slika iz resursa screen savera
        let extensions = ["jpg", "jpeg", "png", "JPG", "JPEG", "PNG"]
        for ext in extensions {
            if let url = bundle.url(forResource: "city_bg", withExtension: ext),
               let defaultData = try? Data(contentsOf: url),
               let texture = makeTexture(from: defaultData) {
                self.cityTexture = texture
                RainRenderer.cachedTexture = texture
                RainRenderer.cachedKey = currentKey
                return
            }
        }
        
        for ext in extensions {
            if let urls = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
               let firstURL = urls.first,
               let defaultData = try? Data(contentsOf: firstURL),
               let texture = makeTexture(from: defaultData) {
                self.cityTexture = texture
                RainRenderer.cachedTexture = texture
                RainRenderer.cachedKey = currentKey
                return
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
        let imgAspect = Float(cityTexture.width) / Float(max(cityTexture.height, 1))
        
        var uniforms = Uniforms(
            time: Float(CFAbsoluteTimeGetCurrent() - startTime),
            monitorSeed: monitorSeed,
            resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            density: settings.density,
            speed: settings.speed,
            blur: settings.blur,
            imageAspect: imgAspect
        )
        
        renderEncoder.setRenderPipelineState(pipelineState)
        renderEncoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        renderEncoder.setFragmentTexture(cityTexture, index: 0)
        
        renderEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        renderEncoder.endEncoding()
        
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

