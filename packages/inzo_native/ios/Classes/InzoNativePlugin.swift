import AVFoundation
import AVKit
import Flutter
import Security
import UIKit
import Vision

public class InzoNativePlugin: NSObject, FlutterPlugin, AVPlayerViewControllerDelegate {
  private var playerController: AVPlayerViewController?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "inzo/native", binaryMessenger: registrar.messenger())
    let instance = InzoNativePlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "ocr":
      guard let path = args?["path"] as? String else {
        result([String]())
        return
      }
      recognize(path: path, result: result)
    case "playNative":
      guard let path = args?["path"] as? String else {
        result(false)
        return
      }
      let start = (args?["position"] as? NSNumber)?.doubleValue ?? 0
      let speed = (args?["speed"] as? NSNumber)?.floatValue ?? 1
      play(path: path, start: start, speed: speed, result: result)
    case "compressVideo":
      guard let path = args?["path"] as? String, let out = args?["out"] as? String else {
        result(nil)
        return
      }
      let height = (args?["height"] as? NSNumber)?.intValue ?? 720
      compress(path: path, out: out, height: height, result: result)
    case "videoFrames":
      guard let path = args?["path"] as? String, let dir = args?["dir"] as? String else {
        result([String]())
        return
      }
      frames(path: path, dir: dir, count: (args?["count"] as? NSNumber)?.intValue ?? 3, result: result)
    case "capStart":
      guard let path = args?["path"] as? String else {
        result(false)
        return
      }
      result(capStart(path: path))
    case "capLevel":
      result(capLevel())
    case "capStop":
      capStop()
      result(true)
    case "secretSet":
      guard let k = args?["k"] as? String else {
        result(FlutterError(code: "safe", message: "key", details: nil))
        return
      }
      let ok = safeSet(k, args?["v"] as? String)
      result(ok == errSecSuccess ? true : FlutterError(code: "safe", message: "\(ok)", details: nil))
    case "secretGet":
      guard let k = args?["k"] as? String else {
        result(nil)
        return
      }
      let (st, v) = safeGet(k)
      if st == errSecSuccess || st == errSecItemNotFound {
        result(v)
      } else {
        result(FlutterError(code: "safe", message: "\(st)", details: nil))
      }
    case "updateWidget":
      // the home-screen widget comes with the Apple account (it needs an app group)
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - The phone's safe (Keychain): this device only, readable after the first unlock

  private func safeQuery(_ key: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.peadey.inzo.safe", kSecAttrAccount as String: key]
  }

  private func safeSet(_ key: String, _ value: String?) -> OSStatus {
    let del = SecItemDelete(safeQuery(key) as CFDictionary)
    guard let value = value else { return del == errSecItemNotFound ? errSecSuccess : del }
    var q = safeQuery(key)
    q[kSecValueData as String] = Data(value.utf8)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(q as CFDictionary, nil)
  }

  private func safeGet(_ key: String) -> (OSStatus, String?) {
    var q = safeQuery(key)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: CFTypeRef?
    let st = SecItemCopyMatching(q as CFDictionary, &out)
    guard st == errSecSuccess, let d = out as? Data else { return (st, nil) }
    return (st, String(data: d, encoding: .utf8))
  }

  // MARK: - The assistant's ears (a small recording that also says how loud it is)

  private var cap: AVAudioRecorder?

  private func capStart(path: String) -> Bool {
    capStop()
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.removeItem(at: url)
    let settings: [String: Any] = [
      AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
      AVSampleRateKey: 16000,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: 32000,
      AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
    ]
    do {
      let r = try AVAudioRecorder(url: url, settings: settings)
      r.isMeteringEnabled = true
      guard r.record() else { return false }
      cap = r
      return true
    } catch {
      cap = nil
      return false
    }
  }

  /// Loudness now, in dB (0 = loudest, -160 = silence / not recording).
  private func capLevel() -> Double {
    guard let r = cap, r.isRecording else { return -160 }
    r.updateMeters()
    return Double(max(r.averagePower(forChannel: 0), r.peakPower(forChannel: 0) - 6))
  }

  private func capStop() {
    cap?.stop()
    cap = nil
  }

  // MARK: - Smaller videos (on the phone, Telegram-like sizes)

  /// Bits per second for each quality: about what Telegram sends (720p ≈ 1.7 Mbps).
  static func videoBitrate(_ height: Int) -> Int {
    switch height {
    case ..<600: return 900_000
    case ..<900: return 1_700_000
    default: return 3_500_000
    }
  }

  /// A few still pictures of a video, spread over its length (for the caption writer).
  private func frames(path: String, dir: String, count: Int, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      let asset = AVURLAsset(url: URL(fileURLWithPath: path))
      let gen = AVAssetImageGenerator(asset: asset)
      gen.appliesPreferredTrackTransform = true
      gen.maximumSize = CGSize(width: 900, height: 900)
      let secs = CMTimeGetSeconds(asset.duration)
      var out = [String]()
      if secs.isFinite && secs > 0 && count > 0 {
        for i in 0..<count {
          let t = CMTime(seconds: secs * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
          guard let cg = try? gen.copyCGImage(at: t, actualTime: nil),
                let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8) else { continue }
          let file = dir + "/frame_\(Int(Date().timeIntervalSince1970 * 1000))_\(i).jpg"
          if (try? data.write(to: URL(fileURLWithPath: file))) != nil { out.append(file) }
        }
      }
      DispatchQueue.main.async { result(out) }
    }
  }

  private func compress(path: String, out: String, height: Int, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      if let done = self.transcode(path: path, out: out, height: height) {
        DispatchQueue.main.async { result(done) }
        return
      }
      // anything odd about the file: Apple's own exporter (bigger, but it works)
      self.exportPreset(path: path, out: out, height: height, result: result)
    }
  }

  /// H.264 at a set bitrate (short side = [height]) + AAC 96 kbps.
  private func transcode(path: String, out: String, height: Int) -> String? {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let vt = asset.tracks(withMediaType: .video).first else { return nil }
    let outURL = URL(fileURLWithPath: out)
    try? FileManager.default.removeItem(at: outURL)
    guard let reader = try? AVAssetReader(asset: asset),
          let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mp4) else { return nil }
    let nat = vt.naturalSize
    let nw = abs(nat.width), nh = abs(nat.height)
    let shortSide = min(nw, nh)
    guard shortSide > 0 else { return nil }
    let scale = min(1.0, CGFloat(height) / shortSide)
    func even(_ v: CGFloat) -> Int { max(2, Int((v * scale).rounded()) / 2 * 2) }
    let w = even(nw), h = even(nh)

    let vOut = AVAssetReaderTrackOutput(track: vt, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    ])
    vOut.alwaysCopiesSampleData = false
    guard reader.canAdd(vOut) else { return nil }
    reader.add(vOut)
    let fps = vt.nominalFrameRate > 0 ? vt.nominalFrameRate : 30
    let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: w,
      AVVideoHeightKey: h,
      AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: InzoNativePlugin.videoBitrate(height),
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoMaxKeyFrameIntervalKey: Int(fps * 2),
        AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
      ],
    ])
    vIn.transform = vt.preferredTransform
    vIn.expectsMediaDataInRealTime = false
    guard writer.canAdd(vIn) else { return nil }
    writer.add(vIn)

    var aOut: AVAssetReaderTrackOutput?
    var aIn: AVAssetWriterInput?
    if let at = asset.tracks(withMediaType: .audio).first {
      var ch = 2
      var rate = 44100.0
      if let fd = at.formatDescriptions.first,
         let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd as! CMAudioFormatDescription)?.pointee {
        ch = max(1, min(2, Int(asbd.mChannelsPerFrame)))
        rate = asbd.mSampleRate >= 47000 ? 48000 : 44100
      }
      let o = AVAssetReaderTrackOutput(track: at, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVNumberOfChannelsKey: ch,
        AVSampleRateKey: rate,
      ])
      let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: ch,
        AVSampleRateKey: rate,
        AVEncoderBitRateKey: ch == 1 ? 64000 : 96000,
      ])
      i.expectsMediaDataInRealTime = false
      if reader.canAdd(o) && writer.canAdd(i) {
        reader.add(o)
        writer.add(i)
        aOut = o
        aIn = i
      }
    }
    writer.shouldOptimizeForNetworkUse = true
    guard reader.startReading(), writer.startWriting() else { return nil }
    writer.startSession(atSourceTime: .zero)

    let group = DispatchGroup()
    func pump(_ input: AVAssetWriterInput, _ output: AVAssetReaderOutput, _ label: String) {
      group.enter()
      var finished = false
      input.requestMediaDataWhenReady(on: DispatchQueue(label: label)) {
        if finished { return }
        while input.isReadyForMoreMediaData {
          if reader.status == .reading, let sb = output.copyNextSampleBuffer() {
            if !input.append(sb) {
              finished = true
              input.markAsFinished()
              group.leave()
              return
            }
          } else {
            finished = true
            input.markAsFinished()
            group.leave()
            return
          }
        }
      }
    }
    pump(vIn, vOut, "inzo.video")
    if let o = aOut, let i = aIn { pump(i, o, "inzo.audio") }
    group.wait()
    if reader.status == .failed || writer.status == .failed {
      reader.cancelReading()
      writer.cancelWriting()
      return nil
    }
    let sem = DispatchSemaphore(value: 0)
    writer.finishWriting { sem.signal() }
    sem.wait()
    return writer.status == .completed ? out : nil
  }

  private func exportPreset(path: String, out: String, height: Int, result: @escaping FlutterResult) {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let preset: String
    switch height {
    case ..<600: preset = AVAssetExportPreset640x480
    case ..<900: preset = AVAssetExportPreset1280x720
    default: preset = AVAssetExportPreset1920x1080
    }
    guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
      DispatchQueue.main.async { result(nil) }
      return
    }
    let outURL = URL(fileURLWithPath: out)
    try? FileManager.default.removeItem(at: outURL)
    session.outputURL = outURL
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    session.exportAsynchronously {
      DispatchQueue.main.async {
        result(session.status == .completed ? out : nil)
      }
    }
  }

  // MARK: - Text in photos (on-device, Apple Vision)

  private func recognize(path: String, result: @escaping FlutterResult) {
    guard let image = UIImage(contentsOfFile: path), let cg = image.cgImage else {
      result([String]())
      return
    }
    var answered = false
    func answer(_ lines: [String]) {
      DispatchQueue.main.async {
        if answered { return }
        answered = true
        result(lines)
      }
    }
    let request = VNRecognizeTextRequest { req, _ in
      let found = (req.results as? [VNRecognizedTextObservation]) ?? []
      // top of the picture first
      let sorted = found.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
      answer(sorted.compactMap { $0.topCandidates(1).first?.string })
    }
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    var langs = ["en-US"]
    if #available(iOS 15.0, *) {
      if let supported = try? request.supportedRecognitionLanguages() {
        let wanted = ["fa-IR", "ar-SA", "en-US"].filter { supported.contains($0) }
        if !wanted.isEmpty { langs = wanted }
      }
    }
    request.recognitionLanguages = langs
    if #available(iOS 16.0, *) {
      request.automaticallyDetectsLanguage = true
    }
    let handler = VNImageRequestHandler(cgImage: cg, orientation: InzoNativePlugin.orientation(image.imageOrientation), options: [:])
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try handler.perform([request])
      } catch {
        answer([])
      }
    }
  }

  private static func orientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch o {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }

  // MARK: - System video player (picture-in-picture, AirPlay)

  private func play(path: String, start: Double, speed: Float, result: @escaping FlutterResult) {
    guard let top = InzoNativePlugin.topController() else {
      result(false)
      return
    }
    let player = AVPlayer(url: URL(fileURLWithPath: path))
    let controller = AVPlayerViewController()
    controller.player = player
    controller.delegate = self
    controller.allowsPictureInPicturePlayback = true
    if #available(iOS 14.2, *) {
      controller.canStartPictureInPictureAutomaticallyFromInline = true
    }
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    try? AVAudioSession.sharedInstance().setActive(true)
    playerController = controller
    top.present(controller, animated: true) {
      if start > 0 {
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600))
      }
      player.playImmediately(atRate: speed > 0 ? speed : 1)
    }
    result(true)
  }

  // Coming back from picture-in-picture: show the full player again.
  public func playerViewController(_ playerViewController: AVPlayerViewController,
                                   restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    if playerViewController.presentingViewController == nil, let top = InzoNativePlugin.topController() {
      top.present(playerViewController, animated: true) { completionHandler(true) }
    } else {
      completionHandler(true)
    }
  }

  private static func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
