//
//  LRCLIBService.swift
//  flo
//
//  Created by rizaldy on 01/02/26.
//

import Alamofire
import Foundation

class LRCLIBService {
  static let shared = LRCLIBService()

  private func cleanTrackTitle(_ title: String) -> String {
    var cleaned = title
    let patterns = [
      "\\s*\\([^)]*\\)",
      "\\s*\\[[^\\]]*\\]",
      "\\s*-\\s*(remaster|live|feat|ft\\.|explicit|clean).*$"
    ]
    for pattern in patterns {
      if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
        let range = NSRange(cleaned.startIndex..., in: cleaned)
        cleaned = regex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "")
      }
    }
    return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func primaryArtist(_ artist: String) -> String {
    let separators = [",", "&", " feat.", " ft.", " x ", " / "]
    var base = artist
    for sep in separators {
      if let range = base.range(of: sep, options: .caseInsensitive) {
        base = String(base[..<range.lowerBound])
      }
    }
    return base.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func fetchLyrics(
    trackName: String,
    artistName: String,
    albumName: String? = nil,
    duration: Double? = nil,
    completion: @escaping (Result<LRCLIBLyrics, Error>) -> Void
  ) {
    var parameters: [String: String] = [
      "track_name": trackName,
      "artist_name": artistName,
    ]

    if let albumName = albumName {
      parameters["album_name"] = albumName
    }

    if let duration = duration,
      duration.isFinite,
      duration > 0,
      duration < Double(Int.max)
    {
      parameters["duration"] = String(Int(duration.rounded()))
    }

    let baseURL = UserDefaultsManager.LRCLIBServerURL.isEmpty
      ? "https://lrclib.net"
      : UserDefaultsManager.LRCLIBServerURL

    APIManager.shared.externalRequest(
      url: "\(baseURL)/api/get",
      parameters: parameters
    ) { [weak self] (response: DataResponse<LRCLIBLyrics, AFError>) in
      switch response.result {
      case .success(let lyrics) where !(lyrics.syncedLyrics ?? "").isEmpty || !(lyrics.plainLyrics ?? "").isEmpty:
        completion(.success(lyrics))
      default:
        self?.searchLyricsFallback(
          baseURL: baseURL,
          trackName: trackName,
          artistName: artistName,
          completion: completion
        )
      }
    }
  }

  private func searchLyricsFallback(
    baseURL: String,
    trackName: String,
    artistName: String,
    completion: @escaping (Result<LRCLIBLyrics, Error>) -> Void
  ) {
    let title = cleanTrackTitle(trackName)
    let artist = primaryArtist(artistName)
    let query = "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)

    APIManager.shared.externalRequest(
      url: "\(baseURL)/api/search",
      parameters: ["q": query]
    ) { (response: DataResponse<[LRCLIBLyrics], AFError>) in
      switch response.result {
      case .success(let results):
        if let best = results.first(where: { !($0.syncedLyrics ?? "").isEmpty })
          ?? results.first(where: { !($0.plainLyrics ?? "").isEmpty })
        {
          completion(.success(best))
        } else {
          completion(.failure(AFError.responseValidationFailed(reason: .dataFileNil)))
        }
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }
}
