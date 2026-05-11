//
//  AudioEngineService.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/27/26.
//

import AVFoundation
import Combine
import OSLog

// MARK: - Logger Extension
// Add this to your existing OSLog extension if you haven't already:
// extension Logger {
//     static let engine = Logger(subsystem: "com.yourapp", category: "AudioEngine")
// }

class AudioEngineService: NSObject, ObservableObject {

    // MARK: - Public Properties

    /// Publishes normalized amplitude samples [0.0 … 1.0] on the main thread.
    /// RecorderViewModel subscribes here exactly like it does with AudioRecorderService.
    let samplePublisher = PassthroughSubject<Float, Never>()

    // MARK: - Private: Engine Graph

    private let audioEngine = AVAudioEngine()

    /// Direct reference to the hardware input node (microphone)
    private var inputNode: AVAudioInputNode { audioEngine.inputNode }

    // MARK: - Private: Recording State

    private var isRecording = false
    private var outputFileURL: URL?

    /// AVAudioFile for writing PCM frames to disk as WAV
    private var outputAudioFile: AVAudioFile?

    /// Keeps track of the last amplitude for smoothing (exponential moving average)
    private var smoothedAmplitude: Float = 0.0

    /// How aggressively to smooth the amplitude envelope.
    /// 0.0 = no smoothing (raw), 1.0 = never changes.
    /// 0.05 is a good starting point for heartbeat detection.
    private let smoothingFactor: Float = 0.05

    // MARK: - Init

    override init() {
        super.init()
        Logger.engine.info("AudioEngineService initialised")
    }

    // MARK: - Permission

    /// Async permission request — mirrors AudioRecorderService.requestPermission()
    func requestPermission() async -> Bool {
        Logger.engine.info("🎙️ Requesting microphone permission")

        if #available(iOS 17.0, *) {
            let granted = await AVAudioApplication.requestRecordPermission()
            Logger.engine.info("Permission result: \(granted)")
            return granted
        } else {
            return await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    Logger.engine.info("Permission result: \(granted)")
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    // MARK: - Recording Controls

    /// Call this from RecorderViewModel (or wherever) after permission is confirmed.
    func startRecording(to url: URL) {
        guard !isRecording else {
            Logger.engine.warning("⚠️ startRecording called while already recording — ignoring")
            return
        }

        outputFileURL = url
        smoothedAmplitude = 0.0

        do {
            try configureAudioSession()
            try openOutputFile(at: url)
            installInputTap()
            try audioEngine.start()
            isRecording = true
            Logger.engine.info("▶️ Engine recording started → \(url.lastPathComponent)")
        } catch {
            Logger.engine.error("❌ Failed to start engine: \(error.localizedDescription)")
            tearDownTap()
        }
    }

    func stopRecording() {
        guard isRecording else { return }

        tearDownTap()
        audioEngine.stop()
        outputAudioFile = nil   // Closes and flushes the WAV file to disk
        isRecording = false

        Logger.engine.info("⏹️ Engine recording stopped → \(self.outputFileURL?.lastPathComponent ?? "nil")")
    }

    // MARK: - Audio Session

    /// Configured for maximum inline-mic sensitivity:
    /// • .measurement mode disables AGC so iOS doesn't squash quiet signals
    /// • .allowBluetooth / .allowBluetoothA2DP let wired + BT inline mics work
    /// • .defaultToSpeaker is intentionally omitted — we don't want speaker bleed
    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()

        // .measurement = no automatic gain control, no noise reduction, no DSP.
        // This is the same mode Apple's own Heart Rate sample code recommends
        // for capturing biological acoustic signals through the mic.
        try session.setCategory(
            .playAndRecord,
            mode: .measurement,
            options: [
                .allowBluetooth,       // Wired inline mics via adapter
                .allowBluetoothA2DP,   // BT headsets with inline mic
                .mixWithOthers         // Don't kill background audio on start
            ]
        )

        // Maximum input gain — requests hardware-level boost where supported.
        // Must be set AFTER setCategory or it can be silently ignored.
        if session.isInputGainSettable {
            try session.setInputGain(1.0)
            Logger.engine.info("🔊 Input gain set to maximum (1.0)")
        } else {
            Logger.engine.info("ℹ️ Input gain is not settable on this device/route")
        }

        // Preferred buffer duration: 1024 frames at 44100 Hz ≈ 23 ms
        // Small enough for responsive waveform updates; matches installTap bufferSize below.
        try session.setPreferredIOBufferDuration(1024.0 / 44100.0)

        try session.setActive(true)
        Logger.engine.info("✅ Audio session configured (measurement mode, gain=max)")
    }

