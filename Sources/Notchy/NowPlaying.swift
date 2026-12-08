import AppKit
import Observation

/// Reads the system "Now Playing" session, so Spotify, Music and YouTube Music in any browser all work.
/// macOS only exposes MediaRemote to Apple-signed processes, so the MediaBridge dylib runs inside /usr/bin/perl.
/// A long-running bridge process reports changes as they happen; polling takes over if it keeps failing.
/// Nothing runs while nothing on screen shows the track.
@Observable
final class NowPlaying {
    var title: String?
    var artist: String?
    var isPlaying = false
    var duration: Double?
    private(set) var source: String?
    /// The app playing the track, which the controls talk to directly.
    @ObservationIgnored private var bundle: String?
    private var storedArtwork: DotArt?
    private var artworkKey: String?
    @ObservationIgnored private var lookupKey: String?
    /// A track from outside a music app waiting to show, with when it started playing.
    @ObservationIgnored private var held: (key: String, since: Date, info: [String: Any], artwork: DotArt?)?
    private var elapsed = 0.0
    private var elapsedAt = Date()

    /// Polls, and retries the bridge, only while the bridge isn't running.
    private var timer: Timer?
    private var polling = false
    @ObservationIgnored private var stream: Process?
    @ObservationIgnored private var streamFailures = 0

    private static let bridge: String? = {
        let candidates = [
            Bundle.main.privateFrameworksURL,
            Bundle.main.executableURL?.deletingLastPathComponent(),
        ].compactMap { $0?.appending(path: "libMediaBridge.dylib").path }
        return candidates.first(where: FileManager.default.fileExists)
    }()

    private static let apps = [
        "com.spotify.client": "Spotify",
        "com.apple.Music": "Music",
        "com.github.th-ch.youtube-music": "YouTube Music",
    ]

    private static let browsers: Set<String> = [
        "app.zen-browser.zen", "org.mozilla.firefox", "com.google.Chrome", "com.microsoft.edgemac",
        "com.apple.Safari", "company.thebrowser.Browser", "com.brave.Browser", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
    ]

    func start() { update() }

