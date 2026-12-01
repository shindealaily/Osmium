import AVFoundation
import CoreVideo
import Flutter
import UIKit

@objc final class OsmiumViewController: FlutterViewController {
  var immersive = false {
    didSet {
      setNeedsStatusBarAppearanceUpdate()
      setNeedsUpdateOfHomeIndicatorAutoHidden()
      setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }
  }
  var wantsPointerLock = false {
    didSet { setNeedsUpdateOfPrefersPointerLocked() }
  }

  override var prefersStatusBarHidden: Bool { immersive }
  override var prefersHomeIndicatorAutoHidden: Bool { immersive }
  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { immersive ? .bottom : [] }
  override var prefersPointerLocked: Bool { wantsPointerLock }
}

private final class StreamTexture: NSObject, FlutterTexture {
  private let registry: FlutterTextureRegistry
  private let lock = NSLock()
  private var pendingFrame = false
  private var surface: Int64 = 0
  private(set) var textureID: Int64 = 0

  init?(registry: FlutterTextureRegistry) {
    self.registry = registry
    super.init()
    surface = OsmiumMac_CreateFrameSink(Unmanaged.passUnretained(self).toOpaque()) { context in
      guard let context else { return }
      Unmanaged<StreamTexture>.fromOpaque(context).takeUnretainedValue().frameReady()
    }
    textureID = registry.register(self)
    if textureID == 0 {
      close()
      return nil
    }
  }

  var surfaceID: Int64 {
    lock.lock()
    defer { lock.unlock() }
    return surface
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    guard let buffer = OsmiumMac_CopyPixelBuffer(surfaceID) else { return nil }
    return Unmanaged.passRetained(buffer)
  }

  private func frameReady() {
    lock.lock()
    if pendingFrame || surface == 0 {
      lock.unlock()
      return
    }
    pendingFrame = true
    lock.unlock()
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.lock.lock()
      self.pendingFrame = false
      self.lock.unlock()
      if self.textureID != 0 { self.registry.textureFrameAvailable(self.textureID) }
    }
  }

  func close() {
    lock.lock()
    let handle = surface
    surface = 0
    lock.unlock()
    OsmiumMac_DestroyFrameSink(handle)
    if textureID != 0 {
      registry.unregisterTexture(textureID)
      textureID = 0
    }
  }
}

final class OsmiumEventStream: NSObject, FlutterStreamHandler {
  var sink: FlutterEventSink?
  var didListen: ((Bool) -> Void)?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    didListen?(true)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    didListen?(false)
    return nil
  }
}

final class OsmiumNativePlugin: NSObject, FlutterPlugin {
  private static let deepLinks = OsmiumEventStream()
  private static var pendingDeepLink: String?

  private let registry: FlutterTextureRegistry
  private let events = OsmiumEventStream()
  private var texture: StreamTexture?
  private var audioActive = false
  private var microphone = false
  private var interrupted = false
  private lazy var input = OsmiumRemoteInput(events: events) { [weak self] in self?.viewController }

