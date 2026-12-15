import Combine
import CryptoKit
import Foundation

struct BackgroundIPARequest: Codable, Equatable {
    let id: UUID
    let asset: Release.Asset
    let installer: String
    let expectedBundleID: String?
    let createdAt: Date

    init(asset: Release.Asset, installer: SigningInstaller, expectedBundleID: String?, id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.asset = asset
        self.installer = installer.rawValue
        self.expectedBundleID = expectedBundleID
        self.createdAt = createdAt
    }

    var fileName: String? {
        guard publicURL(asset.url.absoluteString) != nil else { return nil }
        let name = URL(fileURLWithPath: asset.name.replacingOccurrences(of: "\\", with: "/")).lastPathComponent
        guard isAppIPA(name), !name.hasPrefix("."), name.utf8.count <= 240 else { return nil }
        return name
    }
}

struct BackgroundIPAStorage {
    let root: URL

    static var application: Self {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self(root: folder.appendingPathComponent("BackgroundIPADownloads", isDirectory: true))
    }

    func directory(_ id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func destination(_ request: BackgroundIPARequest) -> URL? {
        request.fileName.map { directory(request.id).appendingPathComponent($0) }
    }

    func write(_ request: BackgroundIPARequest) throws {
        guard destination(request) != nil else { throw ImportError.invalidDownload }
        var root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        let folder = directory(request.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            try JSONEncoder().encode(request).write(to: folder.appendingPathComponent("request.json"), options: .atomic)
        } catch {
            remove(request.id)
            throw error
        }
    }

    func read(_ id: UUID) -> BackgroundIPARequest? {
        let url = directory(id).appendingPathComponent("request.json")
        guard let data = try? Data(contentsOf: url),
              let request = try? JSONDecoder().decode(BackgroundIPARequest.self, from: data),
              request.id == id, request.fileName != nil else { return nil }
        return request
    }

    func all() -> [BackgroundIPARequest] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { UUID(uuidString: $0.lastPathComponent) }.compactMap(read)
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: directory(id))
    }

    func stage(_ temporary: URL, response: URLResponse?, request: BackgroundIPARequest) throws -> URL {
        guard let http = response as? HTTPURLResponse, let final = http.url,
              publicURL(final.absoluteString) != nil, let destination = destination(request) else {
            throw ImportError.invalidDownload
        }
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        let handle = try FileHandle(forReadingFrom: temporary)
        defer { try? handle.close() }
        guard try handle.read(upToCount: 4) == Data([0x50, 0x4B, 0x03, 0x04]) else {
            throw ImportError.invalidDownload
        }
        if let published = request.asset.digest?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           published.hasPrefix("sha256:") ||
            published.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil {
            let expected = published.hasPrefix("sha256:") ? String(published.dropFirst(7)) : published
            try handle.seek(toOffset: 0)
            var digest = SHA256()
            while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty { digest.update(data: bytes) }
            let actual = digest.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == expected else { throw ImportError.invalidDownload }
        }
        let metadata = try IPAMetadata.read(temporary)
        if let expected = request.expectedBundleID,
           expected.caseInsensitiveCompare(metadata.bundleId) != .orderedSame {
            throw ImportError.invalidDownload
        }
        // The URLSession file is only valid during its delegate call. Move it now,
        // and expose its final name only after checks complete.
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }
}

@MainActor
final class BackgroundIPADownloads: ObservableObject {
    static let shared = BackgroundIPADownloads()
    static let sessionIdentifier = (Bundle.main.bundleIdentifier ?? "org.ipawatch.app") + ".ipa.downloads"

    enum Status {
        case downloading(Int64, Int64)
        case ready(URL)
        case failed(Error)

        var isDownloading: Bool {
            if case .downloading = self { return true }
            return false
        }
    }

    struct Transfer {
        let request: BackgroundIPARequest
        let status: Status
    }

    @Published private(set) var transfers: [URL: Transfer] = [:]
    @Published private(set) var finishedDownload: URL?
    private let storage = BackgroundIPAStorage.application
    private var tasks: [UUID: URLSessionDownloadTask] = [:]
    private var systemCompletion: (() -> Void)?

    private lazy var delegate = BackgroundIPADownloadDelegate(
        storage: storage,
        progress: { [weak self] id, received, total in self?.progress(id, received, total) },
        result: { [weak self] id, result in self?.complete(id, result) },
        eventsFinished: { [weak self] in self?.eventsFinished() }
    )

    private lazy var session: URLSession = {
        let settings = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        settings.sessionSendsLaunchEvents = true
        settings.isDiscretionary = false
        settings.timeoutIntervalForResource = 24 * 60 * 60
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        return URLSession(configuration: settings, delegate: delegate, delegateQueue: queue)
    }()

