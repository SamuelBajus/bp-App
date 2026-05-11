// Views/RecordingView.swift

import SwiftUI

struct RecordingView: View {

    let demographic: UserDemographic

    @StateObject private var recorderVM = RecorderViewModel()
    @StateObject private var libraryVM = LibraryViewModel()

    @State private var saveName: String = ""
    @State private var showLibrary: Bool = false

    var body: some View {
        VStack(spacing: 24) {

            // MARK: Raw Waveform
            VStack(alignment: .leading, spacing: 8) {
                Text("Raw Signal")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                GeometryReader { _ in
                    Canvas { context, size in
                        drawWaveform(
                            context: context,
                            size: size,
                            samples: recorderVM.rawSamples,
                            color: .purple
                        )
                    }
                }
                .frame(height: 100)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            // MARK: Filtered Waveform
            VStack(alignment: .leading, spacing: 8) {
                Text("Low-Pass Filtered")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                GeometryReader { _ in
                    Canvas { context, size in
                        drawWaveform(
                            context: context,
                            size: size,
                            samples: recorderVM.filteredSamples,
                            color: .red
                        )
                    }
                }
                .frame(height: 100)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            // MARK: Duration Counter
            // monospacedDigit stops the label jumping width
            // as the numbers change each second
            Text(recorderVM.formattedDuration)
                .font(.system(size: 48, weight: .bold).monospacedDigit())
                .foregroundStyle(recorderVM.isRecording ? .red : .primary)

            // MARK: Record / Stop Button
            Button {
                if recorderVM.isRecording {
                    recorderVM.stopRecording()
                    // Pre-fill save name with a timestamp so the
                    // user has something sensible without typing
                    saveName = "Recording \(Date().formatted(date: .abbreviated, time: .shortened))"
                } else {
                    recorderVM.startRecording()
                }
            } label: {
                Label(
                    recorderVM.isRecording ? "Stop" : "Record",
                    systemImage: recorderVM.isRecording
                        ? "stop.circle.fill"
                        : "mic.circle.fill"
                )
                .font(.title2)
                .foregroundStyle(recorderVM.isRecording ? .red : .green)
            }
            .disabled(!recorderVM.hasPermission)

            // MARK: Save Prompt
            // Slides in after the user stops recording
            // Hidden until recorderVM.showSavePrompt is true
            if recorderVM.showSavePrompt {
                VStack(spacing: 12) {

                    TextField("Recording name", text: $saveName)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: 12) {
                        // Discard — clears the prompt without saving
                        // the .wav file stays on disk but won't appear
                        // in the library since it was never registered
                        Button("Discard", role: .destructive) {
                            recorderVM.showSavePrompt = false
                            saveName = ""
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.bordered)

                        // Save — builds the AudioRecording model and
                        // hands it to LibraryViewModel to persist
                        Button("Save") {
                            handleSave()
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)
                        .disabled(saveName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            Spacer()
        }
        .padding()
        .animation(.spring(response: 0.4), value: recorderVM.showSavePrompt)
        .navigationTitle(demographic.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Library") {
                    showLibrary = true
                }
            }
        }
        .sheet(isPresented: $showLibrary) {
            // Pass libraryVM in so LibraryView works on the same
            // instance — not a fresh empty one
            LibraryView(libraryVM: libraryVM)
        }
        .task {
            // Runs once when the view appears
            // Requests mic permission before the user taps record
            await recorderVM.checkPermission()
        }
        // Permission denied alert
        .alert("Microphone Access Required", isPresented: .constant(!recorderVM.hasPermission)) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please allow microphone access in Settings to record audio.")
        }
    }

    // MARK: - Waveform Drawing
    // Called by both Canvas blocks above
    // color is the only thing that differs between raw and filtered
    private func drawWaveform(
        context: GraphicsContext,
        size: CGSize,
        samples: [Float],
        color: Color
    ) {
        guard samples.count > 1 else {
            var path = Path()
            path.move(to:    CGPoint(x: 0,          y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(path, with: .color(color.opacity(0.2)), lineWidth: 1)
            return
        }

        let halfH  = size.height / 2
        let stepX  = size.width / CGFloat(samples.count - 1)
        let k: Float = 50.0   // log compression — raise for quieter signals

        // ── Grid lines ───────────────────────────────────────────────────────
        for fraction in [0.25, 0.5, 0.75] as [CGFloat] {
            var grid = Path()
            let y = size.height * fraction
            grid.move(to:    CGPoint(x: 0,          y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
            let isZero = fraction == 0.5
            context.stroke(
                grid,
                with: .color(.white.opacity(isZero ? 0.18 : 0.06)),
                lineWidth: 1
            )
        }

        // ── Waveform path ────────────────────────────────────────────────────
        // Samples arrive in [0, 1] (amplitude). Mirror them around centre
        // so the waveform reads as positive/negative like Audacity.
        // For a true bipolar signal (AudioEngineService already produces ±),
        // remove the `* 2 - 1` conversion below.
        var path = Path()
        for (i, sample) in samples.enumerated() {
            let bipolar  = sample * 2 - 1              // [0,1] → [-1,1]
            let sign: Float = bipolar < 0 ? -1 : 1
            let logVal   = sign * log(1 + k * abs(bipolar)) / log(1 + k)
            let x = CGFloat(i) * stepX
            let y = halfH - CGFloat(logVal) * halfH * 0.9

            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
            else       { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        context.stroke(path, with: .color(color), lineWidth: 1.2)

        // ── Fill under curve ─────────────────────────────────────────────────
        var fill = path
        fill.addLine(to: CGPoint(x: size.width, y: halfH))
        fill.addLine(to: CGPoint(x: 0,          y: halfH))
        fill.closeSubpath()
        context.fill(fill, with: .color(color.opacity(0.10)))
    }

    // MARK: - Save Handler
    private func handleSave() {
        guard let recording = recorderVM.buildRecording(
            displayName: saveName,
            owner: demographic
        ) else { return }

        libraryVM.add(recording)
        saveName = ""
    }
}
