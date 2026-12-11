import CoreAudio
import Foundation

/// Mutes and unmutes the default input device.
@MainActor
protocol MicrophoneMuteControlling: AnyObject {
    /// Returns whether the microphone is muted afterwards.
    func toggleMute() throws -> Bool
}

enum MicrophoneMuteError: LocalizedError, Equatable {
    case noInputDevice
    case muteUnsupported
    case coreAudio(OSStatus)

    var errorDescription: String? {
        switch self {
        case .noInputDevice: "No microphone is selected in Sound settings."
        case .muteUnsupported: "The selected microphone can't be muted from software."
        case let .coreAudio(status): "macOS could not change the microphone (status \(status))."
        }
    }
}

@MainActor
final class SystemMicrophoneMuteController: MicrophoneMuteControlling {
    func toggleMute() throws -> Bool {
        let device = try defaultInputDevice()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
            AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue
        else { throw MicrophoneMuteError.muteUnsupported }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted)
        guard status == noErr else { throw MicrophoneMuteError.coreAudio(status) }
        var next: UInt32 = muted == 0 ? 1 : 0
        status = AudioObjectSetPropertyData(device, &address, 0, nil, size, &next)
        guard status == noErr else { throw MicrophoneMuteError.coreAudio(status) }
        return next == 1
    }

    private func defaultInputDevice() throws -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        guard status == noErr else { throw MicrophoneMuteError.coreAudio(status) }
        guard device != kAudioObjectUnknown else { throw MicrophoneMuteError.noInputDevice }
        return device
    }
}
