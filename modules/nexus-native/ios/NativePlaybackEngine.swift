import Foundation
import AVFoundation
import AudioToolbox
import MediaPlayer
import ImageIO
#if os(iOS)
import UIKit
#else
import AppKit
#endif

final class NativePlaybackEngine {
  private enum FadeMode {
    case none
    case playIn
    case pauseOut
    case stopOut
  }
  private let player = AVPlayer()
  private let emit: (String, [String: Any]) -> Void
  private var generation = 0, entryID = ""
  private lazy var sleepTimer = PlaybackSleepTimer(changed: { [weak self] body in self?.emit("sleep", body) }, expired: { [weak self] in self?.remotePause(immediate: false) })
  private var wantsPlay = false
  private var playbackRate: Float = 1
  private var targetVolume: Float = 1
  private var fadeEnabled = false
  private var fadeDurationMs = 500
  private var fadeTimer: DispatchSourceTimer?
  private var fadeMode: FadeMode = .none
  private var fadeStartUptime: Double?
  private var fadeDurationSec: Double = 0
  private var fadeFromVolume: Float = 0
  private var fadeToVolume: Float = 1
  private var fadeCompletion: (() -> Void)?
  private var fadeGeneration = 0
  private var isFadingOutStop: Bool { fadeMode == .stopOut }
  #if os(iOS)
  private var remoteBackgroundTask: UIBackgroundTaskIdentifier = .invalid
  private var remoteTaskTimer: DispatchWorkItem?
  #endif
  private var activeItem: AVPlayerItem?
  private var spectrumEnabled = true
  private var backgroundProgressEnabled = false
  private var appForeground = true
  private var progressIntervalSec = 0.0
  private var fadingOutLoader: AudioResourceLoader?
  private var fadingOutAlias: URL?
  private var fadingOutLocalURL: URL?
  private var fadingOutCacheKey: String?
  private var fadingOutDSP: NexusAudioDSP?
  private var systemLyricLine: String?
  private var systemLyricPosition = "artist"
  private var loading: Task<Void, Never>?
  private var retainedLocalURL: URL?
  private var offlinePlaybackAlias: URL?
  private var loader: AudioResourceLoader?
  private var cacheKey: String?
  private var cachedPlayback = false
  private var originalPayload: [String: Any]?
  private var dsp: NexusAudioDSP?
  private var preampDB = 0.0
  private var eqEnabled = false, gains = [Double](repeating: 0, count: 10)
  private var observation: NSKeyValueObservation?
  private var durationObservation: NSKeyValueObservation?
  private var playerObservation: NSKeyValueObservation?
  private var endObserver: NSObjectProtocol?, interruption: NSObjectProtocol?, routeObserver: NSObjectProtocol?
  private var lifecycleObservers: [NSObjectProtocol] = []
  private var progress: Any?, spectrumTimer: Timer?
  private var listeningTimer:Timer?
  private var remoteTargets: [(MPRemoteCommand, Any)] = []
  private var systemItemID = ""
  private var systemFavorite = false
  private var systemArtwork: MPMediaItemArtwork?
  private var artworkRevision = 0
  private static let artworkQueue = DispatchQueue(label: "nexus.system-artwork", qos: .utility)
  private var metadata: [String: Any] = [:]
  private var knownDuration = 0.0
  private var initialPosition: Double = 0
  private var initialSeekPending = false
  private var listeningSession = UUID().uuidString
  private var listenedSeconds = 0.0, listeningClock = ProcessInfo.processInfo.systemUptime
  private var wasActuallyPlaying = false
  init(muted: Bool = false, emit: @escaping (String, [String: Any]) -> Void) {
    self.emit = emit
    player.isMuted = muted
    #if os(iOS)
    appForeground = UIApplication.shared.applicationState != .background
    #endif
    playerObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async {
        guard let self else { return }
        if self.fadeMode == .playIn && self.fadeStartUptime == nil && self.player.timeControlStatus == .playing {
          self.fadeStartUptime = ProcessInfo.processInfo.systemUptime
          self.tickFade(token: self.fadeGeneration)
        }
        self.syncTimers()
        self.report("status")
      }
    }
    #if os(iOS)
    interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
      guard let self, (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue else { return }
      self.remotePause(immediate: true)
    }
    routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
      guard let self, (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
      self.remotePause(immediate: true)
    }
    lifecycleObservers.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
      self?.setAppForeground(false)
    })
    lifecycleObservers.append(NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
      self?.setAppForeground(true)
    })
    lifecycleObservers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
      self?.setAppForeground(true)
    })
    #endif
    let commands = MPRemoteCommandCenter.shared()
    for (command, action) in [(commands.playCommand, "play"), (commands.pauseCommand, "pause"), (commands.togglePlayPauseCommand, "toggle"), (commands.nextTrackCommand, "next"), (commands.previousTrackCommand, "previous")] {
      let target = command.addTarget { [weak self] _ in self?.handleSystemCommand(action) ?? .commandFailed }
      remoteTargets.append((command, target))
    }
    let target = commands.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      return self?.handleSystemCommand("seek", seconds: event.positionTime) ?? .commandFailed
    }
    remoteTargets.append((commands.changePlaybackPositionCommand, target))
    commands.likeCommand.localizedTitle = "音枢收藏"
    commands.likeCommand.localizedShortTitle = "收藏"
    let favoriteTarget = commands.likeCommand.addTarget { [weak self] event in
      guard let event = event as? MPFeedbackCommandEvent else { return .commandFailed }
      return self?.handleSystemCommand("favorite", favorite: !event.isNegative) ?? .commandFailed
    }
    remoteTargets.append((commands.likeCommand, favoriteTarget))
    updateSystemCommands()
  }
  // All system callbacks enter the same main-thread authority as load/pause/stop.
  func handleSystemCommand(_ action: String, seconds: Double? = nil, favorite: Bool? = nil) -> MPRemoteCommandHandlerStatus {
    if !Thread.isMainThread { return DispatchQueue.main.sync { self.handleSystemCommand(action, seconds: seconds, favorite: favorite) } }
    guard !entryID.isEmpty, !systemItemID.isEmpty else { return .noSuchContent }
    if action == "pause" || (action == "toggle" && wantsPlay) {
      beginRemoteBackgroundTask()
      remotePause(immediate: false)
      return .success
    }
    // Resume and seek must affect the loaded AVPlayer before the system command
    // returns. The tagged JS event below still reconciles the authoritative
    // queue/controller state, but a suspended bridge must not leave a system
    // command acknowledged with no media change.
    if action == "play" || action == "toggle" {
      beginRemoteBackgroundTask()
      play(entryID, generation)
    }
    if action == "next" || action == "previous" {
      beginRemoteBackgroundTask()
    }
    if action == "seek" {
      guard let seconds, seconds.isFinite, seconds >= 0 else { return .commandFailed }
      seek(seconds, entryID, generation)
    }
    var body: [String: Any] = ["action": action == "toggle" ? "play" : action, "entryId": entryID, "itemID": systemItemID, "generation": generation]
    if action == "seek", let seconds { body["seconds"] = seconds }
    if action == "favorite" { guard let favorite else { return .commandFailed }; body["favorite"] = favorite }
    emit("remote", body); return .success
  }
  private func updateSystemCommands() {
    let available = !entryID.isEmpty && !systemItemID.isEmpty
    let commands = MPRemoteCommandCenter.shared()
    for (command, _) in remoteTargets { command.isEnabled = available }
    commands.likeCommand.isActive = available && systemFavorite
  }
  func setSystemFavorite(_ favorite: Bool, _ itemID: String) {
    guard !itemID.isEmpty, itemID == systemItemID else { return }
    systemFavorite = favorite; updateSystemCommands()
  }
  func setSystemArtwork(_ raw: String, _ itemID: String) {
    guard !itemID.isEmpty, itemID == systemItemID else { return }
    artworkRevision += 1
    let revision = artworkRevision
    systemArtwork = nil; updateNowPlaying()
    guard let file = URL(string: raw), file.isFileURL, file.host == nil || file.host == "" || file.host == "localhost" else { return }
    let resolved = file.resolvingSymlinksInPath().standardizedFileURL
    let roots = [FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first, FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first].compactMap { $0?.resolvingSymlinksInPath().standardizedFileURL.path }
    guard roots.contains(where: { resolved.path.hasPrefix($0 + "/") }) else { return }
    Self.artworkQueue.async { [weak self] in
      guard let values = try? resolved.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true,
        let size = values.fileSize, size > 0, size <= 8 * 1024 * 1024,
        let data = try? Data(contentsOf: resolved), data.count <= 8 * 1024 * 1024,
        let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary) else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.systemItemID == itemID, self.artworkRevision == revision else { return }
        #if os(iOS)
        let picture = UIImage(cgImage: image)
        #else
        let picture = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        #endif
        self.systemArtwork = MPMediaItemArtwork(boundsSize: picture.size) { _ in picture }
        self.updateNowPlaying()
      }
    }
  }

  func load(_ json: String, _ id: String, _ newGeneration: Int) {
    guard newGeneration >= generation else { return }
    sleepTimer.trackChanged(to: id)
    stop(newGeneration, preservingSleep: true); entryID = id
    listeningSession = UUID().uuidString; listenedSeconds = 0
    listeningClock = ProcessInfo.processInfo.systemUptime; wasActuallyPlaying = false
    guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
          let rawURL = object["url"] as? String, let url = URL(string: rawURL), ["http", "https", "file", "ipod-library"].contains(url.scheme ?? ""), url.scheme != "ipod-library" || object["deviceMedia"] as? Bool == true else { report("error"); return }
    if LocalAudioFiles.shared.retain(url) { retainedLocalURL = url }
    originalPayload = object
    let redirectRoot = object["redirectRoot"] as? String
    if let redirectRoot { guard let scope = try? DAVScope(redirectRoot), scope.contains(url) else { report("error"); return } }
    systemItemID = object["systemItemID"] as? String ?? "\(newGeneration):\(id)"
    systemFavorite = object["systemFavorite"] as? Bool ?? false
    updateSystemCommands()
    metadata = object["metadata"] as? [String: Any] ?? [:]
    initialPosition = object["startPosition"] as? Double ?? 0
    if !initialPosition.isFinite || initialPosition < 0 { initialPosition = 0 }
    initialSeekPending = true
    updateNowPlaying()
    cacheKey = object["cacheKey"] as? String
    if let cacheKey { AudioCache.shared.retain(cacheKey) }
    let cached = object["skipCache"] as? Bool == true ? nil : cacheKey.flatMap { AudioCache.shared.hit($0) }
    if object["cacheOnly"] as? Bool == true && cached == nil { report("error"); return }
    cachedPlayback = cached != nil
    let asset: AVURLAsset
    if let cached { asset = AVURLAsset(url: cached) }
    else if url.isFileURL && url.pathExtension.lowercased() == "audio" {
      do {
        let alias = try OfflinePlaybackFile.makeAlias(for: url)
        offlinePlaybackAlias = alias; asset = AVURLAsset(url: alias)
      } catch { report("error"); return }
    }
    else if url.isFileURL || url.scheme == "ipod-library" || (redirectRoot == nil && url.pathExtension.lowercased() == "m3u8") { asset = AVURLAsset(url: url) }
    else {
      loader = AudioResourceLoader(url: url, headers: object["headers"] as? [String: String] ?? [:], cacheKey: cacheKey, redirectRoot: redirectRoot)
      asset = loader!.asset
    }
    loading = Task { [weak self] in
      do {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let loadedDuration = (try? await asset.load(.duration).seconds) ?? 0
        guard let self, !Task.isCancelled else { return }
        await MainActor.run {
          guard self.generation == newGeneration, self.entryID == id else { return }
          self.knownDuration = loadedDuration.isFinite && loadedDuration > 0 ? loadedDuration : 0
          let item = AVPlayerItem(asset: asset), dsp = NexusAudioDSP()
          dsp.configure(enabled: self.eqEnabled, gains: self.gains.map(NSNumber.init(value:)), preampDB: self.preampDB)
          let wantSpectrum = self.spectrumEnabled && self.appForeground
          dsp.setSpectrumActive(wantSpectrum)
          // Attach MTAudioProcessingTap once before installing the item so we never
          // mutate `item.audioMix` mid-playback (which causes audible audio pauses).
          if let track = tracks.first { item.audioMix = dsp.audioMix(for: track) }
          self.dsp = dsp
          self.durationObservation = item.observe(\.duration, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
              guard let self, self.player.currentItem === item, self.entryID == id else { return }
              let duration = item.duration.seconds
              guard duration.isFinite, duration > 0 else { return }
              self.report("duration")
            }
          }
          self.observation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
              guard let self, self.player.currentItem === item, self.entryID == id else { return }
              if item.status == .failed { if self.retryCorruptCache() { return }; self.wantsPlay = false; self.cancelFade(restoreVolume: true); self.player.pause(); self.endRemoteBackgroundTask(); self.invalidateCachedPlayback(); self.report("error") }
              else if item.status == .readyToPlay {
                self.report("ready", ["cached": self.cachedPlayback])
                if self.initialSeekPending && self.initialPosition > 0 {
                  let duration=item.duration.seconds
                  let position=duration.isFinite ? min(self.initialPosition,duration) : self.initialPosition
                  self.player.seek(to: CMTime(seconds:position,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero) { [weak self] _ in
                    DispatchQueue.main.async {
                      guard let self,self.player.currentItem === item else { return }
                      self.initialSeekPending=false;if self.wantsPlay {self.startPlaybackWithFade()}
                    }
                  }
                } else {self.initialSeekPending=false;if self.wantsPlay {self.startPlaybackWithFade()}}
              }
            }
          }
          self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            guard let self, self.player.currentItem === item, self.entryID == id else { return }
            if !self.appForeground { self.beginRemoteBackgroundTask() }
            if !self.sleepTimer.ended(id) { self.report("ended") }
          }
          let installItem: () -> Void = { [weak self] in
            guard let self, self.generation == newGeneration, self.entryID == id else { return }
            self.cancelFade()
            self.releaseFadingOutResources()
            self.activeItem = item
            self.player.volume = (self.fadeEnabled && self.fadeDurationMs >= 100 && self.targetVolume > 0) ? 0 : self.targetVolume
            self.player.replaceCurrentItem(with: item)
            self.syncAudioProcessing()
            self.updateNowPlaying()
          }
          if self.isFadingOutStop && self.player.rate > 0 && self.player.volume > 0.02 {
            // Finish a smooth residual fade-out tail without pausing the outgoing track early.
            let startVol = self.player.volume
            let ratio = self.targetVolume > 0 ? Double(min(1.0, max(0.2, startVol / self.targetVolume))) : 1.0
            let tailMs = max(140, Int(Double(min(self.fadeDurationMs, 450)) * ratio))
            self.scheduleFade(mode: .stopOut, from: startVol, to: 0, durationMs: tailMs) { [weak self] in
              guard let self, self.generation == newGeneration, self.entryID == id else { return }
              self.player.pause()
              installItem()
            }
          } else {
            installItem()
          }
        }
      } catch {
        await MainActor.run { [weak self] in
          guard let self, self.generation == newGeneration, !Task.isCancelled else { return }
          if self.retryCorruptCache() { return }; self.wantsPlay = false; self.invalidateCachedPlayback(); self.report("error")
        }
      }
    }
  }
  private var mixWithOthers = false
  func configureMixWithOthers(_ enabled: Bool) {
    mixWithOthers = enabled
    #if os(iOS)
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .default, options: enabled ? [.mixWithOthers] : [])
    #endif
  }
  #if os(iOS)
  private func beginRemoteBackgroundTask() {
    endRemoteBackgroundTask()
    let task = UIApplication.shared.beginBackgroundTask(withName: "NexusRemotePlaybackFade") { [weak self] in
      DispatchQueue.main.async { self?.endRemoteBackgroundTask() }
    }
    guard task != .invalid else { return }
    remoteBackgroundTask = task
    let item = DispatchWorkItem { [weak self] in self?.endRemoteBackgroundTask() }
    remoteTaskTimer = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: item)
  }
  private func endRemoteBackgroundTask() {
    remoteTaskTimer?.cancel(); remoteTaskTimer = nil
    if remoteBackgroundTask != .invalid {
      let id = remoteBackgroundTask
      remoteBackgroundTask = .invalid
      UIApplication.shared.endBackgroundTask(id)
    }
  }
  #else
  private func beginRemoteBackgroundTask() {}
  private func endRemoteBackgroundTask() {}
  #endif
  private func releaseFadingOutResources() {
    fadingOutLoader?.destroy(); fadingOutLoader = nil
    fadingOutDSP = nil
    if let alias = fadingOutAlias { try? FileManager.default.removeItem(at: alias) }; fadingOutAlias = nil
    if let local = fadingOutLocalURL { LocalAudioFiles.shared.release(local) }; fadingOutLocalURL = nil
    if let key = fadingOutCacheKey { AudioCache.shared.release(key) }; fadingOutCacheKey = nil
  }
  private func stopFadeTimerOnly() {
    fadeTimer?.cancel(); fadeTimer = nil
    fadeGeneration += 1
    fadeStartUptime = nil
    fadeCompletion = nil
  }
  private func cancelFade(restoreVolume: Bool = false) {
    let wasStopOut = (fadeMode == .stopOut)
    stopFadeTimerOnly()
    fadeMode = .none
    if wasStopOut {
      player.pause()
      releaseFadingOutResources()
    }
    if restoreVolume { player.volume = targetVolume }
  }
  private func scheduleFade(
    mode: FadeMode,
    from: Float,
    to: Float,
    durationMs: Int,
    waitForPlaying: Bool = false,
    onComplete: @escaping () -> Void
  ) {
    stopFadeTimerOnly()
    fadeMode = mode
    fadeFromVolume = from
    fadeToVolume = to
    fadeDurationSec = max(0.05, Double(durationMs) / 1000.0)
    fadeCompletion = onComplete
    player.volume = from
    let now = ProcessInfo.processInfo.systemUptime
    if !waitForPlaying || player.timeControlStatus == .playing {
      fadeStartUptime = now
    } else {
      fadeStartUptime = nil
    }
    let token = fadeGeneration
    let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
    timer.schedule(deadline: .now() + .milliseconds(16), repeating: .milliseconds(16), leeway: .milliseconds(2))
    timer.setEventHandler { [weak self] in
      self?.tickFade(token: token)
    }
    fadeTimer = timer
    timer.resume()
  }
  private func tickFade(token: Int) {
    guard fadeGeneration == token, fadeMode != .none else { return }
    let now = ProcessInfo.processInfo.systemUptime
    switch fadeMode {
    case .none:
      return
    case .playIn:
      guard wantsPlay else { stopFadeTimerOnly(); fadeMode = .none; return }
      if fadeStartUptime == nil {
        // Wait until audio output actually begins so lock-screen wakeup or
        // network buffering does not consume the fade-in window silently.
        guard player.timeControlStatus == .playing else {
          player.volume = fadeFromVolume
          return
        }
        fadeStartUptime = now
      }
      let elapsed = max(0.0, now - (fadeStartUptime ?? now))
      let progress = min(1.0, elapsed / fadeDurationSec)
      let eased = Float(progress * progress)
      player.volume = fadeFromVolume + (fadeToVolume - fadeFromVolume) * eased
      if progress >= 1.0 {
        let done = fadeCompletion
        stopFadeTimerOnly()
        fadeMode = .none
        player.volume = fadeToVolume
        done?()
      }
    case .pauseOut:
      guard !wantsPlay else { return }
      let elapsed = max(0.0, now - (fadeStartUptime ?? now))
      let progress = min(1.0, elapsed / fadeDurationSec)
      let rem = Float(max(0.0, 1.0 - progress))
      player.volume = fadeFromVolume * rem * rem
      if progress >= 1.0 {
        let done = fadeCompletion
        stopFadeTimerOnly()
        fadeMode = .none
        done?()
      }
    case .stopOut:
      let elapsed = max(0.0, now - (fadeStartUptime ?? now))
      let progress = min(1.0, elapsed / fadeDurationSec)
      let rem = Float(max(0.0, 1.0 - progress))
      player.volume = fadeFromVolume * rem * rem
      if progress >= 1.0 {
        let done = fadeCompletion
        stopFadeTimerOnly()
        fadeMode = .none
        done?()
      }
    }
  }
  private func startPlaybackWithFade(fromVolume: Float? = nil) {
    let resumingFromPauseFade = (fadeMode == .pauseOut)
    let startVol = fromVolume ?? (resumingFromPauseFade ? player.volume : 0)
    cancelFade()
    if fadeEnabled && fadeDurationMs >= 100 && targetVolume > 0 {
      let clampedStart = min(max(0, startVol), targetVolume)
      let remainingFraction = targetVolume > 0 ? Double(max(0.15, (targetVolume - clampedStart) / targetVolume)) : 1.0
      let effectiveMs = max(100, Int(Double(fadeDurationMs) * remainingFraction))
      player.volume = clampedStart
      player.play(); player.rate = playbackRate
      scheduleFade(mode: .playIn, from: clampedStart, to: targetVolume, durationMs: effectiveMs, waitForPlaying: !resumingFromPauseFade) { [weak self] in
        self?.endRemoteBackgroundTask()
      }
    } else {
      player.volume = targetVolume
      player.play(); player.rate = playbackRate
      endRemoteBackgroundTask()
    }
    syncTimers()
    updateNowPlaying()
    report("progress")
  }
  func configureFade(_ enabled: Bool, _ durationMs: Int) {
    fadeEnabled = enabled
    fadeDurationMs = min(3000, max(100, durationMs))
  }
  func setSystemLyricLine(_ line: String?, _ position: String, _ itemID: String) {
    guard !itemID.isEmpty, itemID == systemItemID else { return }
    let trimmed = line?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    systemLyricLine = trimmed.isEmpty ? nil : trimmed
    systemLyricPosition = position == "title" ? "title" : "artist"
    updateNowPlaying()
  }
  func play(_ id: String, _ newGeneration: Int) {
    guard newGeneration == generation, entryID == id else { return }
    let alreadyPlayingOrFadingIn = wantsPlay && activeItem != nil && player.currentItem === activeItem && (fadeMode == .playIn || (fadeMode == .none && player.rate > 0))
    if alreadyPlayingOrFadingIn {
      report("status")
      return
    }
    do {
      #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: mixWithOthers ? [.mixWithOthers] : [])
      try session.setActive(true)
      #endif
      wantsPlay = true
      if let activeItem, player.currentItem === activeItem, activeItem.status == .readyToPlay, !initialSeekPending {
        startPlaybackWithFade()
      }
      report("status")
    } catch { report("error") }
  }
  func pause(_ newGeneration: Int, immediate: Bool = false) {
    guard newGeneration >= generation else { return }
    generation = newGeneration; wantsPlay = false
    // Preserve an in-progress smooth pause fade-out when JS echoes back the
    // remote pause generation, rather than killing or restarting the fade.
    if !immediate && fadeMode == .pauseOut {
      return
    }
    let startVolume = player.volume
    cancelFade()
    if !immediate && fadeEnabled && fadeDurationMs >= 100 && player.rate > 0 && startVolume > 0.01 {
      let remainingFraction = targetVolume > 0 ? Double(min(1.0, max(0.15, startVolume / targetVolume))) : 1.0
      let effectiveMs = max(100, Int(Double(fadeDurationMs) * remainingFraction))
      updateNowPlaying()
      scheduleFade(mode: .pauseOut, from: startVolume, to: 0, durationMs: effectiveMs) { [weak self] in
        guard let self, !self.wantsPlay else { return }
        self.player.pause(); self.player.volume = self.targetVolume; self.syncTimers(); self.report("paused")
        self.endRemoteBackgroundTask()
      }
      return
    }
    player.pause(); player.volume = targetVolume; syncTimers(); report("paused")
    endRemoteBackgroundTask()
    if player.currentItem == nil { loading?.cancel(); loading = nil; loader?.destroy(); loader = nil }
  }
  private func remotePause(immediate: Bool = true) {
    let id = entryID, itemID = systemItemID
    pause(generation + 1, immediate: immediate)
    emit("remote", ["action": "pause", "generation": generation, "entryId": id, "itemID": itemID])
  }
  func stop(_ newGeneration: Int, preservingSleep: Bool = false) {
    guard newGeneration >= generation else { return }
    report("stopped")
    if !preservingSleep { sleepTimer.trackChanged(to: "") }
    generation = newGeneration; wantsPlay = false; activeItem = nil; loading?.cancel(); loading = nil
    syncTimers()
    observation = nil; durationObservation = nil; if let endObserver { NotificationCenter.default.removeObserver(endObserver) }; endObserver = nil
    let startVol = player.volume
    let wasAlreadyFadingOutStop = isFadingOutStop
    let shouldSmoothFadeOut = !preservingSleep && fadeEnabled && fadeDurationMs >= 100 && player.rate > 0 && startVol > 0.01
    if shouldSmoothFadeOut {
      stopFadeTimerOnly()
      if !wasAlreadyFadingOutStop || loader != nil || dsp != nil || offlinePlaybackAlias != nil || retainedLocalURL != nil || cacheKey != nil {
        releaseFadingOutResources()
        fadingOutLoader = loader; loader = nil
        fadingOutDSP = dsp; dsp = nil
        fadingOutAlias = offlinePlaybackAlias; offlinePlaybackAlias = nil
        fadingOutLocalURL = retainedLocalURL; retainedLocalURL = nil
        fadingOutCacheKey = cacheKey; cacheKey = nil
        cachedPlayback = false; originalPayload = nil
      }
      let outMs = min(fadeDurationMs, 1000)
      scheduleFade(mode: .stopOut, from: startVol, to: 0, durationMs: outMs) { [weak self] in
        guard let self else { return }
        self.player.pause(); self.player.replaceCurrentItem(with: nil)
        self.releaseFadingOutResources()
        self.player.volume = self.targetVolume
        self.syncTimers()
        if self.entryID.isEmpty {
          MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
          MPNowPlayingInfoCenter.default().playbackState = .stopped
        }
      }
    } else if preservingSleep && isFadingOutStop {
      // Keep the outgoing track fading smoothly while the new asset prepares asynchronously.
      loader?.destroy(); loader = nil; dsp = nil
      if let offlinePlaybackAlias { try? FileManager.default.removeItem(at: offlinePlaybackAlias) }; offlinePlaybackAlias = nil
      if let retainedLocalURL { LocalAudioFiles.shared.release(retainedLocalURL) }; retainedLocalURL = nil
      if let cacheKey { AudioCache.shared.release(cacheKey) }; cacheKey = nil; cachedPlayback = false; originalPayload = nil
    } else {
      cancelFade(restoreVolume: true)
      player.pause(); player.replaceCurrentItem(with: nil); loader?.destroy(); loader = nil; dsp = nil
      if let offlinePlaybackAlias { try? FileManager.default.removeItem(at: offlinePlaybackAlias) }; offlinePlaybackAlias = nil
      if let retainedLocalURL { LocalAudioFiles.shared.release(retainedLocalURL) }; retainedLocalURL = nil
      if let cacheKey { AudioCache.shared.release(cacheKey) }; cacheKey = nil; cachedPlayback = false; originalPayload = nil
    }
    entryID = ""; metadata = [:]; knownDuration = 0; systemItemID = ""; systemFavorite = false; systemArtwork = nil; systemLyricLine = nil; artworkRevision += 1
    updateSystemCommands()
    if !shouldSmoothFadeOut && !(preservingSleep && isFadingOutStop) {
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
    initialPosition=0;initialSeekPending=false
  }
  private func retryCorruptCache() -> Bool {
    guard cachedPlayback, var payload = originalPayload else { return false }
    invalidateCachedPlayback(); payload["skipCache"] = true
    guard let data = try? JSONSerialization.data(withJSONObject: payload), let json = String(data: data, encoding: .utf8) else { return false }
    let resume = wantsPlay, id = entryID, currentGeneration = generation
    load(json, id, currentGeneration); if resume { play(id, currentGeneration) }; return true
  }
  private func invalidateCachedPlayback() { if cachedPlayback, let cacheKey { AudioCache.shared.invalidate(cacheKey) }; cachedPlayback = false }
  func seek(_ seconds: Double, _ id: String, _ newGeneration: Int) {
    guard seconds.isFinite, seconds >= 0, id == entryID, newGeneration == generation else { return }
    let duration = player.currentItem?.duration.seconds ?? .infinity
    let target = CMTime(seconds: min(seconds, duration.isFinite ? duration : seconds), preferredTimescale: 600)
    player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
      guard finished, let self, self.player.currentItem?.status == .readyToPlay, self.entryID == id, self.generation == newGeneration else { return }
      self.report("seek")
    }
  }
  func configureRate(_ value: Double) {
    guard value.isFinite else { return }
    playbackRate = Float(min(3, max(0.5, value)))
    if #available(iOS 16.0, *) { player.defaultRate = playbackRate }
    // Setting `rate` on a paused player would resume it, so only adjust an
    // item that is already playing.
    if wantsPlay && player.rate > 0 { player.rate = playbackRate; updateNowPlaying() }
  }
  func configureVolume(_ value: Double) {
    guard value.isFinite else { return }
    targetVolume = Float(min(1, max(0, value)))
    if fadeMode == .playIn { fadeToVolume = targetVolume }
    else if fadeMode == .none { player.volume = targetVolume }
  }
  func configureSleep(_ seconds: Double, _ finishCurrent: Bool) -> [String: Any] {
    if finishCurrent && entryID.isEmpty { return sleepTimer.snapshot() }
    _ = sleepTimer.set(seconds: finishCurrent ? 0 : seconds, entryID: finishCurrent ? entryID : nil)
    return sleepTimer.snapshot()
  }
  func sleepSnapshot() -> [String: Any] { sleepTimer.snapshot() }
  func configureEQ(_ enabled: Bool, _ values: [Double], _ preamp: Double = 0) {
    guard preamp.isFinite, values.count == 10, values.allSatisfy({ $0.isFinite }) else { return }
    preampDB = min(12, max(-12, preamp)); eqEnabled = enabled; gains = values.map { min(12, max(-12, $0)) }
    dsp?.configure(enabled: enabled, gains: gains.map(NSNumber.init(value:)), preampDB: preampDB)
    syncAudioProcessing()
  }
  func setSpectrumEnabled(_ enabled: Bool) {
    guard spectrumEnabled != enabled else { return }
    spectrumEnabled = enabled
    syncAudioProcessing()
  }
  func setBackgroundProgressEnabled(_ enabled: Bool) {
    guard backgroundProgressEnabled != enabled else { return }
    backgroundProgressEnabled = enabled
    syncTimers()
  }
  func setAppForeground(_ foreground: Bool) {
    guard appForeground != foreground else { return }
    let returning = foreground && !appForeground
    appForeground = foreground
    syncAudioProcessing()
    if returning && activeItem != nil && player.currentItem === activeItem && !isFadingOutStop {
      report("progress")
    }
  }
  private func syncAudioProcessing() {
    // Keep MTAudioProcessingTap stably attached for the lifetime of the AVPlayerItem;
    // never mutate `item.audioMix` mid-playback (which causes AVFoundation to flush/rebuild
    // the render graph and audibly stutter when opening/closing the Player or toggling EQ).
    let wantSpectrum = spectrumEnabled && appForeground
    dsp?.setSpectrumActive(wantSpectrum)
    syncTimers()
  }
  private func syncTimers() {
    let hasItem = activeItem != nil && player.currentItem === activeItem && !isFadingOutStop && !entryID.isEmpty
    let isPlaying = hasItem && (player.rate > 0 || wantsPlay)
    // Progress timer: 250ms foreground, 500ms background only when live lyrics need it, else off.
    let desiredInterval: Double
    if !isPlaying {
      desiredInterval = 0
    } else if appForeground {
      desiredInterval = 0.25
    } else if backgroundProgressEnabled {
      desiredInterval = 0.5
    } else {
      desiredInterval = 0
    }
    if desiredInterval != progressIntervalSec {
      if let progress { player.removeTimeObserver(progress); self.progress = nil }
      progressIntervalSec = desiredInterval
      if desiredInterval > 0 {
        progress = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: desiredInterval, preferredTimescale: 600), queue: .main) { [weak self] _ in
          self?.report("progress")
        }
      }
    }
    // Spectrum timer: strictly on-demand while playing in foreground with active consumer.
    let wantSpectrumTimer = hasItem && player.rate > 0 && spectrumEnabled && appForeground && dsp != nil
    if wantSpectrumTimer && spectrumTimer == nil {
      spectrumTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
        guard let self, self.player.rate > 0, self.spectrumEnabled, self.appForeground, let dsp = self.dsp else { return }
        var snapshot = dsp.snapshot()
        snapshot["entryId"] = self.entryID; snapshot["generation"] = self.generation
        self.emit("spectrum", snapshot)
      }
    } else if !wantSpectrumTimer && spectrumTimer != nil {
      spectrumTimer?.invalidate(); spectrumTimer = nil
    }
    // Listening stats flush: every 20s only while actively playing (pause/end/stop flush immediately).
    let wantListeningTimer = hasItem && player.rate > 0
    if wantListeningTimer && listeningTimer == nil {
      listeningTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
        guard let self, self.player.rate > 0 else { return }
        self.report("listening")
      }
    } else if !wantListeningTimer && listeningTimer != nil {
      listeningTimer?.invalidate(); listeningTimer = nil
    }
  }
  private func report(_ kind: String, _ extra: [String: Any] = [:]) {
    let itemReadyForCurrentEntry = activeItem != nil && player.currentItem === activeItem && !isFadingOutStop
    if kind == "progress" && !itemReadyForCurrentEntry { return }
    let clock = ProcessInfo.processInfo.systemUptime
    if wasActuallyPlaying { listenedSeconds += max(0, clock - listeningClock) }
    listeningClock = clock
    wasActuallyPlaying = itemReadyForCurrentEntry && player.timeControlStatus == .playing && wantsPlay && kind != "ended" && kind != "stopped" && kind != "error"
    let seconds = itemReadyForCurrentEntry ? player.currentTime().seconds : 0
    let itemDuration = itemReadyForCurrentEntry ? (player.currentItem?.duration.seconds ?? 0) : 0
    let duration = itemDuration.isFinite && itemDuration > 0 ? itemDuration : knownDuration
    let isBuffering = (!itemReadyForCurrentEntry && wantsPlay && !entryID.isEmpty) || (itemReadyForCurrentEntry && player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
    emit("playback", ["kind": kind, "entryId": entryID, "generation": generation,
      "position": seconds.isFinite && seconds >= 0 ? seconds : 0, "duration": duration.isFinite ? duration : 0,
      "playing": itemReadyForCurrentEntry && player.rate > 0, "buffering": isBuffering,
      "listeningSession": listeningSession, "listenedMs": listenedSeconds * 1000].merging(extra) { _, latest in latest })
    if kind != "progress" && kind != "listening" {
      updateNowPlaying()
    }
  }
  private func updateNowPlaying() {
    guard !entryID.isEmpty else { return }
    var title = metadata["title"] as? String ?? "音枢"
    var artist = metadata["artist"] as? String ?? ""
    if wantsPlay && player.rate > 0, let lyric = systemLyricLine, !lyric.isEmpty {
      if systemLyricPosition == "title" { title = lyric } else { artist = lyric }
    }
    var info: [String: Any] = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: artist,
      MPMediaItemPropertyAlbumTitle: metadata["album"] as? String ?? "",
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
      MPNowPlayingInfoPropertyPlaybackRate: wantsPlay ? player.rate : 0]
    if let systemArtwork { info[MPMediaItemPropertyArtwork] = systemArtwork }
    let seconds = player.currentTime().seconds
    let itemDuration = player.currentItem?.duration.seconds ?? 0
    let duration = itemDuration.isFinite && itemDuration > 0 ? itemDuration : knownDuration
    if seconds.isFinite { info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = seconds }
    if duration.isFinite && duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    MPNowPlayingInfoCenter.default().playbackState = wantsPlay && player.rate > 0 ? .playing : .paused
  }
  func dispose() {
    sleepTimer.dispose(); fadeEnabled = false; stop(generation + 1); releaseFadingOutResources(); endRemoteBackgroundTask(); spectrumTimer?.invalidate(); spectrumTimer = nil;listeningTimer?.invalidate();listeningTimer=nil
    if let progress { player.removeTimeObserver(progress) }; progress = nil; progressIntervalSec = 0
    playerObservation = nil
    for observer in [interruption, routeObserver].compactMap({ $0 }) + lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
    lifecycleObservers.removeAll()
    for (command, target) in remoteTargets { command.removeTarget(target) }; remoteTargets.removeAll()
  }
}

