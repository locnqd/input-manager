import AppKit
import SettingsStorage

private func end(_ reason: String) -> Never {
  FileHandle.standardError.write(Data("\(reason)\n".utf8))
  exit(1)
}

let options: LaunchOptions
do {
  options = try LaunchOptions(CommandLine.arguments)
} catch {
  end("Name the folder: --settings-folder FOLDER")
}

let app = NSApplication.shared
// Only the menu bar: no icon in the Dock.
app.setActivationPolicy(.accessory)

// Before anything looks at the settings.
guard let lock = FolderLock(folder: options.settingsFolder) else {
  let reason = "Input Manager is open already. Look for its icon in the menu bar."
  if !options.isTrial {
    let alert = NSAlert()
    alert.messageText = "Input Manager is open already"
    alert.informativeText = "Look for its icon in the menu bar. This second copy quits now."
    app.activate()
    alert.runModal()
  }
  end(reason)
}

let delegate = AppDelegate(options)
app.delegate = delegate
withExtendedLifetime(lock) { app.run() }
