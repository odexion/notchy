import AppKit
import CoreAudio
import CryptoKit
import Foundation
import Testing
@testable import Notchy

@Suite struct UpdaterTests {
    @Test func comparesVersions() {
        #expect(Updater.isNewer("1.7.2", than: "1.7.1"))
        #expect(Updater.isNewer("1.10.0", than: "1.9.9"))
        #expect(Updater.isNewer("2", than: "1.99"))
        #expect(!Updater.isNewer("1.7", than: "1.7.0"))
        #expect(!Updater.isNewer("1.7.0", than: "1.7.1"))
    }

    @Test func picksTheSignedZip() {
        let base = "https://github.com/odexion/notchy/releases/download/v1.8.0/Notchy-1.8.0-arm64.zip"
        let release = Updater.release(tag: "v1.8.0", links: [base, base + ".sig"])
        #expect(release?.asset.absoluteString == base)
        #expect(release?.signature.absoluteString == base + ".sig")
        #expect(Updater.release(tag: "v1.8.0", links: [base]) == nil)
    }

    @Test func publicKeyIsValid() throws {
        let raw = try #require(Data(base64Encoded: Updater.publicKey))
        _ = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    @Test func refusesUnsignedAndTamperedData() {
        let data = Data("Notchy.zip".utf8)
        #expect(!Updater.verify(data, signature: Data()))
        #expect(!Updater.verify(data, signature: Data("not base64!".utf8)))
        // A valid signature from a different key.
        let signature = try! Curve25519.Signing.PrivateKey().signature(for: data)
        #expect(!Updater.verify(data, signature: Data(signature.base64EncodedString().utf8)))
    }
}

@Suite struct HookTests {
    let command = "\"/Applications/Notchy.app/Contents/MacOS/Notchy\" --notchy-hook claude"

    private func parse(_ text: String?) throws -> [String: Any] {
        let text = try #require(text)
        return try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test func addsHooksAndKeepsEverythingElse() throws {
        let original = """
        {
          "model": "opus",
          "hooks": {
            "Stop": [{ "hooks": [{ "type": "command", "command": "say done" }] }]
          }
        }
        """
        let updated = try parse(AgentHooks.rewrite(original, command: command, events: Agent.claude.events, enabled: true))
        #expect(updated["model"] as? String == "opus")
        let hooks = try #require(updated["hooks"] as? [String: [[String: Any]]])
        #expect(Set(hooks.keys) == Set(Agent.claude.events.map(\.0)))
        let stop = try #require(hooks["Stop"])
        #expect(stop.count == 2)
        #expect((stop[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String == "say done")
        #expect(hooks["Notification"]?.first?["matcher"] as? String == "permission_prompt|elicitation_dialog")
    }

    @Test func removingRestoresTheOriginal() throws {
        let original = """
        {
          "model": "opus"
        }

        """
        let added = try #require(AgentHooks.rewrite(original, command: command, events: Agent.claude.events, enabled: true))
        let again = try #require(AgentHooks.rewrite(added, command: command, events: Agent.claude.events, enabled: true))
        #expect(added == again)
        #expect(AgentHooks.rewrite(added, command: command, events: Agent.claude.events, enabled: false) == original)
    }

    @Test func startsAnEmptyFile() throws {
        let updated = try parse(AgentHooks.rewrite("", command: command, events: Agent.codex.events, enabled: true))
        #expect((updated["hooks"] as? [String: Any])?.count == Agent.codex.events.count)
    }

    @Test func leavesBrokenFilesAlone() {
        #expect(AgentHooks.rewrite("{ not json", command: command, events: Agent.claude.events, enabled: true) == nil)
        #expect(AgentHooks.rewrite("[1, 2]", command: command, events: Agent.claude.events, enabled: true) == nil)
    }
}

@Suite struct AgentTests {
    /// A chat's own name wins over the one written for it, and the latest of each counts.
    @Test func readsTheChatTitleFromTheTranscript() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "notchy-\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let lines = [
            #"{"type":"user","message":"hi"}"#,
            #"{"type":"ai-title","aiTitle":"Fix the login bug"}"#,
            #"{"type":"custom-title","customTitle":"Old name"}"#,
            #"{"type":"custom-title","customTitle":"Sidy improvements"}"#,
            #"{"type":"assistant","message":"done"}"#,
        ]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        #expect(AgentHooks.chatTitle(url.path) == "Sidy improvements")
        try lines.prefix(2).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        #expect(AgentHooks.chatTitle(url.path) == "Fix the login bug")
        #expect(AgentHooks.chatTitle("/nonexistent") == nil)
    }

    private func session(_ state: AgentSession.State, hoursAgo: Double, message: String? = nil) -> AgentSession {
        AgentSession(id: UUID().uuidString, agent: .claude, project: "notchy", state: state,
                     since: Date(timeIntervalSinceNow: -hoursAgo * 3600), message: message)
    }

