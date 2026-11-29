// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacAudioFocus",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacAudioFocus", targets: ["MacAudioFocus"])
    ],
    targets: [
        .target(
            name: "MediaRemoteBridge",
            path: "Sources/MediaRemoteBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("CoreAudio")
            ]
        ),
        .executableTarget(
            name: "MacAudioFocus",
            dependencies: ["MediaRemoteBridge"],
            path: "Sources/MacAudioFocus",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Carbon"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("Foundation")
            ]
        )
    ]
)
