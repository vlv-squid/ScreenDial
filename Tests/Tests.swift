// Run via Scripts/test.sh. No hardware writes.
import AppKit
import CoreGraphics
import Foundation

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let dial = Dial()
if #available(macOS 27.0, *) {
  let root = NSMenu()
  let nested = dial.group(root,"Displays","display")
  let child = dial.action(nested,"Color","paintpalette",nil)
  dial.showIcons(root)
  for row in [root.items[0],child] {
    precondition(row.image != nil && (row.value(forKey:"preferredImageVisibility") as? NSNumber)?.intValue == 1)
  }
  print("PASS: explicit top-level and nested menu icons on macOS 27")
}

precondition(Redmi.validHost("MiTV-Sample.local"))
precondition(!Redmi.validHost("MiTV-name.local.example.com"))
precondition(!Redmi.validHost("MiTV-a@localhost.local"))
precondition(!Redmi.validHost("MiTV-test.local\n"))
precondition(Redmi.Reply(status: 0, data: .init(volume: 20, maxVolume: 100)).level == 20)
precondition(Redmi.Reply(status: 1, data: .init(volume: 20, maxVolume: 100)).level == nil)
precondition(Redmi.Reply(status: 0, data: .init(volume: 101, maxVolume: 100)).level == nil)
precondition(Redmi.Reply(status: 0, data: .init(volume: nil, maxVolume: 100)).level == nil)
print("PASS: Redmi LAN host and volume validation")


precondition(Hardware.match("a", ["b", "a"], ["a", "b"]) == 1)
precondition(Hardware.match("a", ["a", "a"], ["a", "a"]) == nil)
precondition(Hardware.match("a", [nil, nil], ["a", "b"]) == nil)
precondition(Hardware.match("a", ["b"], ["a"]) == nil)
precondition(Hardware.match("a", [nil], ["a"]) == 0)
let savedKeys = try JSONEncoder().encode(Shortcut.defaults)
let decodedKeys = try JSONDecoder().decode([Shortcut].self, from: savedKeys)
precondition(decodedKeys == Shortcut.defaults)
func keyboard(_ flags: NSEvent.ModifierFlags) -> NSEvent {
  NSEvent.keyEvent(
    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
    context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40)!
}
precondition(Shortcut.parse(keyboard([])) == nil)
precondition(Shortcut.parse(keyboard([.command, .shift]))?.title == "⇧⌘K")
print("PASS: display matching, ambiguous routes, shortcut persistence and modifiers")
let baseline = Memory(
  width: 1920, height: 1080, pixels: 3840, rate: 60, light: 0.75, sound: 0.5, tone: 80)
