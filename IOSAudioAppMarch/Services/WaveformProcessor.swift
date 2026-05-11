// Services/WaveformProcessor.swift

import Foundation
import OSLog

class WaveformProcessor {

    // MARK: - Public Sample Arrays
    // These are read by RecorderViewModel and pushed to the UI
    private(set) var rawSamples: [Float] = []
    private(set) var filteredSamples: [Float] = []

    // MARK: - Configuration

    /// Software gain applied to every incoming sample before storage.
    ///
    /// Why this exists:
    /// A heartbeat through an inline mic produces RMS values around 0.001–0.05.
    /// At that scale the waveform is invisible when drawn linearly against a 0–1 canvas.
    /// Multiplying by gain brings the signal up to a visible range WITHOUT touching
    /// the audio data written to disk — the WAV file always gets raw samples.
    ///
    /// Suggested values:
    ///   • Normal speech / music:   1.0  (no boost)
    ///   • Quiet room / breathing:  5.0
    ///   • Heartbeat / inline mic:  20.0 – 50.0
    ///   • Absolute silence probe:  100.0
    ///
    /// Start at 20.0 for heartbeat use and tune up if the waveform is still flat.
    var displayGain: Float = 20.0

    /// Alpha controls the IIR low-pass smoothing strength.
    /// 0.05 = very smooth (good for slow signals like heartbeats)
    /// 0.15 = moderate (good for speech)
    /// 0.3+ = starts to look more like raw
    var alpha: Float = 0.08

    /// Max samples kept in memory.
    /// 1000 @ 60 fps ≈ 16 s of visual history. Adjust freely.
    private let maxSamples: Int = 1000

    // MARK: - Filter State

    private var lastFilteredValue: Float = 0.0

    // MARK: - Append Sample

    /// Call this with the raw RMS amplitude from the audio service.
    /// The sample is stored BEFORE gain for raw display and
    /// AFTER gain+filter for the filtered display.
    func appendSample(_ sample: Float) {

        // ── Raw ──────────────────────────────────────────────────────────────
        // Apply gain so the raw waveform is also visible.
        // Clamp to 1.0 so we never draw outside the canvas.
        let amplifiedRaw = min(sample * displayGain, 1.0)
        rawSamples.append(amplifiedRaw)
        if rawSamples.count > maxSamples { rawSamples.removeFirst() }

        // ── IIR Low-Pass Filter ───────────────────────────────────────────────
        // Filter runs on the AMPLIFIED value so the smoothing
        // operates in the same numerical range as the display.
        //
        // Formula: y[n] = α * x[n] + (1 − α) * y[n−1]
        //
        // Example with α=0.08, gain=20, heartbeat spike at 0.01 raw:
        //   amplified input  = 0.01 * 20 = 0.20
        //   previous output  = 0.05
        //   new output       = 0.08 * 0.20 + 0.92 * 0.05 = 0.016 + 0.046 = 0.062
        //   → gentle rise, no flicker
        let amplifiedSample = min(sample * displayGain, 1.0)
        let filtered = alpha * amplifiedSample + (1.0 - alpha) * lastFilteredValue
        lastFilteredValue = filtered
        filteredSamples.append(min(filtered, 1.0))
        if filteredSamples.count > maxSamples { filteredSamples.removeFirst() }

        Logger.waveform.debug(
            "📈 Raw: \(sample) | Amplified: \(amplifiedRaw) | Filtered: \(filtered)"
        )
    }

    // MARK: - Reset

    func reset() {
        rawSamples = []
        filteredSamples = []
        lastFilteredValue = 0.0
        Logger.waveform.info("🔄 WaveformProcessor reset")
    }
}
