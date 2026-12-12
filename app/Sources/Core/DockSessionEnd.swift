// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 The Porthole authors. See LICENSE.
import Foundation

/// Whether a Steam game's session (Madeira Dock, on Wine's desktop) is over once Dock's host has ended (SessionController.dockHostFinished).
///
/// The host writes probe-result 0 only after the whole process tree Valve's client started for the game (and any keep-alive programs) has been gone for a while
/// (madeira-dock src/launch.c). The program the session started is Wine's desktop, which outlives the game, so without this the session never ended and the person
/// was left on an empty desktop. Every check has to agree, twice, 5 s apart; anything else keeps the session open, as before. Pure, so app/Tests/DockSessionEnd
/// checks it on the Mac.
enum DockSessionEnd {
    /// Seconds between the first look (the host has just ended) and the second.
    static let secondLookDelay: TimeInterval = 5
    /// Seconds Wine's desktop gets to close (winios_close_desktop) before the session ends without it.
    static let desktopCloseWait: TimeInterval = 10
    /// Pictures of shown windows between the looks that mean something still draws (a game that started itself again, a launcher).
    static let framesStillDrawing: UInt64 = 2

    /// When the host's report says it ended. nil: look again in `secondLookDelay` seconds. Otherwise why the session stays open.
    static func firstLook(enabled: Bool, running: Bool, gameWindowSeen: Bool, fields: [String: String]) -> String? {
        if !enabled { return "env.MADEIRA_DOCK_END_SESSION is 0" }
        var missing: [String] = []
        if !running { missing.append("running=false") }
        if fields["probe-result"] != "0" { missing.append("probe-result=\(fields["probe-result"] ?? "none")") }
        if !gameWindowSeen { missing.append("game-window-seen=false") }
        if fields["launch-client-error"] != "0" { missing.append("launched=false") }
        if fields["shutdown-complete"] != "1" { missing.append("shutdown-complete=\(fields["shutdown-complete"] ?? "none")") }
        return missing.isEmpty ? nil : missing.joined(separator: " ")
    }

    /// `secondLookDelay` seconds later. nil: the session is over. Otherwise why it stays open.
    /// `gameWindow`: a shown window of a program under steamapps\common, if the census has one. `shownFrames`: madeira_shown_frame_count at each look.
    static func secondLook(running: Bool, fields: [String: String], gameWindow: String?, shownFramesBefore: UInt64, shownFramesNow: UInt64) -> String? {
        if !running { return "the session is no longer running" }
        if fields["probe-result"] != "0" || fields["shutdown-complete"] != "1" { return "Madeira Dock's report changed" }
        if let gameWindow { return "a window of the game is still shown (\(gameWindow))" }
        let drawn = shownFramesNow >= shownFramesBefore ? shownFramesNow - shownFramesBefore : 0
        if drawn >= framesStillDrawing { return "\(drawn) pictures were drawn since the host ended" }
        return nil
    }
}
