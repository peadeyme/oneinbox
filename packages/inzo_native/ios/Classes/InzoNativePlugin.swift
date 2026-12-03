import AVFoundation
import AVKit
import Flutter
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
    case "updateWidget":
      // the home-screen widget comes with the Apple account (it needs an app group)
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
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

  // MARK: - Smaller videos (Apple's own exporter, on the phone)

  private func compress(path: String, out: String, height: Int, result: @escaping FlutterResult) {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let preset: String
    switch height {
    case ..<600: preset = AVAssetExportPreset640x480
    case ..<900: preset = AVAssetExportPreset1280x720
    default: preset = AVAssetExportPreset1920x1080
    }
    guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
      result(nil)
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
