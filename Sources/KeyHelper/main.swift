import AppKit

// A separate Launch Services process owns its own Input Monitoring consent.
// Only direction and availability are sent to this ScreenDial session.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let args = CommandLine.arguments
guard args.count >= 3, let pid = Int32(args[1]),
      let parent = NSRunningApplication(processIdentifier: pid),
      parent.bundleIdentifier == "local.screendial.mac",
      UUID(uuidString: args[2]) != nil else { exit(0) }
let session = args[2]
func send(_ name: String) {
  DistributedNotificationCenter.default().postNotificationName(
    .init("local.screendial.keys." + name), object: session, userInfo: nil, deliverImmediately: true)
}
let lifetime = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
lifetime.setEventHandler { exit(0) }
lifetime.resume()
guard !parent.isTerminated else { exit(0) }
if args.contains("--request") && !CGPreflightListenEventAccess() {
  _ = CGRequestListenEventAccess()
}
guard CGPreflightListenEventAccess() else { send("denied"); exit(0) }
var edges = BrightnessEdges()
func press(_ sign: Int, hardware: Bool) {
  if edges.accept(sign,hardware:hardware,at:ProcessInfo.processInfo.systemUptime) {
    send(sign > 0 ? "up" : "down")
  }
}
BrightnessHID.shared.onPress = { press($0,hardware:true) }
BrightnessHID.shared.start()
let tap = CGEvent.tapCreate(tap:.cghidEventTap,place:.headInsertEventTap,options:.listenOnly,
  eventsOfInterest: 1 << 14, callback: { _,type,event,_ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let tap { CGEvent.tapEnable(tap:tap,enable:true) }
    } else if type.rawValue == 14, let ns = NSEvent(cgEvent:event),
              ns.subtype.rawValue == 8, (ns.data1 & 0xff01) == 0x0a00 {
      let key = (ns.data1 >> 16) & 0xffff
      if key == 2 || key == 3 { press(key == 2 ? 1 : -1,hardware:false) }
    }
    return Unmanaged.passUnretained(event)
  },userInfo:nil)
if let tap, let source = CFMachPortCreateRunLoopSource(nil,tap,0) {
  CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
  CGEvent.tapEnable(tap:tap,enable:true)
}
guard tap != nil || BrightnessHID.shared.active else { send("denied"); exit(0) }
send("ready")
app.run()
