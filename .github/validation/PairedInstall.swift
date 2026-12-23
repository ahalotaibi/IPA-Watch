import Foundation

enum InstallTransport: Equatable {
    case https, paired, unavailable
    static func resolve(hasHTTPS: Bool, hasPairing: Bool, preferPaired: Bool) -> Self {
        if hasPairing && preferPaired { return .paired }
        if hasHTTPS { return .https }
        if hasPairing { return .paired }
        return .unavailable
    }
}

enum PairedInstallFailure: String, Error {
    case unavailable = "local-paired-unavailable"
    case pairing = "local-paired-pairing-failed"
    case tunnel = "local-paired-tunnel-failed"
    case proxy = "local-paired-proxy-failed"
    case inventory = "local-paired-inventory-failed"
    case afc = "local-paired-afc-failed"
    case staging = "local-paired-staging-failed"
    case submitted = "local-paired-submitted-unverified"
    case selfUpdate = "local-paired-self-update"

    var mayReconnect: Bool {
        switch self {
        case .tunnel, .proxy, .inventory, .afc: return true
        case .unavailable, .pairing, .staging, .submitted, .selfUpdate: return false
        }
    }
}

#if IPA_WATCH_DIRECT_SCAN && IPA_WATCH_ONDEVICE_INSTALL
import Darwin

extension DirectInventory {
    // Call only after the existing signing operation has validated and produced
    // the package. This is an alternative transport, not a signing method.
    static func installSignedPackage(_ ipa: URL, expectedBundleID: String?) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    do {
                        try sendSignedPackage(ipa, expectedBundleID: expectedBundleID)
                    } catch let failure as PairedInstallFailure where failure.mayReconnect {
                        // A stale cellular route may recover. At this point no
                        // bytes have been staged and no install was submitted.
                        Thread.sleep(forTimeInterval: 1.0)
                        try sendSignedPackage(ipa, expectedBundleID: expectedBundleID)
                    }
                })
            }
        }
    }

    // Open a single authenticated remote pairing tunnel for inventory,
    // staging, installation and verification. Never tear it down and
    // reconnect between the inventory and transfer steps.
    private static func sendSignedPackage(_ ipa: URL, expectedBundleID: String?) throws {
        let info = try IPAMetadata.read(ipa)
        guard expectedBundleID.map({ $0.caseInsensitiveCompare(info.bundleId) == .orderedSame }) ?? true else {
            throw PairedInstallFailure.staging
        }
        guard info.bundleId != Bundle.main.bundleIdentifier else { throw PairedInstallFailure.selfUpdate }
        guard let data = try? Data(contentsOf: pairingURL) else { throw PairedInstallFailure.pairing }
        let pairing: OpaquePointer
        do { pairing = try pairingHandle(data) }
        catch { throw PairedInstallFailure.pairing }
        defer { rp_pairing_file_free(pairing) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(49152).bigEndian
        _ = "10.7.0.1".withCString { inet_pton(AF_INET, $0, &address.sin_addr) }
        var adapter: OpaquePointer?
        var handshake: OpaquePointer?
        defer {
            if let handshake { rsd_handshake_free(handshake) }
            if let adapter { adapter_free(adapter) }
        }
        let connection = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socket in
                "IPA Watch".withCString {
                    tunnel_create_rppairing(socket, socklen_t(MemoryLayout<sockaddr_in>.size),
                                            $0, pairing, nil, nil, &adapter, &handshake)
                }
            }
        }
        try checkInstall(connection, .tunnel)
        guard let adapter, let handshake else { throw PairedInstallFailure.tunnel }

        // Use the same proven installation-proxy service as Scan Apps first.
        let before: [InstalledAppRecord]
        do {
            var inventoryProxy: OpaquePointer?
            try checkInstall(installation_proxy_connect_rsd(adapter, handshake, &inventoryProxy), .proxy)
            guard let inventoryProxy else { throw PairedInstallFailure.proxy }
            defer { installation_proxy_client_free(inventoryProxy) }
            do { before = try readInventory(proxy: inventoryProxy) }
            catch { throw PairedInstallFailure.inventory }
        }
        let upgrade = before.contains { $0.bundleIdentifier.caseInsensitiveCompare(info.bundleId) == .orderedSame }
        var afc: OpaquePointer?
        try checkInstall(afc_client_connect_rsd(adapter, handshake, &afc), .afc)
        guard let afc else { throw PairedInstallFailure.afc }
        defer { afc_client_free(afc) }
        var proxy: OpaquePointer?
        try checkInstall(installation_proxy_connect_rsd(adapter, handshake, &proxy), .proxy)
        guard let proxy else { throw PairedInstallFailure.proxy }
        defer { installation_proxy_client_free(proxy) }

        // Only a fresh, random staging file. Never enumerate or remove other files.
        let path = "PublicStaging/IPAWatch-" + UUID().uuidString + ".ipa"
        if let failure = "PublicStaging".withCString({ afc_make_directory(afc, $0) }) {
            idevice_error_free(failure) // directory may already exist
        }
        var submitted = false
        var completed = false
        defer {
            // Leave the staging file alone if the service could still be processing it.
            if !submitted || completed, let err = path.withCString({ afc_remove_path(afc, $0) }) {
                idevice_error_free(err)
            }
        }
        let staged = ipa.path.withCString { local in
            path.withCString { remote in ipa_watch_stage_signed_package(afc, local, remote) }
        }
        try checkInstall(staged, .staging)
        submitted = true
        try checkInstall(path.withCString { ipa_watch_submit_signed_package(proxy, $0, upgrade) }, .submitted)
        completed = true

        // Verify using a fresh proxy service on the SAME authenticated tunnel.
        // Never submit another installation request if this verification fails.
        var verifyProxy: OpaquePointer?
        let verificationConnection = installation_proxy_connect_rsd(adapter, handshake, &verifyProxy)
        try checkInstall(verificationConnection, .submitted)
        guard let verifyProxy else { throw PairedInstallFailure.submitted }
        defer { installation_proxy_client_free(verifyProxy) }
        guard let inventory = try? readInventory(proxy: verifyProxy), inventory.contains(where: { record in
            record.bundleIdentifier.caseInsensitiveCompare(info.bundleId) == .orderedSame
            && (info.version.flatMap { VersionParts($0)?.version }.map { expected in expected == record.installedVersion } ?? true)
            && (info.build.map { expected in expected == record.installedBuildVersion } ?? true)
        }) else { throw PairedInstallFailure.submitted }
    }

    private static func checkInstall(_ error: UnsafeMutablePointer<IdeviceFfiError>?, _ failure: PairedInstallFailure) throws {
        if let error {
            idevice_error_free(error)
            throw failure
        }
    }
}
#endif