var reading = baseline
reading.light = nil
reading.sound = 0
reading.tone = nil
reading.rate = 120
let merged = baseline.merging(reading)
precondition(merged.light == 0.75 && merged.sound == 0 && merged.tone == 80 && merged.rate == 120)
let encoded = try JSONEncoder().encode(["screen": merged])
let decoded = try JSONDecoder().decode(SceneMap.self, from: encoded)
precondition(decoded["screen"]?.tone == 80)
print("PASS: missing values, explicit zero, refresh rate, preset round trip")
let desktop = DesktopLayout(panels:[
  .init(id:1,key:"a",rect:CGRect(x:0,y:0,width:1440,height:900)),
  .init(id:2,key:"b",rect:CGRect(x:1440,y:0,width:1080,height:1920))
])
let vertical = desktop.moving(2,to:CGPoint(x:0,y:915))
precondition(vertical.valid && vertical.panels[1].rect.origin == CGPoint(x:0,y:900))
let newMain = vertical.selecting(2)
precondition(newMain.primary == 2 && newMain.panels[0].rect.origin.y == -900)
precondition(newMain.selecting(1) == vertical)
var invalid = desktop
invalid.panels[1].rect.origin.x = 1439
precondition(!invalid.valid)
invalid.panels[1].rect.origin.x = 1441
precondition(!invalid.valid)
invalid.panels[1].rect.origin = CGPoint(x:1440,y:900)
precondition(!invalid.valid)
var scene = SceneMap()
for p in newMain.panels {
  var entry = baseline
  entry.position = newMain.saved(p.id)
  entry.rotation = p.id == 2 ? 270 : nil
  scene[p.key] = entry
}
let roundTrip = try JSONDecoder().decode(SceneMap.self,from:JSONEncoder().encode(scene))
precondition(roundTrip["b"]?.rotation == 270 && desktop.restoring(roundTrip) == newMain)
precondition(decoded["screen"]?.position == nil && decoded["screen"]?.rotation == nil)
scene.removeValue(forKey:"a")
precondition(desktop.restoring(scene) == nil)
print("PASS: snap, rebase, layout validation, preset geometry and legacy decoding")
let savedDesktop = RememberedDesktop(newMain,labels:[:])!
var reattached = desktop
reattached.panels[1] = .init(id:77,key:"b",rect:desktop.panels[1].rect)
let recovered = savedDesktop.target(for:reattached)
precondition(recovered?.primary == 77 && recovered?.panels[0].rect.origin.y == -900)
reattached.panels[1].rect.size.width += 10
precondition(savedDesktop.target(for:reattached) == nil)
precondition(savedDesktop.target(for:DesktopLayout(panels:[desktop.panels[0]])) == nil)
precondition(RememberedDesktop(invalid,labels:[:]) == nil)
print("PASS: match by identity across session IDs, reject changed sizes and missing members")
var order = MenuOrder(order:["rates","invalid","rates"],hidden:["info"])
precondition(order.order.count == MenuFeature.allCases.count && order.section(false).first == .rates)
precondition(order.displayed(revealHidden:true).hidden.isEmpty && order.hidden.contains(.info))
order.move(.rates,by:1)
precondition(order.section(false)[1] == .rates)
let customMenu = NSMenu()
let section = MenuSection(customMenu)
let audioItem = customMenu.addItem(withTitle:"Audio",action:nil,keyEquivalent:"")
section.mark(.audio)
_ = customMenu.addItem(withTitle:"Hidden",action:nil,keyEquivalent:"")
section.mark(.info)
let firstItem = customMenu.addItem(withTitle:"Rates",action:nil,keyEquivalent:"")
section.mark(.rates)
section.finish(order)
precondition(customMenu.items == [firstItem,audioItem])
precondition(Studio.cleanName("  Test\nGroup  ") == "Test Group")
precondition(Studio.cleanName(String(repeating:"图",count:80)).count == 32)
print("PASS: stable menu ordering, hide, unknown and duplicate IDs, preset name validation")
let sample = MonitorChannel(0, 16)
let bar = Level()
sample.slider = bar
sample.present()
precondition(bar.isHidden && !bar.isEnabled)
sample.finish((0, 100))
precondition(bar.isEnabled && !bar.isHidden && bar.doubleValue == 0)
sample.finish((75, 100))
sample.finish(nil)
precondition(bar.isEnabled && bar.doubleValue == 75)
sample.finish((61, 100))
precondition(bar.isEnabled && bar.doubleValue == 61 && sample.failures == 0)
sample.syncFromHardware(42, max: 100)
precondition(bar.doubleValue == 42 && sample.failures == 0)
print("PASS: loading, valid zero, failed readback, recovery, external sync")

let unavailable = MonitorChannel(0, 98)
let independent = MonitorChannel(0, 18)
for ch in [unavailable, independent] {
  ch.finish(nil)
  ch.finish(nil)
  precondition(!ch.fallback)
  ch.finish(nil)
  precondition(ch.fallback)
}
precondition(!unavailable.usesSoftware && independent.usesSoftware && !sample.fallback)
var soft = reading
soft.softwareLight = 87
soft.softwareTone = 106
let softMerged = baseline.merging(soft)
precondition(softMerged.light == nil && softMerged.tone == nil && softMerged.sound == 0)
let softRoundTrip = try JSONDecoder().decode(Memory.self, from: JSONEncoder().encode(softMerged))
precondition(softRoundTrip.softwareLight == 87 && softRoundTrip.softwareTone == 106)
print("PASS: per-channel fallback, no stale hardware preset applied to software controls")

// Percentage / raw DDC scaling for non-100 maximums
precondition(Hardware.percent(from: 0, max: 255) == 0)
precondition(Hardware.percent(from: 128, max: 255) == 50)
precondition(Hardware.percent(from: 255, max: 255) == 100)
precondition(Hardware.percent(from: 5, max: 0) == 0)
precondition(Hardware.rawValue(fromPercent: 50, max: 255) == 128)
precondition(Hardware.rawValue(fromPercent: 120, max: 63) == 63)
precondition(Hardware.rawValue(fromPercent: -10, max: 63) == 0)
precondition(Hardware.rawValue(fromPercent: 33, max: 100) == 33)
print("PASS: arbitrary DDC max scaling and clamping")

