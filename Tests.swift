// Run via test.sh. No hardware writes.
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
print("PASS: loading, valid zero, failed readback, recovery")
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
