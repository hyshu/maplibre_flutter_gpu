import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let controller = FlutterViewController()
    contentViewController = controller
    styleMask.insert(.fullSizeContentView)
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    backgroundColor = .black
    minSize = NSSize(width: 480, height: 360)
    let available = screen?.visibleFrame.size ?? NSSize(width: 1024, height: 768)
    let width = min(1024, available.width, available.height * 4 / 3)
    setContentSize(NSSize(width: width, height: width * 0.75))
    center()
    RegisterGeneratedPlugins(registry: controller)
    super.awakeFromNib()
  }
}
