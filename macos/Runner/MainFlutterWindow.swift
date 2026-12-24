import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var themeChannel: FlutterMethodChannel?
  private var themeObserver: NSObjectProtocol?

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
        }
        result(nil)
      case "getSystemDarkMode":
        result(Self.isSystemDark())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    self.themeObserver = DistributedNotificationCenter.default().addObserver(
      forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.themeChannel?.invokeMethod("onSystemThemeChanged", arguments: Self.isSystemDark())
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  deinit {
    if let observer = themeObserver {
      DistributedNotificationCenter.default().removeObserver(observer)
    }
  }
}
