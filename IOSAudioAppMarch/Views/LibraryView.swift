// Views/LibraryView.swift

import SwiftUI
import Combine
struct LibraryView: View {

    @ObservedObject var libraryVM: LibraryViewModel
    @StateObject private var playerService = AudioPlayerService()
    @State private var currentlyPlayingID: UUID? = nil
    @State private var newName: String = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if libraryVM.recordings.isEmpty {
                    ContentUnavailableView(
                        "No Recordings",
                        systemImage: "waveform.slash",
                        description: Text("Your saved recordings will appear here")
                    )
                } else {
                    List {
                        ForEach(libraryVM.recordings) { recording in
                            HStack(spacing: 12) {

                                // MARK: Play / Pause Button
                                Button {
                                    handlePlayPause(recording: recording)
                                } label: {
                                    Image(systemName: currentlyPlayingID == recording.id
                                          ? "pause.circle.fill"
                                          : "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green)
                                }
                                .buttonStyle(.plain)

                                // MARK: Recording Info
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(recording.displayName)
                                        .font(.headline)
                                        .lineLimit(1)
                                    Text("\(libraryVM.formattedDuration(for: recording)) · \(recording.date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                // MARK: Share Button
                                // ShareLink handles the native iOS share sheet
                                // it receives the .wav file URL directly
                                ShareLink(item: libraryVM.shareURL(for: recording)) {
                                    Image(systemName: "square.and.arrow.up")
                                        .foregroundStyle(.blue)
                                }
                                .buttonStyle(.plain)
                            }
                            // MARK: Swipe Actions
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {

                                // Delete — stops playback first if this row is playing
                                Button(role: .destructive) {
                                    if currentlyPlayingID == recording.id {
                                        playerService.stop()
                                        currentlyPlayingID = nil
                                    }
                                    libraryVM.delete(recording)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }

                                // Rename — sets selectedRecordingForRename which triggers the sheet
                                Button {
                                    libraryVM.startRename(for: recording)
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                .tint(.orange)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                // Load recordings from UserDefaults every time the sheet opens
                // so any newly saved recordings show up immediately
                libraryVM.load()
            }

            // MARK: Rename Sheet
            // Triggered by libraryVM.selectedRecordingForRename being set
            // .sheet(item:) automatically dismisses when the item is set back to nil
            .sheet(item: $libraryVM.selectedRecordingForRename) { recording in
                NavigationStack {
                    Form {
                        Section("New Name") {
                            TextField("Name", text: $newName)
                        }
                    }
                    .navigationTitle("Rename")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel") {
                                libraryVM.cancelRename()
                                newName = ""
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Save") {
                                libraryVM.rename(recording, to: newName)
                                newName = ""
                            }
                            // Disabled until the user has typed something
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .onAppear {
                        // Pre-fill the field with the current name
                        // so the user edits rather than retyping from scratch
                        newName = recording.displayName
                    }
                }
                .presentationDetents([.height(200)])
            }
        }
    }

    // MARK: - Playback Handler
    private func handlePlayPause(recording: AudioRecording) {
        if currentlyPlayingID == recording.id {
            // Tapping the same row again pauses it
            playerService.pause()
            currentlyPlayingID = nil
        } else {
            // Stop whatever was playing before starting the new one
            // This prevents two recordings playing at the same time
            playerService.stop()
            playerService.play(url: recording.fileURL)
            currentlyPlayingID = recording.id
        }
    }
}
