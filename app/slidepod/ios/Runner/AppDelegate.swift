import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SeventhAudio") else {
      return
    }
    SeventhAudio.shared.register(messenger: registrar.messenger())
  }
}

/// The app's sound on iOS, in one AVAudioEngine: the metronome's clicks
/// (lib/click_engine.dart, as Android's ClickEngine.kt) and the mic
/// (lib/pitch_detector_io.dart).
///
/// One engine, because two fight: the record plugin's own engine for the mic
/// stopped, silently, whenever a click stream started (the session's hardware
/// set up again under it), and nothing a player played was heard (2026-12-26).
/// Here, when iOS sets the hardware up again (a stream starting, the route
/// changing, an interruption ending) the one engine sets up both again.
///
/// Clicks: one output stream runs, mostly silence, and a click is mixed in at
/// the sample its timestamps (and the output's latency) say is heard at its
/// time. Played "now" through a media player, they came out late by however
/// much iOS took, never the same twice: uneven, and the notes judged against
/// them late or early.
///
/// The mic: 16 kHz mono 16-bit little-endian PCM, as the record plugin gave.
final class SeventhAudio: NSObject, FlutterStreamHandler {
  static let shared = SeventhAudio()

  private let engine = AVAudioEngine()
  private let lock = NSLock()

  // Clicks.
  private var clicksOn = false
  private var source: AVAudioSourceNode?
  private var beat: [Float] = []
  private var accent: [Float] = []
  private var clickRate: Double = 48000

  /// Clicks to play: when each is to be heard (host time, seconds), accented
  /// or not. Placed on a frame only when it's mixed, with that buffer's own
  /// timestamp.
  private var pending: [(at: Double, accented: Bool)] = []

  /// Clicks being played (render thread only): the frame (the stream's
  /// sample time) each started at, and which.
  private var sounding: [(start: Int64, accented: Bool)] = []

