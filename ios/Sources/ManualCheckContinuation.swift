import BackgroundTasks
import Foundation
import UIKit

/// An iOS 26 continuation for a check that the user starts in the app. The
/// persisted check queue remains the source of truth; the system task grants
/// runtime to the same operation, not to a second copy of the check.
@available(iOS 26.0, *)
@MainActor
final class ManualCheckContinuation {
    static let shared = ManualCheckContinuation()
    private let identifierPrefix = "org.ipawatch.app.check-all."

    private func identifier(_ id: UUID) -> String { identifierPrefix + id.uuidString }
    private var run: UUID?
    private var systemTask: BGContinuedProcessingTask?
    private var onExpiration: (() -> Void)?
    private var status = (completed: 0, total: 1)

    private func register(_ id: UUID) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier(id), using: nil) { task in
            Task { @MainActor in
                guard let continued = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.accept(continued, id: id)
            }
        }
    }

    func begin(expired: @escaping () -> Void) -> UUID? {
        guard run == nil, UIApplication.shared.applicationState == .active else { return nil }
        // Some signing tools change the bundle ID without updating its task
        // identifiers. Such installs still use the legacy grace period.
        guard Bundle.main.bundleIdentifier == "org.ipawatch.app" else { return nil }
        let id = UUID()
        guard register(id) else { return nil }
        run = id
        onExpiration = expired
        status = (0, 1)
        let request = BGContinuedProcessingTaskRequest(identifier: identifier(id), title: "IPA Watch",
                                                       subtitle: WatchLanguage.text("checking"))
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            return id
        } catch {
            run = nil
            onExpiration = nil
            return nil
        }
    }

    private func accept(_ task: BGContinuedProcessingTask, id: UUID) {
        guard run == id, systemTask == nil else {
            task.setTaskCompleted(success: false)
            return
        }
        systemTask = task
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                guard let self, self.run == id else { return }
                self.onExpiration?()
                self.finish(id, success: false)
            }
        }
        report(completed: status.completed, total: status.total)
    }

    func isRunning(_ id: UUID) -> Bool { run == id && systemTask != nil }

    func report(completed: Int, total: Int) {
        status = (completed, max(total, 1))
        systemTask?.progress.totalUnitCount = Int64(status.total)
        systemTask?.progress.completedUnitCount = Int64(min(completed, status.total))
    }

    func finish(_ id: UUID, success: Bool) {
        guard run == id else { return }
        run = nil
        onExpiration = nil
        if let task = systemTask {
            systemTask = nil
            task.expirationHandler = nil
            task.setTaskCompleted(success: success)
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier(id))
        }
    }
}
