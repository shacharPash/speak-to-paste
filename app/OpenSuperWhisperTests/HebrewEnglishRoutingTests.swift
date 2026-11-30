import XCTest
@testable import OpenSuperWhisper

final class HebrewEnglishRouterTests: XCTestCase {
    private func plan(_ language: String, he: Float, en: Float) -> DictationDecodePlan {
        HebrewEnglishRouter.plan(selectedLanguage: language,
                                 probabilities: HebrewEnglishProbabilities(hebrew: he, english: en))
    }

    func testFixedLanguageIgnoresDetection() {
        XCTAssertEqual(plan("he", he: 0.0, en: 0.99), .mainModel(language: "he"))
        XCTAssertEqual(plan("ru", he: 0.0, en: 0.99), .mainModel(language: "ru"))
        XCTAssertEqual(HebrewEnglishRouter.plan(selectedLanguage: "de", probabilities: nil), .mainModel(language: "de"))
    }

    func testFixedEnglishUsesEnglishModel() {
        XCTAssertEqual(plan("en", he: 0.99, en: 0.0), .englishModel)
        XCTAssertEqual(HebrewEnglishRouter.plan(selectedLanguage: "en", probabilities: nil), .englishModel)
    }

    func testDetectorNeededOnlyForAutoAndEnglish() {
        XCTAssertTrue(HebrewEnglishRouter.needsDetector(selectedLanguage: "auto"))
        XCTAssertTrue(HebrewEnglishRouter.needsDetector(selectedLanguage: "en"))
        XCTAssertFalse(HebrewEnglishRouter.needsDetector(selectedLanguage: "he"))
        XCTAssertFalse(HebrewEnglishRouter.needsDetector(selectedLanguage: "ru"))
    }

    func testHebrewIsSelectable() {
        XCTAssertTrue(LanguageUtil.availableLanguages.contains("he"))
        XCTAssertEqual(LanguageUtil.languageNames["he"], "Hebrew")
    }

    func testAutoWithoutDetectorKeepsPreForkPath() {
        XCTAssertEqual(HebrewEnglishRouter.plan(selectedLanguage: "auto", probabilities: nil), .mainModel(language: nil))
    }

    func testClearEnglishUsesEnglishModel() {
        XCTAssertEqual(plan("auto", he: 0.0, en: 0.96), .englishModel)
    }

    func testEnglishAtThresholdUsesEnglishModel() {
        XCTAssertEqual(plan("auto", he: 0.1, en: HebrewEnglishRouter.englishThreshold), .englishModel)
    }

    func testWeakEnglishStaysOnMainModel() {
        XCTAssertEqual(plan("auto", he: 0.01, en: 0.32), .mainModel(language: nil))
    }

    func testClearHebrewForcesHebrewOnMainModel() {
        XCTAssertEqual(plan("auto", he: 0.97, en: 0.02), .mainModel(language: "he"))
    }

    func testWeakHebrewLetsMainModelDecide() {
        XCTAssertEqual(plan("auto", he: 0.3, en: 0.05), .mainModel(language: nil))
    }

    func testOtherLanguageLetsMainModelDecide() {
        XCTAssertEqual(plan("auto", he: 0.02, en: 0.05), .mainModel(language: nil))
    }

    func testTieLetsMainModelDecide() {
        XCTAssertEqual(plan("auto", he: 0.45, en: 0.45), .mainModel(language: nil))
    }

    func testNonFiniteProbabilitiesKeepPreForkPath() {
        XCTAssertEqual(plan("auto", he: .nan, en: 0.9), .mainModel(language: nil))
        XCTAssertEqual(plan("auto", he: 0.1, en: .infinity), .mainModel(language: nil))
    }

    func testMissingDetectorModelLeavesFeatureOff() {
        XCTAssertNil(HebrewEnglishDetector(modelPath: "/nonexistent/ggml-large-v3-turbo-q8_0.bin"))
    }
}

