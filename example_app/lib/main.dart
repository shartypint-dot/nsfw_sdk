import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:nsfw_sdk/nsfw_sdk.dart';
import 'package:nsfw_sdk_audio_flutter/nsfw_sdk_audio_flutter.dart'
    show SherpaTranscriber, WhisperModelFiles, openAudio;
import 'package:nsfw_sdk_image_onnx/nsfw_sdk_image_onnx.dart'
    show OnnxImageModel, prepareInBackground, preparePixelsInBackground;
import 'package:nsfw_sdk_video_flutter/nsfw_sdk_video_flutter.dart'
    show openVideo;

void main() =>
    runApp(const MaterialApp(title: 'nsfw_sdk example', home: ExamplePage()));

/// Text, image, video and audio checks in one screen.
class ExamplePage extends StatefulWidget {
  /// Creates the page.
  const ExamplePage({super.key});

  @override
  State<ExamplePage> createState() => _ExamplePageState();
}

class _ExamplePageState extends State<ExamplePage> {
  final _text = TextEditingController();
  final _imageHash = TextEditingController();
  ImageSupport? _images;
  SpeechSupport? _speech;
  OnnxImageModel? _imageModel;
  SherpaTranscriber? _transcriber;
  var _output = '';
  var _busy = false;

  NsfwGuard get _guard => NsfwGuard(
        images: _images,
        video: VideoSupport(openVideo),
        speech: _speech,
      );

  @override
  void dispose() {
    _text.dispose();
    _imageHash.dispose();
    _imageModel?.close();
    _transcriber?.close();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _output = 'Working...';
    });
    String result;
    try {
      result = await work();
    } catch (e) {
      result = 'Failed: $e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _output = result;
    });
  }

  String _show(ModerationReport report) => [
        'Verdict: ${report.verdict.name}',
        if (report.error != null) 'Problem: ${report.error!.message}',
        for (final f in report.findings)
          '${f.category.name} ${f.score.toStringAsFixed(2)}'
              '${f.timeRange == null ? '' : ' at ${f.timeRange!.start}'}',
        ...report.notes,
      ].join('\n');

  Future<String> _check(ModerationInput input) async => _show(
        await _guard.check(
          input,
          onProgress: (p) {
            if (mounted) setState(() => _output = '${(p * 100).round()} %');
          },
        ),
      );

  Future<void> _pickAndCheck(
    Future<ModerationInput> Function(XFile file) input,
  ) =>
      _run(() async {
        final file = await openFile();
        if (file == null) return 'No file chosen.';
        return _check(await input(file));
      });

  // Opens a file with the native decoders, without any model.
  Future<void> _testDecoders() => _run(() async {
        final file = await openFile();
        if (file == null) return 'No file chosen.';
        final lines = <String>[];
        try {
          final video = await openVideo(file.path);
          final frame = await video.frameAt(Duration.zero);
          lines.add('Video: ${video.duration}, ${frame.width}x${frame.height}');
          await video.close();
        } catch (e) {
          lines.add('Video: could not be read');
        }
        try {
          final audio = await openAudio(file.path);
          lines.add('Sound: ${audio.duration}');
          await audio.close();
        } on NoSoundException {
          lines.add('Sound: no sound track');
        } catch (e) {
          lines.add('Sound: could not be read');
        }
        return lines.join('\n');
      });

  // Pick image_int8.onnx made by tools/image_model/convert.py and paste its
  // SHA-256 from manifest.json.
  Future<void> _loadImageModel() => _run(() async {
        final file = await openFile();
        if (file == null) return 'No file chosen.';
        final model = await OnnxImageModel.load(
          File(file.path),
          sha256: _imageHash.text.trim(),
        );
        await _imageModel?.close();
        _imageModel = model;
        _images = ImageSupport(
          model,
          preparer: prepareInBackground,
          pixelPreparer: preparePixelsInBackground,
        );
        return 'Image model loaded.';
      });

  // Pick the three files of sherpa-onnx-whisper-tiny together.
  Future<void> _loadSpeechModel() => _run(() async {
        final files = await openFiles();
        String path(String end) => files
            .firstWhere(
              (f) => f.name.endsWith(end),
              orElse: () => throw StateError('choose the file ending in $end'),
            )
            .path;
        final transcriber = await SherpaTranscriber.load(
          WhisperModelFiles(
            encoder: path('encoder.int8.onnx'),
            encoderSha256:
                'd24fb083ae3b1041fc24e97971d60e280c9342201fbb67b0ab428a8b4a51a434',
            decoder: path('decoder.int8.onnx'),
            decoderSha256:
                'd2fece8dd42771f1df975c6c0445770d0c292bf7547c2cae04a6c0cc57540925',
            tokens: path('tokens.txt'),
            tokensSha256:
                'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126',
          ),
        );
        await _transcriber?.close();
        _transcriber = transcriber;
        _speech = SpeechSupport(transcriber, openAudio);
        return 'Speech model loaded.';
      });

  Widget _button(String label, Future<void> Function() action) =>
      FilledButton(onPressed: _busy ? null : action, child: Text(label));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('nsfw_sdk example')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _text,
              decoration: const InputDecoration(labelText: 'Text to check'),
            ),
            const SizedBox(height: 8),
            _button(
              'Check text',
              () => _run(() => _check(ModerationInput.text(_text.text))),
            ),
            const Divider(height: 32),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _button(
                  'Check image',
                  () => _pickAndCheck(
                    (f) async => ModerationInput.image(await f.readAsBytes()),
                  ),
                ),
                _button(
                  'Check video',
                  () =>
                      _pickAndCheck((f) async => ModerationInput.video(f.path)),
                ),
                _button(
                  'Check audio',
                  () =>
                      _pickAndCheck((f) async => ModerationInput.audio(f.path)),
                ),
                _button('Test decoders', _testDecoders),
              ],
            ),
            const Divider(height: 32),
            TextField(
              controller: _imageHash,
              decoration:
                  const InputDecoration(labelText: 'Image model SHA-256'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _button('Load image model', _loadImageModel),
                _button('Load speech model', _loadSpeechModel),
              ],
            ),
            const Divider(height: 32),
            SelectableText(_output),
          ],
        ),
      );
}
