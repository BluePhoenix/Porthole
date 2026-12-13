// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 The Porthole authors. See LICENSE.
import Foundation

/// When the Steam sign-in was made, refused and forgotten, kept in Documents/steam-sign-in.txt. The app's log keeps only the last two runs, so the run in which a
/// sign-in went away is often gone by the time anyone looks (2026-12-13: signed in at 12:15, signed out at the next start, both runs' logs overwritten). Never a token.
enum SteamSignInHistory {
    static let fileName = "steam-sign-in.txt"
    private static let keep = 200

    private static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent(fileName)
    }

    /// Adds a dated line, keeping the last `keep` lines.
    static func note(_ text: String, now: Date = Date()) {
        guard let url else { return }
        let stamp = ISO8601DateFormatter.string(from: now, timeZone: .current, formatOptions: [.withFullDate, .withFullTime, .withSpaceBetweenDateAndTime])
        var lines = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        lines.append("[\(stamp)] \(text)")
        try? (lines.suffix(keep).joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// "good until 2027-06-30" from a refresh token's own expiry, for the history and the log.
    static func validity(of token: String) -> String {
        guard let expiry = SteamJWT.expiry(token) else { return "expiry unreadable" }
        return "Steam says it is good until " + ISO8601DateFormatter.string(from: expiry, timeZone: .current, formatOptions: [.withFullDate])
    }
}
