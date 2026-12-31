// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "InputManager",
  platforms: [.macOS("27.0")],
  targets: [
    // The C header of the Rust core.
    .systemLibrary(name: "CInputCore"),
    // The Rust core, as the rest of the app sees it.
    .target(
      name: "InputCore",
      dependencies: ["CInputCore"],
      linkerSettings: [
        .unsafeFlags([Context.packageDirectory + "/../core/target/release/libinput_core.a"])
      ]
    ),
    .testTarget(name: "InputCoreTests", dependencies: ["InputCore"]),
  ]
)
