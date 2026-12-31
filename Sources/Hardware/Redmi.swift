import AppKit

// Explicit per-display pairing with the Bonjour hostname advertised by _airkan._tcp.
enum Redmi {
  static func validHost(_ name: String) -> Bool {
    name.range(of: #"^MiTV-[a-zA-Z0-9-]{1,55}\.local\z"#, options: [.regularExpression, .caseInsensitive]) != nil
  }
  static func host(_ d: UInt32) -> String? {
    guard CGDisplayVendorNumber(d) == 25001, CGDisplayModelNumber(d) == 10163,
      let name = UserDefaults.standard.string(forKey: "redmiHost-" + screenKey(d)),
      validHost(name), !Hardware.onlineDuplicateKeys().contains(screenKey(d)) else { return nil }
    return name
  }
  private final class LocalOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
  }
  private static let client: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForResource = 2
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.connectionProxyDictionary = [:]
    return URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
  }()
  private final class Response: @unchecked Sendable {
    let ready = DispatchSemaphore(value: 0)
    var data: Data?
  }
  struct Reply: Decodable {
    let status: Int
    struct State: Decodable { let volume: Int?; let maxVolume: Int? }
    let data: State
    var level: Int? {
      guard status == 0, data.maxVolume == 100, let v = data.volume, (0...100).contains(v) else { return nil }
      return v
    }
  }
  // Called only on Dial.bus. Never retry an ambiguous relative key press.
  private static func call(_ host: String, _ action: String) -> Reply? {
    guard !Thread.isMainThread, validHost(host),
      let url = URL(string: "http://\(host):6095/controller?action=\(action)") else { return nil }
    let output = Response()
    let task = client.dataTask(with: url) { data, response, error in
      if error == nil, (response as? HTTPURLResponse)?.statusCode == 200 {
        output.data = data
      }
      output.ready.signal()
    }
    task.resume()
    guard output.ready.wait(timeout: .now() + 2.5) == .success, let data = output.data else {
      task.cancel()
      return nil
    }
    return try? JSONDecoder().decode(Reply.self, from: data)
  }
  static func volume(_ host: String, target: Int? = nil) -> (Int, Int)? {
    func read() -> Int? { call(host, "getvolume")?.level }
    guard var value = read() else { return nil }
    guard let target, (0...100).contains(target), target != value else { return (value, 100) }
    let end = ProcessInfo.processInfo.systemUptime + 8
    let step = target > value ? 1 : -1
    let key = step > 0 ? "volumeup" : "volumedown"
    while value != target && ProcessInfo.processInfo.systemUptime < end {
      let count = min(5, abs(target - value))
      for _ in 0..<count {
        guard call(host, "keyevent&keycode=" + key)?.status == 0 else { return nil }
        usleep(45000)
      }
      usleep(80000)
      guard let actual = read() else { return nil }
      if actual != value + step * count { return (actual, 100) }
      value = actual
    }
    return (value, 100)
  }
  static let queue = DispatchQueue(label: "ScreenDial.Redmi", qos: .utility)
}

extension Dial {
  func addRedmiRemote(_ d: UInt32, into parent: NSMenu) {
    guard CGDisplayVendorNumber(d) == 25001, CGDisplayModelNumber(d) == 10163,
      !Hardware.onlineDuplicateKeys().contains(screenKey(d)) else { return }
    let remote = group(parent, L10n.t("小米遥控 · 实验性", "Redmi remote · Beta"), "appletvremote.gen4")
    remote.delegate = self
    builders[ObjectIdentifier(remote)] = { [weak self, weak remote] in
      guard let self, let remote else { return }
      let host = Redmi.host(d)
      self.action(remote, host == nil ? L10n.t("连接显示器…", "Connect…") : L10n.t("取消配对", "Forget device"),
        "network", #selector(pairRedmi(_:))).representedObject = d
      guard let host else { return }
      let bar = self.level(L10n.t("遥控音量", "Remote"), "speaker.wave.2", 0, into: remote)
      bar.isContinuous = false
      func update(_ bar: Level, _ target: Int?) {
        bar.isEnabled = false
        bar.valueLabel.stringValue = "…"
        Redmi.queue.async { [weak bar] in
          guard Redmi.host(d) == host else { return }
          let read = Redmi.volume(host, target: target)
          RunLoop.main.perform(inModes: [.common, .eventTracking]) { [weak bar] in
            guard let bar else { return }
            guard let (v, _) = read else {
              bar.valueLabel.stringValue = L10n.t("离线", "Offline")
              return
            }
            bar.doubleValue = Double(v)
            bar.render()
            bar.isEnabled = true
          }
        }
      }
      update(bar, nil)
      bar.commit = { [weak bar] v in
        guard let bar else { return }
        update(bar, v)
      }
    }
  }
  @objc func pairRedmi(_ item: NSMenuItem) {
    guard let d = item.representedObject as? UInt32 else { return }
    let key = "redmiHost-" + screenKey(d)
    if Redmi.host(d) != nil { UserDefaults.standard.removeObject(forKey: key); return }
    let alert = NSAlert()
    alert.messageText = L10n.t("连接小米显示器", "Connect Redmi display")
    alert.informativeText = L10n.t("输入显示器的 Bonjour 主机名，仅在可信网络中使用。通过局域网 HTTP 发送音量按键，不接管系统音量。", "Enter the display’s Bonjour host on a trusted network. Sends volume keys over local HTTP, separate from system audio.")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
    field.placeholderString = "MiTV-XXXXX.local"
    alert.accessoryView = field
    alert.addButton(withTitle: L10n.t("连接", "Connect"))
    alert.addButton(withTitle: L10n.t("取消", "Cancel"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard Redmi.validHost(name) else { NSSound.beep(); return }
    UserDefaults.standard.set(name, forKey: key)
  }
}