// Per-display preset isolation helper
let partialOutcome = Studio.presetOutcome(
  targets: ["builtin", "extA", "extB"],
  available: ["builtin", "extA"],
  modeFailed: ["extA"],
  paramFailed: []
)
precondition(partialOutcome == ["extA", "extB"])
let okOutcome = Studio.presetOutcome(
  targets: ["builtin", "extA"],
  available: ["builtin", "extA"],
  modeFailed: [],
  paramFailed: []
)
precondition(okOutcome.isEmpty)
print("PASS: per-display preset failure isolation")

// Recording pause/resume restores hotkeys cleanly when disabled/enabled
let prevKeys = Studio.shared.keys
Studio.shared.keys = false
Studio.shared.record(0)
precondition(Studio.shared.recording == 0 && Studio.shared.hotkeys.isEmpty)
Studio.shared.stopRecording()
precondition(Studio.shared.recording == nil && Studio.shared.hotkeys.isEmpty)
Studio.shared.keys = prevKeys
print("PASS: hotkey recording pause/resume state")

// Native media key parsing and routing (zero hardware access)
precondition(MediaKeyEvent.parse(subtype: 8, data1: (2 << 16) | (0x0A << 8)) == MediaKeyEvent(kind: .brightnessUp, isDown: true, isRepeat: false))
precondition(MediaKeyEvent.parse(subtype: 8, data1: (3 << 16) | (0x0B << 8) | 1) == MediaKeyEvent(kind: .brightnessDown, isDown: false, isRepeat: true))
precondition(MediaKeyEvent.parse(subtype: 8, data1: (7 << 16) | (0x0A << 8))?.kind == .mute)
precondition(MediaKeyEvent.parse(subtype: 1, data1: (2 << 16) | (0x0A << 8)) == nil)
for key in [MediaKeyKind.brightnessDown, .brightnessUp, .soundDown, .soundUp, .mute] {
  let down = MediaKeyEvent(kind: key, isDown: true, isRepeat: false)
  let up = MediaKeyEvent(kind: key, isDown: false, isRepeat: false)
  let held = MediaKeyEvent(kind: key, isDown: true, isRepeat: true)
  let expected: Int? = key == .brightnessDown ? -5 : key == .brightnessUp ? 5 : nil
  precondition(BrightnessFollower.delta(for: down, step: 5) == expected)
  precondition(BrightnessFollower.delta(for: up, step: 5) == nil)
  precondition(BrightnessFollower.delta(for: held, step: 5) == nil)
}
precondition(Rotation.angles == [0,90,180,270])
for d in screens() where builtin(d) { precondition(!Rotation.supported(d)) }
precondition(KeyAgent.location.lastPathComponent == "ScreenDialKeys.app")
precondition(!KeyAgent.location.path.hasPrefix(Bundle.main.bundlePath + "/"))
print("PASS: external rotation options and independent helper path")

for hardwareFirst in [true,false] {
  var edges = BrightnessEdges()
  precondition(edges.accept(-1,hardware:hardwareFirst,at:1))
  precondition(!edges.accept(-1,hardware:!hardwareFirst,at:1.01))
  precondition(!edges.accept(-1,hardware:hardwareFirst,at:1.02))
  precondition(edges.accept(1,hardware:hardwareFirst,at:1.03))
  precondition(edges.accept(-1,hardware:hardwareFirst,at:1.11))
}
print("PASS: brightness edge deduplication in both delivery orders")

precondition(UpdaterCore.isNewer("3.10.0", than: "3.9.0"))
print("PASS: brightness follow ignores releases, audio and mute; repeat and numeric version order")

precondition(BrightnessHID.direction(page: 0xff01, usage: 32, apple: true, standard: true) == 1)
precondition(BrightnessHID.direction(page: 0xff01, usage: 33, apple: true, standard: false) == -1)
precondition(BrightnessHID.direction(page: 0xff01, usage: 33, apple: false, standard: false) == nil)
precondition(BrightnessHID.direction(page: 12, usage: 111, apple: false, standard: true) == 1)
precondition(BrightnessHID.direction(page: 12, usage: 112, apple: false, standard: false) == -1)
precondition(BrightnessHID.direction(page: 7, usage: 58, apple: true, standard: false) == -1)
precondition(BrightnessHID.direction(page: 7, usage: 58, apple: true, standard: true) == nil)
precondition(BrightnessHID.direction(page: 7, usage: 4, apple: true, standard: false) == nil)
print("PASS: HID brightness filter and standard function-key preference")

