import Foundation
import SQLite3

enum SQLValue: Equatable {
    case int(Int64)
    case double(Double)
    case text(String)
    case null

    var int: Int? { if case let .int(v) = self { return Int(v) }; if case let .double(d) = self { return Int(d) }; return nil }
    var double: Double? { if case let .double(v) = self { return v }; if case let .int(i) = self { return Double(i) }; return nil }
    var text: String? { if case let .text(v) = self { return v }; return nil }
    var bool: Bool { (int ?? 0) != 0 }
}

typealias Row = [String: SQLValue]

struct DatabaseError: Error, CustomStringConvertible {
    let description: String
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A very small SQLite wrapper. All access goes through one serial queue, and
/// `transaction` makes multi-statement changes all-or-nothing.
final class Database: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "gentlefit.db")
    private let queueKey = DispatchSpecificKey<Bool>()

    init(path: String) throws {
        queue.setSpecific(key: queueKey, value: true)
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            throw DatabaseError(description: "Could not open database at \(path)")
        }
        try execute("PRAGMA journal_mode=WAL")
        try execute("PRAGMA foreign_keys=ON")
    }

    deinit { sqlite3_close(db) }

    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: queueKey) == true { return try body() }
        return try queue.sync(execute: body)
    }

    private var lastError: String { String(cString: sqlite3_errmsg(db)) }

    private func prepare(_ sql: String, _ params: [SQLValue]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError(description: "\(lastError) — \(sql)")
        }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case let .int(v): sqlite3_bind_int64(stmt, idx, v)
            case let .double(v): sqlite3_bind_double(stmt, idx, v)
            case let .text(v): sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            case .null: sqlite3_bind_null(stmt, idx)
            }
        }
        return stmt
    }

    /// Runs a statement. Returns the number of rows changed.
    @discardableResult
    func execute(_ sql: String, _ params: [SQLValue] = []) throws -> Int {
        try sync {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            var rc = sqlite3_step(stmt)
            while rc == SQLITE_ROW { rc = sqlite3_step(stmt) }
            guard rc == SQLITE_DONE else { throw DatabaseError(description: "\(lastError) — \(sql)") }
            return Int(sqlite3_changes(db))
        }
    }

    func query(_ sql: String, _ params: [SQLValue] = []) throws -> [Row] {
        try sync {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            var rows: [Row] = []
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW else { throw DatabaseError(description: "\(lastError) — \(sql)") }
                var row: Row = [:]
                for i in 0..<sqlite3_column_count(stmt) {
                    let name = String(cString: sqlite3_column_name(stmt, i))
                    switch sqlite3_column_type(stmt, i) {
                    case SQLITE_INTEGER: row[name] = .int(sqlite3_column_int64(stmt, i))
                    case SQLITE_FLOAT: row[name] = .double(sqlite3_column_double(stmt, i))
                    case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(stmt, i)))
                    default: row[name] = .null
                    }
                }
                rows.append(row)
            }
            return rows
        }
    }

    func scalarInt(_ sql: String, _ params: [SQLValue] = []) throws -> Int {
        try query(sql, params).first?.values.first?.int ?? 0
    }

    /// All-or-nothing: commits if `body` returns, rolls back if it throws.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try sync {
            try execute("BEGIN IMMEDIATE")
            do {
                let result = try body()
                try execute("COMMIT")
                return result
            } catch {
                _ = try? execute("ROLLBACK")
                throw error
            }
        }
    }
}
