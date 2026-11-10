import Foundation
import SQLite3

/// Once: Maccy's pinned items (with their letters) become Desk pins. Reads a copy of its database.
enum MaccyImport {
    static func run() {
        let done = "import.maccy.done"
        guard !UserDefaults.standard.bool(forKey: done) else { return }
        defer { UserDefaults.standard.set(true, forKey: done) }

        let src = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/org.p0deje.Maccy/Data/Library/Application Support/Maccy")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("desk-maccy-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        for f in ["Storage.sqlite", "Storage.sqlite-wal", "Storage.sqlite-shm"] {
            try? FileManager.default.copyItem(at: src.appendingPathComponent(f), to: tmp.appendingPathComponent(f))
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(tmp.appendingPathComponent("Storage.sqlite").path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return }
        defer { sqlite3_close(db) }

        let sql = """
            SELECT i.ZPIN, c.ZTYPE, c.ZVALUE FROM ZHISTORYITEM i JOIN ZHISTORYITEMCONTENT c ON c.ZITEM = i.Z_PK
            WHERE i.ZPIN IS NOT NULL ORDER BY i.Z_PK
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        var pins: [(pin: String, data: [String: Data])] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pin = String(cString: sqlite3_column_text(stmt, 0))
            let type = String(cString: sqlite3_column_text(stmt, 1))
            guard let bytes = sqlite3_column_blob(stmt, 2) else { continue }
            let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 2)))
            guard Clipboard.kept.map(\.rawValue).contains(type) else { continue }
            if let i = pins.firstIndex(where: { $0.pin == pin }) { pins[i].data[type] = data }
            else { pins.append((pin, [type: data])) }
        }
        for p in pins {
            guard let main = p.data["public.utf8-plain-text"],
                  let text = String(data: main, encoding: .utf8) else { continue }
            Clipboard.shared.add(kind: .text, title: Clipboard.title(text), data: p.data,
                                 key: Clipboard.hash(main), pin: p.pin)
        }
    }
}