let sampleDisplays: [(id: UInt32, key: String, builtin: Bool)] = [
  (1, "builtin", true), (2, "ext-a", false), (3, "ext-b", false),
]
precondition(MediaKeyRouter.route(kind: .brightnessUp, mode: 0, fixedKey: "", pointerDisplay: 1, displays: sampleDisplays, duplicates: []) == .passThrough)
precondition(MediaKeyRouter.route(kind: .brightnessUp, mode: 0, fixedKey: "", pointerDisplay: 2, displays: sampleDisplays, duplicates: []) == .intercept([2]))
precondition(MediaKeyRouter.route(kind: .brightnessDown, mode: 0, fixedKey: "", pointerDisplay: 2, displays: sampleDisplays, duplicates: ["ext-a"]) == .passThrough)
precondition(MediaKeyRouter.route(kind: .soundUp, mode: 1, fixedKey: "ext-b", pointerDisplay: 1, displays: sampleDisplays, duplicates: []) == .intercept([3]))
precondition(MediaKeyRouter.route(kind: .soundUp, mode: 1, fixedKey: "builtin", pointerDisplay: 1, displays: sampleDisplays, duplicates: []) == .passThrough)
precondition(MediaKeyRouter.route(kind: .brightnessUp, mode: 2, fixedKey: "", pointerDisplay: 1, displays: sampleDisplays, duplicates: ["ext-b"]) == .intercept([1, 2]))
print("PASS: native media key parsing and multi-display routing")

// Updater version comparison, release parsing, and SHA256 lookup
precondition(UpdaterCore.isNewer("3.4.0", than: "3.3.0"))
precondition(UpdaterCore.isNewer("v3.10.0", than: "3.9.9"))
precondition(!UpdaterCore.isNewer("3.3.0", than: "3.3.0"))
precondition(!UpdaterCore.isNewer("3.2.9", than: "3.3.0"))
let releaseJSON = """
{
  "tag_name": "v3.4.0",
  "html_url": "https://github.com/vlv-squid/ScreenDial/releases/tag/v3.4.0",
  "body": "Release notes",
  "assets": [
    {"name": "ScreenDial-3.4.0-arm64.zip", "browser_download_url": "https://example.com/ScreenDial-3.4.0-arm64.zip"},
    {"name": "ScreenDial-3.4.0-arm64.dmg", "browser_download_url": "https://example.com/ScreenDial-3.4.0-arm64.dmg"},
    {"name": "SHA256SUMS", "browser_download_url": "https://example.com/SHA256SUMS"},
    {"name": "insecure.zip", "browser_download_url": "http://example.com/insecure.zip"}
  ]
}
""".data(using: .utf8)!
let parsedRelease = UpdaterCore.parseRelease(json: releaseJSON, arch: "arm64")
precondition(parsedRelease?.version == "3.4.0")
precondition(parsedRelease?.zipURL?.lastPathComponent == "ScreenDial-3.4.0-arm64.zip")
precondition(parsedRelease?.dmgURL?.lastPathComponent == "ScreenDial-3.4.0-arm64.dmg")
precondition(parsedRelease?.sumsURL?.lastPathComponent == "SHA256SUMS")
let fakeHash = String(repeating: "a", count: 64)
let sumsText = "\(fakeHash)  ScreenDial-3.4.0-arm64.zip\n"
precondition(UpdaterCore.expectedSHA256(for: "ScreenDial-3.4.0-arm64.zip", in: sumsText) == fakeHash)
precondition(UpdaterCore.expectedSHA256(for: "other.zip", in: sumsText) == nil)
print("PASS: updater version compare, release parsing, SHA256 lookup")

// Universal HiDPI profile derivation & verified regression guards
let vExt = Profile.derive(vendor: 19083, product: 0, pixelWidth: 0, pixelHeight: 0)!
precondition(vExt.verified && vExt.x == 8 && vExt.y == 5 && vExt.low == 1152 && vExt.high == 2560 && vExt.step == 16)
let vIn = Profile.derive(vendor: 1552, product: 41058, pixelWidth: 0, pixelHeight: 0)!
precondition(vIn.verified && vIn.x == 20 && vIn.y == 13 && vIn.low == 1120 && vIn.high == 2560 && vIn.step == 20)
let p4k = Profile.derive(vendor: 4268, product: 1234, pixelWidth: 3840, pixelHeight: 2160)!
precondition(!p4k.verified && p4k.x == 16 && p4k.y == 9 && p4k.height(1920) == 1080 && p4k.low == 1280 && p4k.high == 3840)
let pWide = Profile.derive(vendor: 4268, product: 5678, pixelWidth: 3440, pixelHeight: 1440)!
precondition(!pWide.verified && pWide.height(1720) == 720 && pWide.low == 1136 && pWide.high == 3440)
let pTiny = Profile.derive(vendor: 4268, product: 9, pixelWidth: 800, pixelHeight: 600)
precondition(pTiny == nil)
let p4kData = try p4k.generate(1920)
let p4kDict = try PropertyListSerialization.propertyList(from: p4kData, format: nil) as! [String: Any]
precondition((p4kDict["scale-resolutions"] as! [Data]).contains(p4k.record([3840, 2160, 9, 0x200000])))
print("PASS: universal HiDPI derivation (verified + 4K + ultrawide + reject invalid)")

