import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var themeChannel: FlutterMethodChannel?
  private var themeObservation: NSKeyValueObservation?

  private static func isSystemDark() -> Bool {
    let match = NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
    return match == .darkAqua
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 1280, height: 720))
    self.contentMinSize = NSSize(width: 900, height: 600)
    self.center()

    let registrar = flutterViewController.registrar(forPlugin: "HettatWindowTheme")
    let channel = FlutterMethodChannel(
      name: "hettat/window_theme",
      binaryMessenger: registrar.messenger
    )
    self.themeChannel = channel

    channel.setMethodCallHandler { [weak self] (call, result) in
      switch call.method {
      case "setDarkTheme":
        if let isDark = call.arguments as? Bool {
          self?.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        } else {
          // ThemeMode.system: clear explicit override so NSWindow & FlutterViewController
          // inherit NSApplication.shared.effectiveAppearance natively.
          self?.appearance = nil
        }
        result(nil)
      case "getSystemDarkMode":
        result(Self.isSystemDark())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // Observe NSApplication.effectiveAppearance via KVO so callbacks fire after
    // AppKit updates the effective appearance (including scheduled Auto switches).
    self.themeObservation = NSApplication.shared.observe(
      \.effectiveAppearance,
      options: [.new]
    ) { [weak self] _, _ in
      DispatchQueue.main.async {
        self?.themeChannel?.invokeMethod("onSystemThemeChanged", arguments: Self.isSystemDark())
      }
    }

    // Wire the macOS Application menu "Settings…" (Cmd+,) item once nib setup finishes.
    DispatchQueue.main.async { [weak self] in
      guard let self = self,
            let appMenu = NSApplication.shared.mainMenu?.items.first?.submenu,
            let settingsItem = appMenu.items.first(where: { $0.keyEquivalent == "," }) else {
        return
      }
      settingsItem.title = "Settings…"
      settingsItem.target = self
      settingsItem.action = #selector(self.handleOpenSettingsMenu(_:))
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  @objc private func handleOpenSettingsMenu(_ sender: Any?) {
    themeChannel?.invokeMethod("openSettings", arguments: nil)
  }

  deinit {
    themeObservation?.invalidate()
  }
}
