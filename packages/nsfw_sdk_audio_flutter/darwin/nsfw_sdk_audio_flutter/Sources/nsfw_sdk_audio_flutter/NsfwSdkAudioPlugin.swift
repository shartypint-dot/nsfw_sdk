import AVFoundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

private struct AudioError: Error {}

/// Decodes the sound of a file to 16 kHz mono 16 bit samples in a temporary
/// file, and reads ranges of it.
private actor Sounds {
  private var open: [Int: URL] = [:]
  private var nextId = 1

  /// Deletes decoded sound left behind by an app that was killed.
  func removeOldFiles() {
    let manager = FileManager.default
    let files = try? manager.contentsOfDirectory(
      at: manager.temporaryDirectory, includingPropertiesForKeys: [.contentModificationDateKey])
    for file in files ?? [] where file.lastPathComponent.hasPrefix("nsfw_audio_") {
      let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
      if let changed, changed.timeIntervalSinceNow < -24 * 60 * 60 {
        try? manager.removeItem(at: file)
      }
    }
  }

  func openAudio(path: String) async throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = try await asset.loadTracks(withMediaType: .audio).first
    else { return ["noSound": true] }

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 16000,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    guard reader.canAdd(output) else { throw AudioError() }
    reader.add(output)

    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("nsfw_audio_\(UUID().uuidString).pcm")
    guard FileManager.default.createFile(atPath: url.path, contents: nil)
    else { throw AudioError() }
    var bytes = 0
    do {
      let file = try FileHandle(forWritingTo: url)
      defer { try? file.close() }
      guard reader.startReading() else { throw AudioError() }
      while let sample = output.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
        let length = CMBlockBufferGetDataLength(block)
        if length == 0 { continue }
        var data = Data(count: length)
        let status = data.withUnsafeMutableBytes { buffer in
          CMBlockBufferCopyDataBytes(
            block, atOffset: 0, dataLength: length, destination: buffer.baseAddress!)
        }
        guard status == kCMBlockBufferNoErr else { throw AudioError() }
        try file.write(contentsOf: data)
        bytes += length
      }
      guard reader.status == .completed else { throw AudioError() }
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw error
    }

    let id = nextId
    nextId += 1
    open[id] = url
    return ["id": id, "samples": bytes / 2]
  }

  func read(id: Int, from: Int, count: Int) throws -> Data {
    guard let url = open[id], from >= 0, count >= 0, count <= 16000 * 60
    else { throw AudioError() }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    try file.seek(toOffset: UInt64(from * 2))
    return try file.read(upToCount: count * 2) ?? Data()
  }

  func close(id: Int) {
    if let url = open.removeValue(forKey: id) {
      try? FileManager.default.removeItem(at: url)
    }
  }
}

public class NsfwSdkAudioPlugin: NSObject, FlutterPlugin {
  private let sounds = Sounds()

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "nsfw_sdk_audio", binaryMessenger: messenger)
    let plugin = NsfwSdkAudioPlugin()
    registrar.addMethodCallDelegate(plugin, channel: channel)
    Task { await plugin.sounds.removeOldFiles() }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    let sounds = self.sounds
    Task {
      var value: Any?
      do {
        switch call.method {
        case "open":
          guard let path = arguments["path"] as? String else { throw AudioError() }
          value = try await sounds.openAudio(path: path)
        case "read":
          guard let id = arguments["id"] as? Int,
            let from = arguments["from"] as? Int,
            let count = arguments["count"] as? Int
          else { throw AudioError() }
          value = FlutterStandardTypedData(
            bytes: try await sounds.read(id: id, from: from, count: count))
        case "close":
          if let id = arguments["id"] as? Int { await sounds.close(id: id) }
        default:
          value = FlutterMethodNotImplemented
        }
      } catch {
        // No path or other user data in the message.
        value = FlutterError(code: "audio", message: "could not read the audio", details: nil)
      }
      let reply = value
      await MainActor.run { result(reply) }
    }
  }
}
