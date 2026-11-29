import Foundation

struct HebrewEnglishProbabilities: Equatable {
    let hebrew: Float
    let english: Float
}

enum DictationDecodePlan: Equatable {
    case mainModel(language: String?)
    case englishModel
}

enum HebrewEnglishRouter {
    static let englishThreshold: Float = 0.4
    static let hebrewThreshold: Float = 0.5

    static func needsDetector(selectedLanguage: String) -> Bool {
        selectedLanguage == "auto" || selectedLanguage == "en"
    }

    static func plan(selectedLanguage: String, probabilities: HebrewEnglishProbabilities?) -> DictationDecodePlan {
        if selectedLanguage == "en" {
            return .englishModel
        }
        guard selectedLanguage == "auto" else {
            return .mainModel(language: selectedLanguage)
        }
        guard let p = probabilities, p.hebrew.isFinite, p.english.isFinite else {
            return .mainModel(language: nil)
        }
        if p.english > p.hebrew && p.english >= englishThreshold {
            return .englishModel
        }
        if p.hebrew > p.english && p.hebrew >= hebrewThreshold {
            return .mainModel(language: "he")
        }
        return .mainModel(language: nil)
    }
}

final class HebrewEnglishDetector {
    static let modelFileName = "ggml-large-v3-turbo-q8_0.bin"

    static var defaultModelURL: URL {
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return applicationSupport
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "OpenSuperWhisper")
            .appendingPathComponent("language-id")
            .appendingPathComponent(modelFileName)
    }

    let context: MyWhisperContext
    private let hebrewId = MyWhisperContext.langId(lang: "he")
    private let englishId = MyWhisperContext.langId(lang: "en")

    init?(modelPath: String) {
        guard FileManager.default.fileExists(atPath: modelPath),
              let context = MyWhisperContext.initFromFile(path: modelPath, params: WhisperContextParams()),
              context.isMultilingual else {
            return nil
        }
        self.context = context
    }

    func probabilities(samples: [Float], nThreads: Int) -> HebrewEnglishProbabilities? {
        guard !samples.isEmpty, hebrewId >= 0, englishId >= 0,
              context.pcmToMel(samples: samples, nSamples: samples.count, nThreads: nThreads) else {
            return nil
        }
        var probs = [Float](repeating: 0, count: MyWhisperContext.langMaxId() + 1)
        guard context.langAutoDetect(offsetMs: 0, nThreads: nThreads, langProbs: &probs) >= 0 else {
            return nil
        }
        return HebrewEnglishProbabilities(hebrew: probs[hebrewId], english: probs[englishId])
    }
}
