import AppKit
import CryptoKit
import Foundation

struct ReleaseInfo: Equatable {
  let version: String
  let tag: String
  let notes: String
  let htmlURL: URL
  let zipURL: URL?
  let sumsURL: URL?
  let dmgURL: URL?
}

enum UpdaterCore {
  static let repo = "vlv-squid/ScreenDial"
  static func currentVersion() -> String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
  }
  static func parseVersion(_ raw: String) -> [Int]? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
    let parts = stripped.split(separator: ".", omittingEmptySubsequences: false)
    guard !parts.isEmpty, parts.count <= 4 else { return nil }
    var nums = [Int]()
    for p in parts {
      guard let n = Int(p), n >= 0 else { return nil }
      nums.append(n)
    }
    return nums
  }
  static func isNewer(_ candidate: String, than current: String) -> Bool {
    guard let a = parseVersion(candidate), let b = parseVersion(current) else { return false }
    let count = max(a.count, b.count)
    for i in 0..<count {
      let x = i < a.count ? a[i] : 0
      let y = i < b.count ? b[i] : 0
      if x != y { return x > y }
    }
    return false
  }
  static func parseRelease(json data: Data, arch: String = "arm64") -> ReleaseInfo? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let tag = obj["tag_name"] as? String,
      let html = obj["html_url"] as? String,
      let htmlURL = URL(string: html)
    else { return nil }
    let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
    guard parseVersion(version) != nil else { return nil }
    let notes = (obj["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let assets = obj["assets"] as? [[String: Any]] ?? []
    var zipURL: URL?
    var dmgURL: URL?
    var sumsURL: URL?
    for asset in assets {
      guard let name = asset["name"] as? String,
        let dl = asset["browser_download_url"] as? String,
        let url = URL(string: dl),
        url.scheme == "https"
      else { continue }
      if name == "SHA256SUMS" {
        sumsURL = url
      } else if name.hasSuffix("-\(arch).zip") {
        zipURL = url
      } else if name.hasSuffix("-\(arch).dmg") {
        dmgURL = url
      }
    }
    return ReleaseInfo(
      version: version, tag: tag, notes: notes, htmlURL: htmlURL,
      zipURL: zipURL, sumsURL: sumsURL, dmgURL: dmgURL
    )
  }
  static func expectedSHA256(for fileName: String, in sumsText: String) -> String? {
    for line in sumsText.split(whereSeparator: \.isNewline) {
      let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
      guard fields.count >= 2 else { continue }
      let name = String(fields.last!).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
      if name == fileName || name.hasSuffix("/" + fileName) {
        let digest = String(fields[0]).lowercased()
        if digest.count == 64 && digest.allSatisfy({ $0.isHexDigit }) { return digest }
      }
    }
    return nil
  }
  static func sha256Hex(fileURL: URL) throws -> String {
    let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
  }
}