// AVURLAsset can reject a valid local container with an opaque .audio suffix.
// AudioToolbox identifies the container from its bytes; a short-lived hard link
// gives AVFoundation the right suffix without renaming the durable download or
// copying its contents. This also works on the minimum iOS 15.1 target.
private enum OfflinePlaybackFile {
  private static let directory: Result<URL, Error> = Result {
    let fm = FileManager.default
    let root = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("NexusPlaybackAliases", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard values.isDirectory == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadInvalidFileName) }
    // Only this module's cache names are eligible for crash-orphan cleanup.
    for file in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) where file.lastPathComponent.hasPrefix("nexus-playback-") {
      try? fm.removeItem(at: file)
    }
    return root
  }
  static func makeAlias(for source: URL) throws -> URL {
    let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    guard values.isRegularFile == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadInvalidFileName) }
    var file: AudioFileID?
    guard AudioFileOpenURL(source as CFURL, .readPermission, 0, &file) == noErr, let file else { throw CocoaError(.fileReadCorruptFile) }
    defer { AudioFileClose(file) }
    var format: AudioFileTypeID = 0, size = UInt32(MemoryLayout<AudioFileTypeID>.size)
    let suffixes: [AudioFileTypeID: String] = [kAudioFileWAVEType:"wav", kAudioFileAIFFType:"aiff", kAudioFileAIFCType:"aifc", kAudioFileMP3Type:"mp3", kAudioFileM4AType:"m4a", kAudioFileMPEG4Type:"m4a", kAudioFileAAC_ADTSType:"aac", kAudioFileFLACType:"flac", kAudioFileCAFType:"caf"]
    guard AudioFileGetProperty(file, kAudioFilePropertyFileFormat, &size, &format) == noErr, let suffix = suffixes[format] else { throw CocoaError(.fileReadUnknown) }
    let alias = try directory.get().appendingPathComponent("nexus-playback-" + UUID().uuidString).appendingPathExtension(suffix)
    try FileManager.default.linkItem(at: source, to: alias)
    return alias
  }
}
