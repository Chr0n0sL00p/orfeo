//
//  LRCLIB.swift
//  flo
//
//  Created by rizaldy on 01/02/26.
//

import Foundation

struct LRCLIBLyrics: Codable {
  let id: Int?
  let name: String?
  let trackName: String?
  let artistName: String?
  let albumName: String?
  let instrumental: Bool?
  let plainLyrics: String?
  let syncedLyrics: String?

  private let _duration: Double?

  init(
    id: Int? = nil,
    name: String? = nil,
    trackName: String? = nil,
    artistName: String? = nil,
    albumName: String? = nil,
    instrumental: Bool? = nil,
    plainLyrics: String? = nil,
    syncedLyrics: String? = nil,
    duration: Double? = nil
  ) {
    self.id = id
    self.name = name
    self.trackName = trackName
    self.artistName = artistName
    self.albumName = albumName
    self.instrumental = instrumental
    self.plainLyrics = plainLyrics
    self.syncedLyrics = syncedLyrics
    self._duration = duration
  }

  var duration: Int? {
    guard let dur = _duration else { return nil }

    return Int(dur.rounded())
  }

  enum CodingKeys: String, CodingKey {
    case id
    case name
    case trackName
    case artistName
    case albumName
    case _duration = "duration"
    case instrumental
    case plainLyrics
    case syncedLyrics
  }
}
