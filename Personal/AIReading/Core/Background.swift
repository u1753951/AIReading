import Foundation
import BackgroundTasks

struct BackgroundStatus {
    var registered = false
    var earliest: Date?
    var issue: String?
    var recent: String?
    var attempts = 0

    var summary: String {
        if let issue { return issue }
        if let earliest { return "已提交 · 最早 " + earliest.display("MM/dd HH:mm") }
        return registered ? "已注册，等待提交" : "注册未成功"
    }

    mutating func submit(identifier: String, now: Date, force: Bool = false,
                         send: (BGAppRefreshTaskRequest) throws -> Void) {
        guard registered else { return }
        // Avoid continually postponing a pending request when users switch apps.
        if !force, earliest != nil { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = now.addingTimeInterval(4 * 3600)
        attempts += 1
        do {
            try send(request)
            earliest = request.earliestBeginDate
            issue = nil
        } catch {
            earliest = nil
            issue = "系统未接受请求（\((error as NSError).code)），回到前台会检查更新。"
        }
    }
}

@MainActor
enum BackgroundRefresh {
    // The real BGTask and the isolated tests use the same expiration and completion path.
    static func handle(store: ReadingStore, schedule: () -> Void,
                       onExpiration: (@escaping @Sendable () -> Void) -> Void,
                       complete: (Bool) -> Void) async {
        schedule()
        let work = Task { @MainActor in
            guard store.library.subscriptionsActive else { return false }
            async let authors = store.people.refresh()
            async let normal = store.refresh(origin: .background)
            async let shelf = store.personal.refresh()
            let results = await (normal, authors, shelf)
            return results.0 || results.1 || results.2
        }
        onExpiration { work.cancel() }
        let success = await work.value && !work.isCancelled
        let result = work.isCancelled ? "已超时" : success ? (store.failures > 0 || (store.people.canRefresh && store.people.failedCount > 0) ? "部分成功" : "成功") : "未完成"
        store.background.recent = Date().display("MM/dd HH:mm:ss") + " · " + result
        if !success { store.retryWhenActive = true }
        complete(success)
    }
}
