// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 The Porthole authors. See LICENSE.
import Foundation

// A game that saves through Steam's own API (ISteamRemoteStorage: names with no root, kept in `Steam/userdata/<account>/<app>/remote`) does not look in that folder: it asks
// Valve's client which files it has, and the client answers from its index next to the folder, remotecache.vdf. Valve's client fills the index when it downloads the cloud files
// itself before a launch; under Madeira Dock it only checks (cloud_log.txt: "Starting sync (init,)", never "down"), and SteamCloudSync downloads the files instead. Without
// entries the client found no index, wrote "empty vector, deleting remotecache.vdf" and told the game it had no saves (AIR, 2026-12-12: 225 files downloaded, none shown).
//
// So the index is made to tell the truth about the files SteamCloudSync left identical to the cloud copy: one it does not list is added as synced, and one it lists with
// another checksum (Porthole replaced the file with a newer cloud copy since the client wrote it) is rewritten as synced. An entry whose checksum already matches stays exactly as
// the client wrote it, a file that differs from the cloud (a save the game changed here) is never touched, and so is the rest of the file, the change number included.
enum SteamRemoteCache {
    struct Entry: Equatable {
        var name: String                 // as Steam lists it, relative to the remote folder: "data000.dat"
        var size: Int
        var sha1: String                 // lowercase hex
        var cloudTime: UInt64            // Steam's time for the file
        var localTime: UInt64            // the file's modification time here
    }

    /// The index file for a game's remote folder (`…/<app>/remote` -> `…/<app>/remotecache.vdf`).
    static func url(forRemoteFolder remote: URL) -> URL { remote.deletingLastPathComponent().appendingPathComponent("remotecache.vdf") }

    /// The index with `files` (each identical to its cloud copy on disk) listed as synced, or nil when nothing changes, or when the existing text cannot be read as this
    /// game's index (it is then left alone).
    static func merged(existing: String?, appID: Int, files: [Entry]) -> String? {
        let fresh = existing?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        let text = fresh ? "\"\(appID)\"\n{\n\t\"ChangeNumber\"\t\t\"0\"\n\t\"OSType\"\t\t\"0\"\n}\n" : existing!
        guard let root = SteamVDF.parse(text), let app = root["\(appID)"] as? [String: Any] else { return nil }
        var lines = text.components(separatedBy: "\n")
        var seen = Set<String>()
        var added: [String] = []
        var changed = fresh
        for file in files where !file.name.isEmpty && !file.name.contains("\"") && !file.name.contains("\\") && seen.insert(file.name.lowercased()).inserted {
            let block = entryLines(file)
            guard let listed = app[file.name.lowercased()] else { added += block; continue }
            guard let entry = listed as? [String: Any], (entry["sha"] as? String)?.lowercased() != file.sha1 else { continue }
            guard let range = entryRange(file.name, in: lines) else { return nil }
            lines.replaceSubrange(range, with: block)
            changed = true
        }
        guard changed || !added.isEmpty else { return nil }
        guard let close = lines.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "}" }) else { return nil }
        lines.insert(contentsOf: added, at: close)
        return lines.joined(separator: "\n")
    }

    private static func entryLines(_ file: Entry) -> [String] {
        ["\t\"\(file.name)\"", "\t{",
         "\t\t\"root\"\t\t\"0\"",
         "\t\t\"size\"\t\t\"\(file.size)\"",
         "\t\t\"localtime\"\t\t\"\(file.localTime)\"",
         "\t\t\"time\"\t\t\"\(file.cloudTime)\"",
         "\t\t\"remotetime\"\t\t\"\(file.cloudTime)\"",
         "\t\t\"sha\"\t\t\"\(file.sha1)\"",
         "\t\t\"syncstate\"\t\t\"1\"",          // in sync with the cloud (a save written here and not sent yet is 3)
         "\t\t\"persiststate\"\t\t\"0\"",
         "\t\t\"platformstosync2\"\t\t\"-1\"",
         "\t}"]
    }

    /// The lines of one file's entry (its name through its closing brace), found at the top level of the game's block only.
    private static func entryRange(_ name: String, in lines: [String]) -> ClosedRange<Int>? {
        var depth = 0
        for (i, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t == "{" { depth += 1; continue }
            if t == "}" { depth -= 1; continue }
            guard depth == 1, t.lowercased() == "\"\(name.lowercased())\"", i + 1 < lines.count, lines[i + 1].trimmingCharacters(in: .whitespaces) == "{" else { continue }
            var inner = 0
            for j in (i + 1)..<lines.count {
                let u = lines[j].trimmingCharacters(in: .whitespaces)
                if u == "{" { inner += 1 } else if u == "}" { inner -= 1; if inner == 0 { return i...j } }
            }
            return nil
        }
        return nil
    }

    /// Updates the index next to `remote`, with a one-time backup of the client's own. Returns how many entries were added or rewritten, or nil when it was left as it was.
    @discardableResult
    static func update(remote: URL, appID: Int, files: [Entry], fileManager fm: FileManager = .default) -> Int? {
        guard !files.isEmpty else { return nil }
        let index = url(forRemoteFolder: remote)
        let existing = try? String(contentsOf: index, encoding: .utf8)
        if existing == nil, fm.fileExists(atPath: index.path) { return nil }        // there but unreadable: not ours to replace
        guard let updated = merged(existing: existing, appID: appID, files: files) else { return nil }
        let backup = URL(fileURLWithPath: index.path + SteamCloudSync.backupSuffix)
        if existing != nil, !fm.fileExists(atPath: backup.path) { try? fm.copyItem(at: index, to: backup) }
        do { try updated.write(to: index, atomically: true, encoding: .utf8) } catch { return nil }
        let before = (existing.flatMap(SteamVDF.parse)?["\(appID)"] as? [String: Any]) ?? [:]
        return files.filter { ((before[$0.name.lowercased()] as? [String: Any])?["sha"] as? String)?.lowercased() != $0.sha1 }.count
    }
}
