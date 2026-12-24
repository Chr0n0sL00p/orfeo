//
//  AlbumService.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import Alamofire
import Foundation

class AlbumService {
  static let shared = AlbumService()

  private let coverCacheLock = NSLock()
  private var coverURLCache: [String: String] = [:]
  private var downloadedMediaIdsCache: Set<String>?

  func invalidateCoverCache() {
    coverCacheLock.lock()
    coverURLCache.removeAll()
    downloadedMediaIdsCache = nil
    coverCacheLock.unlock()
  }

  func invalidateDownloadedCache() {
    coverCacheLock.lock()
    coverURLCache.removeAll()
    downloadedMediaIdsCache = nil
    coverCacheLock.unlock()
  }

  func buildRemoteStreamUrl(id: String) -> String {
    let maxBitrate = UserDefaultsManager.maxBitRate

    let format =
      maxBitrate == TranscodingSettings.sourceBitRate
      ? TranscodingSettings.sourceFormat : TranscodingSettings.targetFormat

    return
      "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.stream)\(AuthService.shared.getCreds(key: "subsonicToken"))&id=\(id)&maxBitRate=\(maxBitrate)&format=\(format)"
  }

  func resolveLocalDownloadedFileURL(storedPath: String) -> URL? {
    guard !storedPath.isEmpty else { return nil }
    if LocalFileManager.shared.fileExists(fileName: storedPath),
      let url = LocalFileManager.shared.fileURL(for: storedPath)
    {
      return url
    }
    let nsPath = storedPath as NSString
    let ext = nsPath.pathExtension.lowercased()
    if ext != TranscodingSettings.targetFormat {
      let mp3Path = nsPath.deletingPathExtension + "." + TranscodingSettings.targetFormat
      if LocalFileManager.shared.fileExists(fileName: mp3Path),
        let url = LocalFileManager.shared.fileURL(for: mp3Path)
      {
        return url
      }
    }
    return nil
  }

  func getStreamUrl(id: String) -> String {
    if let localStream = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.mediaFileId, value: id
    ).first,
      let localPath = localStream.fileURL,
      let fileUrl = resolveLocalDownloadedFileURL(storedPath: localPath)
    {
      return fileUrl.absoluteString
    }

    if let cachedUrl = StreamCacheManager.shared.cachedFileURL(mediaFileId: id) {
      let wantsTranscode = UserDefaultsManager.maxBitRate != TranscodingSettings.sourceBitRate
      let cachedIsFlac = cachedUrl.pathExtension.lowercased() == "flac"
      if !(wantsTranscode && cachedIsFlac) {
        return cachedUrl.absoluteString
      }
    }

