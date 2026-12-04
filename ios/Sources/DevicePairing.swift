#if IPA_WATCH_DIRECT_SCAN
import Foundation
import Combine
import UIKit

@MainActor
final class DevicePairing: ObservableObject, Sendable {
    @Published private(set) var running = false
    @Published private(set) var code: String?
    @Published private(set) var message: String?
    private var service: NetService?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func start() {
        guard #available(iOS 27.0, *), !running else { return }
        running = true
        code = nil
        message = "pairing-settings-steps"
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "IPA Watch Pairing") { [weak self] in
            DispatchQueue.main.async { self?.endBackgroundTime() }
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let context = Unmanaged.passUnretained(self).toOpaque()
            var handle: OpaquePointer?
            let error = "IPA Watch".withCString {
                pairable_host_accept($0, nil, 0, pairingReady, pairingPIN, context, nil, &handle)
            }
            let saved = DirectInventory.saveGeneratedPairing(handle, error: error)
            DispatchQueue.main.async { self.finish(saved) }
        }
    }

    fileprivate func advertise(id: String, port: UInt16, txt: Data) {
        let service = NetService(domain: "local.", type: "_remotepairing-pairable-host._tcp.",
                                 name: id, port: Int32(port))
        service.setTXTRecord(txt)
        self.service = service
        service.publish()
    }

    fileprivate func receive(code: String) {
        self.code = code
        message = "pairing-enter-code"
    }

    private func finish(_ saved: Bool) {
        service?.stop()
        service = nil
        code = nil
        running = false
        message = saved ? "pairing-complete" : "pairing-incomplete"
        endBackgroundTime()
    }

    private func endBackgroundTime() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

private let pairingReady: @convention(c) (UnsafePointer<CChar>?, UInt16, UnsafePointer<UInt8>?, UInt, UnsafeMutableRawPointer?) -> Void = {
    id, port, bytes, length, context in
    guard let id, let bytes, let context else { return }
    let owner = Unmanaged<DevicePairing>.fromOpaque(context).takeUnretainedValue()
    let name = String(cString: id)
    let txt = Data(bytes: bytes, count: Int(length))
    DispatchQueue.main.async { owner.advertise(id: name, port: port, txt: txt) }
}

private let pairingPIN: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = { pin, context in
    guard let pin, let context else { return }
    let owner = Unmanaged<DevicePairing>.fromOpaque(context).takeUnretainedValue()
    let code = String(cString: pin)
    DispatchQueue.main.async { owner.receive(code: code) }
}
#endif
