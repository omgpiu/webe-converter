import ImageCore
import SwiftUI

struct SettingsPanel: View {
    @Bindable var model: ConverterModel

    private var options: Binding<ProcessingOptions> { $model.options }
    private var o: ProcessingOptions { model.options }

    var body: some View {
        Form {
            Section("Формат") {
                Picker("Формат", selection: options.format) {
                    ForEach(OutputFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if o.format == .webp {
                    Toggle("Без потерь (lossless)", isOn: options.lossless)
                }
            }

            if o.format.isLossy && !(o.format == .webp && o.lossless) {
                Section {
                    LabeledSlider(title: "Качество", value: options.quality.double, range: 1...100, step: 1) {
                        "\(Int($0))"
                    }
                    .disabled(o.useTargetSize)
                    Toggle("Подобрать под размер файла", isOn: options.useTargetSize)
                    if o.useTargetSize {
                        TextField("Не больше, КБ", value: options.targetSizeKB, format: .number)
                    }
                } header: {
                    Text("Сжатие")
                } footer: {
                    if o.resize == .mobile2x {
                        Text("Пресет «Мобайл @2x» ограничивает качество 75.")
                    } else if o.useTargetSize {
                        Text("Качество подбирается автоматически — максимальное, при котором файл влезает в лимит.")
                    }
                }
            }

            Section("Размер") {
                Picker("Размер", selection: options.resize) {
                    ForEach(ResizeMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                if o.resize == .longSide {
                    TextField("Длинная сторона, px", value: options.longSidePx, format: .number)
                }
                if o.resize == .percent {
                    LabeledSlider(title: "Масштаб", value: options.percent.double, range: 5...200, step: 5) {
                        "\(Int($0))%"
                    }
                }
            }

            Section("Обрезка и поворот") {
                Picker("Пропорции", selection: options.crop) {
                    ForEach(CropAspect.allCases) { Text($0.title).tag($0) }
                }
                Picker("Поворот", selection: options.rotation) {
                    ForEach(Rotation.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Отразить по горизонтали", isOn: options.flipHorizontal)
            }

            Section {
                Toggle("Удалить фон", isOn: options.removeBackground)
            } header: {
                Text("Фон")
            } footer: {
                if o.removeBackground {
                    Text(o.format.supportsAlpha
                         ? "Объект выделяется нейросетью macOS (Vision), фон становится прозрачным."
                         : "JPEG не поддерживает прозрачность — фон будет белым.")
                }
            }

            Section("Водяной знак") {
                Toggle("Добавить текст", isOn: options.watermarkEnabled)
                if o.watermarkEnabled {
                    TextField("Текст", text: options.watermarkText)
                    Picker("Положение", selection: options.watermarkPosition) {
                        ForEach(WatermarkPosition.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: "Прозрачность", value: options.watermarkOpacity, range: 0.1...1, step: 0.05) {
                        "\(Int($0 * 100))%"
                    }
                    LabeledSlider(title: "Размер", value: options.watermarkSizePercent, range: 1...15, step: 0.5) {
                        String(format: "%.1f%%", $0)
                    }
                }
            }

            Section("Сохранение") {
                Picker("Куда", selection: Binding(
                    get: { o.outputDirectory != nil },
                    set: { custom in
                        if custom { model.pickOutputDirectory() } else { model.options.outputDirectory = nil }
                    }
                )) {
                    Text("Рядом с оригиналом").tag(false)
                    Text(o.outputDirectory?.lastPathComponent ?? "В папку…").tag(true)
                }
                if o.outputDirectory != nil {
                    Button("Сменить папку…") { model.pickOutputDirectory() }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(model.isRunning)
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(label(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

extension Binding where Value == Int {
    var double: Binding<Double> {
        Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Int($0.rounded()) })
    }
}
