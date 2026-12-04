import CoreAudio
import Foundation

func addr(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}

func string(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
    var a = addr(sel)
    var ref: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ref)
    return (ref?.takeRetainedValue() as String?) ?? ""
}

var a = addr(kAudioHardwarePropertyDevices)
var size: UInt32 = 0
AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size)
var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids)

guard let bh = ids.first(where: { string($0, kAudioObjectPropertyName).contains("BlackHole") }) else {
    print("BlackHole not found"); exit(1)
}

var outAddr = addr(kAudioHardwarePropertyDefaultOutputDevice)
var current = AudioObjectID(0)
size = UInt32(MemoryLayout<AudioObjectID>.size)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &outAddr, 0, nil, &size, &current)

let realUID = string(current, kAudioDevicePropertyDeviceUID)
let bhUID = string(bh, kAudioDevicePropertyDeviceUID)
print("real output:", string(current, kAudioObjectPropertyName))

let desc: [String: Any] = [
    kAudioAggregateDeviceNameKey: "Multi-Output (BlackHole)",
    kAudioAggregateDeviceUIDKey: "local.multioutput.blackhole",
    kAudioAggregateDeviceIsStackedKey: 1,
    kAudioAggregateDeviceMainSubDeviceKey: realUID,
    kAudioAggregateDeviceSubDeviceListKey: [
        [kAudioSubDeviceUIDKey: realUID],
        [kAudioSubDeviceUIDKey: bhUID, kAudioSubDeviceDriftCompensationKey: 1],
    ],
]
var agg = AudioObjectID(0)
let st = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)
guard st == 0 else { print("create failed:", st); exit(1) }

AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &outAddr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &agg)
print("created and set as default output, id", agg)
