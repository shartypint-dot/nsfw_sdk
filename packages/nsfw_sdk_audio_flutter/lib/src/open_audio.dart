import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';

const _channel = MethodChannel('nsfw_sdk_audio');

/// Opens the sound of an audio or video file with the decoders of Android,
/// iOS or macOS. Pass it to [AudioGuard] as `open`.
///
/// The whole sound is first decoded to a temporary file in the app's cache,
/// about 2 MB per minute, which [AudioSource.close] deletes.
Future<AudioSource> openAudio(String path) async {
  final info = await _channel.invokeMapMethod<String, Object?>('open', {
    'path': path,
  });
  if (info!['noSound'] == true) throw const NoSoundException();
  return _ChannelAudioSource(
    info['id']! as int,
    info['samples']! as int,
  );
}

final class _ChannelAudioSource implements AudioSource {
  _ChannelAudioSource(this._id, this._samples);

  final int _id;
  final int _samples;

  @override
  Duration get duration =>
      Duration(microseconds: _samples * 1000000 ~/ audioSampleRate);

  @override
  Future<Float32List> read(Duration start, Duration length) async {
    int index(Duration d) => d.inMicroseconds * audioSampleRate ~/ 1000000;
    final from = index(start).clamp(0, _samples);
    final to = index(start + length).clamp(from, _samples);
    // 16 bit little endian samples.
    final bytes = await _channel.invokeMethod<Uint8List>('read', {
      'id': _id,
      'from': from,
      'count': to - from,
    });
    final data = ByteData.sublistView(bytes!);
    final out = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = data.getInt16(i * 2, Endian.little) / 32768;
    }
    return out;
  }

  @override
  Future<void> close() => _channel.invokeMethod<void>('close', {'id': _id});
}
