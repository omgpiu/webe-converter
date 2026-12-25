import AppKit
import ImageCore
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class ConverterModel {
    static let shared = ConverterModel()

    enum Status {
        case pending
        case done(ProcessingResult)
        case failed(String)
    }

    struct FileItem: Identifiable {
        let id = UUID()
        let url: URL
        var status: Status = .pending

        var result: ProcessingResult? {
            if case .done(let r) = status { r } else { nil }
        }
    }

    var items: [FileItem] = []
    var options: ProcessingOptions {
        didSet { saveOptions() }
    }
    private(set) var isRunning = false
    private(set) var completed = 0
    private(set) var elapsed: Duration?
    private var task: Task<Void, Never>?

    private static let optionsKey = "processingOptions"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.optionsKey),
           let saved = try? JSONDecoder().decode(ProcessingOptions.self, from: data) {
            options = saved
        } else {
            options = ProcessingOptions()
        }
    }

    private func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: Self.optionsKey)
        }
    }

    // MARK: - Файлы

    /// Принимает файлы и папки (папки обходятся рекурсивно), отбрасывает не-картинки и дубли.
    func add(_ urls: [URL]) {
        guard !isRunning else { return }
        var known = Set(items.map(\.url.standardizedFileURL))
        for url in urls.flatMap(Self.expand) where known.insert(url.standardizedFileURL).inserted {
            items.append(FileItem(url: url))
        }
        resetResults()
    }

    private nonisolated static func expand(_ url: URL) -> [URL] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }
        guard isDir.boolValue else { return isImage(url) ? [url] : [] }
        let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )
        return (enumerator?.allObjects as? [URL] ?? []).filter(isImage).sorted { $0.path < $1.path }
    }

    private nonisolated static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    func remove(_ id: FileItem.ID) {
        guard !isRunning else { return }
        items.removeAll { $0.id == id }
    }

    func clear() {
        guard !isRunning else { return }
        items.removeAll()
        resetResults()
    }

    private func resetResults() {
        for i in items.indices { items[i].status = .pending }
        completed = 0
        elapsed = nil
    }

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .folder]
        panel.prompt = "Добавить"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func pickOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Выбрать"
        if panel.runModal() == .OK, let url = panel.url { options.outputDirectory = url }
    }

    // MARK: - Конвертация

    func start() {
        guard !isRunning, !items.isEmpty else { return }
        resetResults()
        isRunning = true
        let urls = items.map(\.url)
        let options = options
        let clock = ContinuousClock()
        let startedAt = clock.now
        task = Task {
            _ = await BatchProcessor.run(urls, options: options) { item, count in
                await self.apply(item, completed: count)
            }
            elapsed = clock.now - startedAt
            isRunning = false
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    private func apply(_ item: BatchItem, completed count: Int) {
        completed = count
        guard let index = items.firstIndex(where: { $0.url == item.input }) else { return }
        switch item.result {
        case .success(let r): items[index].status = .done(r)
        case .failure(let e): items[index].status = .failed(e.message)
        }
    }

    // MARK: - Итоги

    var results: [ProcessingResult] { items.compactMap(\.result) }
    var failedCount: Int { items.filter { if case .failed = $0.status { true } else { false } }.count }
    var totalInput: Int64 { results.reduce(0) { $0 + $1.inputBytes } }
    var totalOutput: Int64 { results.reduce(0) { $0 + $1.outputBytes } }

    func revealOutputs() {
        NSWorkspace.shared.activateFileViewerSelecting(results.map(\.output))
    }
}