// Read-only diagnostics output stays populated and privacy-safe (no raw display keys)
let diag = Hardware.diagnoseLines()
precondition(diag.count == 3 && diag.allSatisfy { !$0.isEmpty })
for d in Hardware.onlineDisplays() {
  let k = screenKey(d)
  if !k.isEmpty && k != "0-0-0" { precondition(!diag.joined(separator: "\n").contains(k)) }
}
precondition(Hardware.isExternalProxyLocation("External"))
precondition(Hardware.isExternalProxyLocation(nil))
precondition(!Hardware.isExternalProxyLocation("Embedded"))
print("PASS: privacy-safe diagnostics summary & Mac mini proxy filter")

// Unified ColorEngine math, clamping, HDR summary, and read-only ColorSync enumeration
let linear = Curve(r: [0.0, 0.5, 1.0], g: [0.0, 0.5, 1.0], b: [0.0, 0.5, 1.0])
var identity = ColorState()
let same = ColorEngine.transformTable(base: linear, state: identity)
precondition(identity.isIdentity && same.r == linear.r && same.g == linear.g && same.b == linear.b)
var dimmed = ColorState(brightnessDim: 50, contrast: 100, warmth: 0, gamma: 100, redGain: 100, greenGain: 100, blueGain: 100)
let dimOut = ColorEngine.transformTable(base: linear, state: dimmed)
precondition(abs(dimOut.r[2] - 0.5) < 0.001 && abs(dimOut.b[2] - 0.5) < 0.001)
var warm = ColorState(brightnessDim: 100, contrast: 100, warmth: 100, gamma: 100, redGain: 100, greenGain: 100, blueGain: 100)
let warmOut = ColorEngine.transformTable(base: linear, state: warm)
precondition(warmOut.r[2] > warmOut.g[2] && warmOut.g[2] > warmOut.b[2])
var outOfRange = ColorState(brightnessDim: 1, contrast: 200, warmth: -10, gamma: 10, redGain: 20, greenGain: 150, blueGain: 10)
outOfRange.clamp()
precondition(outOfRange.brightnessDim == 20 && outOfRange.contrast == 130 && outOfRange.warmth == 0 && outOfRange.gamma == 70 && outOfRange.redGain == 50 && outOfRange.greenGain == 100 && outOfRange.blueGain == 50)
let hdrOff = HDRStatus(potentialEDR: 1.0, currentEDR: 1.0, referenceEDR: 1.0)
func testSignal(_ id: UInt64, _ hdr: Bool, _ hz: Double = 160, _ vrr: Bool = false,
                _ depth: Int = 10, _ format: String? = nil) -> HDRLink.Mode {
  .init(id: id, width: 3840, height: 2160, depth: depth, hz: hz, vrr: vrr,
        format: hdr ? "HDR10" : "SDR",
        color: format ?? (hdr ? "HDR10_444LimitedRange" : "YCbCr444LimitedRange"))
}
let pq = testSignal(1,true), sdr = testSignal(2,false)
precondition(pq.alternative(in: [testSignal(3,false,60),testSignal(4,false,160,true),
  testSignal(5,false,160,false,10,"RGBFullRange")]) == nil)
precondition(pq.alternative(in:[testSignal(6,false,160,false,8),sdr]) == sdr)
precondition(sdr.alternative(in:[testSignal(7,true,160,false,8)]) == nil)
precondition(sdr.alternative(in:[pq]) == pq)
let legacy = try JSONDecoder().decode(Memory.self, from: JSONEncoder().encode(baseline))
precondition(legacy.hdrEnabled == nil)
for state in [true,false] {
  var scene = legacy
  scene.hdrEnabled = state
  let stored = try JSONDecoder().decode(Memory.self, from: JSONEncoder().encode(scene))
  precondition(stored.hdrEnabled == state && stored.summary.contains(state ? "HDR10" : "SDR"))
}
print("PASS: HDR format pairing, depth, refresh, VRR, encoding, legacy presets and explicit SDR")

