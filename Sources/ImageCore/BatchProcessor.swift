import Foundation

public struct BatchItem: Sendable {
    public let input: URL
    public let result: Result<ProcessingResult, ProcessingFailure>
}

public struct ProcessingFailure: Error, Sendable {
    public let message: String
    public var localizedDescription: String { message }
}

extension ProcessingResult {
    public var savingsPercent: Double {
        inputBytes > 0 ? 100 - Double(outputBytes) * 100 / Double(inputBytes) : 0
    }
}

public enum BatchProcessor {
    /// Параллельная обработка: не больше файлов одновременно, чем ядер (иначе растёт пиковая память).
    public static func run(
        _ files: [URL],
        options: ProcessingOptions,
        onItem: @escaping @Sendable (BatchItem, Int) async -> Void
    ) async -> [BatchItem] {
        let limit = max(1, ProcessInfo.processInfo.activeProcessorCount)
        return await withTaskGroup(of: BatchItem.self) { group in
            var pending = files.makeIterator()
            for _ in 0..<limit {
                guard let file = pending.next() else { break }
                group.addTask { process(file, options: options) }
            }
            var done: [BatchItem] = []
            for await item in group {
                done.append(item)
                await onItem(item, done.count)
                if Task.isCancelled { group.cancelAll(); continue }
                if let file = pending.next() {
                    group.addTask { process(file, options: options) }
                }
            }
            return done
        }
    }

    static func process(_ file: URL, options: ProcessingOptions) -> BatchItem {
        do {
            return BatchItem(input: file, result: .success(try ImagePipeline.process(file, options: options)))
        } catch {
            return BatchItem(input: file, result: .failure(ProcessingFailure(message: error.localizedDescription)))
        }
    }
}