    // MARK: - Output File

    /// Opens a WAV (PCM) file at the given URL using the hardware input format.
    /// We capture in the native hardware format so there's zero re-sampling loss.
    private func openOutputFile(at url: URL) throws {
        // Use the hardware's native format — avoids any SRC inside the engine.
        // On most iPhones this is 44100 Hz, 1-ch, float32 or int16.
        let hwFormat = inputNode.inputFormat(forBus: 0)

        // AVAudioCommonFormat.pcmFormatFloat32 gives us 32-bit float WAV.
        // If you need smaller files swap to .pcmFormatInt16.
        let outputSettings: [String: Any] = [
            AVFormatIDKey:              kAudioFormatLinearPCM,
            AVSampleRateKey:            hwFormat.sampleRate,
            AVNumberOfChannelsKey:      hwFormat.channelCount,
            AVLinearPCMBitDepthKey:     32,
            AVLinearPCMIsFloatKey:      true,
            AVLinearPCMIsNonInterleaved: false
        ]

        outputAudioFile = try AVAudioFile(
            forWriting: url,
            settings: outputSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: true
        )

        Logger.engine.info("📄 Output file opened: \(url.lastPathComponent) @ \(hwFormat.sampleRate) Hz, \(hwFormat.channelCount)ch")
    }

    // MARK: - Input Tap

    /// Installs a real-time tap on the hardware input bus.
    /// Every buffer that arrives:
    ///   1. Gets written verbatim to the WAV file on disk.
    ///   2. Has its RMS amplitude computed and smoothed.
    ///   3. Publishes the smoothed amplitude to samplePublisher (→ ViewModel → WaveformView).
    private func installInputTap() {
        // IMPORTANT: use inputFormat (not outputFormat) so we match the hardware.
        // Using outputFormat here can cause a silent format mismatch crash on some devices.
        let format = inputNode.inputFormat(forBus: 0)

        // bufferSize 1024 gives ~23 ms latency @ 44100 Hz.
        // Go lower (512) for faster waveform response; higher (4096) for battery savings.
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }

            // ── 1. Write raw PCM frames to disk ──────────────────────────────
            do {
                try self.outputAudioFile?.write(from: buffer)
            } catch {
                Logger.engine.error("❌ File write error: \(error.localizedDescription)")
            }

            // ── 2. Compute RMS amplitude of this buffer ───────────────────────
            let rms = self.computeRMS(buffer: buffer)

            // ── 3. Exponential moving average smoothing ───────────────────────
            // Blends the new RMS with the running average so the waveform
            // display doesn't flicker on very quiet signals like heartbeats.
            let alpha = self.smoothingFactor
            self.smoothedAmplitude = alpha * rms + (1.0 - alpha) * self.smoothedAmplitude

            // ── 4. Publish to ViewModel (main thread required for UI) ─────────
            let amplitude = self.smoothedAmplitude
            DispatchQueue.main.async {
                self.samplePublisher.send(amplitude)
            }
        }

        Logger.engine.info("🎚️ Input tap installed (format: \(format))")
    }

    private func tearDownTap() {
        // installTap / removeTap must be balanced — crashing with
        // "tap already installed" is a common AVAudioEngine gotcha.
        inputNode.removeTap(onBus: 0)
        Logger.engine.info("🎚️ Input tap removed")
    }

    // MARK: - RMS Computation

    /// Returns the root-mean-square amplitude of a mono or multi-channel PCM buffer.
    /// Result is in [0.0 … 1.0] (float32 PCM range).
    private func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard
            let channelData = buffer.floatChannelData,
            buffer.frameLength > 0
        else { return 0.0 }

        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)

        var sumOfSquares: Float = 0.0

        // Average RMS across all channels so a stereo inline mic doesn't
        // report half the amplitude of a mono one.
        for ch in 0 ..< channelCount {
            let samples = channelData[ch]
            for i in 0 ..< frameCount {
                let s = samples[i]
                sumOfSquares += s * s
            }
        }

        let totalSamples = Float(frameCount * channelCount)
        guard totalSamples > 0 else { return 0.0 }

        return sqrt(sumOfSquares / totalSamples)
    }
}
