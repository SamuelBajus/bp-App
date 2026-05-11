//
//  AudioRecording.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/2/26.
//

import Foundation
import OSLog

struct AudioRecording: Identifiable , Codable{
    let id: UUID
    var displayName: String
    var fileName: String
    let date: Date
    let duration: TimeInterval
    let ownerID: UUID
    

    // Models/AudioRecording.swift

    var fileURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appending(path: fileName)
    }
    
}