let hdrOn = HDRStatus(potentialEDR: 2.0, currentEDR: 1.5, referenceEDR: 1.0)
precondition(!hdrOff.supportsHDR && hdrOn.supportsHDR)
let iccCount = ColorEngine.installedProfiles().count
precondition(iccCount >= 0)
let probeMsg = ColorEngine.hdrSymbolProbe()
precondition(!probeMsg.isEmpty)
print("PASS: ColorEngine LUT composition, clamping, HDR status, ICC list (\(iccCount)), HDR probe")

// Color gamut filtering (monitor RGB only), labels, DDC 0x14 presets, and display aliases
var fakeMonitorRGB = Data(repeating: 0, count: 20)
fakeMonitorRGB.replaceSubrange(12..<16, with: Array("rtnm".utf8))
fakeMonitorRGB.replaceSubrange(16..<20, with: Array(" BGR".utf8))
precondition(ColorEngine.isDisplayRGBHeader(fakeMonitorRGB))
var fakeCMYK = Data(repeating: 0, count: 20)
fakeCMYK.replaceSubrange(12..<16, with: Array("rtrp".utf8))
fakeCMYK.replaceSubrange(16..<20, with: Array("KYMC".utf8))
precondition(!ColorEngine.isDisplayRGBHeader(fakeCMYK))
precondition(!ColorEngine.isDisplayRGBHeader(Data([1, 2, 3])))

let rawICC = ColorEngine.installedProfiles(displayOnly: false)
let displayICC = ColorEngine.installedProfiles(displayOnly: true)
precondition(displayICC.count <= rawICC.count)
precondition(!displayICC.contains { $0.name.lowercased().contains("cmyk") })
precondition(!displayICC.contains { $0.name.lowercased().contains("sepia") })
precondition(displayICC.contains { $0.shortLabel == "Display P3" })
precondition(displayICC.contains { $0.shortLabel == "sRGB" })

precondition(ColorEngine.gamutMetadata(name: "AdobeRGB1998", desc: "Adobe RGB (1998)").short == "Adobe RGB")
precondition(ColorEngine.gamutMetadata(name: "ITU-709", desc: "Rec. ITU-R BT.709-5").short == "Rec.709")
precondition(ColorEngine.gamutMetadata(name: "ITU-2020", desc: "Rec. ITU-R BT.2020-1").short == "Rec.2020")
precondition(ColorEngine.cleanProfileName("Color LCD-37D8832A-2D66-02CA-B9F7-8F30A301B230") == "Color LCD")
precondition(ColorEngine.cleanProfileName("Display P3") == "Display P3")
precondition(ColorEngine.ddcColorPresetLabel(1) == "sRGB")
precondition(ColorEngine.ddcColorPresetLabel(5) == "6500K")
precondition(ColorEngine.ddcColorPresetLabel(11) == (L10n.shared.resolvedIsEnglish ? "User 1" : "自定义 1"))
precondition(ColorEngine.ddcColorPresetLabel(99) == (L10n.shared.resolvedIsEnglish ? "Preset 99" : "预设 99"))
precondition(ColorEngine.ddcColorPresetOptions(max: 11).contains(5))
precondition(!ColorEngine.ddcColorPresetOptions(max: 11).contains(12))

Studio.shared.aliases["test-alias-key"] = "  主办公屏  "
precondition(Studio.shared.displayName(for: "test-alias-key", fallback: "默认屏") == "主办公屏")
Studio.shared.aliases["test-alias-key"] = "   "
precondition(Studio.shared.displayName(for: "test-alias-key", fallback: "默认屏") == "默认屏")
Studio.shared.aliases.removeValue(forKey: "test-alias-key")
print("PASS: gamut filtering (\(displayICC.count)/\(rawICC.count) display RGB), DDC 0x14 labels, display aliases")

// Localization resolution (pure helper, zero UserDefaults mutation)
precondition(L10n.isEnglish(language: .en, preferredLanguages: ["zh-Hans-CN"]))
precondition(!L10n.isEnglish(language: .zh, preferredLanguages: ["en-US"]))
precondition(!L10n.isEnglish(language: .system, preferredLanguages: ["zh-Hans-CN"]))
precondition(L10n.isEnglish(language: .system, preferredLanguages: ["en-US"]))
print("PASS: localization resolution (system / zh / en)")

