import Foundation

enum DirectInventoryError: String, Error {
    case pairing = "direct-scan-invalid-pairing"
    case connection = "direct-scan-connection"
    case inventory = "direct-scan-inventory"
}

enum DirectInventory {
    static func records(from plists: [[String: Any]]) -> [InstalledAppRecord] {
        var seen = Set<String>()
        let records: [InstalledAppRecord] = plists.compactMap { info in
            guard info["ProfileValidated"] != nil,
                  let raw = info["CFBundleIdentifier"] as? String,
                  let bundle = WatchStore.validSearchBundleID(raw) else { return nil }
            let entitlements = info["Entitlements"] as? [String: Any]
            let signer = info["SignerIdentity"] as? String ?? ""
            guard entitlements?["beta-reports-active"] as? Bool != true,
                  signer.caseInsensitiveCompare("Apple iPhone OS Application Signing") != .orderedSame,
                  seen.insert(bundle.lowercased()).inserted else { return nil }
            let name = [info["CFBundleDisplayName"], info["CFBundleName"]]
                .compactMap { $0 as? String }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return InstalledAppRecord(bundleIdentifier: bundle, originalBundleIdentifier: originalBundle(bundle, entitlements: entitlements),
                                      name: name ?? bundle,
                                      installedVersion: VersionParts(info["CFBundleShortVersionString"] as? String ?? "")?.version,
                                      installedBuildVersion: buildNumber(info["CFBundleVersion"]),
                                      installedTweakVersion: nil, installedTweakBuildVersion: nil)
        }
        let byOriginal = Dictionary(grouping: records) { $0.bundleId.lowercased() }
        return records.map { record in
            guard record.originalBundleIdentifier != nil,
                  byOriginal[record.bundleId.lowercased(), default: []].count > 1 else { return record }
            return InstalledAppRecord(bundleIdentifier: record.bundleIdentifier, originalBundleIdentifier: nil,
                                      name: record.name, installedVersion: record.installedVersion,
                                      installedBuildVersion: record.installedBuildVersion,
                                      installedTweakVersion: record.installedTweakVersion,
                                      installedTweakBuildVersion: record.installedTweakBuildVersion)
        }.sorted { ($0.name ?? $0.bundleId).localizedStandardCompare($1.name ?? $1.bundleId) == .orderedAscending }
    }

    private static func originalBundle(_ signed: String, entitlements: [String: Any]?) -> String? {
        guard let team = entitlements?["com.apple.developer.team-identifier"] as? String,
              team.range(of: #"^[A-Z0-9]{10}$"#, options: .regularExpression) != nil,
              entitlements?["application-identifier"] as? String == team + "." + signed else { return nil }
        let suffix = "." + team
        guard signed.hasSuffix(suffix) else { return nil }
        var original = String(signed.dropLast(suffix.count))
        if original.hasPrefix(team + ".") { original.removeFirst(team.count + 1) }
        return WatchStore.validSearchBundleID(original)
    }
}

#if IPA_WATCH_DIRECT_SCAN
import Darwin
import Network

enum DirectInventoryNetwork: Sendable {
    case unknown, wiFi, cellular, other

    static func changes() -> AsyncStream<Self> {
        AsyncStream { stream in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                if path.usesInterfaceType(.wifi) { stream.yield(.wiFi) }
                else if path.usesInterfaceType(.cellular) { stream.yield(.cellular) }
                else { stream.yield(.other) }
            }
            stream.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "org.ipawatch.inventory-network"))
        }
    }
}

extension DirectInventory {
    private static var pairingURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("device-pairing.plist")
    }

    static var hasPairing: Bool { FileManager.default.fileExists(atPath: pairingURL.path) }

    static func importPairing(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 1024 * 1024
        guard let data = try file.read(upToCount: limit + 1), !data.isEmpty, data.count <= limit else {
            throw DirectInventoryError.pairing
        }
        let handle = try pairingHandle(data)
        rp_pairing_file_free(handle)
        try savePairing(data)
    }

    static func saveGeneratedPairing(_ handle: OpaquePointer?, error: UnsafeMutablePointer<IdeviceFfiError>?) -> Bool {
        defer { if let handle { rp_pairing_file_free(handle) } }
        do {
            try check(error, .pairing)
            guard let handle else { return false }
            var bytes: UnsafeMutablePointer<UInt8>?
            var count: UInt = 0
            try check(rp_pairing_file_to_bytes(handle, &bytes, &count), .pairing)
            guard let bytes else { return false }
            defer { idevice_data_free(bytes, count) }
            try savePairing(Data(bytes: bytes, count: Int(count)))
            return true
        } catch {
            return false
        }
    }

    private static func savePairing(_ data: Data) throws {
        let directory = pairingURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var destination = pairingURL
        try data.write(to: destination, options: [.atomic, .completeFileProtection])
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try destination.setResourceValues(resources)
    }

    private static func pairingHandle(_ data: Data) throws -> OpaquePointer {
        var handle: OpaquePointer?
        let error = data.withUnsafeBytes {
            rp_pairing_file_from_bytes($0.bindMemory(to: UInt8.self).baseAddress, UInt(data.count), &handle)
        }
        try check(error, .pairing)
        guard let handle else { throw DirectInventoryError.pairing }
        return handle
    }

    static func scan() throws -> [InstalledAppRecord] {
        guard let data = try? Data(contentsOf: pairingURL) else { throw DirectInventoryError.pairing }
        let pairing = try pairingHandle(data)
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
        let tunnelError = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socket in
                "IPA Watch".withCString {
                    tunnel_create_rppairing(socket, socklen_t(MemoryLayout<sockaddr_in>.size),
                                            $0, pairing, nil, nil, &adapter, &handshake)
                }
            }
        }
        try check(tunnelError, .connection)
        guard let adapter, let handshake else { throw DirectInventoryError.connection }

        var proxy: OpaquePointer?
        try check(installation_proxy_connect_rsd(adapter, handshake, &proxy), .inventory)
        guard let proxy else { throw DirectInventoryError.inventory }
        defer { installation_proxy_client_free(proxy) }
        var buffer: UnsafeMutableRawPointer?
        var count = 0
        let browseError = "User".withCString {
            installation_proxy_get_apps(proxy, $0, nil, 0, &buffer, &count)
        }
        try check(browseError, .inventory)
        guard let buffer else { return [] }
        let entries = buffer.assumingMemoryBound(to: plist_t?.self)
        defer {
            idevice_plist_array_free(entries, UInt(count))
            idevice_data_free(buffer.assumingMemoryBound(to: UInt8.self), UInt(count * MemoryLayout<plist_t?>.stride))
        }
        guard count <= 5_000 else { throw DirectInventoryError.inventory }
        let metadata: [[String: Any]] = (0..<count).compactMap { index in
            var bytes: UnsafeMutablePointer<CChar>?
            var length: UInt32 = 0
            guard plist_to_bin(entries[index], &bytes, &length) == PLIST_ERR_SUCCESS,
                  let bytes else { return nil }
            defer { plist_mem_free(bytes) }
            guard length > 0, length <= 1024 * 1024 else { return nil }
            return (try? PropertyListSerialization.propertyList(
                from: Data(bytes: bytes, count: Int(length)), format: nil)) as? [String: Any]
        }
        return records(from: metadata)
    }

    private static func check(_ error: UnsafeMutablePointer<IdeviceFfiError>?, _ reason: DirectInventoryError) throws {
        if let error {
            idevice_error_free(error)
            throw reason
        }
    }
}
#endif
