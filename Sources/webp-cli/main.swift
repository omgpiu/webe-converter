import Foundation
import ImageCore

// Консольный прогон пайплайна — для проверки и бенчмарков.
// webp-cli [--format webp|avif|jpeg|png|heic] [--quality N] [--resize none|mobile2x|desktopLite]
//          [--long-side PX] [--percent P] [--crop square|r16x9|...] [--rotate 90|180|270] [--flip]
//          [--target-kb KB] [--lossless] [--remove-bg] [--watermark TEXT] [--out DIR] files...

var options = ProcessingOptions()
var files: [URL] = []
var args = CommandLine.arguments.dropFirst()

func next() -> String {
    guard let value = args.popFirst() else {
        FileHandle.standardError.write("не хватает значения аргумента\n".data(using: .utf8)!)
        exit(2)
    }
    return value
}

while let arg = args.popFirst() {
    switch arg {
    case "--format": options.format = OutputFormat(rawValue: next()) ?? .webp
    case "--quality": options.quality = Int(next()) ?? 80
    case "--resize": options.resize = ResizeMode(rawValue: next()) ?? .none
    case "--long-side": options.resize = .longSide; options.longSidePx = Int(next()) ?? 1920
    case "--percent": options.resize = .percent; options.percent = Int(next()) ?? 50
    case "--crop": options.crop = CropAspect(rawValue: next()) ?? .none
    case "--rotate": options.rotation = Rotation(rawValue: Int(next()) ?? 0) ?? .none
    case "--flip": options.flipHorizontal = true
    case "--target-kb": options.useTargetSize = true; options.targetSizeKB = Int(next()) ?? 200
    case "--lossless": options.lossless = true
    case "--remove-bg": options.removeBackground = true
    case "--watermark": options.watermarkEnabled = true; options.watermarkText = next()
    case "--out": options.outputDirectory = URL(fileURLWithPath: next(), isDirectory: true)
    default: files.append(URL(fileURLWithPath: arg))
    }
}

let start = Date()
let opts = options
let results = await BatchProcessor.run(files, options: opts) { _, _ in }

var failed = false
for item in results {
    switch item.result {
    case .success(let r):
        print("\(item.input.lastPathComponent) → \(r.output.lastPathComponent)  \(r.width)×\(r.height)  "
              + "\(r.inputBytes / 1024) КБ → \(r.outputBytes / 1024) КБ (−\(String(format: "%.0f", r.savingsPercent))%)"
              + (r.quality.map { "  q=\($0)" } ?? ""))
    case .failure(let error):
        failed = true
        print("\(item.input.lastPathComponent): \(error.localizedDescription)")
    }
}
print(String(format: "Готово за %.2f с", Date().timeIntervalSince(start)))
exit(failed ? 1 : 0)
