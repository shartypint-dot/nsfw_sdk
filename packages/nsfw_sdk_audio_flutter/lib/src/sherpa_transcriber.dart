import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// The files of a multilingual Whisper model in sherpa-onnx form, each with
/// the SHA-256 it must have.
final class WhisperModelFiles {
  /// Creates a description of downloaded model files.
  const WhisperModelFiles({
    required this.encoder,
    required this.encoderSha256,
    required this.decoder,
    required this.decoderSha256,
    required this.tokens,
    required this.tokensSha256,
  });

  /// Path of the encoder ONNX file.
  final String encoder;

  /// Expected hash of [encoder], in hex.
  final String encoderSha256;

  /// Path of the decoder ONNX file.
  final String decoder;

  /// Expected hash of [decoder], in hex.
  final String decoderSha256;

  /// Path of the tokens text file.
  final String tokens;

  /// Expected hash of [tokens], in hex.
  final String tokensSha256;
}

/// Whisper speech recognition on the device, in its own isolate.
final class SherpaTranscriber implements Transcriber {
  SherpaTranscriber._(this._isolate, this._requests);

  final Isolate _isolate;
  final SendPort _requests;
  final _waiting = <Completer<Object?>>{};
  var _closed = false;

  /// Verifies [files] and loads them. Throws a [StateError] if a file does not
  /// match its hash or cannot be loaded.
  ///
  /// [libraryDirectory] is only needed where the sherpa-onnx libraries are not
  /// bundled with the app, such as in a command line program.
  static Future<SherpaTranscriber> load(
    WhisperModelFiles files, {
    int threads = 2,
    String? libraryDirectory,
  }) async {
    await _verify(files.encoder, files.encoderSha256);
    await _verify(files.decoder, files.decoderSha256);
    await _verify(files.tokens, files.tokensSha256);

    final ready = ReceivePort();
    final isolate = await Isolate.spawn(
      _worker,
      (
        ready.sendPort,
        files.encoder,
        files.decoder,
        files.tokens,
        threads,
        libraryDirectory,
      ),
      onExit: ready.sendPort,
    );
    final messages = StreamIterator<Object?>(ready);
    await messages.moveNext();
    final first = messages.current;
    await messages.cancel();
    if (first is! SendPort) {
      isolate.kill();
      throw StateError('the speech model could not be loaded');
    }
    return SherpaTranscriber._(isolate, first);
  }

  static Future<void> _verify(String path, String expected) async {
    final file = File(path);
    if (!file.existsSync()) throw StateError('a model file is missing');
    final actual = await sha256.bind(file.openRead()).first;
    if ('$actual' != expected.toLowerCase()) {
      throw StateError('a model file does not match its SHA-256');
    }
  }

  @override
  Future<Transcript> transcribe(Float32List samples, {String? language}) async {
    if (_closed) throw StateError('the transcriber is closed');
    final reply = ReceivePort();
    final answer = Completer<Object?>();
    _waiting.add(answer);
    final subscription = reply.listen((message) {
      if (!answer.isCompleted) answer.complete(message);
    });
    try {
      _requests.send((reply.sendPort, samples, language ?? ''));
      final message = await answer.future;
      if (message is (String, String)) {
        final (text, detected) = message;
        return Transcript(
          text,
          language: detected.replaceAll(RegExp('[<|>]'), ''),
        );
      }
      throw StateError('speech recognition failed');
    } finally {
      _waiting.remove(answer);
      await subscription.cancel();
      reply.close();
    }
  }

  /// Unloads the model. Work that has not finished fails.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final waiting in _waiting.toList()) {
      if (!waiting.isCompleted) waiting.complete(null);
    }
    // The worker frees the native memory and then ends by itself.
    _requests.send(null);
  }

  /// Stops the worker at once, for a recognition that hangs.
  void kill() {
    unawaited(close());
    _isolate.kill(priority: Isolate.immediate);
  }
}

Future<void> _worker(
  (SendPort, String, String, String, int, String?) setup,
) async {
  final (ready, encoder, decoder, tokens, threads, libraries) = setup;
  sherpa.initBindings(libraries);
  final recognizer = sherpa.OfflineRecognizer(
    sherpa.OfflineRecognizerConfig(
      model: sherpa.OfflineModelConfig(
        whisper: sherpa.OfflineWhisperModelConfig(
          encoder: encoder,
          decoder: decoder,
        ),
        tokens: tokens,
        modelType: 'whisper',
        numThreads: threads,
        debug: false,
      ),
    ),
  );
  final requests = ReceivePort();
  ready.send(requests.sendPort);

  await for (final message in requests) {
    if (message is! (SendPort, Float32List, String)) break;
    final (reply, samples, language) = message;
    try {
      final stream = recognizer.createStream();
      try {
        // An empty language means: detect it.
        if (language.isNotEmpty) {
          stream.setOption(key: 'language', value: language);
        }
        // The default limits cut long text off, mostly in scripts that need
        // many tokens per word, such as Hindi and Urdu. -1: all the model has.
        stream.setOption(key: 'max_tokens_per_second', value: '30');
        stream.setOption(key: 'max_context_tokens', value: '-1');
        stream.acceptWaveform(samples: samples, sampleRate: audioSampleRate);
        recognizer.decode(stream);
        final result = recognizer.getResult(stream);
        // The model stops near 440 tokens: then part of the speech is missing.
        reply.send(
          result.tokens.length >= 430 ? false : (result.text, result.lang),
        );
      } finally {
        stream.free();
      }
    } catch (_) {
      // Nothing of the content goes into the message.
      reply.send(false);
    }
  }
  requests.close();
  recognizer.free();
}
