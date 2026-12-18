import Foundation
import NetworkExtension

/// Packaging/signing probe only. This does not start or route a tunnel.
final class InventoryTunnelProbe: NEPacketTunnelProvider {
    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        completionHandler(NSError(domain: "org.ipawatch.native-scan-signing-probe", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Signing probe only; no tunnel was started."]))
    }
}