// Burst coalescing & non-100 DDC range using mock transport (no hardware writes)
let mockQueue = DispatchQueue(label: "ScreenDial.MockDDC")
var mockReads = 0
var mockWrites = [Int]()
var mockVal = 128  // ~50% of max=255
let mockMax = 255
var mockResults = [Int?]()
var coldDone = false
let coordinator = DDCCoordinator(
  readOp: { _, _, _ in
    mockReads += 1
    usleep(40000)
    return (mockVal, mockMax)
  },
  writeOp: { _, _, _, raw in
    mockWrites.append(raw)
    usleep(40000)
    mockVal = raw
    return (mockVal, mockMax)
  },
  queue: mockQueue,
  cacheTTL: 5.0,
  onDeliver: { block in DispatchQueue.main.async(execute: block) }
)
// Cold burst: 6 rapid +5 requests must coalesce cleanly into 1 read and <= 2 writes.
let startReads = mockReads
let expectedFinal = 80
for _ in 0..<6 {
  coordinator.enqueueAdjust(
    display: 999, identity: "mock-0-0", code: 16, delta: 5,
    onOptimistic: { _ in },
    onComplete: { pct in
      mockResults.append(pct)
      coldDone = true
    }
  )
}
let coldDeadline = Date().addingTimeInterval(3.0)
while !coldDone && Date() < coldDeadline {
  RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
}
precondition(coldDone)
precondition(mockReads - startReads == 1)
precondition(mockWrites.count <= 2)
precondition(mockResults.last == expectedFinal)

// Warm burst: 4 rapid -5 requests reuse fresh cache -> 0 reads, <= 2 writes, immediate optimistic feedback.
let coldReads = mockReads - startReads
let coldWrites = mockWrites.count
let warmStartReads = mockReads
let warmStartWrites = mockWrites.count
var optimistic = [Int]()
var warmDone = false
var warmFinal: Int?
for _ in 0..<4 {
  coordinator.enqueueAdjust(
    display: 999, identity: "mock-0-0", code: 16, delta: -5,
    onOptimistic: { optimistic.append($0) },
    onComplete: { pct in
      warmFinal = pct
      warmDone = true
    }
  )
}
let warmDeadline = Date().addingTimeInterval(3.0)
while !warmDone && Date() < warmDeadline {
  RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
}
precondition(warmDone)
precondition(mockReads - warmStartReads == 0)
precondition(mockWrites.count - warmStartWrites <= 2)
precondition(optimistic == [75, 70, 65, 60])
precondition(warmFinal == 60)

// Test failure clearing pending queue without retry storm
var failWrites = 0
var failDone = false
var failFinal: Int? = 999
let failing = DDCCoordinator(
  readOp: { _, _, _ in (50, 100) },
  writeOp: { _, _, _, _ in
    failWrites += 1
    usleep(30000)
    return nil
  },
  queue: mockQueue,
  cacheTTL: 5.0,
  onDeliver: { block in DispatchQueue.main.async(execute: block) }
)
for _ in 0..<4 {
  failing.enqueueAdjust(
    display: 998, identity: "fail-0-0", code: 16, delta: 5,
    onComplete: { pct in
      failFinal = pct
      failDone = true
    }
  )
}
let failDeadline = Date().addingTimeInterval(3.0)
while !failDone && Date() < failDeadline {
  RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
}
precondition(failDone && failWrites == 1 && failFinal == nil)
print(
  "PASS: DDC burst coalescing (cold reads=\(coldReads), cold writes=\(coldWrites), warm reads=\(mockReads - warmStartReads), warm writes=\(mockWrites.count - warmStartWrites), final=\(warmFinal ?? -1)%), failure stop"
)

// Live menu sync helpers, optimistic external preview, SymbolCache, and language refresh
// AppKit may build the menu before menuWillOpen. The rows must still go live.
do {
  let slider = Level()
  dial.registerLiveBrightness(display: 0, slider: slider)
  dial.startLiveSync()
  precondition(dial.liveSyncTimer == nil)
  dial.menuWillOpen(dial.menu)
  let timer = dial.liveSyncTimer
  precondition(timer?.isValid == true)
  dial.menuDidClose(NSMenu())
  precondition(timer?.isValid == true)
  dial.menuDidClose(dial.menu)
  precondition(timer?.isValid == false && dial.liveSyncTimer == nil)
  precondition(dial.liveBrightness.isEmpty && dial.audioListeners.isEmpty)
  dial.menuWillOpen(dial.menu)
  dial.registerLiveBrightness(display: 0, slider: slider)
  dial.startLiveSync()
  precondition(dial.liveSyncTimer?.isValid == true)
  dial.menuDidClose(dial.menu)
  print("PASS: live sync starts in both AppKit callback orders and stops on root close")
}

