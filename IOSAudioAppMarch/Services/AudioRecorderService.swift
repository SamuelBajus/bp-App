// Services/AudioRecorderService.swift

import AVFoundation
import Combine
import OSLog

class AudioRecorderService: NSObject, AVAudioRecorderDelegate {

    // Streams live amplitude samples to RecorderViewModel
    let samplePublisher = PassthroughSubject<Float, Never>()

    private var audioRecorder: AVAudioRecorder?
    private var displayLink: CADisplayLink?

    // MARK: - Permission

    func requestPermission() async -> Bool {
        await Logger.recorder.info("🎙️ Requesting microphone permission")

        if #available(iOS 17.0, *) {
            let granted = await AVAudioApplication.requestRecordPermission()
            await Logger.recorder.info("Permission result: \(granted)")
            return granted
        } else {
            return await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    Logger.recorder.info("Permission result: \(granted)")
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    // MARK: - Recording

    func startRecording(to url: URL) {
        Logger.recorder.info("▶️ Starting recording to: \(url.lastPathComponent)")

        do {
            // Step 1 — configure the audio session for recording
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)

            // Step 2 — define WAV file settings
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false
            ]

            // Step 3 — create and start the recorder
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true  // required to read power levels
            recorder.record()
            audioRecorder = recorder

            Logger.recorder.info("✅ AVAudioRecorder started successfully")

            // Step 4 — start CADisplayLink to poll meter levels in sync with screen
            displayLink = CADisplayLink(target: self, selector: #selector(pollMeterLevel))
            displayLink?.add(to: .main, forMode: .common)

        } catch {
            Logger.recorder.error("❌ Failed to start recording: \(error.localizedDescription)")
        }
    }

    func stopRecording() {
        Logger.recorder.info("⏹️ Stopping recording")

        // Stop the meter polling first
        displayLink?.invalidate()
        displayLink = nil

        // Stop the recorder
        audioRecorder?.stop()
        audioRecorder = nil

        // Release the audio session so other apps / player can use it
        do {
            try AVAudioSession.sharedInstance().setActive(false)
            Logger.recorder.info("✅ Audio session deactivated")
        } catch {
            Logger.recorder.error("❌ Failed to deactivate session: \(error.localizedDescription)")
        }
    }

    // MARK: - Meter Polling

    @objc private func pollMeterLevel() {
        guard let recorder = audioRecorder else { return }

        // Must call updateMeters() first to refresh the values
        recorder.updateMeters()

        // averagePower returns dBFS — a negative number (e.g. -40.0)
        // -160 is silence, 0 is maximum
        let power = recorder.averagePower(forChannel: 0)

        // Convert dBFS to a 0–1 linear amplitude
        // pow(10, power / 20) is the standard dB to linear formula
        let linear = pow(10.0, power / 20.0)
        let clamped = min(max(Float(linear), 0.0), 1.0)  // safety clamp to 0–1

        Logger.recorder.debug("📊 Meter level: \(clamped)")

        // Push sample to RecorderViewModel via Combine
        samplePublisher.send(clamped)
    }

    // MARK: - AVAudioRecorderDelegate

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        if flag {
            Logger.recorder.info("✅ Recording finished successfully")
        } else {
            Logger.recorder.error("❌ Recording finished but was unsuccessful")
        }
    }

    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        if let error {
            Logger.recorder.error("❌ Encode error during recording: \(error.localizedDescription)")
        }
    }
}
