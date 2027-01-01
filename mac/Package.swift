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
    // The settings file. It knows nothing about what the settings mean.
    .target(name: "SettingsStorage"),
    // Stands between the modules, the core and the actions.
    .target(name: "Host", dependencies: ["InputCore", "SettingsStorage"]),
    // What a module hands to the app: itself, its settings and its page.
    .target(name: "ModuleKit", dependencies: ["Host", "InputCore", "SettingsStorage", "Actions"]),
    .target(
      name: "TrackpadModule",
      dependencies: ["ModuleKit", "Host", "InputCore", "SettingsStorage", "Actions"],
      path: "Sources/Modules/Trackpad"),
    .target(
      name: "MouseModule", dependencies: ["ModuleKit", "Host", "SettingsStorage"],
      path: "Sources/Modules/Mouse"),
    .target(
      name: "KeyboardModule",
      dependencies: ["ModuleKit", "Host", "InputCore", "SettingsStorage", "Actions"],
      path: "Sources/Modules/Keyboard"),
    // Reads the settings of MacGesture, for the first start.
    .target(
      name: "OldApp", dependencies: ["TrackpadModule", "InputCore", "Actions"]),
    // The one place that scroll events go through.
    .target(name: "ScrollGate", dependencies: ["Host", "InputCore"]),
    // Keys, clicks, clipboard, links.
    .target(name: "Actions", dependencies: ["InputCore"]),
    // The menu bar app. The only place that puts the parts together.
    .executableTarget(
      name: "InputManager",
      dependencies: [
        "Host", "ModuleKit", "TrackpadModule", "MouseModule", "KeyboardModule", "OldApp",
        "SettingsStorage", "ScrollGate", "Actions", "InputCore",
      ],
      path: "Sources/App"),

    // For developers only. The app never contains any of it.
    .target(
      name: "DeveloperKit",
      dependencies: [
        "Host", "TrackpadModule", "MouseModule", "KeyboardModule", "ScrollGate", "Actions",
        "InputCore", "OldApp", "SettingsStorage",
      ],
      path: "Developer/Kit"),
    .executableTarget(
      name: "list-actions-through-host", dependencies: ["DeveloperKit", "Host", "InputCore"],
      path: "Developer/ListActions"),
    .executableTarget(
      name: "measure-scrolling",
      dependencies: ["DeveloperKit", "Host", "ScrollGate", "Actions", "InputCore"],
      path: "Developer/MeasureScrolling"),
    .executableTarget(
      name: "unattended-run",
      dependencies: [
        "DeveloperKit", "Host", "TrackpadModule", "MouseModule", "ScrollGate", "Actions",
        "InputCore",
      ],
      path: "Developer/UnattendedRun", exclude: ["touches.jsonl"]),

    .testTarget(name: "InputCoreTests", dependencies: ["InputCore"]),
    .testTarget(name: "SettingsStorageTests", dependencies: ["SettingsStorage"]),
    .testTarget(
      name: "HostTests", dependencies: ["Host", "DeveloperKit", "InputCore", "SettingsStorage"]),
    .testTarget(name: "ActionsTests", dependencies: ["Actions", "InputCore"]),
    .testTarget(
      name: "TrackpadModuleTests",
      dependencies: [
        "TrackpadModule", "DeveloperKit", "Host", "InputCore", "Actions", "SettingsStorage",
      ]),
    .testTarget(
      name: "OldAppTests", dependencies: ["OldApp", "TrackpadModule", "InputCore", "Actions"]),
    .testTarget(name: "MouseModuleTests", dependencies: ["MouseModule", "Host"]),
    .testTarget(
      name: "KeyboardModuleTests",
      dependencies: [
        "KeyboardModule", "DeveloperKit", "Host", "InputCore", "SettingsStorage", "ModuleKit",
      ]),
    .testTarget(
      name: "ScrollGateTests",
      dependencies: ["ScrollGate", "MouseModule", "DeveloperKit", "Host", "Actions", "InputCore"]),
    .testTarget(
      name: "AppTests",
      dependencies: [
        "InputManager", "ModuleKit", "TrackpadModule", "MouseModule", "KeyboardModule", "OldApp",
        "SettingsStorage", "DeveloperKit", "Host", "InputCore", "Actions", "ScrollGate",
      ]),
    .testTarget(
      name: "UnattendedRunTests",
      dependencies: ["unattended-run", "DeveloperKit", "ScrollGate", "Actions", "InputCore"]),
  ]
)