    @Test func summarizesTheFirstLine() {
        #expect(session(.done, hoursAgo: 0, message: "\n## Done!\nmore").summary == "Done!")
        #expect(session(.done, hoursAgo: 0, message: "- `item`").summary == "item")
        #expect(session(.done, hoursAgo: 0).summary == nil)
    }

    @Test func dropsSessionsStuckForHours() {
        let sessions = [session(.working, hoursAgo: 3), session(.waiting, hoursAgo: 0.5), session(.done, hoursAgo: 30)]
        #expect(Agents.tidy(sessions).map(\.state) == [.waiting, .done])
    }

    @Test func socketCarriesEvents() async throws {
        let path = NSTemporaryDirectory() + "notchy-test-\(getpid())"
        defer { unlink(path) }
        let event = ["agent": "claude", "session": "abc", "event": "Stop", "message": "Finished"]
        let received: [String: String] = await withCheckedContinuation { done in
            var listener: DispatchSourceRead?
            listener = AgentSocket.listen(at: path) { info in
                listener?.cancel()
                done.resume(returning: info)
            }
            #expect(listener != nil)
            DispatchQueue.global().async { AgentSocket.send(event, to: path) }
        }
        #expect(received == event)
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }
}

@Suite struct UsageTests {
    @Test func readsClaudeLimits() throws {
        let json: [String: Any] = [
            "five_hour": ["utilization": 42.5, "resets_at": "2026-10-11T18:00:00.123456+00:00"],
            "seven_day": ["utilization": 120, "resets_at": NSNull()],
        ]
        let snapshot = try #require(AIUsage.claudeSnapshot(json))
        #expect(snapshot.windows.map(\.label) == ["5h", "7d"])
        #expect(snapshot.windows[0].used == 0.425)
        #expect(snapshot.windows[0].resetsAt == ISO8601DateFormatter().date(from: "2026-10-11T18:00:00Z"))
        #expect(snapshot.windows[1].used == 1)
        #expect(snapshot.windows[1].resetsAt == nil)
        #expect(AIUsage.claudeSnapshot(["error": "nope"]) == nil)
    }

    @Test func readsCodexLimits() throws {
        let json: [String: Any] = [
            "plan_type": "plus",
            "rate_limit": [
                "primary_window": ["used_percent": 10, "limit_window_seconds": 18000, "reset_at": 1_800_000_000],
                "secondary_window": ["used_percent": 55, "limit_window_seconds": 604_800],
            ],
        ]
        let snapshot = try #require(AIUsage.codexSnapshot(json))
        #expect(snapshot.plan == "plus")
        #expect(snapshot.windows.map(\.label) == ["5h", "7d"])
        #expect(snapshot.windows[0].resetsAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(AIUsage.codexSnapshot([:]) == nil)
    }
}

/// NowPlaying lives on the main thread in the app, and its own delayed checks run there, so the tests do too.
@Suite @MainActor struct NowPlayingTests {
    let spotify: [String: Any] = ["title": "Song", "artist": "Band", "playing": true, "duration": 200.0, "bundle": "com.spotify.client"]
    let browser: [String: Any] = ["title": "Video", "artist": "Channel", "playing": true, "duration": 600.0, "bundle": "app.zen-browser.zen"]

    @Test func showsMusicAppsAtOnce() {
        let media = NowPlaying()
        media.receive(spotify, artwork: nil)
        #expect(media.title == "Song")
    }

    /// Players the notch doesn't know, like a web-app wrapper, still change songs at once when they name an album.
    @Test func showsTracksWithAnAlbumAtOnce() {
        let media = NowPlaying()
        media.receive(spotify, artwork: nil)
        var song = browser
        song["album"] = "Teenage Dream"
        song["bundle"] = "com.example.player"
        media.receive(song, artwork: nil)
        #expect(media.title == "Video")
    }

    /// A player that drops Now Playing on pause keeps its song in the notch while the app runs, and loses it once it quits.
    @Test func keepsAPausedSongWhileItsAppRuns() {
        let media = NowPlaying()
        var song = spotify
        song["bundle"] = "com.apple.finder"  // Always running.
        song["album"] = "Album"
        media.receive(song, artwork: nil)
        media.receive(["playing": false], artwork: nil)
        #expect(media.title == "Song")
        #expect(!media.isPlaying)

        song["bundle"] = "com.example.not-running"
        media.receive(song, artwork: nil)
        media.receive(["playing": false], artwork: nil)
        #expect(media.title == nil)
    }

    @Test func ignoresGIFsAndPausedPreviews() {
        let media = NowPlaying()
        var gif = browser
        gif["duration"] = 6.0
        media.receive(gif, artwork: nil)
        var paused = browser
        paused["playing"] = false
        media.receive(paused, artwork: nil)
        #expect(media.title == nil)
    }

    @Test func showsBrowserTracksOnceTheyKeepPlaying() async throws {
        let media = NowPlaying()
        media.receive(spotify, artwork: nil)
        media.receive(browser, artwork: nil)
        #expect(media.title == "Song")
        try await Task.sleep(for: .seconds(NowPlaying.settle + 0.1))
        media.receive(browser, artwork: nil)
        #expect(media.title == "Video")
    }
}

