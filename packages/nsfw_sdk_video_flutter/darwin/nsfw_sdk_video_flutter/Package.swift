// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "nsfw_sdk_video_flutter",
  platforms: [
    .iOS("16.0"),
    .macOS("13.0"),
  ],
  products: [
    .library(name: "nsfw-sdk-video-flutter", targets: ["nsfw_sdk_video_flutter"])
  ],
  dependencies: [
    .package(name: "FlutterFramework", path: "../FlutterFramework")
  ],
  targets: [
    .target(
      name: "nsfw_sdk_video_flutter",
      dependencies: [
        .product(name: "FlutterFramework", package: "FlutterFramework")
      ]
    )
  ]
)
