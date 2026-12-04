import SwiftUI
import AVFoundation
import CoreAudio
import ApplicationServices

struct InputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
}

func inputDevices() -> [InputDevice] {
    var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size)
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids)
    return ids.compactMap { id in
        var sa = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var s: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &sa, 0, nil, &s) == 0, s > 0 else { return nil }
        let buf = UnsafeMutableRawPointer.allocate(byteCount: Int(s), alignment: 16)
        defer { buf.deallocate() }
        AudioObjectGetPropertyData(id, &sa, 0, nil, &s, buf)
        let list = UnsafeMutableAudioBufferListPointer(buf.assumingMemoryBound(to: AudioBufferList.self))
        guard list.reduce(0, { $0 + Int($1.mNumberChannels) }) > 0 else { return nil }
        var na = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var ref: Unmanaged<CFString>?
        var ns = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        AudioObjectGetPropertyData(id, &na, 0, nil, &ns, &ref)
        return InputDevice(id: id, name: (ref?.takeRetainedValue() as String?) ?? "Device \(id)")
    }
}

let defaultSettings: [String: Double] = [
    "interval": 60, "jitter": 30, "ratio": 3, "minRMS": 0.005,
    "cooldown": 3, "postSkip": 2, "delayMin": 0.5, "delayMax": 1.5,
]

func setting(_ k: String) -> Double { UserDefaults.standard.double(forKey: k) }

func pressSpace() {
    for down in [true, false] {
        CGEvent(keyboardEventSource: nil, virtualKey: 49, keyDown: down)?.post(tap: .cghidEventTap)
    }
}

final class Monitor: ObservableObject {
    @Published var running = false
    @Published var level = 0.0
    @Published var baseline = 0.0
    @Published var threshold = 0.0
    @Published var nextIn = 0.0
    @Published var log: [String] = []

    private let engine = AVAudioEngine()
    private var base: Double?
    private var scheduled = 0.0
    private var spikeAt: Double?
    private var cooldownUntil = 0.0

    private func note(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date()))  \(s)")
        if log.count > 12 { log.removeFirst() }
    }

    private func nextScheduled(_ now: Double) -> Double {
        let j = setting("jitter")
        return now + max(1, setting("interval") + Double.random(in: -j...j))
    }

    private func press(_ now: Double, _ why: String) {
        pressSpace()
        note("space (\(why))")
        cooldownUntil = max(cooldownUntil, Date().timeIntervalSince1970 + setting("postSkip"))
    }

    func start(_ device: InputDevice) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            DispatchQueue.main.async {
                guard ok else { self.note("microphone permission denied"); return }
                self.begin(device)
            }
        }
    }

    private func begin(_ device: InputDevice) {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        let input = engine.inputNode
        var id = device.id
        AudioUnitSetProperty(input.audioUnit!, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        let fmt = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 2400, format: fmt) { [weak self] buf, _ in
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = Double((sum / Float(max(n, 1))).squareRoot())
            DispatchQueue.main.async { self?.process(rms) }
        }
        do { try engine.start() } catch { note("engine error: \(error.localizedDescription)"); return }
        base = nil
        spikeAt = nil
        cooldownUntil = 0
        scheduled = nextScheduled(Date().timeIntervalSince1970)
        running = true
        note("started on \(device.name)")
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        note("stopped")
    }

    private func process(_ rms: Double) {
        guard running else { return }
        let now = Date().timeIntervalSince1970
        if base == nil { base = rms }
        let b = base!
        let thr = max(b * setting("ratio"), setting("minRMS"))
        level = rms; baseline = b; threshold = thr; nextIn = max(0, scheduled - now)

        if now >= cooldownUntil && spikeAt == nil && rms > thr {
            let lo = Int((setting("delayMin") / 0.05).rounded())
            let hi = max(lo, Int((setting("delayMax") / 0.05).rounded()))
            let delay = Double(Int.random(in: lo...hi)) * 0.05
            spikeAt = now + delay
            cooldownUntil = now + setting("cooldown")
            note(String(format: "spike rms=%.4f base=%.4f -> space in %.2fs", rms, b, delay))
        }
        base = 0.98 * b + 0.02 * rms

        if let t = spikeAt, now >= t {
            press(now, "spike")
            spikeAt = nil
        }
        if now >= scheduled {
            press(now, "timer")
            scheduled = nextScheduled(now)
        }
    }
}