@Suite struct PaletteTests {
    let purple = SIMD3(0.5, 0.1, 0.7), yellow = SIMD3(1.0, 0.85, 0.2)

    @Test func picksTheMainColorThenAContrastingOne() throws {
        // Mostly purple with a yellow sun, like the snapshot art.
        let pixels = Array(repeating: purple, count: 80) + Array(repeating: yellow, count: 20)
        let palette = DotArt.palette(pixels)
        try #require(palette.count == 2)
        #expect(palette[0].z > palette[0].y)  // Purple first.
        #expect(palette[1].x > palette[1].z)  // Then yellow.
    }

    @Test func keepsOneColorWhenTheArtHasOne() {
        let shades = Array(repeating: purple, count: 50) + Array(repeating: purple * 0.6, count: 50)
        #expect(DotArt.palette(shades).count == 1)
    }

    @Test func givesNothingForGrayArt() {
        #expect(DotArt.palette(Array(repeating: SIMD3(0.4, 0.4, 0.4), count: 100)).isEmpty)
    }
}

@Suite struct DeviceEventTests {
    typealias Network = DeviceEvents.Network

    @Test func namesSoundOutputs() {
        #expect(DeviceEvents.audioSymbol(name: "Zaf's AirPods Pro", transport: kAudioDeviceTransportTypeBluetooth) == "airpodspro")
        #expect(DeviceEvents.audioSymbol(name: "AirPods Max", transport: kAudioDeviceTransportTypeBluetooth) == "airpodsmax")
        #expect(DeviceEvents.audioSymbol(name: "WH-1000XM5", transport: kAudioDeviceTransportTypeBluetooth) == "headphones")
        #expect(DeviceEvents.audioSymbol(name: "MacBook Pro Speakers", transport: kAudioDeviceTransportTypeBuiltIn) == "laptopcomputer")
        #expect(DeviceEvents.audioSymbol(name: "LG UltraFine", transport: kAudioDeviceTransportTypeDisplayPort) == "tv")
    }

    @Test func namesBluetoothInputsAndSkipsTheirExtraInterfaces() {
        #expect(DeviceEvents.hidSymbol(page: 1, usage: 6, product: "Magic Keyboard") == "keyboard")
        #expect(DeviceEvents.hidSymbol(page: 1, usage: 2, product: "MX Master 3") == "computermouse")
        #expect(DeviceEvents.hidSymbol(page: 1, usage: 5, product: "DualSense") == "gamecontroller")
        #expect(DeviceEvents.hidSymbol(page: 1, usage: 2, product: "Magic Trackpad") == "hand.point.up.left")
        #expect(DeviceEvents.hidSymbol(page: 12, usage: 1, product: "Magic Keyboard") == nil)
    }

    @Test func describesNetworkChanges() {
        let wifi = Network(online: true, link: .wifi), wired = Network(online: true, link: .wired)
        let offline = Network(online: false, link: .other)
        #expect(DeviceEvents.networkChange(from: wifi, to: offline)?.title == "Offline")
        #expect(DeviceEvents.networkChange(from: wifi, to: offline)?.alert == true)
        #expect(DeviceEvents.networkChange(from: offline, to: wifi)?.detail == "Back online")
        #expect(DeviceEvents.networkChange(from: wifi, to: wired)?.title == "Ethernet")
        #expect(DeviceEvents.networkChange(from: wifi, to: wifi) == nil)
        #expect(DeviceEvents.networkChange(from: offline, to: offline) == nil)
    }

    @Test func everySymbolExists() {
        for symbol in DeviceEvents.symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}

@Suite struct TimerTests {
    @Test func parsesTypedLengthsAndNames() throws {
        #expect(Clocks.parseTimer("tea 3m")?.seconds == 180)
        #expect(Clocks.parseTimer("tea 3m")?.label == "Tea")
        #expect(Clocks.parseTimer("1h30")?.seconds == 5400)
        #expect(Clocks.parseTimer("1:30")?.seconds == 90)
        #expect(Clocks.parseTimer("25")?.seconds == 1500)
        #expect(Clocks.parseTimer("90min")?.seconds == 5400)
        #expect(Clocks.parseTimer("45s pasta")?.seconds == 45)
        #expect(Clocks.parseTimer("25")?.label == nil)
        #expect(Clocks.parseTimer("tea") == nil)
        #expect(Clocks.parseTimer("") == nil)
    }

    @Test func dialStepsGrowWithTheLength() {
        #expect(Clocks.dialed(300, steps: 1) == 360)
        #expect(Clocks.dialed(600, steps: 1) == 900)
        #expect(Clocks.dialed(900, steps: -1) == 600)
        #expect(Clocks.dialed(3600, steps: 1) == 4500)
        #expect(Clocks.dialed(60, steps: -3) == 60)
        #expect(Clocks.dialed(24 * 3600, steps: 2) == 24 * 3600)
    }
}
