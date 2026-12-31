// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "VoiceBuddy",
    defaultLocalization: "en",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "VoiceBuddy", targets: ["VoiceBuddyApp"])],
    dependencies: [
        // Includes project-specific chat-template fixes beyond v0.0.31 (with Cohere Transcribe 2 support).
        // Review the fork changes before replacing this revision with a release tag.
        .package(url: "https://github.com/zfdang/speech-swift.git", revision: "87717cfba742685136b1c1c6d6accc4fa63db906"),
        .package(url: "https://github.com/sindresorhus/LaunchAtLogin.git", from: "5.0.2"),
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts.git", from: "3.1.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle.git", from: "2.10.1"),
        .package(url: "https://github.com/xzjh/chinese-itn-swift.git", from: "0.3.0")
    ],
    targets: [
        .target(
            name: "VoiceBuddyCore",
            dependencies: [
                .product(name: "ChineseITN", package: "chinese-itn-swift")
            ]
        ),
        .executableTarget(
            name: "VoiceBuddyApp",
            dependencies: [
                "VoiceBuddyCore",
                .product(name: "AudioCommon", package: "speech-swift"),
                .product(name: "CohereTranscribeASR", package: "speech-swift"),
                .product(name: "Qwen3ASR", package: "speech-swift"),
                .product(name: "WhisperASR", package: "speech-swift"),
                .product(name: "SpeechVAD", package: "speech-swift"),
                .product(name: "Qwen3Chat", package: "speech-swift"),
                .product(name: "LaunchAtLogin", package: "LaunchAtLogin"),
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
                .product(name: "Sparkle", package: "Sparkle")
            ],
            exclude: ["Resources"],
            resources: [.process("Localization/Localizable.xcstrings")]
        ),
        .testTarget(name: "VoiceBuddyCoreTests", dependencies: ["VoiceBuddyCore", .product(name: "Qwen3ASR", package: "speech-swift"), .product(name: "SpeechVAD", package: "speech-swift"), .product(name: "Qwen3Chat", package: "speech-swift")]),
        .testTarget(name: "VoiceBuddyAppTests", dependencies: ["VoiceBuddyApp"])
    ]
)