    return buildRemoteStreamUrl(id: id)
  }

  func isStarred(songId: String, completion: @escaping (Bool) -> Void) {
    let params: [String: Any] = [
      "_start": 0, "_end": 1, "id": songId,
    ]

    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getSong, parameters: params) {
      (response: DataResponse<[Song], AFError>) in
      switch response.result {
      case .success(let songs):
        completion(songs.first?.starred ?? false)
      case .failure:
        completion(false)
      }
    }
  }

  func starSong(id: String, completion: @escaping (Bool) -> Void) {
    let url =
      "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.star)\(AuthService.shared.getCreds(key: "subsonicToken"))&id=\(id)"

    let authSession = AuthService.shared.sessionSnapshot()

    APIManager.shared.session.request(url)
      .validate(statusCode: 200..<300)
      .response { response in
        APIManager.notifySessionExpiredIfNeeded(
          response: response.response, error: response.error, authSession: authSession)
        completion(response.error == nil)
      }
  }

  func unstarSong(id: String, completion: @escaping (Bool) -> Void) {
    let url =
      "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.unstar)\(AuthService.shared.getCreds(key: "subsonicToken"))&id=\(id)"

    let authSession = AuthService.shared.sessionSnapshot()

    APIManager.shared.session.request(url)
      .validate(statusCode: 200..<300)
      .response { response in
        APIManager.notifySessionExpiredIfNeeded(
          response: response.response, error: response.error, authSession: authSession)
        completion(response.error == nil)
      }
  }

  func getStarredSongs(completion: @escaping (Result<[Song], Error>) -> Void) {
    APIManager.shared.SubsonicEndpointRequest(
      endpoint: API.SubsonicEndpoint.getStarred2, parameters: nil
    ) {
      (response: DataResponse<Starred2Response, AFError>) in
      switch response.result {
      case .success(let starred):
        completion(.success(starred.songs))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getSongFromAlbum(id: String, completion: @escaping (Result<[Song], Error>) -> Void) {
    // FIXME: get all songs for now
    let params: [String: Any] = [
      "_start": 0, "_end": 0, "_order": "ASC", "_sort": "album", "album_id": id,
    ]

    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getSong, parameters: params) {
      (response: DataResponse<[Song], AFError>) in
      switch response.result {
      case .success(let song):
        completion(.success(song))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getDownloadedAlbum(completion: @escaping (Result<[Album], Error>) -> Void) {
    completion(
      .success(
        CoreDataManager.shared.getRecordsByEntity(entity: PlaylistEntity.self).map(Album.init)))
  }

  func getAlbum(completion: @escaping (Result<[Album], Error>) -> Void) {
    // FIXME: now we fetch all albums. let's see if this will affect performance
    let params: [String: Any] = ["_start": 0, "_end": 0, "_order": "ASC", "_sort": "name"]

    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getAlbum, parameters: params) {
      (response: DataResponse<[Album], AFError>) in
      switch response.result {
      case .success(let albums):
        completion(.success(albums))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getArtists(completion: @escaping (Result<[Artist], Error>) -> Void) {
    let params: [String: Any] = ["_start": 0, "_end": 0, "_order": "ASC", "_sort": "name"]

    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getArtists, parameters: params) {
      (response: DataResponse<[Artist], AFError>) in
      switch response.result {
      case .success(let artists):
        completion(.success(artists))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getAlbumsByArtist(id: String, completion: @escaping (Result<[Album], Error>) -> Void) {
    // TODO: now we fetch all albums. let's see if this will affect performance
    let params: [String: Any] = [
      "_start": 0, "_end": 0, "_order": "ASC", "_sort": "max_year desc,date desc", "artist_id": id,
    ]

    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getAlbum, parameters: params) {
      (response: DataResponse<[Album], AFError>) in
      switch response.result {
      case .success(let albums):
        completion(.success(albums))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getPlaylists(completion: @escaping (Result<[Playlist], Error>) -> Void) {
    let params: [String: Any] = ["_start": 0, "_end": 0, "_order": "ASC", "_sort": "name"]

    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getPlaylists, parameters: params) {
      (response: DataResponse<[Playlist], AFError>) in
      switch response.result {
      case .success(let playlists):
        completion(.success(playlists))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  // FIXME: currently we can't stream from the local (offline) one :)
  func getSongsByPlaylist(id: String, completion: @escaping (Result<[Song], Error>) -> Void) {
    let params: [String: Any] = [
      "playlist_id": id, "_start": 0, "_end": 0, "_order": "ASC", "_sort": "id",
    ]

    let endpoint = "\(API.NDEndpoint.getPlaylists)/\(id)/tracks"

    APIManager.shared.NDEndpointRequest(
      endpoint: endpoint, parameters: params
    ) {
      (response: DataResponse<[Song], AFError>) in
      switch response.result {
      case .success(let songs):
        completion(.success(songs))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getAllSongs(completion: @escaping (Result<[Song], Error>) -> Void) {
    // FIXME: load it all!!!
    let params: [String: Any] = ["_start": "0", "_end": "0", "_order": "ASC", "_sort": "title"]

    APIManager.shared.NDEndpointRequest(
      endpoint: API.NDEndpoint.getSong, parameters: params
    ) {
      (response: DataResponse<[Song], AFError>) in
      switch response.result {
      case .success(let status):
        completion(.success(status))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getAlbumInfo(id: String, completion: @escaping (Result<AlbumInfo, Error>) -> Void) {
    let params: [String: Any] = ["id": id]

    APIManager.shared.SubsonicEndpointRequest(
      endpoint: API.SubsonicEndpoint.albuminfo, parameters: params
    ) {
      (response: DataResponse<AlbumInfo, AFError>) in
      switch response.result {
      case .success(let status):
        completion(.success(status))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func share(
    albumId: String, description: String, downloadable: Bool,
    completion: @escaping (Result<AlbumShare, Error>) -> Void
  ) {
    let params: [String: Any] = [
      "description": description, "resourceIds": albumId, "downloadable": downloadable,
      "resourceType": "album",
    ]

    APIManager.shared.NDEndpointRequest(
      endpoint: API.NDEndpoint.shareAlbum, method: .post, parameters: params,
      encoding: JSONEncoding.default
    ) {
      (response: DataResponse<AlbumShare, AFError>) in
      switch response.result {
      case .success(let id):
        completion(.success(id))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getSongsByAlbumId(albumId: String, limit: Int = 0) -> [Song] {
    let sortByTrackNumber = NSSortDescriptor(key: "trackNumber", ascending: true)

    return CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.albumId, value: albumId,
      sortDescriptors: [sortByTrackNumber]
    ).map(Song.init)
  }

  func getPlaylistSongs(playlistId: String) -> [Song] {
    let sortByPosition = NSSortDescriptor(key: "position", ascending: true)
    let sortByTrackNumber = NSSortDescriptor(key: "trackNumber", ascending: true)

    return CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.albumId, value: playlistId,
      sortDescriptors: [sortByPosition, sortByTrackNumber]
    ).map(Song.init)
  }

  func isPlaylistDownload(id: String) -> Bool {
    let songs = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.albumId, value: id, limit: 1)

    return songs.first?.id?.hasPrefix("pl:") ?? false
  }

  func updatePlaylistPositions(playlistId: String, songs: [Song]) {
    let existing = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.albumId, value: playlistId)

    guard !existing.isEmpty else { return }

    var changed = false

    for (index, song) in songs.enumerated() where song.id.hasPrefix("pl:") {
      guard let entity = existing.first(where: { $0.id == song.id }) else { continue }

      let position = Int32(index)
      if entity.position != position {
        entity.position = position
        changed = true
      }
    }

    if changed {
      CoreDataManager.shared.saveRecord()
    }
  }

  func getAlbumCover(
    artistName: String,
    albumName: String,
    albumId: String = "",
    trackId: String = "",
    contextName: String? = nil,
    albumCover: String = ""
  ) -> String {
    let cacheKey = "al|\(albumId)|\(trackId)|\(artistName)|\(albumName)|\(contextName ?? "")|\(albumCover)"
    coverCacheLock.lock()
    if let cached = coverURLCache[cacheKey] {
      coverCacheLock.unlock()
      return cached
    }
    coverCacheLock.unlock()

    let resolved: String = {
      if !albumCover.isEmpty {
        if albumCover.hasPrefix("/") {
          return albumCover
        } else if albumCover.hasPrefix("http") {
          return albumCover
        } else if LocalFileManager.shared.fileExists(fileName: albumCover) {
          return LocalFileManager.shared.fileURL(for: albumCover)?.path ?? ""
        }
      }

      let target = "Media/\(artistName)/\(albumName)/cover.png"
      let anotherTarget = "Media/Various Artists/\(albumName)/cover/\(trackId).png"
      let contextTarget =
        contextName.map { "Media/Various Artists/\($0)/cover/\(trackId).png" }

      if !artistName.isEmpty, !albumName.isEmpty, LocalFileManager.shared.fileExists(fileName: target) {
        return LocalFileManager.shared.fileURL(for: target)?.path ?? ""
      } else if let contextTarget, LocalFileManager.shared.fileExists(fileName: contextTarget) {
        return LocalFileManager.shared.fileURL(for: contextTarget)?.path ?? ""
      } else if !albumName.isEmpty, !trackId.isEmpty, LocalFileManager.shared.fileExists(fileName: anotherTarget) {
        return LocalFileManager.shared.fileURL(for: anotherTarget)?.path ?? ""
      } else if !albumId.isEmpty, let cached = CoverArtCacheManager.shared.cachedFilePath(albumId: albumId) {
        return cached
      } else {
        return
          "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.coverArt)\(AuthService.shared.getCreds(key: "subsonicToken"))&id=al-\(albumId)&size=300"
      }
    }()

    coverCacheLock.lock()
    if coverURLCache.count > 2000 {
      coverURLCache.removeAll()
    }
    coverURLCache[cacheKey] = resolved
    coverCacheLock.unlock()
    return resolved
  }

  func getPlaylistCover(playlistId: String, playlistName: String? = nil) -> String {
    let cacheKey = "pl|\(playlistId)|\(playlistName ?? "")"
    coverCacheLock.lock()
    if let cached = coverURLCache[cacheKey] {
      coverCacheLock.unlock()
      return cached
    }
    coverCacheLock.unlock()

    let resolved: String = {
      // Downloaded playlists store their own cover next to their tracks:
      // Media/Various Artists/<playlist name>/cover.png
      if let playlistName, !playlistName.isEmpty {
        let nameTarget = "Media/Various Artists/\(playlistName)/cover.png"

        if LocalFileManager.shared.fileExists(fileName: nameTarget) {
          return LocalFileManager.shared.fileURL(for: nameTarget)?.path ?? ""
        }
      }

      let target = "Media/Various Artists/\(playlistId)/cover.png"

      if LocalFileManager.shared.fileExists(fileName: target) {
        return LocalFileManager.shared.fileURL(for: target)?.path ?? ""
      } else if let cached = CoverArtCacheManager.shared.cachedFilePath(albumId: playlistId) {
        return cached
      } else {
        let artId = playlistId.hasPrefix("pl-") ? playlistId : "pl-\(playlistId)"
        return
          "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.coverArt)\(AuthService.shared.getCreds(key: "subsonicToken"))&id=\(artId)&size=300"
      }
    }()

    coverCacheLock.lock()
    if coverURLCache.count > 2000 {
      coverURLCache.removeAll()
    }
    coverURLCache[cacheKey] = resolved
    coverCacheLock.unlock()
    return resolved
  }

  func getArtistCover(artistId: String, imageURL: String = "") -> String {
    if !imageURL.isEmpty {
      return imageURL
    }

    return
      "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.coverArt)\(AuthService.shared.getCreds(key: "subsonicToken"))&id=ar-\(artistId)&size=300"
  }

  func downloadAlbumCover(
    artistName: String, albumId: String, albumName: String,
    completion: @escaping (Result<URL?, Error>) -> Void
  ) {
    let params: [String: Any] = ["id": "al-\(albumId)", "size": 300]

    APIManager.shared.SubsonicEndpointDownload(
      endpoint: API.SubsonicEndpoint.coverArt, parameters: params
    ) { result in
      switch result {
      case .success(let tempFile):
        guard
          let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
            .appendingPathComponent(artistName).appendingPathComponent(albumName)
            .appendingPathComponent("cover.png")
        else {
          return
        }
        LocalFileManager.shared.moveFile(source: tempFile, target: target, completion: completion)
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func downloadAlbumCoverForPlaylist(
    albumId: String,
    playlistName: String,
    trackId: String,
    completion: @escaping (Result<URL?, Error>) -> Void
  ) {
    let params: [String: Any] = ["id": "al-\(albumId)", "size": 300]

    APIManager.shared.SubsonicEndpointDownload(
      endpoint: API.SubsonicEndpoint.coverArt, parameters: params
    ) { result in
      switch result {
      case .success(let tempFile):
        guard
          let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
            .appendingPathComponent("Various Artists").appendingPathComponent(playlistName)
            .appendingPathComponent("cover")
            .appendingPathComponent("\(trackId).png")
        else {
          return
        }

        LocalFileManager.shared.moveFile(
          source: tempFile, target: target, forceOverride: false, completion: completion)
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func downloadPlaylistCover(
    playlistId: String,
    playlistName: String,
    coverArtId: String?,
    completion: @escaping (Result<URL?, Error>) -> Void
  ) {
    let artId = coverArtId ?? (playlistId.hasPrefix("pl-") ? playlistId : "pl-\(playlistId)")
    let params: [String: Any] = ["id": artId, "size": 300]

    APIManager.shared.SubsonicEndpointDownload(
      endpoint: API.SubsonicEndpoint.coverArt, parameters: params
    ) { result in
      switch result {
      case .success(let tempFile):
        guard
          let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
            .appendingPathComponent("Various Artists").appendingPathComponent(playlistName)
            .appendingPathComponent("cover.png")
        else {
          return
        }

        LocalFileManager.shared.moveFile(source: tempFile, target: target, completion: completion)
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func saveDownload(
    albumId: String, albumName: String?, song: Song, status: String, isFromPlaylist: Bool = false,
    playlistIndex: Int = -1
  ) {
    let songId = isFromPlaylist ? "pl:\(albumId):\(song.mediaFileId)" : song.id
    let position = isFromPlaylist ? Int32(playlistIndex) : Int32(-1)

    let checkExistingSong = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.id, value: songId, limit: 1)

    let targetExt =
      UserDefaultsManager.maxBitRate != TranscodingSettings.sourceBitRate
      ? TranscodingSettings.targetFormat : song.suffix
    let safeArtist = (isFromPlaylist ? "Various Artists" : song.artist).replacingOccurrences(of: "/", with: "_")
    let safeAlbum = (albumName ?? "Unknown Albums").replacingOccurrences(of: "/", with: "_")
    let safeTitle = song.title.replacingOccurrences(of: "/", with: "_")
    let fileURL =
      "Media/\(safeArtist)/\(safeAlbum)/\(Int16(song.trackNumber)) \(safeTitle).\(targetExt)"

    let resolvedAlbumName = !song.albumName.isEmpty ? song.albumName : (albumName ?? "")

    if let existingSong = checkExistingSong.first {
      existingSong.fileURL = fileURL
      existingSong.albumName = resolvedAlbumName
      existingSong.status = status
      existingSong.position = position
      existingSong.explicitStatus = song.explicitStatus.rawValue
    } else {
      let downloadedSong = SongEntity(context: CoreDataManager.shared.viewContext)

      downloadedSong.albumId = albumId
      downloadedSong.albumName = resolvedAlbumName
      downloadedSong.id = songId
      downloadedSong.title = song.title
      downloadedSong.artistName = song.artist
      downloadedSong.bitRate = Int64(song.bitRate)
      downloadedSong.sampleRate = Int32(song.sampleRate)
      downloadedSong.discNumber = Int16(song.discNumber)
      downloadedSong.trackNumber = Int16(song.trackNumber)
      downloadedSong.suffix = song.suffix
      downloadedSong.duration = song.duration
      downloadedSong.fileURL = fileURL
      downloadedSong.status = status
      downloadedSong.mediaFileId = isFromPlaylist ? song.mediaFileId : song.id
      downloadedSong.position = position
      downloadedSong.explicitStatus = song.explicitStatus.rawValue
    }

    CoreDataManager.shared.saveRecord()
    invalidateDownloadedCache()
  }

  func saveAlbum(_ albumToDownload: Album) {
    let album = PlaylistEntity(context: CoreDataManager.shared.viewContext)

    album.id = albumToDownload.id
    album.name = albumToDownload.name
    album.genre = albumToDownload.genre
    album.minYear = Int64(albumToDownload.minYear)
    album.artistName = albumToDownload.artist
    album.albumArtist = albumToDownload.albumArtist
    album.explicitStatus = albumToDownload.explicitStatus.rawValue

    CoreDataManager.shared.saveRecord()
    invalidateDownloadedCache()
  }

  func savePlaylist(_ playlistToDownload: Playlist) {
    let playlist = PlaylistEntity(context: CoreDataManager.shared.viewContext)

    playlist.id = playlistToDownload.id
    playlist.name = playlistToDownload.name
    playlist.genre = "\(playlistToDownload.comment) by \(playlistToDownload.ownerName)"

    playlist.albumArtist = "Various Artists"
    playlist.artistName = "Various Artists"

    CoreDataManager.shared.saveRecord()
    invalidateDownloadedCache()
  }

  func checkIfAlbumDownloaded(albumID: String) -> Bool {
    let isPlaylistEntityExist = CoreDataManager.shared.getRecordByKey(
      entity: PlaylistEntity.self, key: \PlaylistEntity.id, value: albumID, limit: 1)

    if isPlaylistEntityExist.isEmpty {
      return false
    } else {
      return CoreDataManager.shared.getRecordByKey(
        entity: SongEntity.self, key: \SongEntity.albumId, value: albumID, limit: 1
      ).first != nil
    }
  }

  // FIXME: refactor later
  func downloadNew(
    artistName: String, albumName: String, id: String, bitrate: Int = 0, trackNumber: String,
    title: String, suffix: String, progressUpdate: ((Double) -> Void)?,
    completion: @escaping (Result<URL?, Error>) -> Void
  ) -> DownloadRequest {
    let selectedRate = UserDefaultsManager.maxBitRate
    let shouldTranscode = selectedRate != TranscodingSettings.sourceBitRate
    let endpoint = shouldTranscode ? API.SubsonicEndpoint.stream : API.SubsonicEndpoint.download
    let targetExt = shouldTranscode ? TranscodingSettings.targetFormat : suffix
    let params: [String: Any] = shouldTranscode
      ? ["id": id, "maxBitRate": selectedRate, "format": TranscodingSettings.targetFormat]
      : ["id": id, "format": "raw", "bitrate": bitrate]

    let safeArtist = artistName.replacingOccurrences(of: "/", with: "_")
    let safeAlbum = albumName.replacingOccurrences(of: "/", with: "_")
    let safeTitle = title.replacingOccurrences(of: "/", with: "_")

    return APIManager.shared.SubsonicEndpointDownloadNew(
      endpoint: endpoint, parameters: params, progressUpdate: progressUpdate
    ) { result in
      switch result {
      case .success(let tempFile):
        guard
          let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
            .appendingPathComponent(safeArtist).appendingPathComponent(safeAlbum)
            .appendingPathComponent("\(trackNumber) \(safeTitle).\(targetExt)")
        else {
          return
        }

        LocalFileManager.shared.moveFile(source: tempFile, target: target, completion: completion)
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  // FIXME: the parameters are so damn long
  func download(
    artistName: String, albumName: String, id: String, bitrate: Int = 0, trackNumber: String,
    title: String, suffix: String, completion: @escaping (Result<URL?, Error>) -> Void
  ) {
    let params: [String: Any] = ["id": id, "format": "raw", "bitrate": bitrate]

    APIManager.shared.SubsonicEndpointDownload(
      endpoint: API.SubsonicEndpoint.download, parameters: params
    ) { result in
      switch result {
      case .success(let tempFile):
        guard
          let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
            .appendingPathComponent(artistName).appendingPathComponent(albumName)
            .appendingPathComponent("\(trackNumber) \(title).\(suffix)")
        else {
          return
        }

        LocalFileManager.shared.moveFile(source: tempFile, target: target, completion: completion)
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func removeDownloadedAlbum(
    artistName: String, albumId: String, albumName: String,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    let checkExistingAlbum = CoreDataManager.shared.getRecordByKey(
      entity: PlaylistEntity.self, key: \PlaylistEntity.name, value: albumName, limit: 1)

    if checkExistingAlbum.first != nil {
      guard
        let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
          .appendingPathComponent(artistName).appendingPathComponent(albumName)
      else { return }

      LocalFileManager.shared.deleteDownloadedAlbum(target: target) { result in
        switch result {
        case .success(let success):
          if success {
            CoreDataManager.shared.deleteRecordByKey(
              entity: PlaylistEntity.self, key: \PlaylistEntity.name, value: albumName)

            CoreDataManager.shared.deleteRecordByKey(
              entity: SongEntity.self, key: \SongEntity.albumId, value: albumId)
            self.invalidateDownloadedCache()
          }

          completion(.success(true))
        case .failure(let error):
          completion(.failure(error))
        }
      }
    }
  }

  func removeDownloadedPlaylist(
    playlistId: String, playlistName: String,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    let checkExistingAlbum = CoreDataManager.shared.getRecordByKey(
      entity: PlaylistEntity.self, key: \PlaylistEntity.name, value: playlistName, limit: 1)

    if checkExistingAlbum.first != nil {
      guard
        let target = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
          .appendingPathComponent("Various Artists").appendingPathComponent(playlistName)
      else { return }

      LocalFileManager.shared.deleteDownloadedAlbum(target: target) { result in
        switch result {
        case .success(let success):
          if success {
            CoreDataManager.shared.deleteRecordByKey(
              entity: PlaylistEntity.self, key: \PlaylistEntity.name, value: playlistName)

            CoreDataManager.shared.deleteRecordByKey(
              entity: SongEntity.self, key: \SongEntity.albumId, value: playlistId)
            self.invalidateDownloadedCache()
          }

          completion(.success(true))
        case .failure(let error):
          completion(.failure(error))
        }
      }
    }
  }

  // MARK: - Recently Played / Added (Subsonic getAlbumList2)

  func getRecentlyPlayedAlbums(limit: Int = 16, completion: @escaping (Result<[Album], Error>) -> Void) {
    let params: [String: Any] = ["type": "recent", "size": limit]
    APIManager.shared.SubsonicEndpointRequest(endpoint: API.SubsonicEndpoint.getAlbumList2, parameters: params) {
      (response: DataResponse<AlbumList2Response, AFError>) in
      switch response.result {
      case .success(let body):
        completion(.success(body.albums))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getRecentlyAddedAlbums(limit: Int = 16, completion: @escaping (Result<[Album], Error>) -> Void) {
    let params: [String: Any] = ["type": "newest", "size": limit]
    APIManager.shared.SubsonicEndpointRequest(endpoint: API.SubsonicEndpoint.getAlbumList2, parameters: params) {
      (response: DataResponse<AlbumList2Response, AFError>) in
      switch response.result {
      case .success(let body):
        completion(.success(body.albums))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func getGenres(completion: @escaping (Result<[Genre], Error>) -> Void) {
    let params: [String: Any] = ["_start": 0, "_end": 0, "_order": "ASC", "_sort": "name"]
    APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getGenre, parameters: params) {
      (response: DataResponse<[Genre], AFError>) in
      switch response.result {
      case .success(let genres): completion(.success(genres))
      case .failure(let error): completion(.failure(error))
      }
    }
  }

  func getAlbumsByGenre(genre: String, limit: Int = 16, completion: @escaping (Result<[Album], Error>) -> Void) {
    let params: [String: Any] = ["type": "byGenre", "genre": genre, "size": limit]
    APIManager.shared.SubsonicEndpointRequest(endpoint: API.SubsonicEndpoint.getAlbumList2, parameters: params) {
      (response: DataResponse<AlbumList2Response, AFError>) in
      switch response.result {
      case .success(let body): completion(.success(body.albums))
      case .failure(let error):
        let fallback: [String: Any] = ["_start": 0, "_end": limit, "_order": "ASC", "_sort": "name", "genre": genre]
        APIManager.shared.NDEndpointRequest(endpoint: API.NDEndpoint.getAlbum, parameters: fallback) {
          (fallbackResponse: DataResponse<[Album], AFError>) in
          switch fallbackResponse.result {
          case .success(let albums): completion(.success(albums))
          case .failure: completion(.failure(error))
          }
        }
      }
    }
  }

  func removeDownloadedSong(
    albumId: String, songId: String, completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    let checkExistingSong = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.id, value: songId, limit: 1)

    if let existingSong = checkExistingSong.first {
      let localFileExist = LocalFileManager.shared.fileExists(fileName: existingSong.fileURL ?? "")

      if localFileExist {
        LocalFileManager.shared.deleteFile(fileName: existingSong.fileURL ?? "") { result in
          switch result {
          case .success(let success):
            if success {
              CoreDataManager.shared.deleteRecordByKey(
                entity: SongEntity.self, key: \SongEntity.id, value: songId)
              self.invalidateDownloadedCache()
            }

            completion(.success(true))
          case .failure(let error):
            completion(.failure(error))
          }
        }
      }
    }
  }
}

// MARK: - Subsonic AlbumList2

struct SubsonicAlbumID3: Codable {
  let id: String
  let name: String?
  let title: String?
  let artist: String?
  let albumArtist: String?
  let coverArt: String?
  let year: Int?
  let genre: String?
  let playCount: Int?
  let starred: String?

  enum CodingKeys: String, CodingKey {
    case id, name, title, artist, coverArt, year, genre, playCount, starred
    case albumArtist
  }

  func toAlbum() -> Album {
    let resolvedName = name ?? title ?? "Unknown Album"
    let resolvedArtist = artist ?? albumArtist ?? "Unknown Artist"
    let resolvedAlbumArtist = albumArtist ?? artist ?? resolvedArtist
    return Album(
      id: id,
      name: resolvedName,
      albumArtist: resolvedAlbumArtist,
      artist: resolvedArtist,
      songs: [],
      genre: genre ?? "", 
      minYear: year ?? 0
    )
  }
}

struct AlbumList2Data: Codable {
  let album: [SubsonicAlbumID3]?
}

struct AlbumList2Response: Codable {
  let subsonicResponse: SubsonicResponse<AlbumList2Data>

  enum CodingKeys: String, CodingKey {
    case subsonicResponse = "subsonic-response"
  }

  var albums: [Album] {
    return subsonicResponse.data?.album?.map { $0.toAlbum() } ?? []
  }
}

extension AlbumList2Data: SubsonicResponseData {
  static var key: String { "albumList2" }
}

//
//  Genre.swift
//  flo
//

import Foundation

struct Genre: Codable, Identifiable, Hashable {
  let id: String
  let name: String
  let songCount: Int?
  let albumCount: Int?

  enum CodingKeys: String, CodingKey {
    case id, name, songCount, albumCount
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    // Navidrome may return id as string or not; handle both
    if let idStr = try? c.decode(String.self, forKey: .id) {
      id = idStr
    } else if let idInt = try? c.decode(Int.self, forKey: .id) {
      id = String(idInt)
    } else {
      id = UUID().uuidString
    }
    name = (try? c.decode(String.self, forKey: .name)) ?? "Unknown"
    songCount = try? c.decode(Int.self, forKey: .songCount)
    albumCount = try? c.decode(Int.self, forKey: .albumCount)
  }

  init(id: String = UUID().uuidString, name: String, songCount: Int? = nil, albumCount: Int? = nil) {
    self.id = id
    self.name = name
    self.songCount = songCount
    self.albumCount = albumCount
  }
}



extension AlbumService {
  func getSimilarSongs(
    songId: String,
    count: Int = 25,
    completion: @escaping (Result<[Song], Error>) -> Void
  ) {
    let params: [String: Any] = ["id": songId, "count": count]
    APIManager.shared.SubsonicEndpointRequest(
      endpoint: API.SubsonicEndpoint.similarSongs,
      parameters: params
    ) { (response: DataResponse<SimilarSongs2Response, AFError>) in
      switch response.result {
      case .success(let res):
        completion(.success(res.songs))
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  func createPlaylist(
    name: String,
    songIds: [String],
    completion: @escaping (Bool) -> Void
  ) {
    let authSession = AuthService.shared.sessionSnapshot()
    var components = URLComponents(
      string: "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.createPlaylist)\(authSession.subsonicCredentials)"
    )
    var items = components?.queryItems ?? []
    items.append(URLQueryItem(name: "name", value: name))
    for sid in songIds {
      items.append(URLQueryItem(name: "songId", value: sid))
    }
    components?.queryItems = items

    guard let url = components?.url?.absoluteString else {
      completion(false)
      return
    }

    APIManager.shared.session.request(url)
      .validate(statusCode: 200..<300)
      .response { response in
        APIManager.notifySessionExpiredIfNeeded(
          response: response.response, error: response.error, authSession: authSession)
        completion(response.error == nil)
      }
  }

  func addSongToPlaylist(
    playlistId: String,
    songId: String,
    completion: @escaping (Bool) -> Void
  ) {
    let authSession = AuthService.shared.sessionSnapshot()
    var components = URLComponents(
      string: "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.updatePlaylist)\(authSession.subsonicCredentials)"
    )
    var items = components?.queryItems ?? []
    items.append(URLQueryItem(name: "playlistId", value: playlistId))
    items.append(URLQueryItem(name: "songIdToAdd", value: songId))
    components?.queryItems = items

    guard let url = components?.url?.absoluteString else {
      completion(false)
      return
    }

    APIManager.shared.session.request(url)
      .validate(statusCode: 200..<300)
      .response { response in
        APIManager.notifySessionExpiredIfNeeded(
          response: response.response, error: response.error, authSession: authSession)
        completion(response.error == nil)
      }
  }

  func deleteSongFromServer(songId: String, completion: @escaping (Bool) -> Void) {
    guard var components = URLComponents(string: UserDefaultsManager.serverBaseURL) else {
      completion(false)
      return
    }
    let currentScheme = (components.scheme ?? "https").lowercased()
    components.scheme = (currentScheme == "https") ? "https" : "http"
    components.port = 4550
    components.path = "/api/delete"
    components.query = nil

    guard let url = components.url?.absoluteString else {
      completion(false)
      return
    }

    let body: [String: Any] = ["id": songId, "confirm": true]
    let ndToken = AuthService.shared.getCreds(key: "NDToken")
    let headers: HTTPHeaders = ndToken.isEmpty ? [] : [API.NDAuthHeader: "Bearer \(ndToken)"]
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: body,
      encoding: JSONEncoding.default,
      headers: headers
    )
    .validate(statusCode: 200..<300)
    .response { response in
      let ok = response.error == nil
      if ok {
        let scanUrl = "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.startScan)\(AuthService.shared.getCreds(key: "subsonicToken"))"
        APIManager.shared.session.request(scanUrl).response { _ in }
      }
      completion(ok)
    }
  }

  /// Helper to build Tailscale-HTTPS-safe URL for odiseo-music (:4550).
  func odiseoMusicURL(path: String) -> String? {
    guard var components = URLComponents(string: UserDefaultsManager.serverBaseURL) else {
      return nil
    }
    let currentScheme = (components.scheme ?? "https").lowercased()
    components.scheme = (currentScheme == "https") ? "https" : "http"
    components.port = 4550
    components.path = path
    components.query = nil
    return components.url?.absoluteString
  }

  /// Requests Odiseo (`odiseo-music` :4550) to download a new FLAC song/URL into Navidrome.
  func requestServerDownload(query: String, completion: @escaping (Bool, String) -> Void) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let url = odiseoMusicURL(path: "/api/download") else {
      completion(false, "Consulta inválida")
      return
    }
    let body: [String: Any] = ["query": trimmed]
    let ndToken = AuthService.shared.getCreds(key: "NDToken")
    let headers: HTTPHeaders = ndToken.isEmpty ? [] : [API.NDAuthHeader: "Bearer \(ndToken)"]
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: body,
      encoding: JSONEncoding.default,
      headers: headers
    )
    .validate(statusCode: 200..<300)
    .responseData { response in
      switch response.result {
      case .success(let data):
        let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["mensaje"] as? String
          ?? "Descarga FLAC iniciada en Odiseo"
        completion(true, msg)
      case .failure:
        completion(false, "No se pudo iniciar la descarga en Odiseo")
      }
    }
  }

  /// Requests Odiseo (`odiseo-music` :4550) to safely back up & replace a song with a new FLAC query/URL.
  func requestServerReplace(
    songId: String, query: String, completion: @escaping (Bool, String) -> Void
  ) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !songId.isEmpty, !trimmed.isEmpty, let url = odiseoMusicURL(path: "/api/replace") else {
      completion(false, "Datos inválidos para reemplazar")
      return
    }
    let body: [String: Any] = ["id": songId, "query": trimmed]
    let ndToken = AuthService.shared.getCreds(key: "NDToken")
    let headers: HTTPHeaders = ndToken.isEmpty ? [] : [API.NDAuthHeader: "Bearer \(ndToken)"]
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: body,
      encoding: JSONEncoding.default,
      headers: headers
    )
    .validate(statusCode: 200..<300)
    .responseData { response in
      switch response.result {
      case .success(let data):
        let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["mensaje"] as? String
          ?? "Reemplazo iniciado en Odiseo"
        let scanUrl = "\(UserDefaultsManager.serverBaseURL)\(API.SubsonicEndpoint.startScan)\(AuthService.shared.getCreds(key: "subsonicToken"))"
        APIManager.shared.session.request(scanUrl).response { _ in }
        completion(true, msg)
      case .failure:
        completion(false, "No se pudo reemplazar en Odiseo")
      }
    }
  }

  /// Removes only the local downloaded copy on the iPhone without touching Odiseo.
  func deleteLocalDownloadedSong(mediaFileId: String) -> Bool {
    guard !mediaFileId.isEmpty else { return false }
    let records = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.mediaFileId, value: mediaFileId
    )
    var removedAny = false
    for entity in records {
      if let path = entity.fileURL, let localUrl = resolveLocalDownloadedFileURL(storedPath: path) {
        try? FileManager.default.removeItem(at: localUrl)
        removedAny = true
      }
    }
    CoreDataManager.shared.deleteRecordByKey(
      entity: SongEntity.self, key: \SongEntity.mediaFileId, value: mediaFileId
    )
    invalidateDownloadedCache()
    return removedAny
  }

  /// Computes local iPhone storage used by offline downloads and stream cache.
  func computeLocalStorageBytes() -> (downloads: Int64, cache: Int64) {
    func dirSize(_ url: URL?) -> Int64 {
      guard let url, FileManager.default.fileExists(atPath: url.path) else { return 0 }
      var total: Int64 = 0
      let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
      if let enumerator = FileManager.default.enumerator(
        at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
      ) {
        for case let fileURL as URL in enumerator {
          if let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
            vals.isRegularFile == true,
            let sz = vals.fileSize
          {
            total += Int64(sz)
          }
        }
      }
      return total
    }
    let mediaDir = LocalFileManager.shared.documentsDirectory?.appendingPathComponent("Media")
    let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
      .appendingPathComponent("StreamCache")
    return (dirSize(mediaDir), dirSize(cacheDir))
  }
}


extension AlbumService {
  func getDownloadedMediaIdSet() -> Set<String> {
    coverCacheLock.lock()
    if let cached = downloadedMediaIdsCache {
      coverCacheLock.unlock()
      return cached
    }
    coverCacheLock.unlock()

    let records = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.status, value: "Downloaded"
    )
    var result = Set<String>()
    for entity in records {
      let mediaId = entity.mediaFileId ?? entity.id ?? ""
      guard !mediaId.isEmpty, let path = entity.fileURL else { continue }
      if resolveLocalDownloadedFileURL(storedPath: path) != nil {
        result.insert(mediaId)
      }
    }
    coverCacheLock.lock()
    downloadedMediaIdsCache = result
    coverCacheLock.unlock()
    return result
  }

  func getDownloadedAlbumIdSet() -> Set<String> {
    let records = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.status, value: "Downloaded"
    )
    var result = Set<String>()
    for entity in records {
      if let albumId = entity.albumId, !albumId.isEmpty {
        result.insert(albumId)
      }
    }
    return result
  }

  func isSongDownloaded(mediaFileId: String) -> Bool {
    guard !mediaFileId.isEmpty else { return false }
    let records = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.mediaFileId, value: mediaFileId
    )
    for entity in records where entity.status == "Downloaded" {
      if let path = entity.fileURL, resolveLocalDownloadedFileURL(storedPath: path) != nil {
        return true
      }
    }
    return false
  }

  func getAllDownloadedSongs() -> [Song] {
    let records = CoreDataManager.shared.getRecordByKey(
      entity: SongEntity.self, key: \SongEntity.status, value: "Downloaded"
    )
    var seenMediaIds = Set<String>()
    var result: [Song] = []
    for entity in records {
      let mediaId = entity.mediaFileId ?? entity.id ?? ""
      guard !mediaId.isEmpty, !seenMediaIds.contains(mediaId) else { continue }
      let storedPath = entity.fileURL ?? ""
      guard let localUrl = resolveLocalDownloadedFileURL(storedPath: storedPath) else { continue }
      seenMediaIds.insert(mediaId)
      let ext = localUrl.pathExtension
      let resolvedSuffix = ext.isEmpty ? (entity.suffix ?? "mp3") : ext
      var songItem = Song(
        id: entity.id ?? mediaId,
        title: entity.title ?? "Sin título",
        albumId: entity.albumId ?? "",
        albumName: entity.albumName ?? "",
        artist: entity.artistName ?? "Artista desconocido",
        trackNumber: Int(entity.trackNumber),
        discNumber: Int(entity.discNumber),
        bitRate: Int(entity.bitRate),
        sampleRate: Int(entity.sampleRate),
        suffix: resolvedSuffix,
        duration: entity.duration,
        mediaFileId: mediaId,
        explicitStatus: ExplicitStatus(from: entity.explicitStatus)
      )
      songItem.fileUrl = localUrl.path
      result.append(songItem)
    }
    return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
  }

  // MARK: - Ecosystem APIs (Cover/Tag Editor, Groq AI Mix, Orfeo Connect)

  struct OrfeoCoverOption: Identifiable {
    let id = UUID()
    let source: String
    let artist: String
    let title: String
    let album: String
    let coverURL: String
  }

  struct OrfeoConnectDevice: Identifiable {
    var id: String { device }
    let device: String
    let name: String
    let songId: String
    let title: String
    let artist: String
    let position: Double
    let duration: Double
    let isPlaying: Bool
    let volume: Double
  }

  struct OrfeoConnectCommand {
    let action: String
    let songId: String?
    let position: Double?
    let volume: Double?
  }

  func searchOfficialCovers(
    artist: String,
    title: String,
    album: String = "",
    completion: @escaping ([OrfeoCoverOption]) -> Void
  ) {
    guard let url = odiseoMusicURL(path: "/api/cover-search") else {
      completion([])
      return
    }
    let params: [String: String] = ["artist": artist, "title": title, "album": album]
    APIManager.shared.session.request(url, method: .get, parameters: params)
      .validate(statusCode: 200..<300)
      .responseData { resp in
        guard case .success(let data) = resp.result,
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let arr = json["results"] as? [[String: Any]]
        else {
          completion([])
          return
        }
        let items = arr.compactMap { d -> OrfeoCoverOption? in
          guard let cov = d["cover_url"] as? String, !cov.isEmpty else { return nil }
          return OrfeoCoverOption(
            source: (d["source"] as? String) ?? "Oficial",
            artist: (d["artist"] as? String) ?? "",
            title: (d["title"] as? String) ?? "",
            album: (d["album"] as? String) ?? "",
            coverURL: cov
          )
        }
        completion(items)
      }
  }

  func applyOfficialCoverOrTags(
    songId: String,
    coverURL: String,
    title: String,
    artist: String,
    album: String,
    completion: @escaping (Bool, String) -> Void
  ) {
    guard !songId.isEmpty, let url = odiseoMusicURL(path: "/api/cover-apply") else {
      completion(false, "URL o ID inválido")
      return
    }
    let body: [String: Any] = [
      "id": songId,
      "cover_url": coverURL,
      "title": title,
      "artist": artist,
      "album": album,
    ]
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: body,
      encoding: JSONEncoding.default
    )
    .validate(statusCode: 200..<300)
    .responseData { resp in
      switch resp.result {
      case .success(let data):
        let ok = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["ok"] as? Bool) ?? true
        completion(ok, ok ? "Actualizado en Odiseo y re-escaneado" : "Error al aplicar cambios")
      case .failure:
        completion(false, "No se pudo conectar con Odiseo")
      }
    }
  }

  func fetchAIMix(
    mood: String,
    completion: @escaping (Result<(title: String, subtitle: String, songs: [Song]), Error>) -> Void
  ) {
    guard let url = odiseoMusicURL(path: "/api/ai-mix") else {
      completion(.failure(NSError(domain: "Orfeo", code: -1, userInfo: [NSLocalizedDescriptionKey: "Servidor no configurado"])))
      return
    }
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: ["mood": mood],
      encoding: JSONEncoding.default
    )
    .validate(statusCode: 200..<300)
    .responseData { resp in
      switch resp.result {
      case .success(let data):
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          (json["ok"] as? Bool) == true,
          let arr = json["songs"] as? [[String: Any]]
        else {
          completion(.failure(NSError(domain: "Orfeo", code: -2, userInfo: [NSLocalizedDescriptionKey: "No se pudo armar el mix"])))
          return
        }
        let mixTitle = (json["title"] as? String) ?? "Mix IA"
        let mixSub = (json["subtitle"] as? String) ?? ""
        let songs: [Song] = arr.compactMap { d in
          guard let id = d["id"] as? String, !id.isEmpty else { return nil }
          return Song(
            id: id,
            title: (d["title"] as? String) ?? "Sin título",
            albumId: "",
            albumName: (d["album"] as? String) ?? "",
            artist: (d["artist"] as? String) ?? "Artista desconocido",
            trackNumber: 0,
            discNumber: 0,
            bitRate: (d["bitRate"] as? Int) ?? 0,
            sampleRate: 0,
            suffix: (d["suffix"] as? String) ?? "flac",
            duration: (d["duration"] as? Double) ?? 0,
            mediaFileId: id
          )
        }
        completion(.success((title: mixTitle, subtitle: mixSub, songs: songs)))
      case .failure(let err):
        completion(.failure(err))
      }
    }
  }

  func sendConnectHeartbeat(
    songId: String,
    title: String,
    artist: String,
    position: Double,
    duration: Double,
    isPlaying: Bool,
    volume: Double,
    completion: @escaping ([OrfeoConnectCommand]) -> Void
  ) {
    guard NetworkMonitor.shared.isServerReachable,
      let url = odiseoMusicURL(path: "/api/connect/heartbeat")
    else {
      completion([])
      return
    }
    let body: [String: Any] = [
      "device": "iphone",
      "name": "iPhone de Abraham",
      "song_id": songId,
      "title": title,
      "artist": artist,
      "position": position.isFinite ? position : 0,
      "duration": duration.isFinite ? duration : 0,
      "is_playing": isPlaying,
      "volume": volume.isFinite ? volume : 1.0,
    ]
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: body,
      encoding: JSONEncoding.default
    )
    .responseData { resp in
      guard case .success(let data) = resp.result,
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let cmds = json["commands"] as? [[String: Any]]
      else {
        completion([])
        return
      }
      let parsed = cmds.compactMap { c -> OrfeoConnectCommand? in
        guard let action = c["action"] as? String else { return nil }
        return OrfeoConnectCommand(
          action: action,
          songId: c["song_id"] as? String,
          position: c["position"] as? Double,
          volume: c["volume"] as? Double
        )
      }
      completion(parsed)
    }
  }

  func fetchConnectDevices(completion: @escaping ([OrfeoConnectDevice]) -> Void) {
    guard let url = odiseoMusicURL(path: "/api/connect/state") else {
      completion([])
      return
    }
    APIManager.shared.session.request(url, method: .get)
      .validate(statusCode: 200..<300)
      .responseData { resp in
        guard case .success(let data) = resp.result,
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let arr = json["devices"] as? [[String: Any]]
        else {
          completion([])
          return
        }
        let devs = arr.compactMap { d -> OrfeoConnectDevice? in
          guard let dev = d["device"] as? String else { return nil }
          return OrfeoConnectDevice(
            device: dev,
            name: (d["name"] as? String) ?? dev,
            songId: (d["song_id"] as? String) ?? "",
            title: (d["title"] as? String) ?? "",
            artist: (d["artist"] as? String) ?? "",
            position: (d["position"] as? Double) ?? 0,
            duration: (d["duration"] as? Double) ?? 0,
            isPlaying: (d["is_playing"] as? Bool) ?? false,
            volume: (d["volume"] as? Double) ?? 1.0
          )
        }
        completion(devs)
      }
  }

  func sendConnectCommand(
    target: String,
    action: String,
    songId: String? = nil,
    position: Double? = nil,
    volume: Double? = nil,
    completion: ((Bool) -> Void)? = nil
  ) {
    guard let url = odiseoMusicURL(path: "/api/connect/command") else {
      completion?(false)
      return
    }
    var body: [String: Any] = ["target": target, "action": action]
    if let songId = songId { body["song_id"] = songId }
    if let position = position { body["position"] = position }
    if let volume = volume { body["volume"] = volume }
    APIManager.shared.session.request(
      url,
      method: .post,
      parameters: body,
      encoding: JSONEncoding.default
    )
    .responseData { resp in
      if case .success = resp.result {
        completion?(true)
      } else {
        completion?(false)
      }
    }
  }
}
