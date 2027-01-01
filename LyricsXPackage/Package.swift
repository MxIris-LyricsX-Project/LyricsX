// swift-tools-version:6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription
import Foundation

func envEnable(_ key: String, default defaultValue: Bool = false) -> Bool {
    guard let value = Context.environment[key] else {
        return defaultValue
    }
    if value == "1" {
        return true
    } else if value == "0" {
        return false
    } else {
        return defaultValue
    }
}

let useLocalDependency = envEnable("LYRICSX_USE_LOCAL_DEPENDENCY", default: false)

extension Package.Dependency {
    enum LocalSearchPath {
        case package(path: String, isRelative: Bool, isEnabled: Bool)
    }

    static func package(local localSearchPaths: LocalSearchPath..., remote: Package.Dependency) -> Package.Dependency {
        let currentFilePath = #filePath
        let isClonedDependency = currentFilePath.contains("/checkouts/") ||
            currentFilePath.contains("/SourcePackages/") ||
            currentFilePath.contains("/.build/")

        if isClonedDependency {
            return remote
        }
        for local in localSearchPaths {
            switch local {
            case .package(let path, let isRelative, let isEnabled):
                guard isEnabled else { continue }
                let url = if isRelative {
                    URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: #filePath))
                } else {
                    URL(fileURLWithPath: path)
                }

                if FileManager.default.fileExists(atPath: url.path) {
                    return .package(path: url.path)
                }
            }
        }
        return remote
    }
}

