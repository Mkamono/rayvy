import AppKit
import CoreAudio
import IOKit.pwr_mgt

/// Only inspect activity at expiry. No audio samples or screen contents are accessed.
enum PlaybackGuard {
    static func isBusy(_ app: NSRunningApplication) -> Bool {
        var assertions: Unmanaged<CFDictionary>?
        if IOPMCopyAssertionsByProcess(&assertions) == kIOReturnSuccess,
           let groups = assertions?.takeRetainedValue() as? [NSNumber: [[String: Any]]] {
            for (pid, list) in groups where list.contains(where: {
                $0["AssertType"] as? String == "PreventUserIdleDisplaySleep" && ($0["AssertLevel"] as? Int) != 0
            }) {
                if belongs(pid.int32Value, to: app) { return true }
            }
        }
        var list = address(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else {
            // Older systems lack per-process audio information.
            return outputDeviceBusy()
        }
        guard size > 0 else { return false }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &objects) == noErr else { return true }
        for object in objects where read(object, kAudioProcessPropertyIsRunningOutput) == 1 {
            if let pid = read(object, kAudioProcessPropertyPID), belongs(pid_t(bitPattern: pid), to: app) { return true }
        }
        return false
    }

    private static func belongs(_ pid: pid_t, to app: NSRunningApplication) -> Bool {
        if pid == app.processIdentifier { return true }
        guard let helper = NSRunningApplication(processIdentifier: pid) else { return false }
        if let root = app.bundleURL?.path, helper.executableURL?.path.hasPrefix(root + "/") == true { return true }
        guard let id = app.bundleIdentifier, let other = helper.bundleIdentifier else { return false }
        return other == id || other.hasPrefix(id + ".") ||
            (id == "com.apple.Safari" && other.hasPrefix("com.apple.WebKit."))
    }

    private static func outputDeviceBusy() -> Bool {
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        else { return true }
        return read(device, kAudioDevicePropertyDeviceIsRunningSomewhere) != 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var key = address(selector)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var value: UInt32 = 0
        return AudioObjectGetPropertyData(object, &key, 0, nil, &size, &value) == noErr ? value : nil
    }
}
