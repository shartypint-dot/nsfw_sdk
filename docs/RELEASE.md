# Release checklist

Publishing only with Khalid's permission. A published version cannot be removed.

1. All items under "Publish se pehle" in `PENDING.md` are done.
2. `tool/release_check.sh` shows PASS everywhere; read the dry run warnings.
3. Check the package names are still free on pub.dev.
4. Public GitHub repository; add `repository:` to every `pubspec.yaml`.
5. Set versions and `CHANGELOG.md`. Start with 0.1.0, not 1.0.0, until it has
   run on real devices.
6. Remove `publish_to: none` and `dependency_overrides`.
7. Publish in this order: core, text_ml, image, video, audio, then
   text_onnx, image_onnx, video_flutter, audio_flutter, nsfw_sdk.
8. Tag the commit (`v0.1.0`) and push.