    private init() {
        for request in storage.all().sorted(by: { $0.createdAt < $1.createdAt }) {
            // Keep completed transfers available across relaunches without
            // keeping old multi-gigabyte exports indefinitely.
            if let file = storage.destination(request), FileManager.default.fileExists(atPath: file.path) {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                    ?? request.createdAt
                if Date().timeIntervalSince(modified) > 48 * 60 * 60 {
                    storage.remove(request.id)
                } else {
                    transfers[request.asset.url] = Transfer(request: request, status: .ready(file))
                }
            } else {
                transfers[request.asset.url] = Transfer(request: request, status: .downloading(0, 0))
            }
        }
        // Completion callbacks and this snapshot can race after an OS relaunch.
        // Do not delete restored request files just because a completed task has
        // already disappeared from the daemon's task list.
        session.getAllTasks { [weak self] found in
            DispatchQueue.main.async {
                guard let self else { return }
                let live = Set(found.compactMap { $0.taskDescription.flatMap(UUID.init(uuidString:)) })
                for case let task as URLSessionDownloadTask in found {
                    guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)),
                          let transfer = self.transfer(id), transfer.status.isDownloading else {
                        task.cancel()
                        continue
                    }
                    self.tasks[id] = task
                    self.progress(id, task.countOfBytesReceived, task.countOfBytesExpectedToReceive)
                    if task.state == .suspended { task.resume() }
                }
                // Allow any queued completion delegate events to catch up.
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.reconcileRestoredTasks(live)
                }
            }
        }
    }

    func receiveBackgroundEvents(_ completion: @escaping () -> Void) {
        systemCompletion = completion
        _ = session
    }

    private func eventsFinished() {
        guard let completion = systemCompletion else { return }
        systemCompletion = nil
        completion()
    }

    private func transfer(_ id: UUID) -> Transfer? {
        transfers.values.first { $0.request.id == id }
    }

    private func reconcileRestoredTasks(_ live: Set<UUID>) {
        for transfer in Array(transfers.values) where transfer.status.isDownloading {
            let request = transfer.request
            guard !live.contains(request.id), tasks[request.id] == nil else { continue }
            if let file = storage.destination(request), FileManager.default.fileExists(atPath: file.path) {
                complete(request.id, .success(file))
            } else {
                // Explicit force quit is one example where iOS cancels transfers.
                // Leave a retry state but keep the request available for a late delegate event.
                transfers[request.asset.url] = Transfer(request: request, status: .failed(URLError(.networkConnectionLost)))
            }
        }
    }

    func start(_ asset: Release.Asset, installer: SigningInstaller, expectedBundleID: String? = nil) {
        guard transfers[asset.url]?.status.isDownloading != true else { return }
        cancel(asset.url)
        let request = BackgroundIPARequest(asset: asset, installer: installer, expectedBundleID: expectedBundleID)
        do {
            try storage.write(request)
            let task = session.downloadTask(with: URLRequest(url: asset.url, timeoutInterval: 90))
            task.taskDescription = request.id.uuidString
            tasks[request.id] = task
            transfers[asset.url] = Transfer(request: request, status: .downloading(0, 0))
            task.resume()
        } catch {
            transfers[asset.url] = Transfer(request: request, status: .failed(error))
        }
    }

    func cancel(_ url: URL) {
        guard let transfer = transfers.removeValue(forKey: url) else { return }
        tasks.removeValue(forKey: transfer.request.id)?.cancel()
        storage.remove(transfer.request.id)
    }

    private func progress(_ id: UUID, _ received: Int64, _ total: Int64) {
        guard let transfer = transfer(id), transfer.status.isDownloading else { return }
        transfers[transfer.request.asset.url] = Transfer(request: transfer.request, status: .downloading(received, total))
    }

    private func complete(_ id: UUID, _ result: Result<URL, Error>) {
        tasks[id] = nil
        guard let transfer = transfer(id) else { return }
        let request = transfer.request
        switch result {
        case .success(let file):
            transfers[request.asset.url] = Transfer(request: request, status: .ready(file))
            finishedDownload = request.asset.url
        case .failure(let error):
            if case .ready = transfer.status { return }
            storage.remove(request.id)
            transfers[request.asset.url] = Transfer(request: request, status: .failed(error))
        }
    }
}

private final class BackgroundIPADownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let storage: BackgroundIPAStorage
    private let progress: @MainActor (UUID, Int64, Int64) -> Void
    private let result: @MainActor (UUID, Result<URL, Error>) -> Void
    private let eventsFinished: @MainActor () -> Void
    // The session owns a serial delegate queue; don't publish a SwiftUI update
    // for every network chunk when an IPA is several gigabytes.
    private var lastProgressAt: [UUID: TimeInterval] = [:]

    init(storage: BackgroundIPAStorage, progress: @escaping @MainActor (UUID, Int64, Int64) -> Void,
         result: @escaping @MainActor (UUID, Result<URL, Error>) -> Void,
         eventsFinished: @escaping @MainActor () -> Void) {
        self.storage = storage
        self.progress = progress
        self.result = result
        self.eventsFinished = eventsFinished
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.flatMap { publicURL($0.absoluteString) } == nil ? nil : request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - (lastProgressAt[id] ?? -Double.infinity) >= 0.2 ||
                totalBytesWritten == totalBytesExpectedToWrite else { return }
        lastProgressAt[id] = now
        DispatchQueue.main.async { self.progress(id, totalBytesWritten, totalBytesExpectedToWrite) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)),
              let request = storage.read(id) else { return }
        let staged = Result { try storage.stage(location, response: downloadTask.response, request: request) }
        DispatchQueue.main.async { self.result(id, staged) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        lastProgressAt[id] = nil
        if let error { DispatchQueue.main.async { self.result(id, .failure(error)) } }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async { self.eventsFinished() }
    }
}
