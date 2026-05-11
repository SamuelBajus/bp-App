//
//  AudioPlayerService.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/9/26.
//

// Services/AudioPlayerService.swift

import AVFoundation
import OSLog
import Combine

class AudioPlayerService: NSObject, AVAudioPlayerDelegate, ObservableObject {

    private var audioPlayer: AVAudioPlayer?

    // MARK: - Playback

    func play(url: URL) {
        Logger.player.info("▶️ Attempting to play: \(url.lastPathComponent)")

        do {
            
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            // Step 2 — create the player from the file URL
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self

            // Step 3 — prepareToPlay buffers the audio ahead of time
            // this reduces the delay between tapping play and hearing audio
            player.prepareToPlay()
            player.play()

            audioPlayer = player

            Logger.player.info("✅ Playback started: \(url.lastPathComponent)")

        } catch {
            Logger.player.error("❌ Failed to play audio: \(error.localizedDescription)")
        }
    }

    func pause() {
        guard let player = audioPlayer, player.isPlaying else {
            Logger.player.warning("⚠️ Pause called but nothing is playing")
            return
        }

        audioPlayer?.pause()
        Logger.player.info("⏸️ Playback paused")
    }

    func stop() {
        guard audioPlayer != nil else { return }

        audioPlayer?.stop()
        audioPlayer = nil

        // Deactivate the session so other audio in the app
        // (e.g. a new recording) can take over cleanly
        do {
            try AVAudioSession.sharedInstance().setActive(false)
            Logger.player.info("⏹️ Playback stopped and session deactivated")
        } catch {
            Logger.player.error("❌ Failed to deactivate session after stop: \(error.localizedDescription)")
        }
    }

    var isPlaying: Bool {
        return audioPlayer?.isPlaying ?? false
    }

    // MARK: - AVAudioPlayerDelegate

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        // Called automatically by AVFoundation when the file reaches the end
        // Clean up so isPlaying returns false and the UI resets
        audioPlayer = nil

        do {
            try AVAudioSession.sharedInstance().setActive(false)
        } catch {
            Logger.player.error("❌ Failed to deactivate session after finish: \(error.localizedDescription)")
        }

        if flag {
            Logger.player.info("✅ Playback finished successfully")
        } else {
            Logger.player.error("❌ Playback finished unsuccessfully")
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        if let error {
            Logger.player.error("❌ Decode error during playback: \(error.localizedDescription)")
        }
        audioPlayer = nil
    }
}
