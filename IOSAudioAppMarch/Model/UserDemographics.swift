//
//  UserDemographics.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/2/26.
//

import Foundation
struct UserDemographic: Codable{
    let id: UUID
    var name: String
    var age: Int
    var gender: String
}
