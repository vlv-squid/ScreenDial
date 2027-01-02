import AppKit
import Security

/// Preserve the exact executable to which the user granted Input Monitoring.
final class KeyAgent {
  static let shared = KeyAgent()
  static let location = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
    .appendingPathComponent("ScreenDial/ScreenDialKeys.app")
  private let pin = "brightnessHelperV1Hash"
  private var process: NSRunningApplication?
  private var lifetime: NSKeyValueObservation?
  private var session: String?
  private var observers = [NSObjectProtocol]()
  private(set) var ready = false
  private(set) var unavailable = false
  var installed: Bool { UserDefaults.standard.data(forKey:pin) != nil }
  private func identity(_ url: URL) -> Data? {
    var code: SecStaticCode?
    var info: CFDictionary?
    let flags = SecCSFlags(rawValue:0)
    guard SecStaticCodeCreateWithPath(url as CFURL,flags,&code) == errSecSuccess, let code,
      SecStaticCodeCheckValidity(code,flags,nil) == errSecSuccess,
      SecCodeCopySigningInformation(code,flags,&info) == errSecSuccess,
      let values = info as? [String:Any],
      values[kSecCodeInfoIdentifier as String] as? String == "local.screendial.keys"
    else { return nil }
    return values[kSecCodeInfoUnique as String] as? Data
  }
  func install() throws {
    let source = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ScreenDialKeys.app")
    let fm = FileManager.default
    guard let hash = identity(source) else { throw CocoaError(.fileReadCorruptFile) }
    try fm.createDirectory(at:Self.location.deletingLastPathComponent(),withIntermediateDirectories:true)
    if !fm.fileExists(atPath:Self.location.path) {
      try fm.copyItem(at:source,to:Self.location)
    }
    guard identity(Self.location) == hash else { throw CocoaError(.fileWriteFileExists) }
    UserDefaults.standard.set(hash,forKey:pin)
  }
  func stop() {
    lifetime = nil
    session = nil
    observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
    observers.removeAll()
    if let process, !process.isTerminated { process.terminate() }
    process = nil
    ready = false
    unavailable = false
  }
  func start(request: Bool = false) {
    if request || process?.isTerminated == true { stop() }
    guard session == nil else { return }
    guard let expected = UserDefaults.standard.data(forKey:pin), identity(Self.location) == expected else {
      unavailable = true
      return
    }
    let id = UUID().uuidString
    session = id
    for event in ["ready","denied","up","down"] {
      observers.append(DistributedNotificationCenter.default().addObserver(
        forName:.init("local.screendial.keys." + event),object:id,queue:.main
      ) { [weak self] _ in
        guard let self, self.session == id else { return }
        if event == "ready" || event == "denied" {
          self.ready = event == "ready"
          self.unavailable = !self.ready
          BrightnessFollower.shared.updateStatus()
        } else if self.ready {
          BrightnessFollower.shared.submit((event == "up" ? 1 : -1) * Studio.shared.step,hardware:true)
        }
      })
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.createsNewApplicationInstance = true
    config.arguments = [String(getpid()),id] + (request ? ["--request"] : [])
    NSWorkspace.shared.openApplication(at:Self.location,configuration:config) { [weak self] app,_ in
      DispatchQueue.main.async {
        guard let self, self.session == id else { app?.terminate(); return }
        self.process = app
        self.lifetime = app?.observe(\.isTerminated,options:[.new]) { [weak self] app,_ in
          guard app.isTerminated else { return }
          DispatchQueue.main.async {
            guard let self, self.session == id else { return }
            self.ready = false
            self.unavailable = true
            BrightnessFollower.shared.updateStatus()
          }
        }
        if app == nil || app?.isTerminated == true {
          self.unavailable = true
          self.ready = false
          BrightnessFollower.shared.updateStatus()
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in
      guard let self, self.session == id, !self.ready else { return }
      self.unavailable = true
      BrightnessFollower.shared.updateStatus()
    }
  }
}
