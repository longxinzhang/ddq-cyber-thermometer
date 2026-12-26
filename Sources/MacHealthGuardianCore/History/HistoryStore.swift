import Foundation
import SQLite3

/// Owned by a single serial worker. Only minute rollups, day rollups and events reach SQLite.
public final class HistoryStore {
    public let root: URL
    public private(set) var options: HistoryOptions
    public private(set) var info = ArchiveInfo()
    private var db: OpaquePointer?
    private var minute: Report?
    private var lastTime: Double?
    private var dirty = false
    private var lastAttempt: Date?
    private let space: (URL) -> Int64
    private let files = FileManager.default
    private var directory: URL { root.appendingPathComponent("History") }
    private var database: URL { directory.appendingPathComponent("monitor-v1.sqlite") }
    private var calendar: Calendar { Calendar.current }
    private var retention: Int { options.days }
    public init(
        root: URL, options: HistoryOptions, freeSpace: @escaping (URL) -> Int64 = HistoryStore.available
    ) {
        self.root = root
        self.options = options
        space = freeSpace
    }
    public static func available(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? 0)
    }
    deinit { if let db { sqlite3_close(db) } }

    public func prepare(at date: Date) {
        info.problem = nil
        lastAttempt = date
        do {
            info.bytes = try usage()
            guard options.enabled else { return }
            try checkSpace()
            if db == nil { try open() }
            try transaction {
                try prune(at: date)
                if !options.names { try sql("UPDATE events SET name=NULL WHERE name IS NOT NULL") }
            }
            let stamp = Self.minuteStart(date)
            let day = calendar.startOfDay(for: date)
            if minute == nil { minute = try lookup(kind: 0, date: stamp) }
            if info.today == nil { info.today = try lookup(kind: 1, date: day) }
            info.events = try loadEvents()
            info.problem = nil
            info.bytes = try usage()
        } catch { info.problem = error.localizedDescription }
    }

    public func configure(_ new: HistoryOptions, at date: Date) {
        flush()
        // Prune using the old journal budget first. A large shrink must not run
        // under the smaller cap until the original database has released pages.
        if new.limitMB < options.limitMB, db != nil {
            let old = options
            do {
                try checkSpace()
                options = new
                try transaction { try prune(at: date) }
            } catch {
                info.problem = error.localizedDescription
            }
            options = old
        }
        let erase = options.names && !new.names
        if erase {
            info.events.indices.forEach {
                info.events[$0].process = nil
                info.events[$0].processes = nil
            }
            if db != nil {
                do { try sql("UPDATE events SET name=NULL WHERE name IS NOT NULL") } catch {
                    info.problem = error.localizedDescription
                }
            }
        }
        if new.enabled != options.enabled {
            minute = nil
            lastTime = nil
            dirty = false
            info.today = nil
            info.events = []
        }
        options = new
        close()
        prepare(at: date)
    }

    public func record(_ point: SamplePoint, level: LoadLevel) {
        let now = point.time
        let dt = point.uptime - (lastTime ?? point.uptime)
        lastTime = point.uptime
        if options.enabled && (db == nil || info.problem != nil) {
            if let prior = lastAttempt, abs(now.timeIntervalSince(prior)) < 60 { return }
            prepare(at: now)
            guard info.problem == nil else { return }
        }
        let stamp = Self.minuteStart(now)
        if minute?.start != stamp {
            flush()
            guard info.problem == nil || !options.enabled else { return }
            minute = Report(start: stamp)
        }
        let day = calendar.startOfDay(for: now)
        if info.today?.start != day { info.today = Report(start: day) }
        guard dt > 0, dt <= 5, !point.gap else { return }
        minute?.add(point, level, dt)
        info.today?.add(point, level, dt)
        dirty = options.enabled
    }

    public func flush() {
        guard options.enabled, dirty, let minute, let day = info.today, db != nil else { return }
        lastAttempt = minute.start
        do {
            try checkSpace()
            try transaction {
                try prune(at: minute.start)
                try save(minute, kind: 0)
                try save(day, kind: 1)
            }
            dirty = false
            info.problem = nil
            info.bytes = try usage()
        } catch { info.problem = error.localizedDescription }
    }

    public func append(_ event: MonitorEvent) {
        guard options.events else { return }
        var item = event
        if !options.names {
            item.process = nil
            item.processes = nil
        }
        info.events.insert(item, at: 0)
        info.events = Array(info.events.prefix(200))
        guard options.enabled, db != nil else { return }
        do {
            try checkSpace()
            let name: Data?
            if let detail = item.processes {
                name = try JSONEncoder().encode(detail)
            } else {
                name = item.process.map { Data($0.utf8) }
            }
            item.process = nil
            item.processes = nil
            let payload = try JSONEncoder().encode(item)
            try transaction {
                try statement("INSERT INTO events(time,payload,name) VALUES(?, ?, ?)") { stmt in
                    sqlite3_bind_double(stmt, 1, item.time.timeIntervalSince1970)
                    try bind(payload, at: 2, in: stmt)
                    if let name { try bind(name, at: 3, in: stmt) }
                    try finish(stmt)
                }
                try sql(
                    "DELETE FROM events WHERE id NOT IN (SELECT id FROM events ORDER BY id DESC LIMIT 200)")
            }
            info.bytes = try usage()
        } catch { info.problem = error.localizedDescription }
    }

    // The optional name column holds either a legacy plain name or a bounded JSON snapshot.
    // Locate the exact UUID, even if multiple events share a timestamp. Never reinsert cleared data.
    public func attach(_ capture: EventProcesses, to eventID: UUID) {
        guard options.events, options.names,
            let index = info.events.firstIndex(where: { $0.id == eventID }),
            abs(capture.sampledAt.timeIntervalSince(info.events[index].time)) <= 5
        else { return }
        info.events[index].processes = capture
        info.events[index].process = capture.cpu.first?.name
        guard options.enabled, db != nil else { return }
        do {
            try checkSpace()
            let data = try JSONEncoder().encode(capture)
            try transaction {
                let id = try statement("SELECT id,payload FROM events WHERE time=?") { stmt -> Int64? in
                    sqlite3_bind_double(stmt, 1, info.events[index].time.timeIntervalSince1970)
                    while try row(stmt) {
                        if try JSONDecoder().decode(MonitorEvent.self, from: blob(stmt, 1)).id == eventID {
                            return sqlite3_column_int64(stmt, 0)
                        }
                    }
                    return nil
                }
                guard let id else { return }
                try statement("UPDATE events SET name=? WHERE id=?") { stmt in
                    try bind(data, at: 1, in: stmt)
                    sqlite3_bind_int64(stmt, 2, id)
                    try finish(stmt)
                }
            }
            info.bytes = try usage()
        } catch { info.problem = error.localizedDescription }
    }

    public func clear() {
        close()
        dirty = false
        minute = nil
        lastTime = nil
        lastAttempt = nil
        info = ArchiveInfo()
        do {
            try verifyPath()
            for suffix in ["", "-journal", "-wal", "-shm"] {
                let path = database.path + suffix
                if files.fileExists(atPath: path) { try files.removeItem(atPath: path) }
            }
            info.bytes = try usage()
        } catch { info.problem = error.localizedDescription }
    }

    public func reports(days: Bool, at date: Date, from: Date? = nil) throws -> [Report] {
        let earliest = max(from ?? .distantPast, cutoff(days: days, at: date))
        var rows: [Report] = []
        if db != nil && options.enabled {
            try statement("SELECT value FROM history WHERE kind=? AND stamp BETWEEN ? AND ? ORDER BY stamp") {
                stmt in
                sqlite3_bind_int(stmt, 1, days ? 1 : 0)
                sqlite3_bind_double(stmt, 2, earliest.timeIntervalSince1970)
                sqlite3_bind_double(stmt, 3, date.timeIntervalSince1970)
                while try row(stmt) { if let r = Report(data: blob(stmt, 0)) { rows.append(r) } }
            }
        }
        if let current = days ? info.today : minute, current.seconds > 0, current.start >= earliest,
            current.start <= date
        {
            rows.removeAll { $0.start == current.start }
            rows.append(current)
        }
        return rows
    }

    private static func minuteStart(_ d: Date) -> Date {
        Date(timeIntervalSince1970: floor(d.timeIntervalSince1970 / 60) * 60)
    }
    private func cutoff(days: Bool, at date: Date) -> Date {
        if days {
            return calendar.date(byAdding: .day, value: -89, to: calendar.startOfDay(for: date)) ?? date
        }
        return date.addingTimeInterval(-86400 * Double(retention))
    }
    private func prune(at date: Date) throws {
        let m = cutoff(days: false, at: date), d = cutoff(days: true, at: date)
        try sql(
            "DELETE FROM history WHERE kind=0 AND stamp<\(Int(m.timeIntervalSince1970)); DELETE FROM history WHERE kind=1 AND stamp<\(Int(d.timeIntervalSince1970)); DELETE FROM events WHERE time<\(Int(m.timeIntervalSince1970))"
        )
        info.events.removeAll { $0.time < m }
    }
    private func lookup(kind: Int, date: Date) throws -> Report? {
        try statement(
            "SELECT value FROM history WHERE kind=\(kind) AND stamp=\(Int(date.timeIntervalSince1970))"
        ) { stmt in
            try row(stmt) ? Report(data: blob(stmt, 0)) : nil
        }
    }
    private func save(_ report: Report, kind: Int) throws {
        try statement("INSERT OR REPLACE INTO history(kind,stamp,value) VALUES(?,?,?)") { stmt in
            sqlite3_bind_int(stmt, 1, Int32(kind))
            sqlite3_bind_int64(stmt, 2, Int64(report.start.timeIntervalSince1970))
            try bind(report.encoded, at: 3, in: stmt)
            try finish(stmt)
        }
    }
    private func loadEvents() throws -> [MonitorEvent] {
        try statement("SELECT payload,name FROM events ORDER BY id DESC LIMIT 200") { stmt in
            var result: [MonitorEvent] = []
            while try row(stmt) {
                if var item = try? JSONDecoder().decode(MonitorEvent.self, from: blob(stmt, 0)) {
                    if options.names && sqlite3_column_type(stmt, 1) != SQLITE_NULL {
                        let data = blob(stmt, 1)
                        if let detail = try? JSONDecoder().decode(EventProcesses.self, from: data) {
                            item.processes = detail
                            item.process = detail.cpu.first?.name
                        } else {
                            item.process = String(data: data, encoding: .utf8)
                        }
                    }
                    result.append(item)
                }
            }
            return result
        }
    }

    private func verifyPath() throws {
        for url in [root, directory, database] {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                throw Issue("历史目录包含符号链接，已停止写入")
            }
        }
    }
    private func checkSpace() throws {
        try verifyPath()
        try files.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard space(directory) >= 1_000_000_000 else { throw Issue("可用空间不足 1 GB，已暂停历史写入") }
        let used = try usage()
        let fileBytes = (try? database.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard used - fileBytes <= options.limit / 10, used <= options.limit else {
            throw Issue("历史目录已满，已暂停写入")
        }
    }
    private func usage() throws -> Int {
        guard
            let items = files.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        else { return 0 }
        var total = 0
        for case let url as URL in items {
            let v = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if v.isRegularFile == true { total += v.fileSize ?? 0 }
        }
        return total
    }
    private func open() throws {
        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(
            database.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            throw Issue("无法打开采样历史")
        }
        db = handle
        do {
            // Keep the DB under 44% so even a rollback journal covering every page stays in budget.
            try sql(
                "PRAGMA page_size=8192; PRAGMA auto_vacuum=FULL; PRAGMA journal_mode=DELETE; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-512; PRAGMA secure_delete=ON"
            )
            try sql("PRAGMA max_page_count=\(options.limit*44/100/8192)")
            try sql(
                "CREATE TABLE IF NOT EXISTS history(kind INTEGER,stamp INTEGER,value BLOB NOT NULL,PRIMARY KEY(kind,stamp)) WITHOUT ROWID; CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY,time REAL,payload BLOB NOT NULL,name BLOB)"
            )
        } catch {
            close()
            throw error
        }
    }
    private func close() {
        if let db { sqlite3_close(db) }
        db = nil
    }
    private func transaction(_ body: () throws -> Void) throws {
        try sql("BEGIN IMMEDIATE")
        do {
            try body()
            try sql("COMMIT")
        } catch {
            try? sql("ROLLBACK")
            throw error
        }
    }
    private func sql(_ query: String) throws {
        guard let db, sqlite3_exec(db, query, nil, nil, nil) == SQLITE_OK else { throw issue() }
    }
    private func statement<T>(_ query: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var stmt: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw issue()
        }
        defer { sqlite3_finalize(stmt) }
        return try body(stmt)
    }
    private func row(_ stmt: OpaquePointer) throws -> Bool {
        switch sqlite3_step(stmt) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw issue()
        }
    }
    private func finish(_ stmt: OpaquePointer) throws {
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw issue() }
    }
    private func bind(_ data: Data, at index: Int32, in stmt: OpaquePointer) throws {
        let result = data.withUnsafeBytes {
            sqlite3_bind_blob(
                stmt, index, $0.baseAddress, Int32(data.count),
                unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard result == SQLITE_OK else { throw issue() }
    }
    private func blob(_ stmt: OpaquePointer, _ index: Int32) -> Data {
        guard let ptr = sqlite3_column_blob(stmt, index) else { return Data() }
        return Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, index)))
    }
    private func issue() -> Issue { Issue(db.map { String(cString: sqlite3_errmsg($0)) } ?? "历史库未打开") }
    private struct Issue: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}
