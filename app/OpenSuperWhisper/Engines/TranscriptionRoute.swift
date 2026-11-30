import Foundation

struct TranscriptionRoute: Equatable {
    static let choices = ["he", "en"]

    let modelName: String
    let language: String?

    init(modelName: String, language: String?) {
        self.modelName = modelName
        self.language = language
    }

    init(modelPath: String, language: String?) {
        self.init(modelName: Self.modelName(fromPath: modelPath), language: language)
    }

    static func modelName(fromPath path: String) -> String {
        var name = URL(fileURLWithPath: path).lastPathComponent
        if name.hasPrefix("ggml-") {
            name.removeFirst("ggml-".count)
        }
        if name.hasSuffix(".bin") {
            name.removeLast(".bin".count)
        }
        return name
    }

    static func label(modelName: String?, language: String?) -> String? {
        guard let modelName, !modelName.isEmpty else { return nil }
        let languageName = language.map { LanguageUtil.languageNames[$0] ?? $0 } ?? "Auto"
        return "\(languageName) · \(modelName)"
    }
}

extension Recording {
    var routeLabel: String? {
        TranscriptionRoute.label(modelName: modelName, language: language)
    }
}
