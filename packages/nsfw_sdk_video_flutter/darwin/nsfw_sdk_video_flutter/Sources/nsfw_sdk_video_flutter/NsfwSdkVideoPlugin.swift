import AVFoundation
import CoreGraphics

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

private struct VideoError: Error {}

/// Frame generators of the open videos.
private actor Videos {
  private var open: [Int: AVAssetImageGenerator] = [:]
  private var nextId = 1

  func openVideo(path: String) async throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = try await asset.loadTracks(withMediaType: .video).first
    else { throw VideoError() }
    // The picture can be shorter than the sound.
    let range = try await track.load(.timeRange)
    let seconds = CMTimeGetSeconds(range.end)
    guard seconds.isFinite, seconds > 0 else { throw VideoError() }

    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    // The exact frame, not the nearest key frame.
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let id = nextId
    nextId += 1
    open[id] = generator
    return ["id": id, "durationMs": Int(seconds * 1000)]
  }

  func frame(id: Int, timeMs: Int, maxSide: Int) async throws -> [String: Any] {
    guard let generator = open[id] else { throw VideoError() }
    generator.maximumSize = CGSize(width: maxSide, height: maxSide)
    let time = CMTime(value: CMTimeValue(timeMs), timescale: 1000)
    let (image, actualTime) = try await generator.image(at: time)

    let width = image.width
    let height = image.height
    var pixels = Data(count: width * height * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height,
          bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { throw VideoError() }
    return [
      "rgba": FlutterStandardTypedData(bytes: pixels),
      "width": width,
      "height": height,
      "timeMs": Int(CMTimeGetSeconds(actualTime) * 1000),
    ]
  }

  func close(id: Int) {
    open[id] = nil
  }
}

public class NsfwSdkVideoPlugin: NSObject, FlutterPlugin {
  private let videos = Videos()

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "nsfw_sdk_video", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(NsfwSdkVideoPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    let videos = self.videos
    Task {
      var value: Any?
      do {
        switch call.method {
        case "open":
          guard let path = arguments["path"] as? String else { throw VideoError() }
          value = try await videos.openVideo(path: path)
        case "frame":
          guard let id = arguments["id"] as? Int,
            let timeMs = arguments["timeMs"] as? Int,
            let maxSide = arguments["maxSide"] as? Int
          else { throw VideoError() }
          value = try await videos.frame(id: id, timeMs: timeMs, maxSide: maxSide)
        case "close":
          if let id = arguments["id"] as? Int { await videos.close(id: id) }
        default:
          value = FlutterMethodNotImplemented
        }
      } catch {
        // No path or other user data in the message.
        value = FlutterError(code: "video", message: "could not read the video", details: nil)
      }
      let reply = value
      await MainActor.run { result(reply) }
    }
  }
}
