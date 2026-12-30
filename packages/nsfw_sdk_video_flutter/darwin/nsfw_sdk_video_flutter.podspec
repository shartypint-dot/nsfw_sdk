Pod::Spec.new do |s|
  s.name             = 'nsfw_sdk_video_flutter'
  s.version          = '0.1.0'
  s.summary          = 'Video frames for nsfw_sdk_video.'
  s.description      = 'Extracts video frames with AVFoundation.'
  s.homepage         = 'https://pub.dev/packages/nsfw_sdk_video_flutter'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'nsfw_sdk' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'nsfw_sdk_video_flutter/Sources/**/*.swift'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '16.0'
  s.osx.deployment_target = '13.0'
  s.swift_version    = '5.0'
end
