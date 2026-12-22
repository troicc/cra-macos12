// swift-tools-version:5.10
import PackageDescription

// The macOS 12 port builds on CEF 150, the last Chromium that runs on Monterey (docs/macos12.md). Upstream builds on
// Chrome's own framework, which needs macOS 14, and dropped CEF on 17 Dec 2026; the CEF bridge lives on here.
//
// CEF (Chromium Embedded Framework) lives in vendor/cef, fetched by the workflow or scripts/fetch-cef.sh, with its
// C++ wrapper built by CMake into vendor/cef/build/libcef_dll_wrapper.
let cefRoot = Context.environment["CRA_CEF_DIR"] ?? "\(Context.packageDirectory)/vendor/cef"

// Same flags CEF uses for its own wrapper (vendor/cef/cmake/cef_variables.cmake),
// so the ABI of the wrapper classes matches.
let cefCXXFlags: [String] = [
    "-fno-exceptions", "-fno-rtti", "-fno-threadsafe-statics",
    "-fobjc-call-cxx-cdtors", "-fno-strict-aliasing",
    "-Wno-unused-parameter", "-Wno-deprecated-declarations",
    "-I", cefRoot,
]

let cefLinkerFlags: [String] = [
    "-L\(cefRoot)/build/libcef_dll_wrapper",
]

// Sparkle, the updater framework Arc ships, lives in vendor/sparkle (scripts/fetch-sparkle.sh);
// scripts/build.sh copies Sparkle.framework into Cra.app/Contents/Frameworks.
let sparkleRoot = "\(Context.packageDirectory)/vendor/sparkle"

let packageTargets: [Target] = [
    .executableTarget(name: "CraPluginHost", path: "Sources/CraPluginHost",
                      linkerSettings: [.linkedFramework("JavaScriptCore")]),
    // Objective-C++ bridge between Swift and CEF, under the header upstream's engine has (include/CraEngine.h).
    .target(
        name: "CraEngine",
        path: "Sources/CraEngine",
        exclude: ["ChromiumEngine.m"],
        publicHeadersPath: "include",
        cxxSettings: [.unsafeFlags(cefCXXFlags + ["-fobjc-arc"])],
        linkerSettings: [
            // Cra links the framework at launch, like the helpers (Sources/CraHelper/main.cc).
            .unsafeFlags(cefLinkerFlags + ["-F", "\(cefRoot)/Release", "-Xlinker", "-needed_framework",
                                           "-Xlinker", "Chromium Embedded Framework"]),
            .linkedLibrary("cef_dll_wrapper"),
            .linkedFramework("AppKit"),
            .linkedFramework("IOSurface"),
        ]
    ),
    // Subprocess executable (renderer, GPU, utility...). Bundled five
    // times as "Cra Helper*.app" inside Cra.app/Contents/Frameworks.
    .executableTarget(
        name: "CraHelper",
        path: "Sources/CraHelper",
        exclude: ["ChromiumEmbeddedFramework.tbd"],
        cxxSettings: [.unsafeFlags(cefCXXFlags)],
        linkerSettings: [
            // The framework is a launch-time dependency, not a dlopen (main.cc says why).
            .unsafeFlags(cefLinkerFlags + ["-Xlinker", "-needed_library", "-Xlinker",
                "\(Context.packageDirectory)/Sources/CraHelper/ChromiumEmbeddedFramework.tbd"]),
            .linkedLibrary("cef_dll_wrapper"),
            .linkedFramework("AppKit"),
            .linkedFramework("IOSurface"),
        ]
    ),
    // Dock tile plug-in: keeps the icon picked in Settings after Cra quits.
    .target(
        name: "CraDockTile",
        path: "Sources/CraDockTile",
        linkerSettings: [.linkedFramework("AppKit")]
    ),
    // The browser itself: AppKit window, SwiftUI sidebar and command bar.
    .executableTarget(
        name: "Cra",
        dependencies: [
            "CraEngine",
            .product(name: "CraCore", package: "CraCore"),
            .product(name: "Perception", package: "swift-perception"),
        ],
        path: "Sources/Cra",
        swiftSettings: [.unsafeFlags(["-F", sparkleRoot]), .unsafeFlags(["-Onone"], .when(configuration: .debug))],
        linkerSettings: [.unsafeFlags(["-F", sparkleRoot, "-Xlinker", "-weak_framework", "-Xlinker", "Sparkle",
                                       "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
    ),
]

let package = Package(
    name: "Cra",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "Cra", targets: ["Cra"]),
        .executable(name: "CraHelper", targets: ["CraHelper"]),
        .executable(name: "CraPluginHost", targets: ["CraPluginHost"]),
        // Loaded by the Dock, not by Cra; scripts/build.sh wraps it in
        // Cra.app/Contents/PlugIns/CraDockTile.docktileplugin.
        .library(name: "CraDockTile", type: .dynamic, targets: ["CraDockTile"]),
    ],
    dependencies: [
        // Models and decisions that need no AppKit or CEF, with tests that run without vendor/cef.
        .package(path: "Packages/CraCore"),
        .package(url: "https://github.com/pointfreeco/swift-perception", from: "1.3.5"),
    ],
    targets: packageTargets,
    swiftLanguageVersions: [.v5],
    cxxLanguageStandard: .cxx20
)
