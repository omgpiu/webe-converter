import ImageCore
import SwiftUI

/// Сравнение «до/после» со шторкой, как в Squoosh.
struct CompareView: View {
    let result: ProcessingResult
    @Environment(\.dismiss) private var dismiss
    @StateObject private var split = Local(0.5)
    @StateObject private var before = Local<NSImage?>(nil)
    @StateObject private var after = Local<NSImage?>(nil)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Оригинал · \(result.inputBytes.fileSize)", systemImage: "photo")
                Spacer()
                Text(result.output.lastPathComponent).foregroundStyle(.secondary)
                Spacer()
                Label("\(result.output.pathExtension.uppercased()) · \(result.outputBytes.fileSize)", systemImage: "sparkles")
            }
            .padding(12)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Checkerboard())
            Divider()
            HStack {
                Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([result.output]) }
                Spacer()
                Button("Закрыть") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(minWidth: 820, minHeight: 620)
        .task {
            before.value = NSImage(contentsOf: result.input)
            after.value = NSImage(contentsOf: result.output)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let before = before.value, let after = after.value {
            if sameAspect(before.size, after.size) {
                slider(before: before, after: after)
            } else {
                // После обрезки/поворота шторка не имеет смысла — показываем рядом.
                HStack(spacing: 1) {
                    Image(nsImage: before).resizable().scaledToFit()
                    Image(nsImage: after).resizable().scaledToFit()
                }
                .padding(8)
            }
        } else {
            ProgressView()
        }
    }

    private func slider(before: NSImage, after: NSImage) -> some View {
        GeometryReader { geo in
            let fitted = fit(after.size, in: geo.size)
            let origin = CGPoint(x: (geo.size.width - fitted.width) / 2, y: (geo.size.height - fitted.height) / 2)
            let lineX = origin.x + fitted.width * split.value
            ZStack(alignment: .topLeading) {
                Image(nsImage: after).resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .offset(x: origin.x, y: origin.y)
                Image(nsImage: before).resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: fitted.width * split.value)
                    }
                    .offset(x: origin.x, y: origin.y)
                Rectangle()
                    .fill(.white)
                    .frame(width: 2, height: fitted.height)
                    .shadow(radius: 2)
                    .offset(x: lineX - 1, y: origin.y)
                Image(systemName: "arrow.left.and.right.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white, .black.opacity(0.5))
                    .offset(x: lineX - 14, y: origin.y + fitted.height / 2 - 14)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                split.value = min(max((value.location.x - origin.x) / max(fitted.width, 1), 0), 1)
            })
        }
    }

    private func sameAspect(_ a: CGSize, _ b: CGSize) -> Bool {
        guard a.height > 0, b.height > 0 else { return false }
        return abs(a.width / a.height - b.width / b.height) < 0.01
    }

    private func fit(_ size: CGSize, in bounds: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// Шахматка, чтобы было видно прозрачность после удаления фона.
struct Checkerboard: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 10
            for row in 0..<Int(size.height / cell) + 1 {
                for col in 0..<Int(size.width / cell) + 1 where (row + col).isMultiple(of: 2) {
                    ctx.fill(Path(CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)),
                             with: .color(.gray.opacity(0.15)))
                }
            }
        }
    }
}
