import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import Vision

public enum ProcessingError: LocalizedError {
    case cannotRead
    case cannotDecode
    case cannotRender
    case backgroundRemoval(String)
    case encodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cannotRead: "Не удалось открыть файл"
        case .cannotDecode: "Не удалось декодировать изображение"
        case .cannotRender: "Ошибка отрисовки"
        case .backgroundRemoval(let msg): "Удаление фона: \(msg)"
        case .encodeFailed(let msg): "Ошибка кодирования: \(msg)"
        }
    }
}

public struct ProcessingResult: Sendable {
    public let input: URL
    public let output: URL
    public let inputBytes: Int64
    public let outputBytes: Int64
    public let width: Int
    public let height: Int
    public let quality: Int?
}

public enum ImagePipeline {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Полный цикл: прочитать → трансформировать → закодировать → записать.
    public static func process(_ input: URL, options: ProcessingOptions) throws -> ProcessingResult {
        var image = try load(input, options: options)

        if options.rotation != .none || options.flipHorizontal {
            image = try rotate(image, by: options.rotation, flip: options.flipHorizontal)
        }
        if let ratio = options.crop.ratio {
            image = try crop(image, ratio: ratio)
        }
        if let size = targetSize(for: image, options: options) {
            image = try resize(image, to: size)
        }
        if options.removeBackground {
            image = try removeBackground(image)
        }
        if options.watermarkEnabled, !options.watermarkText.trimmingCharacters(in: .whitespaces).isEmpty {
            image = try watermark(image, options: options)
        }

        let (data, quality) = try ImageEncoder.encode(image, options: options)
        let output = options.outputURL(for: input)
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: output, options: .atomic)

        let inputBytes = (try? input.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        return ProcessingResult(
            input: input, output: output,
            inputBytes: inputBytes, outputBytes: Int64(data.count),
            width: image.width, height: image.height,
            quality: quality
        )
    }

    // MARK: - Загрузка

    /// Декодирует с учётом EXIF-ориентации. Если нужен только даунскейл по длинной стороне,
    /// ImageIO сразу декодирует в уменьшенном размере — это сильно быстрее для больших фото.
    static func load(_ url: URL, options: ProcessingOptions) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw ProcessingError.cannotRead
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else {
            throw ProcessingError.cannotDecode
        }
        var decodeSide = max(w, h)
        if options.crop == .none, let maxSide = options.maxLongSide {
            decodeSide = min(decodeSide, maxSide)
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: decodeSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            throw ProcessingError.cannotDecode
        }
        return image
    }

    // MARK: - Трансформации

    static func render(width: Int, height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw ProcessingError.cannotRender }
        ctx.interpolationQuality = .high
        draw(ctx)
        guard let image = ctx.makeImage() else { throw ProcessingError.cannotRender }
        return image
    }

    static func rotate(_ image: CGImage, by rotation: Rotation, flip: Bool) throws -> CGImage {
        let swap = rotation == .cw90 || rotation == .ccw90
        let w = swap ? image.height : image.width
        let h = swap ? image.width : image.height
        return try render(width: w, height: h) { ctx in
            ctx.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
            // CoreGraphics: положительный угол — против часовой стрелки.
            ctx.rotate(by: -CGFloat(rotation.rawValue) * .pi / 180)
            if flip { ctx.scaleBy(x: -1, y: 1) }
            ctx.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                                       width: CGFloat(image.width), height: CGFloat(image.height)))
        }
    }

    static func crop(_ image: CGImage, ratio: Double) throws -> CGImage {
        let w = Double(image.width), h = Double(image.height)
        let rect: CGRect
        if w / h > ratio {
            let newW = (h * ratio).rounded()
            rect = CGRect(x: ((w - newW) / 2).rounded(), y: 0, width: newW, height: h)
        } else {
            let newH = (w / ratio).rounded()
            rect = CGRect(x: 0, y: ((h - newH) / 2).rounded(), width: w, height: newH)
        }
        guard let cropped = image.cropping(to: rect) else { throw ProcessingError.cannotRender }
        return cropped
    }

    static func targetSize(for image: CGImage, options: ProcessingOptions) -> (Int, Int)? {
        let w = Double(image.width), h = Double(image.height)
        let scale: Double
        switch options.resize {
        case .none:
            return nil
        case .percent:
            scale = Double(min(max(options.percent, 1), 400)) / 100
        case .mobile2x, .desktopLite, .longSide:
            guard let maxSide = options.maxLongSide, max(w, h) > Double(maxSide) else { return nil }
            scale = Double(maxSide) / max(w, h)
        }
        let size = (max(1, Int((w * scale).rounded())), max(1, Int((h * scale).rounded())))
        return size == (image.width, image.height) ? nil : size
    }

    static func resize(_ image: CGImage, to size: (Int, Int)) throws -> CGImage {
        try render(width: size.0, height: size.1) { ctx in
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: size.0, height: size.1))
        }
    }

    static func removeBackground(_ image: CGImage) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([request])
        } catch {
            throw ProcessingError.backgroundRemoval(error.localizedDescription)
        }
        guard let observation = request.results?.first else {
            throw ProcessingError.backgroundRemoval("объект не найден")
        }
        do {
            let buffer = try observation.generateMaskedImage(
                ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: false
            )
            let ci = CIImage(cvPixelBuffer: buffer)
            guard let cg = CIContext().createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: sRGB) else {
                throw ProcessingError.cannotRender
            }
            return cg
        } catch let error as ProcessingError {
            throw error
        } catch {
            throw ProcessingError.backgroundRemoval(error.localizedDescription)
        }
    }

    static func watermark(_ image: CGImage, options: ProcessingOptions) throws -> CGImage {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let fontSize = max(10, min(w, h) * options.watermarkSizePercent / 100)
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
        let alpha = min(max(options.watermarkOpacity, 0.05), 1)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: alpha),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: options.watermarkText, attributes: attrs))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let margin = fontSize * 0.8

        let x: CGFloat, y: CGFloat
        switch options.watermarkPosition {
        case .bottomRight: (x, y) = (w - bounds.width - margin, margin)
        case .bottomLeft: (x, y) = (margin, margin)
        case .topRight: (x, y) = (w - bounds.width - margin, h - bounds.height - margin)
        case .topLeft: (x, y) = (margin, h - bounds.height - margin)
        case .center: (x, y) = ((w - bounds.width) / 2, (h - bounds.height) / 2)
        }

        return try render(width: image.width, height: image.height) { ctx in
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setShadow(offset: CGSize(width: 0, height: -fontSize * 0.05), blur: fontSize * 0.15,
                          color: CGColor(red: 0, green: 0, blue: 0, alpha: alpha * 0.8))
            ctx.textPosition = CGPoint(x: x - bounds.minX, y: y - bounds.minY)
            CTLineDraw(line, ctx)
        }
    }
}