final class Updater: NSObject, ObservableObject, URLSessionDownloadDelegate {
  static let shared = Updater()
  enum Phase: Equatable {
    case idle
    case checking
    case upToDate
    case available
    case downloading
    case verifying
    case readyToRelaunch
    case failed
  }
  @Published var phase: Phase = .idle
  @Published var message = L10n.t("当前已是最新或尚未检查", "Up to date or not checked yet")
  @Published var latest: ReleaseInfo?
  @Published var progress: Double = 0
  func refreshLanguage() {
    switch phase {
    case .idle:
      message = L10n.t("当前已是最新或尚未检查", "Up to date or not checked yet")
    case .upToDate:
      message = L10n.t("已是最新版本 \(UpdaterCore.currentVersion())", "Up to date (\(UpdaterCore.currentVersion()))")
    case .available:
      if let tag = latest?.tag { message = L10n.t("发现新版本 \(tag)", "Update available: \(tag)") }
    case .readyToRelaunch:
      if let tag = latest?.tag {
        message = L10n.t("已安装 \(tag)，重启应用生效（保留设置与登录项）", "Installed \(tag). Relaunch to finish.")
      }
    default: break
    }
  }
  @Published var autoCheck = UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true {
    didSet { UserDefaults.standard.set(autoCheck, forKey: "autoCheckUpdates") }
  }
  @Published var lastCheck: Date? = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date
  private var downloadContinuation: CheckedContinuation<URL, Error>?
  private var session: URLSession?
  private var stagedAppURL: URL?
  private func archString() -> String {
    #if arch(arm64)
      return "arm64"
    #else
      return "x86_64"
    #endif
  }
  @MainActor func checkIfDue() {
    guard autoCheck else { return }
    if let last = lastCheck, Date().timeIntervalSince(last) < 86_400 { return }
    Task { await check(silent: true) }
  }
  @MainActor func check(silent: Bool = false) async {
    guard phase != .checking && phase != .downloading && phase != .verifying else { return }
    phase = .checking
    message = "正在检查 GitHub Releases…"
    let url = URL(string: "https://api.github.com/repos/\(UpdaterCore.repo)/releases/latest")!
    var req = URLRequest(url: url, timeoutInterval: 15)
    req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    req.setValue("ScreenDial/\(UpdaterCore.currentVersion())", forHTTPHeaderField: "User-Agent")
    do {
      let (data, resp) = try await URLSession.shared.data(for: req)
      guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
        throw URLError(.badServerResponse)
      }
      guard let release = UpdaterCore.parseRelease(json: data, arch: archString()) else {
        throw NSError(domain: "ScreenDial.Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法解析版本信息"])
      }
      let now = Date()
      lastCheck = now
      UserDefaults.standard.set(now, forKey: "lastUpdateCheck")
      if UpdaterCore.isNewer(release.version, than: UpdaterCore.currentVersion()) {
        latest = release
        phase = .available
        message = "发现新版本 \(release.tag)"
      } else {
        latest = release
        phase = .upToDate
        message = "已是最新版本 \(UpdaterCore.currentVersion())"
      }
    } catch {
      if silent {
        phase = .idle
        message = "尚未完成自动检查"
      } else {
        phase = .failed
        message = "检查更新失败：\(error.localizedDescription)"
      }
    }
  }
  @MainActor func installLatest() async {
    guard let release = latest, let zipURL = release.zipURL, let sumsURL = release.sumsURL else {
      phase = .failed
      message = "此版本缺少自动更新所需的 ZIP 或 SHA256SUMS，请前往 Release 页面手动下载"
      return
    }
    let currentApp = Bundle.main.bundleURL.standardizedFileURL
    let parentDir = currentApp.deletingLastPathComponent()
    guard currentApp.pathExtension == "app", FileManager.default.isWritableFile(atPath: parentDir.path) else {
      phase = .failed
      message = "当前运行目录不可写，请下载安装包拖入「应用程序」后升级"
      return
    }
    phase = .downloading
    progress = 0
    message = "正在下载校验文件…"
    let workDir = FileManager.default.temporaryDirectory.appendingPathComponent(
      "ScreenDial-update-\(UUID().uuidString)", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
      let (sumsData, sumsResp) = try await URLSession.shared.data(from: sumsURL)
      guard let http = sumsResp as? HTTPURLResponse, (200...299).contains(http.statusCode),
        let sumsText = String(data: sumsData, encoding: .utf8),
        let expectedHash = UpdaterCore.expectedSHA256(for: zipURL.lastPathComponent, in: sumsText)
      else {
        throw NSError(domain: "ScreenDial.Updater", code: 2, userInfo: [NSLocalizedDescriptionKey: "未找到有效的 SHA256 校验项"])
      }
      message = "正在下载 \(zipURL.lastPathComponent)…"
      let downloaded = try await download(url: zipURL)
      let localZip = workDir.appendingPathComponent(zipURL.lastPathComponent)
      try FileManager.default.moveItem(at: downloaded, to: localZip)

      phase = .verifying
      message = "正在校验 SHA256 与签名…"
      let actualHash = try UpdaterCore.sha256Hex(fileURL: localZip)
      guard actualHash == expectedHash else {
        throw NSError(domain: "ScreenDial.Updater", code: 3, userInfo: [NSLocalizedDescriptionKey: "SHA256 校验不匹配，已中止更新"])
      }
      let extractDir = workDir.appendingPathComponent("extract", isDirectory: true)
      try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
      try runTool("/usr/bin/ditto", ["-x", "-k", localZip.path, extractDir.path])
      let newApp = extractDir.appendingPathComponent("ScreenDial.app")
      guard FileManager.default.fileExists(atPath: newApp.path) else {
        throw NSError(domain: "ScreenDial.Updater", code: 4, userInfo: [NSLocalizedDescriptionKey: "安装包中未找到 ScreenDial.app"])
      }
      try runTool("/usr/bin/codesign", ["--verify", "--strict", "--deep", newApp.path])
      guard let plist = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist")),
        let bundleID = plist["CFBundleIdentifier"] as? String,
        bundleID == "local.screendial.mac",
        let newVersion = plist["CFBundleShortVersionString"] as? String,
        newVersion == release.version
      else {
        throw NSError(domain: "ScreenDial.Updater", code: 5, userInfo: [NSLocalizedDescriptionKey: "更新包身份或版本号不匹配"])
      }
      // Stage beside destination for atomic replacement with backup rollback
      let backup = parentDir.appendingPathComponent("ScreenDial.app.backup-\(ProcessInfo.processInfo.processIdentifier)")
      let staged = parentDir.appendingPathComponent("ScreenDial.app.new-\(ProcessInfo.processInfo.processIdentifier)")
      try? FileManager.default.removeItem(at: staged)
      try FileManager.default.copyItem(at: newApp, to: staged)
      do {
        try FileManager.default.moveItem(at: currentApp, to: backup)
        do {
          try FileManager.default.moveItem(at: staged, to: currentApp)
          try? FileManager.default.removeItem(at: backup)
        } catch {
          try? FileManager.default.moveItem(at: backup, to: currentApp)
          throw error
        }
      } catch {
        try? FileManager.default.removeItem(at: staged)
        throw error
      }
      stagedAppURL = currentApp
      try? FileManager.default.removeItem(at: workDir)
      phase = .readyToRelaunch
      message = "已安装 \(release.tag)，重启应用生效（保留设置与登录项）"
    } catch {
      try? FileManager.default.removeItem(at: workDir)
      phase = .failed
      message = "更新失败：\(error.localizedDescription)"
    }
  }
  func relaunch() {
    let target = stagedAppURL ?? Bundle.main.bundleURL
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: target, configuration: config) { _, error in
      DispatchQueue.main.async {
        if let error {
          self.phase = .failed
          self.message = "重启失败：\(error.localizedDescription)，请手动重新打开应用"
        } else {
          NSApp.terminate(nil)
        }
      }
    }
  }
  private func runTool(_ path: String, _ args: [String]) throws {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: path)
    proc.arguments = args
    let errPipe = Pipe()
    proc.standardError = errPipe
    try proc.run()
    proc.waitUntilExit()
    if proc.terminationStatus != 0 {
      let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
      throw NSError(
        domain: "ScreenDial.Updater", code: Int(proc.terminationStatus),
        userInfo: [NSLocalizedDescriptionKey: errText.isEmpty ? "\(path) 校验失败" : errText.trimmingCharacters(in: .whitespacesAndNewlines)])
    }
  }
  private func download(url: URL) async throws -> URL {
    let cfg = URLSessionConfiguration.ephemeral
    let session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
    self.session = session
    defer {
      session.finishTasksAndInvalidate()
      self.session = nil
    }
    return try await withCheckedThrowingContinuation { continuation in
      self.downloadContinuation = continuation
      session.downloadTask(with: url).resume()
    }
  }
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    if totalBytesExpectedToWrite > 0 {
      progress = min(1, max(0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }
  }
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    let copied = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenDial-dl-\(UUID().uuidString).zip")
    do {
      try FileManager.default.copyItem(at: location, to: copied)
      downloadContinuation?.resume(returning: copied)
    } catch {
      downloadContinuation?.resume(throwing: error)
    }
    downloadContinuation = nil
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error, let cont = downloadContinuation {
      downloadContinuation = nil
      cont.resume(throwing: error)
    }
  }
}
