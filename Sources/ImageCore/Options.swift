import Foundation

public enum OutputFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case webp, avif, jpeg, png, heic

    public var id: Self { self }
    public var title: String {
        switch self {
        case .webp: "WebP"
        case .avif: "AVIF"
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIC"
        }
    }
    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        default: rawValue
        }
    }
    /// PNG через ImageIO только без потерь — качество к нему не применяется.
    public var isLossy: Bool { self != .png }
    public var supportsAlpha: Bool { self != .jpeg }
}

public enum ResizeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, mobile2x, desktopLite, longSide, percent

    public var id: Self { self }
    public var title: String {
        switch self {
        case .none: "Без изменения размера"
        case .mobile2x: "Мобайл @2x (800px)"
        case .desktopLite: "Десктоп-лайт (1280px)"
        case .longSide: "По длинной стороне"
        case .percent: "В процентах"
        }
    }
}

public enum CropAspect: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, square, r4x3, r3x2, r16x9, r9x16, r4x5

    public var id: Self { self }
    public var title: String {
        switch self {
        case .none: "Не обрезать"
        case .square: "1:1"
        case .r4x3: "4:3"
        case .r3x2: "3:2"
        case .r16x9: "16:9"
        case .r9x16: "9:16"
        case .r4x5: "4:5"
        }
    }
    /// Ширина / высота.
    public var ratio: Double? {
        switch self {
        case .none: nil
        case .square: 1
        case .r4x3: 4.0 / 3
        case .r3x2: 3.0 / 2
        case .r16x9: 16.0 / 9
        case .r9x16: 9.0 / 16
        case .r4x5: 4.0 / 5
        }
    }
}

public enum Rotation: Int, Codable, CaseIterable, Identifiable, Sendable {
    case none = 0, cw90 = 90, r180 = 180, ccw90 = 270

    public var id: Self { self }
    public var title: String {
        switch self {
        case .none: "0°"
        case .cw90: "90° ↻"
        case .r180: "180°"
        case .ccw90: "90° ↺"
        }
    }
}

public enum WatermarkPosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case bottomRight, bottomLeft, topRight, topLeft, center

    public var id: Self { self }
    public var title: String {
        switch self {
        case .bottomRight: "Справа снизу"
        case .bottomLeft: "Слева снизу"
        case .topRight: "Справа сверху"
        case .topLeft: "Слева сверху"
        case .center: "По центру"
        }
    }
}

public struct ProcessingOptions: Codable, Equatable, Sendable {
    public var format: OutputFormat = .webp
    public var quality: Int = 80
    public var lossless = false
    /// Подбирать качество под целевой размер файла (КБ).
    public var useTargetSize = false
    public var targetSizeKB = 200

    public var resize: ResizeMode = .none
    public var longSidePx = 1920
    public var percent = 50

    public var crop: CropAspect = .none
    public var rotation: Rotation = .none
    public var flipHorizontal = false

    public var removeBackground = false

    public var watermarkEnabled = false
    public var watermarkText = "© "
    public var watermarkPosition: WatermarkPosition = .bottomRight
    public var watermarkOpacity = 0.6
    /// Высота текста в процентах от короткой стороны картинки.
    public var watermarkSizePercent = 4.0

    /// nil — сохранять рядом с оригиналом.
    public var outputDirectory: URL?

    public init() {}

    /// Мобайл-пресет ограничивает качество 75, как в Electron-версии.
    public var effectiveQuality: Int {
        let q = min(max(quality, 1), 100)
        return resize == .mobile2x ? min(q, 75) : q
    }

    /// Ограничение длинной стороны (только уменьшение).
    public var maxLongSide: Int? {
        switch resize {
        case .mobile2x: 800
        case .desktopLite: 1280
        case .longSide: max(longSidePx, 1)
        case .none, .percent: nil
        }
    }

    var nameSuffix: String {
        switch resize {
        case .none: ""
        case .mobile2x: "_mobile2x"
        case .desktopLite: "_desktop_lite"
        case .longSide: "_\(longSidePx)px"
        case .percent: "_\(percent)pct"
        }
    }

    public func outputURL(for input: URL) -> URL {
        let dir = outputDirectory ?? input.deletingLastPathComponent()
        let base = input.deletingPathExtension().lastPathComponent
        var suffix = nameSuffix
        let ext = format.fileExtension
        // Не перезаписываем оригинал, если формат и имя совпадают.
        if suffix.isEmpty, dir.standardizedFileURL == input.deletingLastPathComponent().standardizedFileURL,
           input.pathExtension.lowercased() == ext || (ext == "jpg" && input.pathExtension.lowercased() == "jpeg") {
            suffix = "_compressed"
        }
        return dir.appendingPathComponent(base + suffix).appendingPathExtension(ext)
    }
}