  private var viewController: OsmiumViewController? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController as? OsmiumViewController
  }

  private init(registry: FlutterTextureRegistry) {
    self.registry = registry
    super.init()
    events.didListen = { [weak self] listening in self?.input.setListening(listening) }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(audioInterruption(_:)),
                       name: AVAudioSession.interruptionNotification, object: nil)
    center.addObserver(self, selector: #selector(audioRouteChanged(_:)),
                       name: AVAudioSession.routeChangeNotification, object: nil)
    center.addObserver(self, selector: #selector(audioServicesReset),
                       name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = OsmiumNativePlugin(registry: registrar.textures())
    let messenger = registrar.messenger()
    registrar.addMethodCallDelegate(plugin, channel: FlutterMethodChannel(
      name: "com.osmium.mobile/native", binaryMessenger: messenger))
    FlutterEventChannel(name: "com.osmium.mobile/input_events", binaryMessenger: messenger)
      .setStreamHandler(plugin.events)
    FlutterEventChannel(name: "com.osmium.mobile/deep_links", binaryMessenger: messenger)
      .setStreamHandler(deepLinks)
    registrar.publish(plugin)
  }

  static func receiveDeepLink(_ url: URL) {
    guard url.scheme?.lowercased() == "osmium",
          let host = url.host?.lowercased(), ["qr-login", "oauth-done"].contains(host) else { return }
    if let sink = deepLinks.sink {
      sink(url.absoluteString)
    } else {
      pendingDeepLink = url.absoluteString
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "createSurface":
      if texture == nil { texture = StreamTexture(registry: registry) }
      guard let texture else { result(FlutterError(code: "texture", message: "Cannot register video texture", details: nil)); return }
      result(["textureId": texture.textureID, "surfaceHandleId": texture.surfaceID])
    case "resizeSurface":
      // Pixel buffers are allocated at the negotiated stream size.
      result(nil)
    case "rebindSurface": result(texture?.surfaceID ?? 0)
    case "destroySurface": texture?.close(); texture = nil; result(nil)
    case "getAppVersionCode":
      result((Bundle.main.infoDictionary?["CFBundleVersion"] as? String).flatMap { Int($0) })
    case "getInitialDeepLink":
      result(Self.pendingDeepLink)
      Self.pendingDeepLink = nil
    case "openExternalUrl":
      guard let text = args["url"] as? String, let url = URL(string: text),
            url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
            url.user == nil, url.password == nil else { result(false); return }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    case "compressAvatar":
      let data = (args["bytes"] as? FlutterStandardTypedData)?.data
      result(data.flatMap(Self.compressAvatar))
    case "setImmersiveMode": viewController?.immersive = args["enabled"] as? Bool == true; result(nil)
    case "setOrientationLock":
      if let scene = viewController?.view.window?.windowScene {
        let mode = args["mode"] as? Int ?? 0
        let orientations: UIInterfaceOrientationMask = mode == 2 ? .landscape : mode == 1 ? .portrait : .all
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
      }
      result(nil)
    case "setPointerCapture": input.setPointerCapture(args["enabled"] as? Bool == true, result: result)
    case "isHardwareAv1Supported": result(OsmiumMac_IsHardwareDecodeSupported(3) != 0)
    case "setAudioSession":
      let enabled = args["active"] as? Bool == true
      let mic = args["microphone"] as? Bool == true
      do {
        try configureAudio(active: enabled, mic: mic)
        result(true)
      } catch {
        result(FlutterError(code: "audio_session", message: error.localizedDescription, details: nil))
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func configureAudio(active: Bool, mic: Bool) throws {
    let session = AVAudioSession.sharedInstance()
    if !active {
      if audioActive { try session.setActive(false, options: .notifyOthersOnDeactivation) }
    } else {
      if mic {
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
      } else {
        try session.setCategory(.playback, mode: .default)
      }
      try? session.setPreferredIOBufferDuration(0.01)
      try session.setActive(true)
    }
    audioActive = active
    microphone = active && mic
    interrupted = false
  }

  @objc private func audioInterruption(_ note: Notification) {
    guard audioActive, let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
    if type == .began {
      interrupted = true
      events.sink?(["kind": "audio_interrupted"])
    } else {
      audioServicesReset()
    }
  }

  @objc private func audioRouteChanged(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: raw), reason != .categoryChange else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.audioActive, !self.interrupted else { return }
      self.events.sink?(["kind": "audio_reset"])
    }
  }

  @objc private func audioServicesReset() {
    guard audioActive else { return }
    do {
      try configureAudio(active: true, mic: microphone)
      events.sink?(["kind": "audio_reset"])
    } catch {
      events.sink?(["kind": "audio_interrupted"])
    }
  }

  private static func compressAvatar(_ data: Data) -> String? {
    guard let source = UIImage(data: data), min(source.size.width, source.size.height) > 0 else { return nil }
    let size = CGSize(width: 128, height: 128)
    let scale = 128 / min(source.size.width, source.size.height)
    let width = source.size.width * scale
    let height = source.size.height * scale
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      UIColor.white.setFill()
      UIRectFill(CGRect(origin: .zero, size: size))
      source.draw(in: CGRect(x: (128 - width) / 2, y: (128 - height) / 2, width: width, height: height))
    }
    for quality in [0.9, 0.75, 0.6, 0.45] {
      if let jpeg = rendered.jpegData(compressionQuality: quality), jpeg.count <= 48 * 1024 {
        return "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
      }
    }
    return nil
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    input.setListening(false)
    texture?.close()
    texture = nil
    try? configureAudio(active: false, mic: false)
  }

  deinit { NotificationCenter.default.removeObserver(self) }
}