struct Row: View {
    let title: String
    let key: String
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    let digits: Int
    @AppStorage private var value: Double

    init(_ title: String, _ key: String, _ range: ClosedRange<Double>, step: Double, unit: String = "", digits: Int = 1) {
        self.title = title; self.key = key; self.range = range; self.step = step; self.unit = unit; self.digits = digits
        _value = AppStorage(wrappedValue: defaultSettings[key]!, key)
    }

    var body: some View {
        HStack {
            Text(title).frame(width: 150, alignment: .leading)
            Slider(value: $value, in: range, step: step)
            Text(String(format: "%.\(digits)f", value) + unit).monospacedDigit().frame(width: 70, alignment: .trailing)
        }
    }
}

struct Meter: View {
    @ObservedObject var m: Monitor
    func pos(_ v: Double) -> Double { min(1, (v / 0.2).squareRoot()) }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.gray.opacity(0.2))
                Rectangle().fill(m.level > m.threshold ? Color.red : Color.green).frame(width: g.size.width * pos(m.level))
                Rectangle().fill(Color.orange).frame(width: 2).offset(x: g.size.width * pos(m.threshold))
            }
        }
        .frame(height: 16).cornerRadius(3)
    }
}

final class DevicePicker: ObservableObject {
    @Published var devices = inputDevices()
    @Published var selected: AudioDeviceID = 0

    init() { selectDefault() }

    func selectDefault() {
        if !devices.contains(where: { $0.id == selected }) {
            selected = (devices.first { $0.name.contains("BlackHole") } ?? devices.first)?.id ?? 0
        }
    }

    func refresh() { devices = inputDevices(); selectDefault() }
}

struct ContentView: View {
    @StateObject private var m = Monitor()
    @StateObject private var pick = DevicePicker()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Input", selection: $pick.selected) {
                    ForEach(pick.devices) { Text($0.name).tag($0.id) }
                }
                .disabled(m.running)
                Button("Refresh") { pick.refresh() }.disabled(m.running)
                Button(m.running ? "Stop" : "Start") {
                    if m.running { m.stop() } else if let d = pick.devices.first(where: { $0.id == pick.selected }) { m.start(d) }
                }
                .keyboardShortcut(.defaultAction)
            }

            Meter(m: m)
            Text(String(format: "level %.4f   baseline %.4f   threshold %.4f (orange)   next timer press in %.0fs", m.level, m.baseline, m.threshold, m.nextIn))
                .font(.caption).monospacedDigit().foregroundColor(.secondary)

            Divider()
            Row("Timer interval", "interval", 10...300, step: 5, unit: "s", digits: 0)
            Row("Timer jitter (±)", "jitter", 0...60, step: 1, unit: "s", digits: 0)
            Row("Spike ratio (× baseline)", "ratio", 1.2...10, step: 0.1, unit: "×")
            Row("Min level", "minRMS", 0.001...0.1, step: 0.001, digits: 3)
            Row("Press delay min", "delayMin", 0...3, step: 0.05, unit: "s", digits: 2)
            Row("Press delay max", "delayMax", 0...3, step: 0.05, unit: "s", digits: 2)
            Row("Spike cooldown", "cooldown", 0...10, step: 0.5, unit: "s")
            Row("Skip after any press", "postSkip", 0...5, step: 0.1, unit: "s")

            Divider()
            Text(m.log.reversed().joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        }
        .padding(16)
        .frame(width: 560)
    }
}

@main
struct SpaceOnSpikeApp: App {
    init() { UserDefaults.standard.register(defaults: defaultSettings) }
    var body: some Scene {
        WindowGroup("Space On Spike") { ContentView() }
            .windowResizability(.contentSize)
    }
}