let liveBrightBar = Level()
liveBrightBar.minValue = 0
liveBrightBar.maxValue = 100
Dial.applyBrightnessValue(liveBrightBar, value: 0.64)
precondition(Int(liveBrightBar.doubleValue.rounded()) == 64 && liveBrightBar.valueLabel.stringValue == "64%")

let liveAudioBar = Level()
let liveAudioIcon = NSImageView()
liveAudioBar.minValue = 0
liveAudioBar.maxValue = 100
Dial.applyAudioState(liveAudioBar, icon: liveAudioIcon, volume: 0.42, muted: true)
precondition(
  Int(liveAudioBar.doubleValue.rounded()) == 0
    && liveAudioBar.valueLabel.stringValue == (L10n.shared.resolvedIsEnglish ? "Muted" : "静音")
    && liveAudioIcon.image != nil)
Dial.applyAudioState(liveAudioBar, icon: liveAudioIcon, volume: 0.42, muted: false)
precondition(Int(liveAudioBar.doubleValue.rounded()) == 42 && liveAudioBar.valueLabel.stringValue == "42%")
precondition(Hardware.audioIconName(volumePercent: 50, muted: true) == "speaker.slash.fill")
precondition(Hardware.audioIconName(volumePercent: 0, muted: false) == "speaker.slash.fill")
precondition(Hardware.audioIconName(volumePercent: 30, muted: false) == "speaker.wave.1.fill")
precondition(Hardware.audioIconName(volumePercent: 80, muted: false) == "speaker.wave.3.fill")

sample.previewOptimistic(88)
precondition(Int(bar.doubleValue.rounded()) == 88 && bar.valueLabel.stringValue == "88%" && sample.last?.0 == 42)
if let img1 = SymbolCache.image("sun.max.fill"), let img2 = SymbolCache.image("sun.max.fill") {
  precondition(img1 === img2)
}
let savedLangRaw = UserDefaults.standard.object(forKey: "appLanguage")
let savedLang = L10n.shared.language
L10n.shared.language = .en
Updater.shared.refreshLanguage()
precondition(Updater.shared.message == "Up to date or not checked yet")
L10n.shared.language = .zh
Updater.shared.refreshLanguage()
precondition(Updater.shared.message == "当前已是最新或尚未检查")
L10n.shared.language = savedLang
if let savedLangRaw {
  UserDefaults.standard.set(savedLangRaw, forKey: "appLanguage")
} else {
  UserDefaults.standard.removeObject(forKey: "appLanguage")
}
let metaDisplay = Hardware.onlineDisplays().first ?? 1
let m1 = ColorEngine.shared.cachedMeta(display: metaDisplay)
let m2 = ColorEngine.shared.cachedMeta(display: metaDisplay)
precondition(m1 == m2)
ColorEngine.shared.invalidateMeta(display: metaDisplay)
let m3 = ColorEngine.shared.cachedMeta(display: metaDisplay)
precondition(m1 == m3)
print("PASS: live brightness/audio/mute sync, optimistic preview, SymbolCache, Updater i18n, meta cache")

// Absolute raw DDC coalescing (used by hardware R/G/B gain steppers)
var rawWrites = [Int]()
var rawFinal: (Int, Int)?
var rawDone = false
let rawCoord = DDCCoordinator(
  readOp: { _, _, _ in (50, 100) },
  writeOp: { _, _, _, raw in
    rawWrites.append(raw)
    usleep(35000)
    return (raw, 100)
  },
  queue: mockQueue,
  cacheTTL: 5.0,
  onDeliver: { block in DispatchQueue.main.async(execute: block) }
)
for v in 51...55 {
  rawCoord.enqueueSetRaw(display: 997, identity: "rgb-0-0", code: 0x16, rawValue: v) { res in
    rawFinal = res
    rawDone = true
  }
}
let rawDeadline = Date().addingTimeInterval(3.0)
while !rawDone && Date() < rawDeadline {
  RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
}
precondition(rawDone && rawWrites.count <= 2 && rawFinal?.0 == 55)
print("PASS: raw DDC gain coalescing (writes=\(rawWrites), final=\(rawFinal?.0 ?? -1))")

Task { @MainActor in
  var ticks = 0
  let beat = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
    MainActor.assumeIsolated { ticks += 1 }
  }
  let captured = await Studio.shared.capture()
  beat.invalidate()
  print("Read-only capture:", captured.count, "displays, main run loop ticks:", ticks)
  exit(0)
}
app.run()
