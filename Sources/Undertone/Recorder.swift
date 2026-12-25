import AVFoundation
import CoreAudio
import IOKit
import UndertoneCore

struct Microphone: Identifiable, Hashable {
    let id: String
    let name: String
    let isBluetooth: Bool
    let isBuiltIn: Bool
}

/// Captures 16 kHz mono audio. Uses AVCaptureSession so a microphone can be chosen without
/// touching the system default input or the output device.
final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    enum Failure: LocalizedError {
        case noMicrophone, cannotOpen(String)
        var errorDescription: String? {
            switch self {
            case .noMicrophone: return "No microphone found."
            case .cannotOpen(let n): return "\(n) could not be opened."
            }
        }
    }

    private let queue = DispatchQueue(label: "undertone.audio", qos: .userInteractive)
    private let control = DispatchQueue(label: "undertone.audio.control", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var samples: [Float] = []
    private var voice = VoiceActivity()
    private var recovery: FileHandle?
    private var delivering = false

    var onLevel: ((Float) -> Void)?
    var onReady: (() -> Void)?
    var onInterrupted: (() -> Void)?

    static let recoveryFile = Folders.root.appendingPathComponent("recovery.f32")

    static func microphones() -> [Microphone] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices.map {
                let t = UInt32(bitPattern: $0.transportType)
                return Microphone(
                    id: $0.uniqueID, name: $0.localizedName,
                    isBluetooth: t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE,
                    isBuiltIn: t == kAudioDeviceTransportTypeBuiltIn)
            }
    }

    static var lidClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?
            .takeRetainedValue() as? Bool ?? false
    }

    /// A chosen microphone wins. Otherwise the system default, except that Bluetooth headsets are
    /// swapped for the built-in microphone: opening a headset mic drops it to call quality.
    static func pick(_ settings: AppSettings) -> AVCaptureDevice? {
        if let id = settings.microphoneID, let d = AVCaptureDevice(uniqueID: id), d.isConnected { return d }
        let fallback = AVCaptureDevice.default(for: .audio)
        guard settings.avoidBluetoothMic, !lidClosed, let f = fallback else { return fallback }
        let all = microphones()
        if all.first(where: { $0.id == f.uniqueID })?.isBluetooth == true, let b = all.first(where: \.isBuiltIn) {
            return AVCaptureDevice(uniqueID: b.id) ?? f
        }
        return f
    }

    func start(settings: AppSettings, completion: @escaping (Result<String, Error>) -> Void) {
        control.async { [self] in
            stopSession()
            queue.sync { samples = []; voice = VoiceActivity(); delivering = false }
            guard let device = Self.pick(settings) else { return completion(.failure(Failure.noMicrophone)) }
            let s = AVCaptureSession()
            let out = AVCaptureAudioDataOutput()
            out.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
            out.setSampleBufferDelegate(self, queue: queue)
            guard let input = try? AVCaptureDeviceInput(device: device), s.canAddInput(input), s.canAddOutput(out) else {
                return completion(.failure(Failure.cannotOpen(device.localizedName)))
            }
            s.addInput(input)
            s.addOutput(out)
            FileManager.default.createFile(
                atPath: Self.recoveryFile.path, contents: nil, attributes: [.posixPermissions: 0o600])
            let handle = try? FileHandle(forWritingTo: Self.recoveryFile)
            queue.sync { recovery = handle }
            NotificationCenter.default.addObserver(
                self, selector: #selector(interrupted), name: AVCaptureSession.runtimeErrorNotification, object: s)
            NotificationCenter.default.addObserver(
                self, selector: #selector(interrupted), name: AVCaptureDevice.wasDisconnectedNotification, object: device)
            session = s
            s.startRunning()
            completion(s.isRunning ? .success(device.localizedName) : .failure(Failure.cannotOpen(device.localizedName)))
        }
    }

    /// Stops and hands back everything captured.
    func stop(completion: @escaping ([Float], VoiceActivity) -> Void) {
        control.async { [self] in
            stopSession()
            let (all, heard) = queue.sync { () -> ([Float], VoiceActivity) in
                try? recovery?.close()
                recovery = nil
                return (samples, voice)
            }
            completion(all, heard)
        }
    }

    func snapshot() -> [Float] { queue.sync { samples } }
    func activity() -> VoiceActivity { queue.sync { voice } }

    static func clearRecovery() { try? FileManager.default.removeItem(at: recoveryFile) }

    /// Audio left behind by a crash or a forced quit mid-dictation.
    static func recovered() -> [Float]? {
        guard let d = try? Data(contentsOf: recoveryFile), d.count >= 4 * 8_000 else { return nil }
        return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private func stopSession() {
        guard let s = session else { return }
        NotificationCenter.default.removeObserver(self)
        if s.isRunning { s.stopRunning() }
        session = nil
    }

    @objc private func interrupted() { onInterrupted?() }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
        let bytes = CMBlockBufferGetDataLength(block)
        let count = bytes / MemoryLayout<Float>.size
        guard count > 0 else { return }
        var chunk = [Float](repeating: 0, count: count)
        guard CMBlockBufferCopyDataBytes(
            block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: &chunk) == noErr
        else { return }
        samples.append(contentsOf: chunk)
        voice.add(chunk)
        chunk.withUnsafeBytes { try? recovery?.write(contentsOf: Data($0)) }
        if !delivering { delivering = true; onReady?() }
        let power = chunk.reduce(0) { $0 + $1 * $1 } / Float(count)
        onLevel?(power.squareRoot())
    }
}

/// Mutes the speakers during dictation and always puts them back, even after a crash.
enum SpeakerMute {
    private static let flag = "undertoneMutedOutput"

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func output() -> AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }
    private static func isMuted(_ id: AudioDeviceID) -> Bool {
        var v: UInt32 = 0, size = UInt32(4)
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v)
        return v == 1
    }
    private static func set(_ id: AudioDeviceID, _ on: Bool) {
        var v: UInt32 = on ? 1 : 0
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v)
    }
    static func mute() {
        let id = output()
        guard !isMuted(id) else { return }
        UserDefaults.standard.set(Int(id), forKey: flag)
        set(id, true)
    }
    static func restore() {
        guard let id = UserDefaults.standard.object(forKey: flag) as? Int else { return }
        UserDefaults.standard.removeObject(forKey: flag)
        set(AudioDeviceID(id), false)
    }
}
