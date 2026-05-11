// ViewModels/LibraryViewModel.swift

import Foundation
import SwiftUI
import OSLog
import Combine

class LibraryViewModel: ObservableObject {

    // MARK: - Published Properties

    @Published var recordings: [AudioRecording] = []

    // When this is set the rename sheet appears in LibraryView
    // When set back to nil the sheet dismisses automatically
    @Published var selectedRecordingForRename: AudioRecording? = nil

    // MARK: - Private Properties

    private let saveKey = "saved_recordings"

    // MARK: - Load

    func load() {
        Logger.library.info("📂 Loading recordings from UserDefaults")

        // Guard early if nothing has been saved yet
        // This is expected on first launch — not an error
        guard let data = UserDefaults.standard.data(forKey: saveKey) else {
            Logger.library.info("ℹ️ No saved recordings found — starting fresh")
            return
        }

        do {
            let decoded = try JSONDecoder().decode([AudioRecording].self, from: data)
            recordings = decoded
            Logger.library.info("✅ Loaded \(decoded.count) recording(s)")
        } catch {
            Logger.library.error("❌ Failed to decode recordings: \(error.localizedDescription)")
        }
    }

    // MARK: - Add

    func add(_ recording: AudioRecording) {
        // Insert at front so newest recording always appears at top of list
        recordings.insert(recording, at: 0)
        save()
        Logger.library.info("➕ Added recording: \(recording.displayName)")
    }

    // MARK: - Rename

    func rename(_ recording: AudioRecording, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)

        guard !trimmed.isEmpty else {
            Logger.library.warning("⚠️ Rename rejected — new name was empty")
            return
        }

        guard let index = recordings.firstIndex(where: { $0.id == recording.id }) else {
            Logger.library.error("❌ Rename failed — recording not found")
            return
        }

        let oldName = recordings[index].displayName
        recordings[index].displayName = trimmed
        save()

        // Dismiss the rename sheet by clearing the selected recording
        selectedRecordingForRename = nil

        Logger.library.info("✏️ Renamed '\(oldName)' → '\(trimmed)'")
    }

    // MARK: - Delete

    func delete(_ recording: AudioRecording) {
        Logger.library.warning("🗑️ Deleting: \(recording.displayName)")

        // Delete the actual .wav file from disk first
        // If we only remove from the array the file silently
        // sits in the Documents folder wasting storage
        do {
            try FileManager.default.removeItem(at: recording.fileURL)
            Logger.library.info("✅ File deleted from disk: \(recording.fileName)")
        } catch {
            // Log but continue — still remove from the list
            // even if the file was already missing from disk
            Logger.library.error("❌ Could not delete file: \(error.localizedDescription)")
        }

        recordings.removeAll { $0.id == recording.id }
        save()
    }

    // Convenience overload for SwiftUI List .onDelete(perform:)
    // which passes an IndexSet rather than an individual recording
    func delete(at offsets: IndexSet) {
        offsets.forEach { index in
            delete(recordings[index])
        }
    }

    // MARK: - Share

    func shareURL(for recording: AudioRecording) -> URL {
        // Returns the file URL directly
        // LibraryView passes this into ShareLink which handles
        // the native iOS share sheet automatically
        Logger.library.info("📤 Sharing: \(recording.displayName)")
        return recording.fileURL
    }

    // MARK: - Rename Sheet Helpers

    func startRename(for recording: AudioRecording) {
        // Setting this @Published property triggers
        // the .sheet(item:) in LibraryView to appear
        selectedRecordingForRename = recording
        Logger.library.info("✏️ Rename sheet opened for: \(recording.displayName)")
    }

    func cancelRename() {
        selectedRecordingForRename = nil
        Logger.library.info("✏️ Rename cancelled")
    }

    // MARK: - Formatted Duration Helper

    func formattedDuration(for recording: AudioRecording) -> String {
        // Formats raw seconds into mm:ss for display in the recording row
        let minutes = Int(recording.duration) / 60
        let seconds = Int(recording.duration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    // MARK: - Private Save

    private func save() {
        do {
            let data = try JSONEncoder().encode(recordings)
            UserDefaults.standard.set(data, forKey: saveKey)
            Logger.library.info("💾 Saved \(self.recordings.count) recording(s)")
        } catch {
            Logger.library.error("❌ Failed to save recordings: \(error.localizedDescription)")
        }
    }
}
