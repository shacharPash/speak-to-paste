import XCTest
@testable import OpenSuperWhisper

final class TranscriptionRouteTests: XCTestCase {
    func testModelNameDropsGgmlPrefixAndBinExtension() {
        XCTAssertEqual(TranscriptionRoute.modelName(fromPath: "/x/whisper-models/ggml-ivrit-large-v3-turbo.bin"), "ivrit-large-v3-turbo")
        XCTAssertEqual(TranscriptionRoute.modelName(fromPath: "/x/language-id/ggml-large-v3-turbo-q8_0.bin"), "large-v3-turbo-q8_0")
        XCTAssertEqual(TranscriptionRoute.modelName(fromPath: "/x/custom-model.gguf"), "custom-model.gguf")
    }

    func testLabelNamesLanguageAndModel() {
        XCTAssertEqual(TranscriptionRoute.label(modelName: "large-v3-turbo-q8_0", language: "en"), "English · large-v3-turbo-q8_0")
        XCTAssertEqual(TranscriptionRoute.label(modelName: "ivrit-large-v3-turbo", language: "he"), "Hebrew · ivrit-large-v3-turbo")
        XCTAssertEqual(TranscriptionRoute.label(modelName: "ivrit-large-v3-turbo", language: nil), "Auto · ivrit-large-v3-turbo")
        XCTAssertEqual(TranscriptionRoute.label(modelName: "m", language: "xx"), "xx · m")
    }

    func testLabelIsNilWithoutModel() {
        XCTAssertNil(TranscriptionRoute.label(modelName: nil, language: nil))
        XCTAssertNil(TranscriptionRoute.label(modelName: "", language: "en"))
    }
}
