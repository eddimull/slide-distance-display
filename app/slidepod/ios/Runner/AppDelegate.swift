import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// The metronome's scheduled clicks (ClickEngine), while a drill has them.
  private var clicks: ClickEngine?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SeventhClicks") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "app.seventh/clicks", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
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
        result(Int(AVAudioSession.sharedInstance().sampleRate.rounded()))
      case "start":
        self.clicks?.close()
        let rate = (args?["rate"] as? NSNumber)?.doubleValue ?? 48000
        do {
          self.clicks = try ClickEngine(beat: pcm("beat"), accent: pcm("accent"), rate: rate)
          result(nil)
        } catch {
          self.clicks = nil
          result(FlutterError(code: "clicks", message: "\(error)", details: nil))
        }
      case "at":
        if let ms = (args?["ms"] as? NSNumber)?.int64Value {
          self.clicks?.at(epochMs: ms, accented: (args?["accent"] as? Bool) ?? false)
        }
        result(nil)
      case "cancelFrom":
        if let ms = (args?["ms"] as? NSNumber)?.int64Value {
          self.clicks?.cancelFrom(epochMs: ms)
        }
        result(nil)
      case "latency":
        result(self.clicks?.latencyMs())
      case "stop":
        self.clicks?.close()
        self.clicks = nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// The metronome's clicks, each at the moment asked for (lib/click_engine.dart),
/// as Android's ClickEngine.kt.
///
/// Played "now" through a media player, a click reaches the speaker however
/// much later iOS takes, never the same twice: the click was uneven and the
/// notes judged against it late or early (2026-12-26). Here one output stream
/// runs the whole time, mostly silence, and a click is mixed in at the sample
/// the stream's timestamps say will be heard at its time. Clicks asked for too
/// late to be on time play at once.
final class ClickEngine {
  private let engine = AVAudioEngine()
  private var source: AVAudioSourceNode!
  private let beat: [Float]
  private let accent: [Float]
  private let rate: Double
  private let lock = NSLock()

  /// Clicks to play: when each is to be heard (host time, seconds), accented
  /// or not. Placed on a frame only when it's mixed, with that buffer's own
  /// timestamp.
  private var pending: [(at: Double, accented: Bool)] = []

  /// Clicks being played: the frame (the stream's sample time) each started
  /// at, and which.
  private var sounding: [(start: Int64, accented: Bool)] = []

  private var observer: NSObjectProtocol?

  init(beat: [Float], accent: [Float], rate: Double) throws {
    self.beat = beat
    self.accent = accent
    self.rate = rate
    guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
      throw NSError(domain: "clicks", code: 1)
    }
    source = AVAudioSourceNode(format: format) { [unowned self] _, timestamp, frames, buffers in
      self.render(timestamp.pointee, Int(frames), UnsafeMutableAudioBufferListPointer(buffers))
      return noErr
    }
    engine.attach(source)
    engine.connect(source, to: engine.mainMixerNode, format: format)
    engine.prepare()
    try engine.start()
    // The recorder starting, or the route changing, stops the engine: it's
    // started again (the clicks are placed by host time, so they keep it).
    observer = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
    ) { [weak self] _ in
      guard let self = self, !self.engine.isRunning else { return }
      try? self.engine.start()
    }
  }

  /// Now on the host clock, in seconds.
  private static func hostNow() -> Double {
    AVAudioTime.seconds(forHostTime: mach_absolute_time())
  }

  /// [epochMs] (the wall clock, as Dart's DateTime) on the host clock.
  private static func hostOf(epochMs: Int64) -> Double {
    hostNow() + Double(epochMs) / 1000 - Date().timeIntervalSince1970
  }

  /// A click to be heard at [epochMs]. It must come sooner than the stream is
  /// written ahead or it plays late: the metronome hands them over
  /// Metronome.lookaheadMs ahead.
  func at(epochMs: Int64, accented: Bool) {
    let t = ClickEngine.hostOf(epochMs: epochMs)
    lock.lock()
    pending.append((at: t, accented: accented))
    lock.unlock()
  }

  func cancelFrom(epochMs: Int64) {
    let t = epochMs < 0 ? -Double.infinity : ClickEngine.hostOf(epochMs: epochMs)
    lock.lock()
    pending.removeAll { $0.at >= t }
    lock.unlock()
  }

  /// How long a sample written now takes to be heard (ms).
  func latencyMs() -> Double {
    let s = AVAudioSession.sharedInstance()
    return (s.outputLatency + s.ioBufferDuration) * 1000
  }

  private func render(
    _ ts: AudioTimeStamp, _ n: Int, _ buffers: UnsafeMutableAudioBufferListPointer
  ) {
    let first = Int64(ts.mSampleTime)
    // When this buffer's first sample is heard: its time at the output, and
    // the output's own latency (the speaker's path) after it.
    let heard =
      (ts.mFlags.contains(.hostTimeValid)
        ? AVAudioTime.seconds(forHostTime: ts.mHostTime) : ClickEngine.hostNow())
      + AVAudioSession.sharedInstance().outputLatency
    lock.lock()
    var i = 0
    while i < pending.count {
      let c = pending[i]
      let f = first + Int64(((c.at - heard) * rate).rounded())
      if f < first + Int64(n) {
        // Too late to be on time: at once.
        sounding.append((start: max(f, first), accented: c.accented))
        pending.remove(at: i)
      } else {
        i += 1
      }
    }
    lock.unlock()
    for b in buffers {
      guard let data = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
      for k in 0..<n {
        var v: Float = 0
        for s in sounding {
          let pcm = s.accented ? accent : beat
          let j = Int(first + Int64(k) - s.start)
          if j >= 0 && j < pcm.count { v += pcm[j] }
        }
        data[k] = max(-1, min(1, v))
      }
    }
    sounding.removeAll { s in
      first + Int64(n) - s.start >= Int64((s.accented ? accent : beat).count)
    }
  }

  func close() {
    if let o = observer { NotificationCenter.default.removeObserver(o) }
    observer = nil
    engine.stop()
  }
}