final class HebrewEnglishModelIntegrationTests: XCTestCase {
    private func env(_ key: String) -> String? {
        ProcessInfo.processInfo.environment[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    private func requiredFile(_ key: String) throws -> String {
        guard let path = env(key), FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("\(key) is not set to an existing file")
        }
        return path
    }

    private func settings(language: String) -> Settings {
        var s = Settings()
        s.selectedLanguage = language
        s.translateToEnglish = false
        s.showTimestamps = false
        s.initialPrompt = ""
        s.useBeamSearch = false
        s.temperature = 0
        return s
    }

    private func containsHebrew(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0590...0x05FF).contains($0.value) }
    }

    private func loadedEngine(withDetector: Bool) async throws -> WhisperEngine {
        let main = try requiredFile("OSW_TEST_MAIN_MODEL")
        let detector = withDetector ? try requiredFile("OSW_TEST_DETECTOR_MODEL") : "/nonexistent/detector.bin"
        let engine = WhisperEngine(modelPath: main, detectorModelPath: detector)
        try await engine.initialize()
        XCTAssertFalse(engine.isLanguageDetectorLoaded)
        engine.updateLanguageDetector(for: "auto")
        XCTAssertEqual(engine.isLanguageDetectorLoaded, withDetector)
        return engine
    }

    func testDetectorSeparatesHebrewFromEnglish() async throws {
        let model = try requiredFile("OSW_TEST_DETECTOR_MODEL")
        let he = try requiredFile("OSW_TEST_HEBREW_WAV")
        let en = try requiredFile("OSW_TEST_ENGLISH_WAV")
        let detector = try XCTUnwrap(HebrewEnglishDetector(modelPath: model))
        let converter = WhisperEngine(modelPath: model, detectorModelPath: model)
        for (path, expected) in [(he, DictationDecodePlan.mainModel(language: "he")), (en, .englishModel)] {
            let samples = try await converter.convertAudioToPCM(fileURL: URL(fileURLWithPath: path))
            let p = detector.probabilities(samples: try XCTUnwrap(samples), nThreads: 4)
            XCTAssertEqual(HebrewEnglishRouter.plan(selectedLanguage: "auto", probabilities: p), expected, path)
        }
    }

    func testAutoModePastesEnglishForEnglishAndHebrewForHebrew() async throws {
        let he = try requiredFile("OSW_TEST_HEBREW_WAV")
        let en = try requiredFile("OSW_TEST_ENGLISH_WAV")
        let mainPath = try requiredFile("OSW_TEST_MAIN_MODEL")
        let detectorPath = try requiredFile("OSW_TEST_DETECTOR_MODEL")
        let engine = try await loadedEngine(withDetector: true)
        let english = try await engine.transcribeAudio(url: URL(fileURLWithPath: en), settings: settings(language: "auto"))
        XCTAssertEqual(engine.lastRoute, TranscriptionRoute(modelPath: detectorPath, language: "en"))
        let hebrew = try await engine.transcribeAudio(url: URL(fileURLWithPath: he), settings: settings(language: "auto"))
        XCTAssertEqual(engine.lastRoute, TranscriptionRoute(modelPath: mainPath, language: "he"))
        XCTAssertFalse(containsHebrew(english), english)
        XCTAssertTrue(english.lowercased().contains("pull request"), english)
        XCTAssertTrue(containsHebrew(hebrew), hebrew)
    }

    func testFixedHebrewMatchesUpstreamAndFixedEnglishUsesEnglishModel() async throws {
        let he = try requiredFile("OSW_TEST_HEBREW_WAV")
        let en = try requiredFile("OSW_TEST_ENGLISH_WAV")
        let mainPath = try requiredFile("OSW_TEST_MAIN_MODEL")
        let detectorPath = try requiredFile("OSW_TEST_DETECTOR_MODEL")
        let plain = try await loadedEngine(withDetector: false)
        let routed = try await loadedEngine(withDetector: true)
        for path in [he, en] {
            let url = URL(fileURLWithPath: path)
            let before = try await plain.transcribeAudio(url: url, settings: settings(language: "he"))
            let after = try await routed.transcribeAudio(url: url, settings: settings(language: "he"))
            XCTAssertEqual(before, after, path)
        }
        XCTAssertFalse(routed.isLanguageDetectorLoaded)
        let english = try await routed.transcribeAudio(url: URL(fileURLWithPath: en), settings: settings(language: "en"))
        XCTAssertTrue(routed.isLanguageDetectorLoaded)
        XCTAssertEqual(routed.lastRoute, TranscriptionRoute(modelPath: detectorPath, language: "en"))
        XCTAssertFalse(containsHebrew(english), english)
        XCTAssertTrue(english.lowercased().contains("pull request"), english)
        _ = try await plain.transcribeAudio(url: URL(fileURLWithPath: en), settings: settings(language: "en"))
        XCTAssertEqual(plain.lastRoute, TranscriptionRoute(modelPath: mainPath, language: "en"))
        let url = URL(fileURLWithPath: he)
        let autoBefore = try await plain.transcribeAudio(url: url, settings: settings(language: "auto"))
        let autoAfter = try await routed.transcribeAudio(url: url, settings: settings(language: "auto"))
        XCTAssertEqual(autoBefore, autoAfter)
    }
}
