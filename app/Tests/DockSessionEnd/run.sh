#!/bin/bash
# Compiles DockSessionEnd (Sources/Core/DockSessionEnd.swift) for the Mac and checks when a Steam game's session may end after Madeira Dock's host has ended.
# The "real run" cases are the reports of three device runs (AIR, Fields of Mistria, Capybara Spa, 2026-12-12) that each left the session on Wine's empty desktop.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mktemp -d)"
cat > "$OUT/main.swift" <<'S'
import Foundation
var failed = 0
func check(_ ok: Bool, _ message: String) { print(ok ? "ok:   \(message)" : "FAIL: \(message)"); if !ok { failed += 1 } }
typealias E = DockSessionEnd
// The end of an online and an offline run's report, as the app read it.
let online = ["launch-client-error": "0", "session-authenticated-online": "1", "probe-result": "0", "session-auth-test-result": "0", "shutdown-begin": "0", "shutdown-complete": "1"]
let offline = ["launch-client-error": "0", "session-offline-requested": "1", "probe-result": "0", "session-auth-test-result": "0", "shutdown-begin": "0", "shutdown-complete": "1"]
func first(enabled: Bool = true, running: Bool = true, seen: Bool = true, _ fields: [String: String] = online) -> String? {
    E.firstLook(enabled: enabled, running: running, gameWindowSeen: seen, fields: fields)
}
func second(running: Bool = true, _ fields: [String: String] = online, window: String? = nil, before: UInt64 = 1000, now: UInt64 = 1000) -> String? {
    E.secondLook(running: running, fields: fields, gameWindow: window, shownFramesBefore: before, shownFramesNow: now)
}
var f = online

// Real runs: the session ends.
check(first() == nil && second() == nil, "real run (online, AIR / Fields of Mistria): the session ends")
check(first(offline) == nil && second(offline) == nil, "real run (offline sign-in, Capybara Spa): the session ends")
check(second(now: 1001) == nil, "one stray picture between the looks does not keep it open")

// First look: anything missing keeps the session open, and the reason says what.
check(first(enabled: false) != nil, "env.MADEIRA_DOCK_END_SESSION = 0: stays open")
check(first(running: false)?.contains("running=false") == true, "the session already ended or failed: nothing to do")
check(first(seen: false)?.contains("game-window-seen=false") == true, "no game window was ever found (only the 360 s fallback): stays open")
f = online; f["launch-client-error"] = nil
check(first(f)?.contains("launched=false") == true, "Steam never started the game: stays open")
f = online; f["launch-client-error"] = "2"
check(first(f) != nil, "Steam refused to start the game: stays open")
f = online; f["shutdown-complete"] = nil
check(first(f)?.contains("shutdown-complete=none") == true, "the host ended without a complete shutdown: stays open")
f = online; f["shutdown-complete"] = "0"
check(first(f) != nil, "shutdown-complete=0: stays open")
f = online; f["probe-result"] = "60"
check(first(f) != nil, "the host crashed (probe-result 60): stays open (the failure path handles it)")
f = online; f["probe-result"] = nil
check(first(f) != nil, "the host has not ended: stays open")
check(first([:]) != nil, "an empty report: stays open")
check(first(running: false, seen: false)?.split(separator: " ").count == 2, "every missing check is named")

// Second look, 5 s later.
check(second(running: false) != nil, "the session ended in the meantime: nothing more to do")
f = online; f["probe-result"] = nil
check(second(f)?.contains("report changed") == true, "the report was replaced (a new host): stays open")
check(second(window: "c:\\steam\\steamapps\\common\\game\\game.exe 1920x1080")?.contains("still shown") == true,
      "a game window is still shown (a game that started itself again): stays open")
check(second(now: 1002)?.contains("pictures") == true, "pictures are still being drawn: stays open")
check(second(before: 500, now: 900) != nil, "a game drawing at full speed: stays open")
check(second(before: 1000, now: 10) == nil, "a counter that went backwards counts as nothing drawn")

// Background: with background-run, iOS suspends the whole app (game, host and Porthole together), so nothing new is reported while suspended. Coming back, the
// second look runs with whatever is true then.
check(second(now: 1000) == nil, "came back from the background after the game had quit: the session ends")
check(second(window: "c:\\steam\\steamapps\\common\\game\\game.exe 1280x720") != nil, "came back and the game's window is shown: stays open")

check(E.secondLookDelay == 5, "the second look is 5 s after the first")
check(E.desktopCloseWait > E.secondLookDelay, "Wine's desktop gets longer to close than the gap between the looks")
print(failed == 0 ? "\nALL PASSED" : "\n\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
S
swiftc -swift-version 5 -o "$OUT/t" "$OUT/main.swift" "$HERE/../../Sources/Core/DockSessionEnd.swift"
"$OUT/t"
rm -rf "$OUT"
