import SwiftUI

/// Замена `@State`: в текущем SDK это макрос, плагин которого есть только в полном Xcode.
/// `@StateObject` — обычный property wrapper, поэтому проект собирается одними Command Line Tools.
final class Local<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}
