//
//  RecorderViewModel.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/9/26.
//

// ViewModels/RecorderViewModel.swift

import Foundation
import Combine
import SwiftUI
import OSLog

class RecorderViewModel: ObservableObject {

    // MARK: - Published Properties
    // These are what RecordingView watches and reacts to

    @Published var rawSamples: [Float] = []
    @Published var filteredSamples: [Float] = []
    @Published var isRecording: Bool = false
    @Published var recordingDuration: TimeInterval = 0.0
    @Published var hasPermission: Bool = false

    // Shown after recording stops — drives the save UI in RecordingView
    @Published var pendingRecordingURL: URL? = nil
    @Published var showSavePrompt: Bool = false

    // MARK: - Private Dependencies

    private let recorder = AudioRecorderService()
    private let processor = WaveformProcessor()
    private var cancellables = Set<AnyCancellable>()
    private var durationTimer: Timer?
    private var currentRecordingURL: URL?

    // MARK: - Init

    init() {
        subscribeToSamples()
    }

    // MARK: - Sample Subscription

    private func subscribeToSamples() {
        // Listen to the recorder's samplePublisher
        // Every time a new amplitude sample arrives from CADisplayLink:
        // 1. Pass it to the processor which updates rawSamples + filteredSamples
        // 2. Copy both arrays back to @Published so the View redraws
        // receive(on: main) is critical — UI updates must happen on the main thread
        recorder.samplePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sample in
                guard let self else { return }
                self.processor.appendSample(sample)
                self.rawSamples = self.processor.rawSamples
                self.filteredSamples = self.processor.filteredSamples
            }
            .store(in: &cancellables)

        Logger.recorder.info("✅ Subscribed to samplePublisher")
    }

    // MARK: - Permission

    func checkPermission() async {
        Logger.recorder.info("🔐 Checking microphone permission")

        let granted = await recorder.requestPermission()

        // Must jump back to main thread to update @Published property
        await MainActor.run {
            self.hasPermission = granted
            if !granted {
                Logger.recorder.warning("⚠️ Microphone permission denied")
            } else {
                Logger.recorder.info("✅ Microphone permission granted")
            }
        }
    }

    // MARK: - Recording Controls

    func startRecording() {
        guard hasPermission else {
            Logger.recorder.warning("⚠️ Attempted to record without permission")
            return
        }

        // Step 1 — build a unique file URL in the Documents directory
        // UUID ensures no two recordings ever clash
        let fileName = "rec_\(UUID().uuidString).wav"
        let documentsURL = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = documentsURL.appending(path: fileName)

        Logger.recorder.info("📁 Recording file will be saved to: \(fileName)")

        // Step 2 — clear old waveform data so previous recording
        // doesn't show while the new one is starting
        processor.reset()
        rawSamples = []
        filteredSamples = []

        // Step 3 — store the URL so stopRecording() can return it
        currentRecordingURL = url
        pendingRecordingURL = nil
        showSavePrompt = false

        // Step 4 — tell the service to start recording to that URL
        recorder.startRecording(to: url)

        // Step 5 — update state so the View switches to recording mode
        isRecording = true
        recordingDuration = 0.0

        // Step 6 — start a timer that increments duration every second
        // This drives the mm:ss counter shown in RecordingView
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.recordingDuration += 1.0
            Logger.recorder.debug("⏱️ Duration: \(self.recordingDuration)s")
        }

        Logger.recorder.info("▶️ Recording started")
    }

    func stopRecording() {
        Logger.recorder.info("⏹️ Stopping recording")

        // Step 1 — kill the duration timer first
        durationTimer?.invalidate()
        durationTimer = nil

        // Step 2 — tell the service to stop
        // This also stops CADisplayLink so no more samples arrive
        recorder.stopRecording()

        // Step 3 — flip state so the View switches to save mode
        isRecording = false

        // Step 4 — surface the URL so RecordingView can show the save prompt
        pendingRecordingURL = currentRecordingURL
        showSavePrompt = true

        Logger.recorder.info("✅ Recording stopped. Duration: \(self.recordingDuration)s")
    }

    // MARK: - Build Recording Model

    func buildRecording(displayName: String, owner: UserDemographic) -> AudioRecording? {
        // Called when the user taps Save after stopping
        // Constructs the AudioRecording model that LibraryViewModel will store

        guard let url = currentRecordingURL else {
            Logger.recorder.error("❌ buildRecording called but currentRecordingURL is nil")
            return nil
        }

        let recording = AudioRecording(
            id: UUID(),
            displayName: displayName.isEmpty ? "Recording \(Date().formatted(date: .abbreviated, time: .shortened))" : displayName,
            fileName: url.lastPathComponent,
            date: Date(),
            duration: recordingDuration,
            ownerID: owner.id
        )

        Logger.recorder.info("💾 Built recording model: \(recording.displayName)")

        // Clean up so ViewModel is ready for the next recording
        currentRecordingURL = nil
        pendingRecordingURL = nil
        showSavePrompt = false
        recordingDuration = 0.0

        return recording
    }

    // MARK: - Helpers

    // Formats raw seconds into mm:ss for display in RecordingView
    // Usage: Text(recorderVM.formattedDuration)
    var formattedDuration: String {
        let minutes = Int(recordingDuration) / 60
        let seconds = Int(recordingDuration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
