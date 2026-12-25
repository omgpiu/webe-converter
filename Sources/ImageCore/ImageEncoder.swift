import CWebP
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageEncoder {
    /// Возвращает данные и фактически использованное качество (nil — без потерь).
    static func encode(_ image: CGImage, options: ProcessingOptions) throws -> (Data, Int?) {
        var image = image
        if !options.format.supportsAlpha, hasAlpha(image) {
            image = try flatten(image)
        }

        let lossless = options.format == .png || (options.format == .webp && options.lossless)
        if lossless {
            return (try encode(image, format: options.format, quality: 100, lossless: true), nil)
        }
        guard options.useTargetSize else {
            let q = options.effectiveQuality
            return (try encode(image, format: options.format, quality: q, lossless: false), q)
        }
        return try encodeToTargetSize(image, options: options)
    }

    /// Бинарный поиск максимального качества, при котором файл укладывается в целевой размер.
    static func encodeToTargetSize(_ image: CGImage, options: ProcessingOptions) throws -> (Data, Int?) {
        let target = max(options.targetSizeKB, 1) * 1024
        var lo = 1, hi = options.resize == .mobile2x ? 75 : 100
        var best: (Data, Int)?
        var smallest: (Data, Int)?
        while lo <= hi {
            let q = (lo + hi) / 2
            let data = try encode(image, format: options.format, quality: q, lossless: false)
            if smallest == nil || data.count < smallest!.0.count { smallest = (data, q) }
            if data.count <= target {
                best = (data, q)
                lo = q + 1
            } else {
                hi = q - 1
            }
        }
        // Если не влезли даже в минимальное качество — отдаём самый маленький вариант.
        let result = best ?? smallest!
        return (result.0, result.1)
    }

    static func encode(_ image: CGImage, format: OutputFormat, quality: Int, lossless: Bool) throws -> Data {
        switch format {
        case .webp: try encodeWebP(image, quality: quality, lossless: lossless)
        case .avif: try encodeImageIO(image, type: UTType("public.avif")!, quality: quality)
        case .jpeg: try encodeImageIO(image, type: .jpeg, quality: quality)
        case .heic: try encodeImageIO(image, type: .heic, quality: quality)
        case .png: try encodeImageIO(image, type: .png, quality: nil)
        }
    }

    // MARK: - ImageIO

    static func encodeImageIO(_ image: CGImage, type: UTType, quality: Int?) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw ProcessingError.encodeFailed("формат \(type.identifier) не поддерживается")
        }
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = Double(quality) / 100 }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ProcessingError.encodeFailed(type.identifier) }
        return data as Data
    }

    // MARK: - libwebp

    /// Те же настройки, что у `cwebp -q N -m 6 -mt` в Electron-версии.
    static func encodeWebP(_ image: CGImage, quality: Int, lossless: Bool) throws -> Data {
        let (pixels, width, height) = try rgbaPixels(image)
        defer { pixels.deallocate() }

        var config = WebPConfig()
        guard WebPConfigInit(&config) != 0 else { throw ProcessingError.encodeFailed("WebPConfigInit") }
        if lossless {
            guard WebPConfigLosslessPreset(&config, 6) != 0 else { throw ProcessingError.encodeFailed("lossless preset") }
        } else {
            config.quality = Float(quality)
            config.method = 6
        }
        config.thread_level = 1

        var picture = WebPPicture()
        guard WebPPictureInit(&picture) != 0 else { throw ProcessingError.encodeFailed("WebPPictureInit") }
        defer { WebPPictureFree(&picture) }
        picture.width = Int32(width)
        picture.height = Int32(height)
        picture.use_argb = 1
        guard WebPPictureImportRGBA(&picture, pixels, Int32(width * 4)) != 0 else {
            throw ProcessingError.encodeFailed("нехватка памяти")
        }

        let writer = UnsafeMutablePointer<WebPMemoryWriter>.allocate(capacity: 1)
        WebPMemoryWriterInit(writer)
        defer {
            WebPMemoryWriterClear(writer)
            writer.deallocate()
        }
        picture.writer = WebPMemoryWrite
        picture.custom_ptr = UnsafeMutableRawPointer(writer)

        guard WebPEncode(&config, &picture) != 0 else {
            throw ProcessingError.encodeFailed("libwebp код \(picture.error_code.rawValue)")
        }
        return Data(bytes: writer.pointee.mem, count: writer.pointee.size)
    }

    /// RGBA 8 бит без премультипликации — то, что ждёт WebPPictureImportRGBA.
    static func rgbaPixels(_ image: CGImage) throws -> (UnsafeMutablePointer<UInt8>, Int, Int) {
        let w = image.width, h = image.height
        let count = w * h * 4
        let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        pixels.initialize(repeating: 0, count: count)
        guard let ctx = CGContext(
            data: pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: ImagePipeline.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            pixels.deallocate()
            throw ProcessingError.cannotRender
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        if hasAlpha(image) {
            var i = 0
            while i < count {
                let a = Int(pixels[i + 3])
                if a != 0, a != 255 {
                    pixels[i] = UInt8(min(255, (Int(pixels[i]) * 255 + a / 2) / a))
                    pixels[i + 1] = UInt8(min(255, (Int(pixels[i + 1]) * 255 + a / 2) / a))
                    pixels[i + 2] = UInt8(min(255, (Int(pixels[i + 2]) * 255 + a / 2) / a))
                }
                i += 4
            }
        }
        return (pixels, w, h)
    }

    static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    /// Для JPEG: прозрачность заливаем белым.
    static func flatten(_ image: CGImage) throws -> CGImage {
        try ImagePipeline.render(width: image.width, height: image.height) { ctx in
            let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(rect)
            ctx.draw(image, in: rect)
        }
    }
}