    /// Runs the bridge, and polls instead while the bridge won't run.
    private func update() {
        if stream == nil { startStream(); poll() }
        if stream == nil {
            guard timer == nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.update() }
            timer?.tolerance = 1
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    /// Album art for the current track, once the player has sent it.
    var artwork: DotArt? { artworkKey != nil && artworkKey == trackKey ? storedArtwork : nil }

    /// Matches the key MediaBridge builds, so artwork is only sent when the track changes.
    private var trackKey: String? { title.map { $0 + "\u{1F}" + (artist ?? "") } }

    /// One snapshot, for when the stream isn't running.
    func poll() {
        guard stream == nil, !polling else { return }
        polling = true
        let have = artworkKey ?? ""
        DispatchQueue.global(qos: .utility).async {
            let output = Self.bridgeProcess("mb_info", environment: ["MB_ARTWORK_HAVE": have]).flatMap(Self.run)
            let (info, artwork) = Self.parse(output ?? Data())
            DispatchQueue.main.async {
                self.receive(info, artwork: artwork)
                self.polling = false
            }
        }
    }

    private func startStream() {
        // A bridge that keeps dying (e.g. a future macOS closing the loophole) leaves polling in charge.
        guard stream == nil, streamFailures < 5, let process = Self.bridgeProcess("mb_stream") else { return }
        let output = Pipe()
        process.standardOutput = output
        // Notchy holds the write end; when Notchy quits it closes and the bridge exits.
        process.standardInput = Pipe()
        var buffer = Data()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { handle.readabilityHandler = nil; return }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                let (info, artwork) = Self.parse(Data(line))
                DispatchQueue.main.async {
                    self?.receive(info, artwork: artwork)
                    self?.streamFailures = 0
                }
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.stream === process else { return }
                self.stream = nil
                self.streamFailures += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.update() }
            }
        }
        guard (try? process.run()) != nil else { streamFailures += 1; return }
        stream = process
    }

    private func stopStream() {
        let process = stream
        stream = nil
        process?.terminate()
    }

    private static func parse(_ data: Data) -> ([String: Any], DotArt?) {
        let info = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let artwork = (info["artwork"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(DotArt.init)
        return (info, artwork)
    }

    /// Browsers and other apps report any video playing with sound, such as a preview under the pointer or a GIF.
    /// A new track from anything but a music app only shows once it has played a few seconds,
    /// and clips as short as a GIF never do. A track with an album is music wherever it plays, so it shows at once:
    /// previews and GIFs never carry one.
    static let settle: TimeInterval = 3
    static let shortestClip: TimeInterval = 30

    func receive(_ info: [String: Any], artwork: DotArt?) {
        var artwork = artwork
        if let key = Self.key(info), key != trackKey, !Self.isMusic(info) {
            let duration = info["duration"] as? Double ?? 0
            guard info["playing"] as? Bool == true, duration == 0 || duration >= Self.shortestClip else { held = nil; return }
            guard let since = held?.key == key ? held?.since : nil else {
                held = (key, Date(), info, artwork)
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) { [weak self] in
                    guard let held = self?.held, held.key == key else { return }
                    self?.receive(held.info, artwork: held.artwork)
                }
                return
            }
            artwork = artwork ?? held?.artwork
            guard Date().timeIntervalSince(since) >= Self.settle else {
                held = (key, since, info, artwork)
                return
            }
        }
        held = nil
        apply(info)
        if let artwork {
            storedArtwork = artwork
            artworkKey = trackKey
        } else if self.artwork == nil {
            lookUpArtwork()
        }
    }

    /// Shows a made-up track, for renders of the notch that shouldn't show whatever is really playing.
    func preview(title: String, artist: String, source: String, duration: Double, elapsed: Double, artwork: DotArt?) {
        stopStream()
        timer?.invalidate()
        self.title = title
        self.artist = artist
        self.source = source
        self.duration = duration
        self.elapsed = elapsed
        elapsedAt = Date()
        isPlaying = true
        storedArtwork = artwork
        artworkKey = trackKey
    }

    func playPause() { command(isPlaying ? 1 : 0, else: "mb_toggle") }
    func next() { command(4, else: "mb_next") }
    func previous() { command(5, else: "mb_previous") }

    /// Sends a MediaRemote command to the track's own app. Some players give up Now Playing while paused, and a plain
    /// command would then go to whatever macOS picks, which is often Music. Without a known app, the plain one goes.
    private func command(_ number: Int, else fallback: String) {
        guard let bundle else { return send(fallback) }
        send("mb_send_app", environment: ["MB_BUNDLE": bundle, "MB_COMMAND": String(number)])
    }

    /// Playback position, extrapolated from the last report while playing.
    func position(at date: Date = Date()) -> Double {
        let position = elapsed + (isPlaying ? date.timeIntervalSince(elapsedAt) : 0)
        return min(max(position, 0), duration ?? position)
    }

    func seek(to seconds: Double) {
        elapsed = seconds
        elapsedAt = Date()
        send("mb_seek", environment: ["MB_SEEK": String(seconds)])
    }

    /// Browsers publish artwork only briefly, or not at all while their tab is in the background,
    /// so a track without any is looked up once in the iTunes catalog. Only a matching artist counts.
    private func lookUpArtwork() {
        guard let key = trackKey, lookupKey != key, let title, let artist, !artist.isEmpty else { return }
        lookupKey = key
        // "Song (Official Video)" finds nothing; the bare title does.
        let name = title.replacingOccurrences(of: #"\s*[(\[].*?[)\]]"#, with: "", options: .regularExpression)
        var search = URLComponents(string: "https://itunes.apple.com/search")!
        search.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(name)"),
                             URLQueryItem(name: "entity", value: "song"), URLQueryItem(name: "limit", value: "5")]
        URLSession.shared.dataTask(with: search.url!) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let match = (json?["results"] as? [[String: Any]])?.first { result in
                guard let found = (result["artistName"] as? String)?.lowercased() else { return false }
                return found.contains(artist.lowercased()) || artist.lowercased().contains(found)
            }
            guard let small = match?["artworkUrl100"] as? String,
                  let url = URL(string: small.replacingOccurrences(of: "100x100bb", with: "300x300bb")) else { return }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let art = data.flatMap(DotArt.init) else { return }
                DispatchQueue.main.async {
                    // The player's own artwork wins if it turned up meanwhile.
                    guard self.trackKey == key, self.artwork == nil else { return }
                    self.storedArtwork = art
                    self.artworkKey = key
                }
            }.resume()
        }.resume()
    }

    private func send(_ command: String, environment: [String: String] = [:]) {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.bridgeProcess(command, environment: environment).flatMap(Self.run)
            // The stream reports the change by itself; polling needs a nudge.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.poll() }
        }
    }

    private func apply(_ info: [String: Any]) {
        let title = (info["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        // Some players drop their Now Playing info a little after pausing. While the app still runs, its song stays,
        // paused, so play in the notch can pick it up again.
        if title == nil, self.title != nil, info["playing"] as? Bool != true, let bundle, Self.isRunning(bundle) {
            elapsed = position()
            elapsedAt = Date()
            isPlaying = false
            return
        }
        bundle = title == nil ? nil : info["bundle"] as? String
        self.title = title
        artist = info["artist"] as? String
        isPlaying = title != nil && info["playing"] as? Bool == true
        source = title == nil ? nil : Self.sourceName(info)
        duration = (info["duration"] as? Double).flatMap { $0 > 0 ? $0 : nil }
        elapsed = info["elapsed"] as? Double ?? 0
        elapsedAt = (info["timestamp"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
    }

    private static func isRunning(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    /// From a music app, or anything that names the track's album.
    private static func isMusic(_ info: [String: Any]) -> Bool {
        apps[info["bundle"] as? String ?? ""] != nil || !(info["album"] as? String ?? "").isEmpty
    }

    /// Matches `trackKey`, for a report not applied yet.
    private static func key(_ info: [String: Any]) -> String? {
        guard let title = info["title"] as? String, !title.isEmpty else { return nil }
        return title + "\u{1F}" + (info["artist"] as? String ?? "")
    }

    /// Browsers don't say which site is playing. YouTube Music sends an album, plain YouTube videos don't.
    private static func sourceName(_ info: [String: Any]) -> String? {
        let bundle = info["bundle"] as? String ?? ""
        if let name = apps[bundle] { return name }
        if browsers.contains(bundle), let album = info["album"] as? String, !album.isEmpty { return "YT Music" }
        return info["app"] as? String
    }

    private static func bridgeProcess(_ function: String, environment: [String: String] = [:]) -> Process? {
        guard let bridge else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", """
            use DynaLoader;
            my ($path, $name) = @ARGV;
            my $lib = DynaLoader::dl_load_file($path, 0) or exit 1;
            my $symbol = DynaLoader::dl_find_symbol($lib, $name) or exit 1;
            DynaLoader::dl_install_xsub("main::run", $symbol);
            run();
            """, bridge, function]
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardError = FileHandle.nullDevice
        return process
    }

    /// Runs a one-shot bridge call and returns what it printed.
    private static func run(_ process: Process) -> Data? {
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }
}

/// Album art shrunk to a small square grid, for drawing as colored dots.
struct DotArt {
    static let size = 96
    /// Row-major RGB, top-left first.
    let pixels: [SIMD3<Double>]
    /// The art's most vivid color, then a second of a clearly different hue when the art has one,
    /// brightened to read on black. Empty for gray or near-black art.
    let palette: [SIMD3<Double>]
    var tint: SIMD3<Double>? { palette.first }

    init?(data: Data) {
        guard let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let n = Self.size
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // Fill the square, cropping the longer side.
            let scale = CGFloat(n) / CGFloat(min(image.width, image.height))
            let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: (CGFloat(n) - width) / 2, y: (CGFloat(n) - height) / 2, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        pixels = stride(from: 0, to: bytes.count, by: 4).map {
            SIMD3(Double(bytes[$0]), Double(bytes[$0 + 1]), Double(bytes[$0 + 2])) / 255
        }
        palette = Self.palette(pixels)
    }

    /// Sorts the vivid pixels into twelve hue bins, weighted toward saturated, bright ones, and returns the average
    /// color of the heaviest bin, then of the heaviest bin at least 60° of hue away from it, if it carries even a little weight.
    static func palette(_ pixels: [SIMD3<Double>]) -> [SIMD3<Double>] {
        let bins = 12
        var sums = [SIMD3<Double>](repeating: SIMD3(), count: bins)
        var weights = [Double](repeating: 0, count: bins)
        for pixel in pixels {
            let high = pixel.max(), low = pixel.min()
            guard high > 0, high > low else { continue }
            let saturation = (high - low) / high
            let w = saturation * saturation * high
            let bin = Int(hue(pixel, high: high, low: low) / 360 * Double(bins)) % bins
            sums[bin] += pixel * w
            weights[bin] += w
        }
        guard !pixels.isEmpty, weights.reduce(0, +) / Double(pixels.count) > 0.02,
              let first = weights.indices.max(by: { weights[$0] < weights[$1] }) else { return [] }
        // Two bins apart is at least 60° of hue, so the pair reads as two colors rather than shades of one.
        let apart = weights.indices.filter { min(abs($0 - first), bins - abs($0 - first)) >= 2 }
        let second = apart.max(by: { weights[$0] < weights[$1] }).flatMap { weights[$0] >= weights[first] * 0.06 ? $0 : nil }
        return [first, second].compactMap { $0 }.map { bin in
            let color = sums[bin] / weights[bin]
            // Full brightness, then a little toward white so dark hues still read on the black notch.
            return color / max(color.max(), 0.001) * 0.85 + SIMD3(repeating: 0.15)
        }
    }

    private static func hue(_ c: SIMD3<Double>, high: Double, low: Double) -> Double {
        let delta = high - low
        let h: Double = high == c.x ? (c.y - c.z) / delta
            : high == c.y ? 2 + (c.z - c.x) / delta
            : 4 + (c.x - c.y) / delta
        return (h * 60 + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The art averaged down to `grid`×`grid` cells.
    func colors(_ grid: Int) -> [SIMD3<Double>] {
        let n = Self.size, grid = min(grid, n)
        // Each cell covers the stored pixels between its edges, so any grid size works.
        let edges = (0...grid).map { $0 * n / grid }
        return (0..<grid * grid).map { cell in
            let xs = edges[cell % grid]..<edges[cell % grid + 1], ys = edges[cell / grid]..<edges[cell / grid + 1]
            var sum = SIMD3<Double>()
            for y in ys { for x in xs { sum += pixels[y * n + x] } }
            return sum / Double(xs.count * ys.count)
        }
    }
}
