import AVFoundation
import CoreAudio
import XCTest
@testable import OpenSuperWhisper

final class AudioAndMicrophoneTests: XCTestCase {
    func testClassifyIsBuiltInAcceptsBuiltInTransport() {
        XCTAssertTrue(
            MicrophoneService.classifyIsBuiltIn(
                uniqueID: "BuiltInMicrophoneDevice",
                name: "MacBook Air Microphone",
                manufacturer: "Apple Inc.",
                transportType: kAudioDeviceTransportTypeBuiltIn
            )
        )
    }

    func testClassifyIsBuiltInRejectsAppleAirPodsBluetooth() {
        XCTAssertFalse(
            MicrophoneService.classifyIsBuiltIn(
                uniqueID: "F0-04-E1-EF-D7-10:input",
                name: "Shachar's AirPods",
                manufacturer: "Apple Inc.",
                transportType: kAudioDeviceTransportTypeBluetooth
            )
        )
        XCTAssertFalse(
            MicrophoneService.classifyIsBuiltIn(
                uniqueID: "F0-04-E1-EF-D7-10:input",
                name: "Shachar's AirPods",
                manufacturer: "Apple Inc.",
                transportType: kAudioDeviceTransportTypeBluetoothLE
            )
        )
    }

    func testClassifyIsBuiltInRejectsMACAddressEvenWithUnknownTransport() {
        XCTAssertFalse(
            MicrophoneService.classifyIsBuiltIn(
                uniqueID: "F0-04-E1-EF-D7-10:input",
                name: "Wireless Headset",
                manufacturer: "Apple Inc.",
                transportType: 0
            )
        )
    }

    func testClassifyIsBuiltInRejectsContinuityAndUSB() {
        XCTAssertFalse(
            MicrophoneService.classifyIsBuiltIn(
                uniqueID: "4B1E27BB-92C8-4C53-99EB-8CF000000001",
                name: "ה-iPhone של Shachar Microphone",
                manufacturer: "Apple Inc.",
                transportType: 0
            )
        )
        XCTAssertFalse(
            MicrophoneService.classifyIsBuiltIn(
                uniqueID: "AppleUSBAudioEngine:Blue:Yeti",
                name: "Yeti Stereo Microphone",
                manufacturer: "Blue Microphones",
                transportType: kAudioDeviceTransportTypeUSB
            )
        )
    }

    func testIsBluetoothTransportRecognizesClassicAndLE() {
        XCTAssertTrue(MicrophoneService.isBluetoothTransport(kAudioDeviceTransportTypeBluetooth))
        XCTAssertTrue(MicrophoneService.isBluetoothTransport(kAudioDeviceTransportTypeBluetoothLE))
        XCTAssertFalse(MicrophoneService.isBluetoothTransport(kAudioDeviceTransportTypeBuiltIn))
        XCTAssertFalse(MicrophoneService.isBluetoothTransport(kAudioDeviceTransportTypeUSB))
    }

    func testHasNonZeroAudioReturnsFalseForAllZeroWAV() throws {
        let url = try makeTestWAV(samples: Array(repeating: 0.0, count: 16_000))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertFalse(AudioRecorder.hasNonZeroAudio(at: url))
    }

    func testHasNonZeroAudioIgnoresStartupDSPTransientFollowedBySilence() throws {
        // Simulates AirPods HFP failure: brief -50 dB DSP ringdown in the first ~100ms, then silence.
        var samples = Array(repeating: Float(0.0), count: 32_000)
        for i in 0..<1_600 {
            samples[i] = 0.003 * Float(1_600 - i) / 1_600.0
        }
        let url = try makeTestWAV(samples: samples)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertFalse(AudioRecorder.hasNonZeroAudio(at: url))
    }

    func testHasNonZeroAudioReturnsTrueForRecordedSignal() throws {
        var samples = Array(repeating: Float(0.0), count: 16_000)
        samples[8_000] = 0.05
        let url = try makeTestWAV(samples: samples)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertTrue(AudioRecorder.hasNonZeroAudio(at: url))
    }

    func testHasNonZeroAudioReturnsFalseForMissingFile() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).wav")
        XCTAssertFalse(AudioRecorder.hasNonZeroAudio(at: missing))
    }

    private func makeTestWAV(samples: [Float]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let dst = buffer.floatChannelData![0]
        for (i, s) in samples.enumerated() {
            dst[i] = s
        }
        try file.write(from: buffer)
        return url
    }
}
