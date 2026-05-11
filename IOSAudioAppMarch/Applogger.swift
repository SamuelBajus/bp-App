//
//  Applogger.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/2/26.
//

import OSLog
extension Logger {
    private static let subsystem = Bundle.main.bundleIdentifier!
    
    static let recorder = Logger(subsystem: subsystem, category: "Recorder")
    static let player = Logger(subsystem: subsystem, category: "Player")
    static let waveform = Logger(subsystem: subsystem, category: "Waveform")
    static let library = Logger(subsystem: subsystem, category: "Library")
    static let engine = Logger(subsystem: subsystem, category: "Engine")
}