let package = Package(
    name: "LyricsXPackage",
    platforms: [.macOS(.v14)],
    products: [
        .library(
            name: "LyricsFoundation",
            targets: ["LyricsFoundation"]
        ),
        .library(
            name: "LyricsAppleMusicUI",
            targets: ["LyricsAppleMusicUI"]
        ),
        .library(
            name: "LyricsWidgetShared",
            targets: ["LyricsWidgetShared"]
        ),
        .library(
            name: "LyricsSettings",
            targets: ["LyricsSettings"]
        ),
        .library(
            name: "LyricsUtilities",
            targets: ["LyricsUtilities"]
        ),
        .library(
            name: "LyricsAppCore",
            targets: ["LyricsAppCore"]
        ),
        .library(
            name: "LyricsQuickLook",
            targets: ["LyricsQuickLook"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/MxIris-LyricsX-Project/GenericID",
            from: "1.8.0"
        ),
        .package(
            url: "https://github.com/MxIris-Library-Forks/SwiftCF",
            from: "0.2.2"
        ),
        .package(
            local: .package(
                path: "../../LyricsKit",
                isRelative: true,
                isEnabled: useLocalDependency
            ),
            remote: .package(
                url: "https://github.com/MxIris-LyricsX-Project/LyricsKit",
                exact: "2.0.1"
            )
        ),
        .package(
            local: .package(
                path: "../../MusicPlayer",
                isRelative: true,
                isEnabled: useLocalDependency
            ),
            remote: .package(
                url: "https://github.com/MxIris-LyricsX-Project/MusicPlayer",
                exact: "1.13.0"
            )
        ),
        .package(
            url: "https://github.com/Mx-Iris/FrameworkToolbox",
            // 0.12.0 and 0.13.0 expand @Loggable to `Logger.disabled`, which
            // dyld cannot find below the 26.4 releases: the app dies at launch.
            from: "0.14.0"
        ),
        .package(
            url: "https://github.com/Mx-Iris/UIFoundation",
            // 0.42.0 is the first release with PlaybackSlider; 0.54.0 the first
            // with the settings window's toolbar style, which the classic
            // settings window uses; 0.55.0 the first whose untinted plain
            // symbols take the sidebar's tint, which the sidebar pages use;
            // 0.58.0 the first with WindowLifecycleController, which gives the
            // app its Dock icon while a window is open.
            from: "0.58.0",
            // AppleInternal: the panel's scrubber, PlaybackSlider, draws
            // Music's colours with plus-lighter blending, a private Core
            // Animation filter that UIFoundation compiles in only under this
            // trait. Settings: UIFoundationSettings (PersistentSettings and
            // its store) is compiled only under this trait.
            traits: ["AppleInternal", "Settings"]
        ),
        .package(
            url: "https://github.com/pointfreeco/swift-dependencies",
            from: "1.17.0"
        ),
        .package(
            url: "https://github.com/SwiftyLab/MetaCodable",
            from: "1.6.0"
        ),
        .package(
            url: "https://github.com/Lakr233/MSDisplayLink",
            // 2.2.1 has DisplayLinkFrameRateRange, which the search panel's
            // preview asks its display link for.
            from: "2.2.1"
        ),
    ],
    targets: [
        .target(
            name: "LyricsUtilities",
            dependencies: [
                "LyricsPolicies",
                .product(name: "SwiftCF", package: "SwiftCF"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "LyricsAppCore",
            dependencies: [
                "LyricsUtilities",
                "LyricsFoundation",
                "LyricsSettings",
                "LyricsWidgetShared",
                .product(name: "MusicPlayer", package: "MusicPlayer"),
                .product(name: "GenericID", package: "GenericID"),
                .product(name: "Dependencies", package: "swift-dependencies"),
                .product(name: "OSToolbox", package: "FrameworkToolbox"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "LyricsPolicies",
            dependencies: [
                .product(name: "LyricsKit", package: "LyricsKit"),
                .product(name: "MusicPlayer", package: "MusicPlayer"),
                .product(name: "OSToolbox", package: "FrameworkToolbox"),
            ]
        ),
        .target(
            name: "LyricsTranslation",
            dependencies: [
                .product(name: "LyricsKit", package: "LyricsKit"),
            ]
        ),
        .target(
            name: "LyricsUI",
            dependencies: [
                "LyricsPolicies",
                .product(name: "OSToolbox", package: "FrameworkToolbox"),
            ]
        ),
        .target(
            name: "LyricsFoundation",
            dependencies: [
                "LyricsPolicies",
                "LyricsTranslation",
                "LyricsUI",
                .product(name: "LyricsKit", package: "LyricsKit"),
                .product(name: "FoundationToolbox", package: "FrameworkToolbox"),
            ]
        ),
        .target(
            name: "LyricsSettings",
            dependencies: [
                .product(name: "UIFoundationSettings", package: "UIFoundation"),
                .product(name: "Dependencies", package: "swift-dependencies"),
                .product(name: "DependenciesMacros", package: "swift-dependencies"),
                .product(name: "MetaCodable", package: "MetaCodable"),
                .product(name: "OSToolbox", package: "FrameworkToolbox"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "LyricsAppCoreTests",
            dependencies: [
                "LyricsAppCore",
                "LyricsUtilities",
                "LyricsSettings",
                "LyricsFoundation",
                "LyricsWidgetShared",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "LyricsSettingsTests",
            dependencies: [
                "LyricsSettings",
                // For the tests that meet LyricsFoundation's types: the
                // rules both modules keep a copy of, checked to agree (the
                // translation engine, language tags, saving locations), the
                // Lyrics Sources page's list and ordering mode, the status
                // menu's MenuItemSwitch and the Search Lyrics panel's layout.
                // LyricsSettings itself does not depend on it.
                "LyricsFoundation",
            ],
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "LyricsWidgetShared",
            dependencies: [
                .product(name: "FoundationToolbox", package: "FrameworkToolbox"),
            ]
        ),
        .target(
            name: "LyricsQuickLook",
            dependencies: [
                // For the rule that picks which translation to show. The
                // extension stays off LyricsPolicies and LyricsAppCore, which
                // bring the music players with them.
                "LyricsTranslation",
                .product(name: "LyricsKit", package: "LyricsKit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "LyricsAppleMusicUI",
            dependencies: [
                "LyricsPolicies",
                .product(name: "LyricsKit", package: "LyricsKit"),
                .product(name: "MusicPlayer", package: "MusicPlayer"),
                .product(name: "OSToolbox", package: "FrameworkToolbox"),
                .product(name: "UIFoundation", package: "UIFoundation"),
                .product(name: "MSDisplayLink", package: "MSDisplayLink"),
            ],
            resources: [
                .process("ArtworkGradientShaders.metal"),
            ],
            swiftSettings: [
                // The sources moved here verbatim from the app target, which
                // builds with SWIFT_VERSION 5 — this keeps them compiling
                // identically instead of also taking on a strict-concurrency
                // migration in the same change.
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "LyricsAppleMusicUITests",
            dependencies: [
                "LyricsAppleMusicUI",
                "LyricsUI",
                .product(name: "LyricsKit", package: "LyricsKit"),
                .product(name: "UIFoundation", package: "UIFoundation"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "LyricsFoundationTests",
            dependencies: [
                "LyricsPolicies",
                "LyricsTranslation",
                "LyricsUI",
                "LyricsFoundation",
            ]
        ),
        .testTarget(
            name: "LyricsWidgetSharedTests",
            dependencies: ["LyricsWidgetShared"]
        ),
        .testTarget(
            name: "LyricsQuickLookTests",
            dependencies: ["LyricsQuickLook"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "StatusItemProbeSupport",
            dependencies: [
                "LyricsUI",
                "LyricsPolicies",
                .product(name: "LyricsKit", package: "LyricsKit"),
            ],
            path: "Tests/StatusItemProbeSupport"
        ),
        .executableTarget(
            name: "StatusItemProbeHost",
            dependencies: [
                "StatusItemProbeSupport",
                "LyricsUI",
                "LyricsPolicies",
                .product(name: "LyricsKit", package: "LyricsKit"),
            ],
            path: "Tests/StatusItemProbeHost"
        ),
        .testTarget(
            name: "MenuBarLyricsTests",
            dependencies: [
                "StatusItemProbeSupport",
                "StatusItemProbeHost",
            ]
        ),
    ]
)
