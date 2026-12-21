import AVFoundation
import Foundation
import SwiftUI
import AppKit
import CoreAudio

class AudioRecorder: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var isPlaying = false
    @Published var currentlyPlayingURL: URL?
    @Published var canRecord = false
    @Published var isConnecting = false
    
    private var audioRecorder: AVAudioRecorder?
    private var audioPlayer: AVAudioPlayer?
    private var notificationSound: NSSound?
    private let temporaryDirectory: URL
    private var currentRecordingURL: URL?
    private var notificationObserver: Any?
    private var microphoneChangeObserver: Any?
    private var connectionCheckTimer: DispatchSourceTimer?
    private var recordingDeviceID: AudioDeviceID?
    private let recorderLock = NSLock()
    private var recordingSessionID = UUID()
    private var connectionRetryCount = 0
    private var connectionAttemptStart = Date()

    private static let maxBluetoothRetries = 2
    private static let bluetoothRetryDelay: TimeInterval = 0.8
    private static let bluetoothGiveUpDelay: TimeInterval = 1.2
    private static let liveSignalPeakThresholdDB: Float = -100.0
    private static let requiredConsecutiveLiveTicks = 3

    // MARK: - Singleton Instance

    static let shared = AudioRecorder()
    
    override private init() {
        let tempDir = FileManager.default.temporaryDirectory
        temporaryDirectory = tempDir.appendingPathComponent("temp_recordings")
        
        super.init()
        createTemporaryDirectoryIfNeeded()
        setup()
    }
    
    deinit {
        if let observer = notificationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = microphoneChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    private func setup() {
        updateCanRecordStatus()
        
        notificationObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasConnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateCanRecordStatus()
        }
        
        NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasDisconnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateCanRecordStatus()
        }
        
        microphoneChangeObserver = NotificationCenter.default.addObserver(
            forName: .microphoneDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateCanRecordStatus()
        }
    }
    
    private func updateCanRecordStatus() {
        canRecord = MicrophoneService.shared.getActiveMicrophone() != nil
    }
    
    private func createTemporaryDirectoryIfNeeded() {
        do {
            try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        } catch {
            print("Failed to create temporary recordings directory: \(error)")
        }
    }
    
    private func playNotificationSound() {
        // Try to play using NSSound first
        guard let soundURL = Bundle.main.url(forResource: "notification", withExtension: "mp3") else {
            print("Failed to find notification sound file")
            // Fall back to system sound if notification.mp3 is not found
            NSSound.beep()
            return
        }
        
        if let sound = NSSound(contentsOf: soundURL, byReference: false) {
            // Set maximum volume to ensure it's audible
            sound.volume = 0.3
            sound.play()
            notificationSound = sound
        } else {
            print("Failed to create NSSound from URL, falling back to system beep")
            // Fall back to system beep if NSSound creation fails
            NSSound.beep()
        }
    }
    
    func startRecording() {
        guard canRecord else {
            print("Cannot start recording - no audio input available")
            return
        }
        
        if isRecording || isConnecting {
            print("stop recording while recording")
            _ = stopRecording()
        }
        
        if AppPreferences.shared.playSoundOnRecordStart {
            playNotificationSound()
        }
        
        let fileURL = makeTemporaryRecordingURL()
        let sessionID = UUID()
        recorderLock.lock()
        recordingSessionID = sessionID
        connectionRetryCount = 0
        currentRecordingURL = fileURL
        recorderLock.unlock()
        
        print("start record file to \(fileURL)")
        
        #if os(macOS)
        if let activeMic = MicrophoneService.shared.getActiveMicrophone() {
            _ = MicrophoneService.shared.setAsSystemDefaultInput(activeMic)
            print("Set system default input to: \(activeMic.displayName)")
            
            if let deviceID = MicrophoneService.shared.getCoreAudioDeviceID(for: activeMic) {
                recordingDeviceID = deviceID
            }
        }
        #endif
        
        let requiresConnection = MicrophoneService.shared.isActiveMicrophoneRequiresConnection()
        updateRecordingState(isRecording: false, isConnecting: requiresConnection)
        startRecordingWithRecorder(fileURL: fileURL, monitorConnection: requiresConnection, sessionID: sessionID)
    }

    private func makeTemporaryRecordingURL() -> URL {
        let filename = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).wav"
        return temporaryDirectory.appendingPathComponent(filename)
    }
    
    private func startRecordingWithRecorder(fileURL: URL, monitorConnection: Bool, sessionID: UUID) {
        var channelCount = 1
        if let activeMic = MicrophoneService.shared.getActiveMicrophone() {
            channelCount = MicrophoneService.shared.getInputChannelCount(for: activeMic)
            print("Recording with \(channelCount) input channel(s) from \(activeMic.displayName)")
        }
        
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: channelCount,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true
        ]
        
        do {
            let recorder = try AVAudioRecorder(url: fileURL, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = monitorConnection
            guard recorder.record() else {
                print("Failed to start recording: AVAudioRecorder.record() returned false")
                recorderLock.lock()
                if recordingSessionID == sessionID {
                    audioRecorder = nil
                    currentRecordingURL = nil
                }
                recorderLock.unlock()
                try? FileManager.default.removeItem(at: fileURL)
                updateRecordingState(isRecording: false, isConnecting: false)
                return
            }

            recorderLock.lock()
            guard recordingSessionID == sessionID else {
                recorderLock.unlock()
                recorder.stop()
                try? FileManager.default.removeItem(at: fileURL)
                return
            }
            audioRecorder = recorder
            currentRecordingURL = fileURL
            connectionAttemptStart = Date()
            recorderLock.unlock()

            if monitorConnection {
                startConnectionMonitoring(sessionID: sessionID)
            } else {
                updateRecordingState(isRecording: true, isConnecting: false)
            }
            print("Recording started successfully")
        } catch {
            print("Failed to start recording: \(error)")
            recorderLock.lock()
            if recordingSessionID == sessionID {
                audioRecorder = nil
                currentRecordingURL = nil
            }
            recorderLock.unlock()
            updateRecordingState(isRecording: false, isConnecting: false)
        }
    }
    
    func stopRecording() -> URL? {
        stopConnectionMonitoring()

        recorderLock.lock()
        recordingSessionID = UUID()
        let recorder = audioRecorder
        let url = currentRecordingURL
        audioRecorder = nil
        currentRecordingURL = nil
        recorderLock.unlock()

        recorder?.stop()
        updateRecordingState(isRecording: false, isConnecting: false)
        
        guard let url else {
            return nil
        }

        if let duration = try? AVAudioPlayer(contentsOf: url).duration,
           duration < 1.0
        {
            try? FileManager.default.removeItem(at: url)
            return nil
        }

        if !Self.hasNonZeroAudio(at: url) {
            print("Discarding silent all-zero recording at \(url.lastPathComponent)")
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        
        return url
    }
    
    func cancelRecording() {
        stopConnectionMonitoring()

        recorderLock.lock()
        recordingSessionID = UUID()
        let recorder = audioRecorder
        let url = currentRecordingURL
        audioRecorder = nil
        currentRecordingURL = nil
        recorderLock.unlock()

        recorder?.stop()
        updateRecordingState(isRecording: false, isConnecting: false)
        
        if let url {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func hasNonZeroAudio(at url: URL) -> Bool {
        guard let audioFile = try? AVAudioFile(forReading: url) else {
            return false
        }
        let totalFrames = audioFile.length
        guard totalFrames > 0 else { return false }

        let format = audioFile.processingFormat
        // Skip brief startup DSP transients (e.g. AirPods noise-suppression ringdown in the first ~100ms
        // when Bluetooth HFP fails StartIO, followed by digital silence for the rest of the clip).
        let startupSkipFrames = min(Int64(format.sampleRate * 0.25), totalFrames / 4)
        audioFile.framePosition = startupSkipFrames

        let chunkSize: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
            return false
        }

        while audioFile.framePosition < totalFrames {
            buffer.frameLength = 0
            do {
                try audioFile.read(into: buffer)
            } catch {
                return false
            }
            guard buffer.frameLength > 0, let channelData = buffer.floatChannelData else {
                break
            }
            let frames = Int(buffer.frameLength)
            let channels = Int(format.channelCount)
            for ch in 0..<channels {
                let samples = channelData[ch]
                for i in 0..<frames {
                    if abs(samples[i]) > 1e-5 {
                        return true
                    }
                }
            }
        }
        return false
    }
    
    
    func moveTemporaryRecording(from tempURL: URL, to finalURL: URL) throws {

        let directory = finalURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        if FileManager.default.fileExists(atPath: finalURL.path) {
            try FileManager.default.removeItem(at: finalURL)
        }
        try FileManager.default.moveItem(at: tempURL, to: finalURL)
    }
    
    func playRecording(url: URL) {
        // Stop current playback if any
        stopPlaying()
        
        do {
            audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer?.delegate = self
            audioPlayer?.play()
            isPlaying = true
            currentlyPlayingURL = url
        } catch {
            print("Failed to play recording: \(error), url: \(url)")
            isPlaying = false
            currentlyPlayingURL = nil
        }
    }
    
    func stopPlaying() {
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        currentlyPlayingURL = nil
    }
    
    private func updateRecordingState(isRecording: Bool, isConnecting: Bool) {
        DispatchQueue.main.async {
            self.isRecording = isRecording
            self.isConnecting = isConnecting
        }
    }
    
    private func startConnectionMonitoring(sessionID: UUID) {
        stopConnectionMonitoring()
        
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
        timer.schedule(deadline: .now() + 0.05, repeating: 0.05)
        var consecutiveLiveTicks = 0
        
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }

            self.recorderLock.lock()
            guard self.recordingSessionID == sessionID,
                  let recorder = self.audioRecorder,
                  let url = self.currentRecordingURL else {
                self.recorderLock.unlock()
                self.stopConnectionMonitoring()
                return
            }
            let elapsed = Date().timeIntervalSince(self.connectionAttemptStart)
            let retries = self.connectionRetryCount
            self.recorderLock.unlock()

            recorder.updateMeters()
            let peakDB = recorder.peakPower(forChannel: 0)
            if peakDB > Self.liveSignalPeakThresholdDB {
                consecutiveLiveTicks += 1
                if consecutiveLiveTicks >= Self.requiredConsecutiveLiveTicks {
                    self.stopConnectionMonitoring()
                    self.updateRecordingState(isRecording: true, isConnecting: false)
                    return
                }
            } else {
                consecutiveLiveTicks = 0
            }

            // Bluetooth HFP (e.g. AirPods waking from idle) can fail the first StartIO before
            // ownership finishes transferring, leaving AVAudioRecorder writing digital zeros.
            // Restarting the recorder once ownership completes recovers the input stream.
            if retries < Self.maxBluetoothRetries && elapsed >= Self.bluetoothRetryDelay {
                self.stopConnectionMonitoring()
                self.recorderLock.lock()
                guard self.recordingSessionID == sessionID else {
                    self.recorderLock.unlock()
                    return
                }
                self.connectionRetryCount += 1
                self.audioRecorder = nil
                self.currentRecordingURL = nil
                self.recorderLock.unlock()

                recorder.stop()
                try? FileManager.default.removeItem(at: url)
                let retryURL = self.makeTemporaryRecordingURL()
                print("Bluetooth input stayed silent for \(String(format: "%.2f", elapsed))s; retrying recorder (attempt \(retries + 1))")
                self.startRecordingWithRecorder(fileURL: retryURL, monitorConnection: true, sessionID: sessionID)
                return
            }

            if retries >= Self.maxBluetoothRetries && elapsed >= Self.bluetoothGiveUpDelay {
                self.stopConnectionMonitoring()
                self.updateRecordingState(isRecording: true, isConnecting: false)
            }
        }
        recorderLock.lock()
        connectionCheckTimer = timer
        recorderLock.unlock()
        timer.resume()
    }
    
    private func stopConnectionMonitoring() {
        recorderLock.lock()
        let timer = connectionCheckTimer
        connectionCheckTimer = nil
        recorderLock.unlock()
        timer?.cancel()
    }
}

extension AudioRecorder: AVAudioRecorderDelegate {
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        if !flag {
            recorderLock.lock()
            if audioRecorder === recorder {
                currentRecordingURL = nil
            }
            recorderLock.unlock()
        }
    }
}

extension AudioRecorder: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        currentlyPlayingURL = nil
    }
}
