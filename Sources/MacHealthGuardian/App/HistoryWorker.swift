import Foundation
import MacHealthGuardianCore

/// Every access to the store goes through this FIFO, including clear, export and shutdown.
final class HistoryWorker: @unchecked Sendable {
    let root: URL
    private let queue = DispatchQueue(label: "ddq.monitor.history", qos: .utility)
    private let store: HistoryStore
    init(root: URL, options: HistoryOptions) {
        self.root = root
        self.store = HistoryStore(root: root, options: options)
    }
    func change(
        _ update: @escaping @Sendable (HistoryStore) -> Void,
        reply: @escaping @MainActor @Sendable (ArchiveInfo) -> Void
    ) {
        queue.async { [self] in
            update(store)
            let result = store.info
            DispatchQueue.main.async { reply(result) }
        }
    }
    func fetch(
        days: Bool, from: Date? = nil, through: Date? = nil,
        reply: @escaping @MainActor @Sendable (Result<[Report], Error>) -> Void
    ) {
        queue.async { [self] in
            let result = Result { try store.reports(days: days, at: through ?? Date(), from: from) }
            DispatchQueue.main.async { reply(result) }
        }
    }
    /// Fetch at most one day of minute summaries per turn. Yield to pending samples
    /// between chunks instead of materializing all rows of a multi-month history.
    func export(days: Bool, url: URL, reply: @escaping @MainActor @Sendable (String) -> Void) {
        queue.async { [self] in
            let scratch = url.deletingLastPathComponent().appendingPathComponent(".ddq-" + UUID().uuidString)
            let end = Date()
            let start = end.addingTimeInterval(-86400 * Double(days ? 90 : store.options.days))
            do {
                try Data().write(to: scratch, options: .withoutOverwriting)
                let stream = try FileHandle(forWritingTo: scratch)
                writeBatch(
                    days: days, url: url, scratch: scratch, stream: stream, start: start, end: end, count: 0,
                    epoch: revision, reply: reply)
            } catch {
                try? FileManager.default.removeItem(at: scratch)
                DispatchQueue.main.async { reply(error.localizedDescription) }
            }
        }
    }
    private var revision = 0
    private func writeBatch(
        days: Bool, url: URL, scratch: URL, stream: FileHandle, start: Date, end: Date, count: Int,
        epoch: Int, reply: @escaping @MainActor @Sendable (String) -> Void
    ) {
        do {
            guard epoch == revision else { throw CancellationError() }
            let until = days ? end : min(end, start.addingTimeInterval(86399))
            let rows = try store.reports(days: days, at: until, from: start)
            if !rows.isEmpty {
                try autoreleasepool {
                    let content = Report.csv(rows, includeHeader: count == 0)
                    try stream.write(contentsOf: Data(content.utf8))
                }
            }
            let total = count + rows.count
            if until < end {
                let next = Date(timeIntervalSince1970: floor(until.timeIntervalSince1970) + 1)
                queue.async { [self] in
                    writeBatch(
                        days: days, url: url, scratch: scratch, stream: stream, start: next, end: end,
                        count: total, epoch: epoch, reply: reply)
                }
                return
            }
            try stream.close()
            guard total > 0 else { throw ExportFailure() }
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: scratch)
            } else {
                try FileManager.default.moveItem(at: scratch, to: url)
            }
            DispatchQueue.main.async { reply("已导出 \(total) 条记录") }
        } catch {
            try? stream.close()
            try? FileManager.default.removeItem(at: scratch)
            DispatchQueue.main.async { reply(error.localizedDescription) }
        }
    }
    func invalidateExport() {
        queue.async { [self] in revision += 1 }
    }
    func flush() { queue.sync { store.flush() } }
    private struct ExportFailure: LocalizedError { var errorDescription: String? { "暂无可导出的汇总记录" } }
}
