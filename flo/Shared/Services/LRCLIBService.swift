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

  private var lyricsCacheDir: URL? {
    guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
      return nil
    }
    let dir = base.appendingPathComponent("OrfeoLyrics", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func cacheURL(artistName: String, trackName: String) -> URL? {
    guard let dir = lyricsCacheDir else { return nil }
    let raw = "\(artistName.lowercased())_\(trackName.lowercased())"
    let safe = raw.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
    let trimmed = String(safe.prefix(120))
    return dir.appendingPathComponent("\(trimmed).json")
  }

  private func loadCachedLyrics(artistName: String, trackName: String) -> LRCLIBLyrics? {
    guard let url = cacheURL(artistName: artistName, trackName: trackName),
      let data = try? Data(contentsOf: url),
      let decoded = try? JSONDecoder().decode(LRCLIBLyrics.self, from: data)
    else { return nil }
    if !(decoded.syncedLyrics ?? "").isEmpty || !(decoded.plainLyrics ?? "").isEmpty {
      return decoded
    }
    return nil
  }

  private func saveCachedLyrics(_ lyrics: LRCLIBLyrics, artistName: String, trackName: String) {
    guard let url = cacheURL(artistName: artistName, trackName: trackName),
      let data = try? JSONEncoder().encode(lyrics)
    else { return }
    try? data.write(to: url, options: .atomic)
  }

  func fetchLyrics(
    trackName: String,
    artistName: String,
    albumName: String? = nil,
    duration: Double? = nil,
    completion: @escaping (Result<LRCLIBLyrics, Error>) -> Void
  ) {
    // 1. Instant local offline cache hit
    if let cached = loadCachedLyrics(artistName: artistName, trackName: trackName) {
      completion(.success(cached))
      return
    }

    // 2. Try Odiseo server-side LRCLIB cache first (fast & shared across devices)
    if NetworkMonitor.shared.isServerReachable,
      let odiseoURL = AlbumService.shared.odiseoMusicURL(path: "/api/lyrics")
    {
      var oParams: [String: String] = [
        "artist": artistName,
        "title": trackName,
      ]
      if let albumName = albumName { oParams["album"] = albumName }
      if let duration = duration, duration.isFinite, duration > 0 {
        oParams["duration"] = String(Int(duration.rounded()))
      }
      APIManager.shared.session.request(odiseoURL, method: .get, parameters: oParams)
        .validate(statusCode: 200..<300)
        .responseData { [weak self] resp in
          if case .success(let data) = resp.result,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            (json["found"] as? Bool) == true
          {
            let synced = (json["syncedLyrics"] as? String)
            let plain = (json["plainLyrics"] as? String)
            if !(synced ?? "").isEmpty || !(plain ?? "").isEmpty {
              let obj = LRCLIBLyrics(
                id: nil,
                name: trackName,
                trackName: trackName,
                artistName: artistName,
                albumName: albumName,
                instrumental: false,
                plainLyrics: plain,
                syncedLyrics: synced,
                duration: duration
              )
              self?.saveCachedLyrics(obj, artistName: artistName, trackName: trackName)
              completion(.success(obj))
              return
            }
          }
          self?.fetchDirectFromLRCLIB(
            trackName: trackName,
            artistName: artistName,
            albumName: albumName,
            duration: duration,
            completion: completion
          )
        }
      return
    }

    fetchDirectFromLRCLIB(
      trackName: trackName,
      artistName: artistName,
      albumName: albumName,
      duration: duration,
      completion: completion
    )
  }

  private func fetchDirectFromLRCLIB(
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
        self?.saveCachedLyrics(lyrics, artistName: artistName, trackName: trackName)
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
    ) { [weak self] (response: DataResponse<[LRCLIBLyrics], AFError>) in
      switch response.result {
      case .success(let results):
        if let best = results.first(where: { !($0.syncedLyrics ?? "").isEmpty })
          ?? results.first(where: { !($0.plainLyrics ?? "").isEmpty })
        {
          self?.saveCachedLyrics(best, artistName: artistName, trackName: trackName)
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
