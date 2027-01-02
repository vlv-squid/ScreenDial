import AppKit
import IOKit.hid

// Some keyboards expose only the physical top-row elements. Match only
// brightness usages, Fn and F1/F2; never request general typing events.
final class BrightnessHID {
  static let shared = BrightnessHID()
  private var manager: IOHIDManager?
  private var fnDevices = Set<UInt64>()
  private var held: Int?
  var onPress: ((Int) -> Void)?
  var active: Bool { manager != nil }
  func stop() {
    release()
    fnDevices.removeAll()
    if let manager {
      IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      IOHIDManagerClose(manager, 0)
    }
    manager = nil
  }
  func start() {
    guard manager == nil else { return }
    let m = IOHIDManagerCreate(nil,0)
    IOHIDManagerSetDeviceMatchingMultiple(m, [
      [kIOHIDDeviceUsagePageKey:1, kIOHIDDeviceUsageKey:6],
      [kIOHIDDeviceUsagePageKey:12, kIOHIDDeviceUsageKey:1]
    ] as CFArray)
    let usages = [(12,111),(12,112),(7,58),(7,59),(255,3),(255,4),(255,5),(0xff01,32),(0xff01,33)]
    IOHIDManagerSetInputValueMatchingMultiple(m, usages.map {
      [kIOHIDElementUsagePageKey:$0.0, kIOHIDElementUsageKey:$0.1]
    } as CFArray)
    IOHIDManagerRegisterInputValueCallback(m, { _,result,_,value in
      guard result == kIOReturnSuccess else { return }
      BrightnessHID.shared.process(value)
    },nil)
    IOHIDManagerRegisterDeviceRemovalCallback(m, { _,_,_,device in
      BrightnessHID.shared.fnDevices.remove(UInt64(IOHIDDeviceGetService(device)))
      BrightnessHID.shared.release()
    },nil)
    IOHIDManagerScheduleWithRunLoop(m,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
    guard IOHIDManagerOpen(m,0) == kIOReturnSuccess else {
      IOHIDManagerUnscheduleFromRunLoop(m,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
      IOHIDManagerClose(m,0)
      return
    }
    manager = m
  }
  static func direction(page: UInt32, usage: UInt32, apple: Bool, standard: Bool) -> Int? {
    switch (page,usage) {
    case (12,111): return 1
    case (12,112): return -1
    case (0xff01,32) where apple: return 1
    case (0xff01,33) where apple: return -1
    case (255,4) where apple: return 1
    case (255,5) where apple: return -1
    case (7,58) where apple && !standard: return -1
    case (7,59) where apple && !standard: return 1
    default: return nil
    }
  }
  private func release() {
    held = nil
  }
  private func process(_ value: IOHIDValue) {
    let element = IOHIDValueGetElement(value)
    let page = IOHIDElementGetUsagePage(element)
    let usage = IOHIDElementGetUsage(element)
    let device = IOHIDElementGetDevice(element)
    let vendor = IOHIDDeviceGetProperty(device,kIOHIDVendorIDKey as CFString) as? NSNumber
    let deviceID = UInt64(IOHIDDeviceGetService(device))
    if page == 255 && usage == 3 {
      if IOHIDValueGetIntegerValue(value) == 0 { fnDevices.remove(deviceID) }
      else { fnDevices.insert(deviceID) }
      return
    }
    let standard = UserDefaults.standard.bool(forKey:"com.apple.keyboard.fnState") != fnDevices.contains(deviceID)
    guard let sign = Self.direction(page:page, usage:usage, apple:[76,1452].contains(vendor?.intValue ?? 0), standard:standard && IOHIDValueGetIntegerValue(value) != 0) else { return }
    if IOHIDValueGetIntegerValue(value) == 0 {
      if held == sign { release() }
      return
    }
    guard held != sign, manager != nil else { return }
    release()
    held = sign
    onPress?(sign)
  }
}

struct BrightnessEdges {
  private var last = [Int:(Bool, TimeInterval)]()
  mutating func accept(_ sign: Int, hardware: Bool, at now: TimeInterval) -> Bool {
    if let (source,stamp) = last[sign], now - stamp < (source == hardware ? 0.045 : 0.18) {
      return false
    }
    last[sign] = (hardware,now)
    return true
  }
}
