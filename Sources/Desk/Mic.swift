import CoreAudio
import Foundation

/// Mutes the microphone the way MuteKey does: the input device's volume goes to 0 (and its mute
/// switch on, where it has one); unmuting puts back the volume it had. Stays muted across a change
/// of input device (AirPods connecting, say): the new one is muted too.
final class Mic {
    static let shared = Mic()
    var onChange: ((Bool) -> Void)?

    private let defaults = UserDefaults.standard
    private(set) var muted: Bool {
        get { defaults.bool(forKey: "mic.muted") }
        set { defaults.set(newValue, forKey: "mic.muted"); onChange?(newValue) }
    }

    init() {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            guard let self, self.muted else { return }
            self.apply(true)
        }
        // What the device says wins over what we remember (it may have been changed elsewhere).
        if let d = Mic.device(), let v = volume(d) { defaults.set(v == 0 || isMuted(d), forKey: "mic.muted") }
    }

    func toggle() {
        muted.toggle()
        apply(muted)
    }

    private func apply(_ mute: Bool) {
        guard let d = Mic.device() else { return }
        let key = "mic.volume.\(uid(d))"
        if mute {
            if let v = volume(d), v > 0 { defaults.set(v, forKey: key) }
            setVolume(d, 0)
            setMute(d, true)
        } else {
            setMute(d, false)
            let saved = defaults.object(forKey: key) as? Float ?? 0.75
            setVolume(d, saved > 0 ? saved : 0.75)
        }
    }

    // MARK: Core Audio

    static func device() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return err == noErr && id != 0 ? id : nil
    }

    private func uid(_ d: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(d, &addr, 0, nil, &size, &uid) == noErr, let s = uid?.takeRetainedValue() else {
            return "\(d)"
        }
        return s as String
    }

    /// The main element, else channel 1 and 2 (some devices only have per-channel volume).
    private func volumeElements(_ d: AudioDeviceID) -> [UInt32] {
        for els in [[kAudioObjectPropertyElementMain], [1, 2], [1]] {
            if els.allSatisfy({ has(d, kAudioDevicePropertyVolumeScalar, $0) }) { return els }
        }
        return []
    }

    private func volume(_ d: AudioDeviceID) -> Float? {
        guard let el = volumeElements(d).first else { return nil }
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioDevicePropertyVolumeScalar, el)
        return AudioObjectGetPropertyData(d, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    private func setVolume(_ d: AudioDeviceID, _ v: Float) {
        for el in volumeElements(d) {
            var value = Float32(v)
            var addr = address(kAudioDevicePropertyVolumeScalar, el)
            AudioObjectSetPropertyData(d, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        }
    }

    private func isMuted(_ d: AudioDeviceID) -> Bool {
        guard has(d, kAudioDevicePropertyMute, kAudioObjectPropertyElementMain) else { return false }
        var v = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(kAudioDevicePropertyMute, kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(d, &addr, 0, nil, &size, &v) == noErr && v != 0
    }

    private func setMute(_ d: AudioDeviceID, _ on: Bool) {
        guard has(d, kAudioDevicePropertyMute, kAudioObjectPropertyElementMain) else { return }
        var v = UInt32(on ? 1 : 0)
        var addr = address(kAudioDevicePropertyMute, kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(d, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }

    private func address(_ sel: AudioObjectPropertySelector, _ el: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioDevicePropertyScopeInput, mElement: el)
    }

    private func has(_ d: AudioDeviceID, _ sel: AudioObjectPropertySelector, _ el: UInt32) -> Bool {
        var addr = address(sel, el)
        guard AudioObjectHasProperty(d, &addr) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(d, &addr, &settable) == noErr && settable.boolValue
    }
}