  // The mic.
  private var micSink: FlutterEventSink?
  private var tapped = false
  private let micFormat = AVAudioFormat(
    commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!

  private override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(configurationChanged),
      name: .AVAudioEngineConfigurationChange, object: engine)
    NotificationCenter.default.addObserver(
      self, selector: #selector(interrupted(_:)),
      name: AVAudioSession.interruptionNotification, object: nil)
  }

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.seventh/clicks", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        self?.clicksCall(call, result)
      }
    FlutterMethodChannel(name: "app.seventh/mic", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        switch call.method {
        case "running":
          result(self.micSink != nil && self.tapped && self.engine.isRunning)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    FlutterEventChannel(name: "app.seventh/mic/pcm", binaryMessenger: messenger)
      .setStreamHandler(self)
  }

  // MARK: The engine

  /// Runs the engine with what's wanted (clicks, the mic), set up afresh:
  /// after a configuration change the input's format may be another.
  private func run() {
    let session = AVAudioSession.sharedInstance()
    try? session.setActive(true)
    if engine.isRunning { engine.stop() }
    if tapped {
      engine.inputNode.removeTap(onBus: 0)
      tapped = false
    }
    lock.lock()
    sounding.removeAll()
    lock.unlock()
    if micSink != nil { tapMic() }
    guard clicksOn || micSink != nil else { return }
    engine.prepare()
    do {
      try engine.start()
    } catch {
      NSLog("SeventhAudio: engine didn't start: \(error)")
    }
  }

  /// A set-up again already on its way: the changes a restart itself makes
  /// come in a burst, and one run after them is enough.
  private var rerunQueued = false

  @objc private func configurationChanged() {
    DispatchQueue.main.async {
      guard !self.rerunQueued else { return }
      self.rerunQueued = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        self.rerunQueued = false
        self.run()
      }
    }
  }

  @objc private func interrupted(_ n: Notification) {
    guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      AVAudioSession.InterruptionType(rawValue: raw) == .ended
    else { return }
    DispatchQueue.main.async { self.run() }
  }

  // MARK: The mic

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    micSink = events
    run()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    micSink = nil
    run()
    return nil
  }

  private func tapMic() {
    let input = engine.inputNode
    let from = input.inputFormat(forBus: 0)
    guard from.sampleRate > 0, from.channelCount > 0,
      let converter = AVAudioConverter(from: from, to: micFormat)
    else {
      NSLog("SeventhAudio: no mic input (\(from))")
      return
    }
    let ratio = micFormat.sampleRate / from.sampleRate
    input.installTap(onBus: 0, bufferSize: 1024, format: from) { [weak self] buffer, _ in
      guard let self = self else { return }
      let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
      guard let out = AVAudioPCMBuffer(pcmFormat: self.micFormat, frameCapacity: cap) else {
        return
      }
      var given = false
      var error: NSError?
      converter.convert(to: out, error: &error) { _, status in
        if given {
          status.pointee = .noDataNow
          return nil
        }
        given = true
        status.pointee = .haveData
        return buffer
      }
      guard error == nil, out.frameLength > 0, let samples = out.int16ChannelData else { return }
      let data = Data(bytes: samples[0], count: Int(out.frameLength) * 2)
      DispatchQueue.main.async {
        self.micSink?(FlutterStandardTypedData(bytes: data))
      }
    }
    tapped = true
  }

  // MARK: Clicks

  private func clicksCall(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    func pcm(_ name: String) -> [Float] {
      // 16-bit little-endian samples.
      guard let data = args?[name] as? FlutterStandardTypedData else { return [] }
      let b = [UInt8](data.data)
      return stride(from: 0, to: b.count - 1, by: 2).map { i in
        Float(Int16(bitPattern: UInt16(b[i]) | UInt16(b[i + 1]) << 8)) / 32768
      }
    }
    switch call.method {
    case "rate":
      result(Int(engine.outputNode.outputFormat(forBus: 0).sampleRate.rounded()))
    case "start":
      let rate = (args?["rate"] as? NSNumber)?.doubleValue ?? 48000
      lock.lock()
      beat = pcm("beat")
      accent = pcm("accent")
      pending.removeAll()
      lock.unlock()
      if source == nil || rate != clickRate {
        clickRate = rate
        attachSource()
      }
      clicksOn = true
      run()
      result(engine.isRunning ? nil : FlutterError(code: "clicks", message: "no output", details: nil))
    case "at":
      if let ms = (args?["ms"] as? NSNumber)?.int64Value {
        let t = SeventhAudio.hostOf(epochMs: ms)
        lock.lock()
        pending.append((at: t, accented: (args?["accent"] as? Bool) ?? false))
        lock.unlock()
      }
      result(nil)
    case "cancelFrom":
      if let ms = (args?["ms"] as? NSNumber)?.int64Value {
        let t = ms < 0 ? -Double.infinity : SeventhAudio.hostOf(epochMs: ms)
        lock.lock()
        pending.removeAll { $0.at >= t }
        lock.unlock()
      }
      result(nil)
    case "latency":
      let s = AVAudioSession.sharedInstance()
      result((s.outputLatency + s.ioBufferDuration) * 1000)
    case "stop":
      lock.lock()
      pending.removeAll()
      lock.unlock()
      clicksOn = false
      run()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func attachSource() {
    let wasRunning = engine.isRunning
    if wasRunning { engine.stop() }
    if let old = source {
      engine.detach(old)
      source = nil
    }
    guard let format = AVAudioFormat(standardFormatWithSampleRate: clickRate, channels: 1) else {
      return
    }
    let node = AVAudioSourceNode(format: format) { [unowned self] _, timestamp, frames, buffers in
      self.render(timestamp.pointee, Int(frames), UnsafeMutableAudioBufferListPointer(buffers))
      return noErr
    }
    engine.attach(node)
    engine.connect(node, to: engine.mainMixerNode, format: format)
    source = node
  }

  /// Now on the host clock, in seconds.
  private static func hostNow() -> Double {
    AVAudioTime.seconds(forHostTime: mach_absolute_time())
  }

  /// [epochMs] (the wall clock, as Dart's DateTime) on the host clock.
  private static func hostOf(epochMs: Int64) -> Double {
    hostNow() + Double(epochMs) / 1000 - Date().timeIntervalSince1970
  }

  private func render(
    _ ts: AudioTimeStamp, _ n: Int, _ buffers: UnsafeMutableAudioBufferListPointer
  ) {
    let first = Int64(ts.mSampleTime)
    // When this buffer's first sample is heard: its time at the output, and
    // the output's own latency (the speaker's path) after it.
    let heard =
      (ts.mFlags.contains(.hostTimeValid)
        ? AVAudioTime.seconds(forHostTime: ts.mHostTime) : SeventhAudio.hostNow())
      + AVAudioSession.sharedInstance().outputLatency
    lock.lock()
    var i = 0
    while i < pending.count {
      let c = pending[i]
      let f = first + Int64(((c.at - heard) * clickRate).rounded())
      if f < first + Int64(n) {
        // Too late to be on time: at once.
        sounding.append((start: max(f, first), accented: c.accented))
        pending.remove(at: i)
      } else {
        i += 1
      }
    }
    let beat = self.beat, accent = self.accent
    let playing = sounding
    lock.unlock()
    for b in buffers {
      guard let data = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
      for k in 0..<n {
        var v: Float = 0
        for s in playing {
          let pcm = s.accented ? accent : beat
          let j = Int(first + Int64(k) - s.start)
          if j >= 0 && j < pcm.count { v += pcm[j] }
        }
        data[k] = max(-1, min(1, v))
      }
    }
    lock.lock()
    sounding.removeAll { s in
      first + Int64(n) - s.start >= Int64((s.accented ? accent : beat).count)
    }
    lock.unlock()
  }
}
