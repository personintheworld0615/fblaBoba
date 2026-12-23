import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    placeMainWindow()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
      self?.placeMainWindow()
    }
  }

  private func placeMainWindow() {
    let window = NSApplication.shared.windows.first(where: {
      $0.contentViewController is FlutterViewController
    }) ?? NSApplication.shared.mainWindow
    guard let window else { return }
    window.isRestorable = false
    window.minSize = NSSize(width: 800, height: 600)
    window.setFrame(NSRect(x: 80, y: 120, width: 1100, height: 760), display: true)
    window.makeKeyAndOrderFront(nil)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return false
  }
}
