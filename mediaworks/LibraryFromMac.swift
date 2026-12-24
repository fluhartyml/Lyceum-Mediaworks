//
//  LibraryFromMac.swift
//  mediaworks
//
//  iPhone and iPad: find the Mac on the home network, receive its library cache, keep the last copy, and browse it.
//
// REM  Platforms lines 002 / 002a / 003 (2026-10-10, LOCKED). The phone never picks a folder. It looks for a Mac
// REM  announcing "_lyceum._tcp", takes the whole cache in one piece, and keeps it — so the library still shows when
// REM  the Mac is asleep or out of reach (the iCloud half of the hybrid, for away from home, comes next).
// REM  Checked again every minute while the app is in front.
//

#if !os(macOS)
import SwiftUI
import AVFoundation
import Network
import Observation

@MainActor
@Observable
final class MacLibrary {
    private(set) var snapshot: LibrarySnapshot? = LibraryCache.load()
    /// True while a Mac is being looked for or read.
    private(set) var looking = false
    /// When this device last heard from the Mac.
    private(set) var heard: Date?
    /// True when the copy on show came from iCloud because the Mac was out of reach (platforms 002a).
    private(set) var fromCloud = false
    /// A title picked in the system's search, waiting for the player (line 016, LibrarySearch.swift).
    var searchPick: String?
    @ObservationIgnored private var browser: NWBrowser?
    /// A fetch is running; another asked for meanwhile runs once it ends instead of beside it.
    @ObservationIgnored private var fetching = false
    @ObservationIgnored private var fetchAgain = false
    /// This device's copies of the files — Off, Automatic or Manual (DeviceSync.swift).
    let sync = DeviceSync()

    /// The device's library, for the Advanced playback toggles (PlaybackToggles.swift).
    private(set) static weak var shared: MacLibrary?

    init() {
        Self.shared = self
        // A file played to the end on this device leaves the watchlists (A-041).
        PlayPositions.shared.onFinished = { [weak self] path in self?.watched(path) }
    }

    // MARK: Watchlists (amber A-041)

    /// The watchlists — the plain "Watchlist" first, then by name.
    var watchlistNames: [String] { playlistNames.filter(LibraryCache.isWatchlist) }

    func isIn(_ list: String, _ path: String) -> Bool { snapshot?.playlists?[list]?.contains(path) ?? false }

    /// Into or out of one watchlist; adding to one that is not there yet starts it.
    func watchlist(_ name: String, add: Bool, _ path: String) {
        #if os(iOS)
        guard !MyVideos.isOwn(path) else { return }
        #endif
        guard add != isIn(name, path) else { return }
        send(CacheRequest(op: add ? .addToPlaylist : .removeFromPlaylist, path: path, playlist: name))
    }

    /// Played to the end: out of every watchlist that holds it.
    func watched(_ path: String) {
        // REM  Amber 05.003: a subscription video played to the end unchecks itself (the Mac does the same for its own playing).
        if snapshot?.subscriptions?.allPaths.contains(path) == true, snapshot?.file(at: path)?.checked != false {
            send(CacheRequest(op: .uncheck, path: path))
        }
        for name in watchlistNames where isIn(name, path) { watchlist(name, add: false, path) }
    }

    /// Runs the sync against the copy on hand — after each word from the Mac, and when the mode changes.
    func syncNow() {
        // REM  APPLE TV: the listing syncs, the files never do — "apple tv is synch only with no physical copies" (004d).
        #if os(tvOS)
        return
        #else
        guard let snapshot else { return }
        Task { await sync.run(snapshot) }
        #endif
    }

    /// Looks for the Mac now and every minute after. Call from a `.task`.
    /// Choosing a different Mac (MacFinder) fetches from it at once, and forgets the old stream address.
    func keepUpToDate() async {
        // REM  001.13: start the Mac search (and with it Apple's Local Network question) at launch, so the
        // REM  Local Network status is known from the first screen (MacFinder.swift).
        _ = MacFinder.shared
        let watch = Task { @MainActor in
            for await _ in NotificationCenter.default.notifications(named: MacFinder.changed) {
                MacLibrary.streamBase = nil
                await fetch()
            }
        }
        defer { watch.cancel() }
        // REM  WITH NO LIBRARY YET, LOOK EVERY 10 SECONDS — his report 2026-12-07 (relayed by Grok): the Apple TV sat on "Your
        // REM  Library Comes From Your Mac" and seemed stuck. It did retry, but only once a minute. Each look also waits up to
        // REM  8 seconds for a Mac, so one that opens meanwhile is taken at once. With a library on show, once a minute as before.
        while !Task.isCancelled {
            await fetch()
            try? await Task.sleep(for: .seconds(snapshot == nil ? 10 : 60))
        }
    }

    // REM  CHANGES WAIT ON THE DEVICE when the Mac is out of reach (platforms 002b: "if one ios device changes a file the mac
    // REM  updates all nodes"). Kept on disk, sent oldest first; each one the Mac answers is crossed off.
    // REM  Kept in a FILE, not UserDefaults — a tag edit can carry a picture, too big for the defaults store.
    private static var pendingURL: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "PendingChanges.json") }
    private(set) var pending: [CacheRequest] = {
        guard let data = try? Data(contentsOf: MacLibrary.pendingURL) else { return [] }
        return (try? JSONDecoder().decode([CacheRequest].self, from: data)) ?? []
    }() {
        didSet { try? JSONEncoder().encode(pending).write(to: Self.pendingURL, options: .atomic) }
    }

    // REM  CHECK NOW — his word, 2026-11-11 16:3x: "can the label be turned into a button?" · "no add it to media works".
    // REM  Pressing the server-down bar asks the serving Mac again at once instead of waiting for the minute timer.
    /// Asks the serving Mac for the library now — the same fetch the minute timer runs.
    func checkNow() {
        Task { await fetch() }
    }

    /// An iPad tag edit or Trash move for the Mac to carry out (platforms 003a / 003b). Waits here if the Mac is away.
    func send(_ request: CacheRequest) {
        var request = request
        request.device = Self.deviceName
        if ChangeProblems.covers(request) { request.id = UUID().uuidString }
        pending.append(request)
        // Shown here at once, as 👍/👎 are — the Mac's answer then confirms it, or puts it back and says why (line 031).
        if let copy = snapshot { snapshot = copy.applying(request) }
        Task { await fetch() }
    }

    /// The serving Mac keeps folder orders (line 012).
    var keepsOrders: Bool {
        (snapshot?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= LibraryCache.folderOrderBuild
    }

    /// His own order for a folder, sent to every device through the Mac. Empty = by name.
    func setOrder(_ path: String, _ names: [String]) {
        send(CacheRequest(op: .setOrder, path: path, picture: try? JSONEncoder().encode(FolderOrder(names: names, changed: .now))))
    }

    /// Waits until the Mac has taken this file's waiting changes, up to `seconds` — true when it has.
    func waitUntilTaken(_ path: String, seconds: Double = 10) async -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while pending.contains(where: { $0.path == path }), Date.now < end { try? await Task.sleep(for: .milliseconds(100)) }
        return !pending.contains { $0.path == path }
    }

    /// A change for the Mac: shown here at once, sent now, kept until the Mac takes it.
    func change(_ op: CacheRequest.Op, _ path: String) {
        // REM  Your own videos (MyVideos.swift) are not in the library until they arrive — no mark goes to the Mac for them.
        #if os(iOS)
        guard !MyVideos.isOwn(path) else { return }
        #endif
        let request = CacheRequest(op: op, path: path, device: Self.deviceName)
        pending.append(request)
        if let copy = snapshot { snapshot = Self.showing(request, in: copy) }
        Task { await fetch() }
    }

    /// The listing with one waiting change in it.
    private static func showing(_ request: CacheRequest, in listing: LibrarySnapshot) -> LibrarySnapshot {
        let op = request.op
        guard [.check, .uncheck, .thumbsUp, .thumbsDown, .unthumb].contains(op), let path = request.path else { return listing.applying(request) }
        var copy = listing
        if op != .unthumb { copy.root = Self.marking(copy.root, path.split(separator: "/").map(String.init), op) }
        if op == .unthumb {
            var lists = copy.playlists ?? [:]
            for name in lists.keys where LibraryCache.isThumbsUp(name) {
                lists[name]?.removeAll { $0 == path }
                if lists[name]?.isEmpty == true { lists[name] = nil }
            }
            copy.playlists = lists
        }
        if op == .thumbsUp {
            let name = copy.thumbsUpList(for: path)
            var list = copy.playlists?[name] ?? []
            if !list.contains(path) { list.append(path) }
            copy.playlists = (copy.playlists ?? [:]).merging([name: list]) { $1 }
        }
        return copy
    }

    /// The playlists, Thumbs Up first, then by name.
    var playlistNames: [String] {
        (snapshot?.playlists?.keys.map { $0 } ?? []).sorted { a, b in
            LibraryCache.playlistOrder(a, b)
        }
    }

    /// Only the checked files — PL9: "an unchecked song … is not synchronized or is not available to play."
    func playable(_ paths: [String]) -> [String] {
        paths.filter { snapshot?.file(at: $0)?.isChecked ?? true }
    }

    func isPlayable(_ path: String) -> Bool { snapshot?.file(at: path)?.isChecked ?? true }

    /// This device as the Mac's change list shows it.
    static var deviceName: String {
        let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let name = UIDevice.current.name
        return name.isEmpty || name == idiom ? idiom : name
    }

    private static func marking(_ folder: CachedFolder, _ parts: [String], _ op: CacheRequest.Op) -> CachedFolder {
        var folder = folder
        guard let first = parts.first else { return folder }
        if parts.count == 1 {
            folder.files = folder.files.map { file in
                guard file.name == first else { return file }
                var file = file
                file.checked = (op == .check || op == .thumbsUp) ? nil : false
                return file
            }
        } else {
            folder.folders = folder.folders.map { $0.name == first ? marking($0, Array(parts.dropFirst()), op) : $0 }
        }
        return folder
    }

    // REM  ONE FETCH AT A TIME (crash 2026-10-11 15:19, Apple TV build 149). The minute timer, the Mac-changed watch and
    // REM  every 👍/👎 each start a fetch; two at once sent the same change, the first crossed it off, and the second's
    // REM  removeFirst() hit an empty list — or crossed off a later change that was never sent. A call that arrives
    // REM  while one runs is folded into one more pass after it.
    private func fetch() async {
        guard !fetching else { fetchAgain = true; return }
        fetching = true
        defer { fetching = false }
        repeat {
            fetchAgain = false
            await fetchOnce()
        } while fetchAgain
    }

    private func fetchOnce() async {
        looking = true
        defer { looking = false }
        // Waiting changes go first, one per connection; each answer is the whole cache with that change in it.
        while let next = pending.first {
            var answer = await Self.ask(next)
            // REM  A delete or move is asked twice: the Mac may have done it and only its answer was lost.
            if answer == nil, ChangeProblems.covers(next) { answer = await Self.ask(next) }
            guard let data = answer, let fresh = try? LibraryCache.decoder.decode(LibrarySnapshot.self, from: data) else {
                giveUpWaiting()
                return
            }
            pending.removeFirst()
            if ChangeProblems.covers(next) {
                if let why = fresh.refusal(of: next) { problems.add(next, named: name(next, in: fresh), why: why) }
                else { taken = taken.suffix(19) + [next] }
            }
            take(fresh, data)
        }
        guard let data = await Self.ask(CacheRequest(op: .get)),
              let fresh = try? LibraryCache.decoder.decode(LibrarySnapshot.self, from: data) else {
            // REM  THE MAC IS OUT OF REACH → the copy it last saved to iCloud, if that is newer than the one on hand.
            if let cloud = await LibraryCloud.download(), cloud.made > (snapshot?.made ?? .distantPast),
               let fresh = try? LibraryCache.decoder.decode(LibrarySnapshot.self, from: cloud.data) {
                take(fresh, cloud.data, fromCloud: true)
            }
            return
        }
        take(fresh, data)
    }

    // REM  LINE 031 — SAY SO WHEN A DELETE OR MOVE FAILS (2026-12-08). His words: "i think ive actually seen this failure first
    // REM  hand, i deleted a music video and it kept showing up." The video left the list at once and nothing said the Mac had
    // REM  not done it. Now it comes back to the list and Apple's alert says why (ChangeProblems.swift).
    // REM  OUT OF REACH: a delete or move no longer waits on the device. It is back in the list, so doing it later, unasked,
    // REM  would be a surprise. Marks, tags and playlists still wait, as before (002b).
    @ObservationIgnored private let problems = ChangeProblems()
    /// Deletes and moves the Mac took. One passed to another server can still fail; a later answer says so.
    @ObservationIgnored private var taken: [CacheRequest] = []

    /// The Mac can't be reached: waiting deletes and moves are dropped, and their files shown again.
    private func giveUpWaiting() {
        let dropped = pending.filter(ChangeProblems.covers)
        guard !dropped.isEmpty else { return }
        pending.removeAll(where: ChangeProblems.covers)
        if let last = LibraryCache.load() { snapshot = pending.reduce(last) { Self.showing($1, in: $0) } }
        for request in dropped { problems.add(request, named: name(request, in: snapshot), why: nil) }
    }

    private func name(_ request: CacheRequest, in listing: LibrarySnapshot?) -> String {
        let path = request.path ?? ""
        return listing?.file(at: path)?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    private func take(_ fresh: LibrarySnapshot, _ data: Data, fromCloud: Bool = false) {
        // Changes still waiting stay shown: the second of two quick deletes must not flash back into the list.
        // Line 049: the folders turned off for the other devices are left out here (FolderShown.swift).
        snapshot = pending.reduce(fresh.forOtherDevices()) { Self.showing($1, in: $0) }
        for request in taken {
            guard let id = request.id, let why = fresh.refusals?[id] else { continue }
            taken.removeAll { $0.id == id }
            problems.add(request, named: name(request, in: fresh), why: why)
        }
        self.fromCloud = fromCloud
        if !fromCloud { heard = .now }
        try? data.write(to: LibraryCache.fileURL, options: .atomic)
        syncNow()
    }

    /// Finds the first Mac announcing a Lyceum library, connects, and sends one request. Nil if none answers in 8 seconds.
    static func open(sending request: CacheRequest) async -> NWConnection? {
        let message = Framing.frame((try? LibraryCache.encoder.encode(request)) ?? Data())
        return await withCheckedContinuation { (done: CheckedContinuation<NWConnection?, Never>) in
            let browser = NWBrowser(for: .bonjour(type: LibraryCache.serviceType, domain: nil), using: .tcp)
            var finished = false
            func finish(_ connection: NWConnection?) {
                guard !finished else { connection?.cancel(); return }
                finished = true
                browser.cancel()
                done.resume(returning: connection)
            }
            browser.browseResultsChangedHandler = { results, _ in
                MainActor.assumeIsolated {
                    // One connection per request — a second sighting of the same Mac must not send the change twice.
                    guard !finished, let mac = MacFinder.pick(results) else { return }
                    let connection = NWConnection(to: mac.endpoint, using: .tcp)
                    // REM  A CONNECTION THAT CANNOT COME UP GIVES UP — his report, 2026-10-21: on a fresh install the welcome
                    // REM  screen sat "for a few long minutes" until he force-quit. Reading the answer had no time limit, so a
                    // REM  connection left waiting (the local-network permission is the likely one, not proven) held the
                    // REM  fetch — and the once-a-minute retry behind it — for good. Waiting, failed, or not up in 20 seconds →
                    // REM  cancelled; the read ends empty and the next minute tries again.
                    let ready = Flag()
                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready: ready.value = true
                        case .waiting, .failed: connection.cancel()
                        default: break
                        }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                        if !ready.value { connection.cancel() }
                    }
                    connection.start(queue: .main)
                    connection.send(content: message, completion: .contentProcessed { _ in })
                    finish(connection)
                }
            }
            browser.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { MainActor.assumeIsolated { finish(nil) } }
        }
    }

    /// The web address a video player can stream `path` from — straight from the Mac (platforms N05).
    // REM  The Mac answers ordinary "GET /media/<path>" requests on the same port as the library exchange. Its address is
    // REM  looked up through Bonjour once and kept for a minute; IPv4 is asked for, so the address is a plain one.
    static func streamURL(_ path: String) async -> URL? {
        if let base = streamBase, Date.now.timeIntervalSince(base.when) < 60 { return make(base.url, path) }
        let found: URL? = await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            let browser = NWBrowser(for: .bonjour(type: LibraryCache.serviceType, domain: nil), using: .tcp)
            var finished = false
            func finish(_ url: URL?) {
                guard !finished else { return }
                finished = true
                browser.cancel()
                done.resume(returning: url)
            }
            browser.browseResultsChangedHandler = { results, _ in
                MainActor.assumeIsolated {
                    guard !finished, let mac = MacFinder.pick(results) else { return }
                    let parameters = NWParameters.tcp
                    (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
                    let probe = NWConnection(to: mac.endpoint, using: parameters)
                    probe.stateUpdateHandler = { state in
                        guard case .ready = state else { return }
                        MainActor.assumeIsolated {
                            if case let .hostPort(host, port) = probe.currentPath?.remoteEndpoint {
                                var text = "\(host)"
                                if let cut = text.firstIndex(of: "%") { text = String(text[..<cut]) }
                                finish(URL(string: "http://\(text):\(port.rawValue)"))
                            }
                            probe.cancel()
                        }
                    }
                    probe.start(queue: .main)
                }
            }
            browser.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { MainActor.assumeIsolated { finish(nil) } }
        }
        guard let found else { return nil }
        streamBase = (found, .now)
        return make(found, path)
    }

    fileprivate static var streamBase: (url: URL, when: Date)?

    /// The file's own picture at full size, from the Mac (LibraryCatalog's /art/). Nil when the Mac is out of reach or the
    /// file carries none — the card then keeps the small icon from the cache.
    static func artwork(_ path: String) async -> Data? {
        guard let media = await streamURL(path),
              let url = URL(string: media.absoluteString.replacingOccurrences(of: "/media/", with: "/art/")) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, UIImage(data: data) != nil else { return nil }
        return data
    }

    /// The address a player should open for `path`: the Mac's live conversion for a file above 1080p (E-013), else the
    /// file itself. A Mac on an older build doesn't know /which and answers 404 — the file itself is used.
    // REM  E-013, his "4k is never needed it is always lower than 4k": the Mac decides, because it can read the file's
    // REM  real size. Asked once per play; a slow answer (5 s) falls back to the file so playing never waits on it.
    static func playURL(_ path: String) async -> URL? {
        guard let media = await streamURL(path),
              let base = media.absoluteString.components(separatedBy: "/media/").first else { return nil }
        let query = "f=" + (path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? path)
        guard let which = URL(string: base + "/which?" + query) else { return media }
        var request = URLRequest(url: which)
        request.timeoutInterval = 5
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, String(decoding: data, as: UTF8.self) == "live",
              let live = URL(string: base + "/live/index.m3u8?" + query) else { return media }
        return live
    }

    private static func make(_ base: URL, _ path: String) -> URL? {
        URL(string: base.absoluteString + "/media/" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path))
    }

    /// Sends one request and reads the cache the Mac answers with.
    static func ask(_ request: CacheRequest) async -> Data? {
        guard let connection = await open(sending: request) else { return nil }
        return await withCheckedContinuation { (done: CheckedContinuation<Data?, Never>) in
            Framing.read(connection) { data in
                DispatchQueue.main.async { connection.cancel(); done.resume(returning: data) }
            }
        }
    }

    /// Copies one library file from the Mac into `destination`, a piece at a time. False if it did not arrive whole.
    static func download(_ path: String, to destination: URL) async -> Bool {
        guard let connection = await open(sending: CacheRequest(op: .file, path: path)) else { return false }
        let partial = destination.appendingPathExtension("partial")
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: partial.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: partial) else { connection.cancel(); return false }
        let whole = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            connection.receive(minimumIncompleteLength: 8, maximumLength: 8) { header, _, _, _ in
                guard let header, header.count == 8 else { done.resume(returning: false); return }
                let length = header.reduce(0) { ($0 << 8) | Int($1) }
                guard length > 0 else { done.resume(returning: false); return }
                let got = Counter()
                func more() {
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { chunk, _, complete, error in
                        if let chunk { try? handle.write(contentsOf: chunk); got.value += chunk.count }
                        if got.value >= length { done.resume(returning: true) }
                        else if complete || error != nil { done.resume(returning: false) }
                        else { more() }
                    }
                }
                more()
            }
        }
        try? handle.close()
        connection.cancel()
        guard whole else { try? FileManager.default.removeItem(at: partial); return false }
        try? FileManager.default.removeItem(at: destination)
        do { try FileManager.default.moveItem(at: partial, to: destination) } catch { return false }
        return true
    }

    private final class Counter: @unchecked Sendable { var value = 0 }
    private final class Flag: @unchecked Sendable { var value = false }
}

// MARK: - Browsing the copy

/// Where the library came from, the sync counts and this build: the foot of Lyceum Media and Lyceum Library.
private struct LibraryFoot: View {
    let snapshot: LibrarySnapshot
    let library: MacLibrary

    /// At the end of the list instead of over it.
    // REM  ALWAYS ON THE APPLE TV, his 2026-12-08: "you dont see the top rows or the botttom rows because the frosted band goes from
    // REM  cler to black". The band covered a quarter of the screen and six rows were left. Apple TV fades a row as it leaves
    // REM  the edge of a list, and its switch for that (scrollEdgeEffectHidden) changes nothing there (simulator, tvOS 27).
    static func scrolls(_ size: DynamicTypeSize) -> Bool {
        #if os(tvOS)
        true
        #else
        size.isAccessibilitySize
        #endif
    }

    var body: some View {
        #if DEBUG || TESTFLIGHT
        box
        #else
        // REM  Amber 05.016 (1) LOCKED, Michael Dec 13: "move to development builds and remove from distribution builds". The App Store
        // REM  build keeps only what the person needs: changes still waiting for the Mac. The rest (the Mac, its build, the date, this build) is
        // REM  the development box below; the build number stays in About for everyone.
        if !library.pending.isEmpty {
            Text("\(library.pending.count) change\(library.pending.count == 1 ? "" : "s") waiting for your Mac")
                .font(.lyceumDetail)
                .foregroundStyle(.secondary)
        }
        #endif
    }

    #if DEBUG || TESTFLIGHT
    private var box: some View {
        // REM  ONE THING PER LINE — his layout, 2026-10-17, after "the status / feedback to user is disorganized
        // REM  and doesnt look good": "from homelab b, build ca7b105, oct 17 2026 10:18, 69/2280 on this device
        // REM  2206 left to synch, 8.62 gb copied 218.42 gb total, 418.16gb free, dadasda.mp4, build 199".
        VStack(spacing: 2) {
            Text("From \(snapshot.macName)")
            let server = MacLibraryView.serverBuild(snapshot)
            // REM  THE SAME BUILD IS SAID ONCE (050) — his screenshot 2026-12-08 had "Build 312 · 61189e4" twice: the server's
            // REM  line and this device's. The server's line shows only when the two differ.
            if !server.isEmpty, server != " · build \(BuildStamp.number) · \(BuildStamp.commit)" { Text(server.replacingOccurrences(of: " · build ", with: "Build ")).monospacedDigit() }
            Text(snapshot.made.formatted(date: .abbreviated, time: .shortened)
                 + (library.fromCloud ? " · from iCloud" : library.heard == nil ? " · saved copy" : ""))
            if !library.pending.isEmpty {
                Text("\(library.pending.count) change\(library.pending.count == 1 ? "" : "s") waiting for your Mac")
            }
            if let progress = library.sync.progress {
                // REM  HIS COMMAS ARE THE LINE BREAKS — "i used a comma to indicate a line feed".
                Group {
                    Text("\(progress.onDevice.formatted()) / \(progress.total.formatted()) on this device · \(progress.left.formatted()) left to sync")
                    Text("\(MacLibraryView.size(progress.copiedBytes)) copied · \(MacLibraryView.size(progress.totalBytes)) total")
                    Text("\(MacLibraryView.size(progress.freeBytes)) free")
                }
                .monospacedDigit()
            }
            if !library.sync.status.isEmpty {
                Text(library.sync.status).lineLimit(3)
            }
            // REM  THE BUILD NUMBER ON EVERY SCREEN — his rule (BUILD-NUMBER-STANDARD), caught 2026-10-10 12:59 on
            // REM  the iPhone: "it doesnt show the build number". It was only on the waiting-for-your-Mac screen.
            Text("Build \(BuildStamp.number) · \(BuildStamp.commit)").monospacedDigit()
        }
        .font(.lyceumDetail)
        .foregroundStyle(.secondary)
    }
    #endif
}

/// The Library on iPhone and iPad: the Mac's folders and files, read from the cache.
struct MacLibraryView: View {
    let library: MacLibrary
    /// The iPhone's Lyceum Media page: only what is on this device, for playing (PhonePlayer.swift, the four pages).
    var mediaOnly = false
    /// Line 050: the iPhone's Library tab passes its own, so it can open the page the Apple TV is on (TVPage.swift).
    var navigation: LibraryNavigation? = nil
    @State private var ownNavigation = LibraryNavigation()
    private var nav: LibraryNavigation { navigation ?? ownNavigation }
    @Environment(\.dynamicTypeSize) private var textSize
    /// The server-down bar was pressed: its details are on show.
    @State private var showingDown = false

    #if os(tvOS)
    static let barMaterial = Material.thin
    #else
    static let barMaterial = Material.bar
    #endif

    // REM  THE SERVER'S BUILD, DEVELOPMENT BUILDS ONLY — his ask, 2026-10-13: "during development can the from homelab b date and
    // REM  time stamp also display the server build number?" · "it will show on the macbook as a test server before we push
    // REM  to testflight". App Store builds leave it out, like the title-bar build. A Mac older than 176 never sent it.
    // REM  2026-10-15: TestFlight builds show it too (the TestFlight configuration, his "yes add it with all three").
    static func serverBuild(_ snapshot: LibrarySnapshot) -> String {
        #if DEBUG || TESTFLIGHT
        return " · build " + (snapshot.serverBuild ?? "older than 176")
        #else
        return ""
        #endif
    }

    /// The words behind the server-down bar: who is down, what that costs, who is serving, and when this device last heard it.
    static func downDetails(_ down: [String], _ snapshot: LibrarySnapshot, heard: Date?) -> String {
        let names = ListFormatter.localizedString(byJoining: down)
        var lines = ["\(names) is not answering \(snapshot.macName). Its media is missing from the library until it does."]
        if let heard { lines.append("Last heard from \(snapshot.macName) at \(heard.formatted(date: .omitted, time: .shortened)).") }
        lines.append("Mediaworks checks again every minute. If its drive was unplugged, plug it back in and reopen Mediaworks on that server, then choose Check Now.")
        return lines.joined(separator: "\n\n")
    }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    var body: some View {
        if let snapshot = library.snapshot {
            // LINE 050 — pages by name (LibraryRoute), so the phone can open the page the TV is on.
            NavigationStack(path: Binding(get: { nav.route }, set: { nav.route = $0 })) {
                CachedFolderList(folder: snapshot.root, path: "", isTop: true, mediaOnly: mediaOnly)
                    .navigationDestination(for: LibraryRoute.self) { destination($0) }
                    #if os(iOS)
                    .settingsGear()
                    #endif
                    // REM  A SERVER DOWN, SAID AT THE TOP — his word, 2026-11-08 12:2x: "i would think the alert to the apple tv
                    // REM  client is needed" · "yes build it". Build 255, every client — his word 12:5x: "all clients would
                    // REM  still need to know" · "yes build it for all clients". The serving Mac lists the ticked servers it cannot hear
                    // REM  (LibrarySnapshot.missing); their media is not in this library until they answer. Only while this
                    // REM  TV is hearing a Mac — a saved or iCloud copy would show an old list.
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if let down = snapshot.missing, !down.isEmpty, library.heard != nil, !library.fromCloud {
                            // REM  THE BAR IS A BUTTON — his word 2026-11-11 16:3x: "can the label be turned into a button?" ·
                            // REM  "no add it to media works". Pressed (click, tap, or the Siri Remote), it shows which server
                            // REM  is down, when this device last heard the serving Mac, and a Check Now. Every client.
                            Button { showingDown = true } label: {
                                VStack(spacing: 4) {
                                    ForEach(down, id: \.self) { name in
                                        Label("\(name) not responding — its media is missing", systemImage: "exclamationmark.triangle.fill")
                                            .symbolRenderingMode(.multicolor)
                                    }
                                }
                                .font(.lyceumBody)
                                .frame(maxWidth: .infinity)
                                .padding(12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(Self.barMaterial)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Server down")
                            .accessibilityHint("Shows details and checks again")
                            .accessibilityIdentifier("serversDown")
                            .alert("Server Not Responding", isPresented: $showingDown) {
                                Button("Check Now") { library.checkNow() }
                                Button("OK", role: .cancel) {}
                            } message: {
                                Text(Self.downDetails(down, snapshot, heard: library.heard))
                            }
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        // Line 023: at the accessibility text sizes it would cover a third of the screen, so it scrolls with the list.
                        // REM  Amber 05.021 LOCKED, Michael Dec 17: the Media tab's bottom stays clean — no server name, sync time or build box.
                        // REM  They moved to Settings → Advanced → Server (ServerConnectionRows). Lyceum Library keeps its foot.
                        if !mediaOnly, !LibraryFoot.scrolls(textSize) {
                            LibraryFoot(snapshot: snapshot, library: library)
                                .frame(maxWidth: .infinity)
                                .padding(8)
                                .background(Self.barMaterial)
                        }
                    }
                    // REM  NO SETTINGS ON THE TOP PAGE — his word, 2026-10-28: "pressing < on the top exits the app, im saying then
                    // REM  dont put settings button on the top". Back on the top page leaves the app (Apple's rule), so Settings
                    // REM  and Info are only at the foot of the pages below it, where Back goes back a page.
            }
            .environment(library)
            .environment(nav)
            #if os(tvOS)
            .onChange(of: nav.route, initial: true) { TVPageNow.shared.route = nav.route }
            #endif
        }
    }

    @ViewBuilder private func destination(_ route: LibraryRoute) -> some View {
        switch route {
        case .recent: RecentlyViewedList().tvFooter()
        case .playlist(let name): PlaylistList(name: name).tvFooter()
        case .folder(let path):
            if let folder = library.snapshot?.folder(at: path) {
                CachedFolderList(folder: folder, path: path, mediaOnly: mediaOnly).tvFooter()
            } else {
                ContentUnavailableView("Folder Not Found", systemImage: "folder", description: Text("It was moved, renamed or turned off for this device."))
            }
        }
    }
}

#if os(iOS)
// REM  THE SYNC CHOICE LIVES IN SETTINGS — his words, 2026-10-21: "the arrow pointing to the door with automatic - ...
// REM  manual-... should be in the settings sheet too", and the Library's Sync Everything toggle with it. Two toggles, never
// REM  both on: "off if both are toggled off". Replaces the Library's Sync menu (platforms 002d — still per device).
/// Settings → Sync to This Device (iPhone and iPad).
struct DeviceSyncSettingsSection: View {
    @Environment(MacLibrary.self) private var library: MacLibrary?

    var body: some View {
        if let library {
            @Bindable var sync = library.sync
            Section {
                Toggle("Sync Everything to This Device", isOn: $sync.syncsEverything)
                    .info("Automatic — every media file in the library is copied here, checked or not. Turning it on turns Sync Only Checked Media off.")
                Toggle("Sync Only Checked Media", isOn: $sync.syncsCheckedOnly)
                    .info("Manual — only checked media files are copied here. Turning it on turns Sync Everything off. With both off, nothing syncs.")
                Text("A folder can still be left out with its own Sync to This Device switch in Lyceum Library.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Sync to This \(SyncSummarySection.device)").font(.lyceumHeadline)
            }
            .font(.lyceumBody)
            .onChange(of: library.sync.mode) { library.syncNow() }
        }
    }
}

// REM  STREAMING NEEDS NO SYNC, AND THE PAGE SAYS SO (050) — his TestFlight feedback 2026-12-08, build 312 on the iPhone 16e:
// REM  "What if i dont want to sync to my phone and only want to stream to it?" It always could (PhonePlayer.load streams when
// REM  there is no copy), but this page only said to turn syncing on.
/// Lyceum Media's way to the library that streams, shown whether or not anything syncs.
struct StreamingSection: View {
    @Environment(PhonePlayer.self) private var phone: PhonePlayer?

    var body: some View {
        // Only while the Library module is on (Modules.swift) — the button goes there.
        if let phone, UIDevice.current.userInterfaceIdiom == .pad || ModuleStore.shared.isOn(.library) {
            Section {
                Button { phone.module = .library } label: {
                    Label("Stream from Lyceum Library", systemImage: "play.rectangle.on.rectangle")
                }
                .accessibilityLabel("Stream Library")
                .accessibilityIdentifier("streamLibrary")
            } header: {
                Text("Streaming").font(.lyceumHeadline)
            } footer: {
                Text("Media in rotation plays straight from your Mac. You don't need to sync.").font(.lyceumBody)
            }
        }
    }
}

/// The top of Lyceum Media: how syncing stands, and which library folders land in which folder on this device.
struct SyncSummarySection: View {
    @Environment(MacLibrary.self) private var library

    static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    /// Where the Files app shows the copies (DeviceSync.folder = Documents/Synced).
    static var filesPlace: String { "On My \(device) › Lyceum Mediaworks › Synced" }

    private var sync: DeviceSync { library.sync }

    var body: some View {
        Section {
            // REM  Amber 05.016 (6) LOCKED, Michael Dec 13: "Sync is Off" was plain text that looked like a button. A standard switch shows on or off itself.
            // REM  On turns on Sync Only Checked Media (the same as Settings); off turns syncing off. Sync Everything stays a Settings choice.
            Toggle("Sync to This \(Self.device)", isOn: Binding(
                get: { sync.mode != .off },
                set: { on in if on { library.sync.syncsCheckedOnly = true } else { library.sync.mode = .off } }))
                .accessibilityIdentifier("syncToThisDevice")
            if sync.mode != .off {
                Text(sync.mode == .automatic ? "Sync Everything — every media file" : "Sync Only Checked Media")
                    .foregroundStyle(.secondary)
            }
            if let progress = sync.progress {
                Group {
                    Text("\(progress.onDevice.formatted()) / \(progress.total.formatted()) on this \(Self.device) · \(progress.left.formatted()) left to sync")
                    Text("\(MacLibraryView.size(progress.copiedBytes)) copied · \(MacLibraryView.size(progress.totalBytes)) total")
                    Text("\(MacLibraryView.size(progress.freeBytes)) free")
                }
                .monospacedDigit()
            }
            if !sync.status.isEmpty { Text(sync.status).foregroundStyle(.secondary) }
        } header: {
            Text("Syncing").font(.lyceumHeadline)
        }
        if sync.mode != .off {
            Section {
                ForEach(folderLines, id: \.self) { Text($0) }
                ForEach(sync.listChoices.sorted(), id: \.self) { name in
                    Text("👍 \(name) → each file in its own library folder, under Synced")
                }
                if folderLines.isEmpty && sync.listChoices.isEmpty {
                    Text("No folders or Thumbs Up lists are switched on.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Library → \(Self.filesPlace)").font(.lyceumHeadline)
            }
        }
    }

    /// One line per folder switch: what syncs and the folder it lands in; a switched-off folder says it is left out.
    private var folderLines: [String] {
        sync.folderChoices.sorted { $0.key < $1.key }.compactMap { path, on in
            if path.isEmpty { return on ? "The whole library → Synced" : nil }
            return on ? "\(path) → Synced/\(path)" : "\(path) — left out"
        }
    }
}
#endif

// REM  056g — FASTER UP / DOWN IN FOLDERS ON THE APPLE TV. The list's focus lives here, outside the list, so a focus move
// REM  (every Up / Down press) no longer redraws the whole folder list and decodes its pictures again. This view only
// REM  passes the focus on and tells the phone which row the remote is on (line 050).
private struct CachedFolderList: View {
    let folder: CachedFolder
    /// This folder, relative to the library ("" for the top).
    let path: String
    var isTop = false
    /// Lyceum Media: only this device's copies; no checkboxes, playlists or sync switches (those are Lyceum Library's).
    var mediaOnly = false
    // REM  KEEP YOUR PLACE AFTER TRASH OR MOVE — his catch, 2026-10-28: "after deleting or moving to trash it looses your
    // REM  place and goes to [> play all so you have to scroll back down thousands of media files and hope you get back".
    // REM  The row remembers the file below it (above, if it was last); when it leaves the list, focus lands there.
    @FocusState private var focusedFile: String?

    var body: some View {
        let rows = CachedFolderRows(folder: folder, path: path, isTop: isTop, mediaOnly: mediaOnly, focusedFile: $focusedFile)
        #if os(tvOS)
        rows
            .equatable()
            .onChange(of: focusedFile) { if let focusedFile { TVPageNow.shared.highlighted = focusedFile } }
        #else
        rows
        #endif
    }
}

private struct CachedFolderRows: View, Equatable {
    let folder: CachedFolder
    /// This folder, relative to the library ("" for the top).
    let path: String
    var isTop = false
    /// Lyceum Media: only this device's copies; no checkboxes, playlists or sync switches (those are Lyceum Library's).
    var mediaOnly = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(MacLibrary.self) private var library

    #if os(tvOS)
    @Environment(TVTheater.self) private var theater
    #else
    @Environment(PhonePlayer.self) private var phone: PhonePlayer?
    #endif
    @State private var savedAs: String?
    @State private var movingFolder: String?
    // Long press on a playlist row (his catch 2026-12-13): the playlist being renamed, saved as new, or deleted.
    @State private var renamingList: String?
    @State private var savingList: String?
    @State private var listName = ""
    @AppStorage(AdvancedNavigation.key) private var advancedNav = false
    // REM  KEEP YOUR PLACE AFTER TRASH OR MOVE — his catch, 2026-10-28: "after deleting or moving to trash it looses your
    // REM  place and goes to [> play all so you have to scroll back down thousands of media files and hope you get back".
    // REM  The row remembers the file below it (above, if it was last); when it leaves the list, focus lands there.
    var focusedFile: FocusState<String?>.Binding
    @State private var leaving: (gone: String, next: String)?

    // Only what the list shows: a focus move changes none of these, so the rows are left as they are.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.folder == b.folder && a.path == b.path && a.isTop == b.isTop && a.mediaOnly == b.mediaOnly
    }

    /// The serving Mac can make a playlist from a folder from build 184 on (LibraryCache.folderRequestsBuild).
    private var macCanSaveFolder: Bool {
        (library.snapshot?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= LibraryCache.folderRequestsBuild
    }

    /// The serving Mac can check or uncheck a whole folder from build 196 on (LibraryCache.folderCheckBuild).
    private var macCanCheckFolder: Bool {
        (library.snapshot?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= LibraryCache.folderCheckBuild
    }

    // REM  LINE 050 — on the TV, the row the remote is on is told to the phone (TVPageNow); on the phone, that row is tinted and
    // REM  scrolled to while Play On is the TV and it is on this page.
    var body: some View {
        #if os(iOS)
        ScrollViewReader { proxy in
            list
                .onChange(of: tvHighlight, initial: true) {
                    guard let highlighted = tvHighlight else { return }
                    withAnimation { proxy.scrollTo((highlighted as NSString).lastPathComponent, anchor: .center) }
                }
        }
        #else
        list
        #endif
    }

    #if os(iOS)
    /// The row the Apple TV's remote is on, when the TV is on this page.
    private var tvHighlight: String? {
        let remote = TVRemote.shared
        guard !mediaOnly, remote.target != nil, let page = remote.state?.page, page.tab == AppModule.library.rawValue,
              let highlighted = page.highlighted, (highlighted as NSString).deletingLastPathComponent == path else { return nil }
        return highlighted
    }
    #else
    private var tvHighlight: String? { nil }
    #endif

    private var list: some View {
        List {
            if !isTop { TVListHeading(title: folder.name) }
            // CONTINUE WATCHING — line 015 (ContinueWatching.swift), at the top of Lyceum Media and Lyceum Library.
            if isTop, !ContinueWatching.shared.paths(in: library.snapshot).isEmpty {
                Section {
                    ContinueWatchingRow(snapshot: library.snapshot) { path, queue in
                        #if os(tvOS)
                        theater.play(path, in: queue)
                        #else
                        phone?.play(path, in: queue)
                        #endif
                    }
                } header: {
                    Text("Continue Watching").font(.lyceumHeadline)
                }
            }
            // REM  SYNC THIS FOLDER — his ask, 2026-10-17: "he only wants to toggle folders to synch" · "all folders probably
            // REM  should get a toggle on or off" · "first synch off". THIS device only; checkmarks are untouched (DeviceSync.swift).
            #if os(iOS)
            // REM  SYNC STATS AND WHERE THE COPIES GO — his ask, 2026-10-21: "on this sheet it should show the sync stats and what
            // REM  folders are being synced to what folder on the iphone".
            // REM  YOUR OWN VIDEOS at the top of Lyceum Media — amber 004.1, his 2026-11-09 word (MyVideos.swift).
            if isTop, mediaOnly { YourVideosSection() }
            if isTop, mediaOnly { StreamingSection() }
            if isTop, mediaOnly { SyncSummarySection() }
            if mediaOnly, shownFolders.isEmpty, shownFiles.isEmpty, !(isTop && !MyVideos.shared.videos.isEmpty) {
                // REM  HIS CATCH, build 243 on the iPad (2026-11-04): "It says 'on this iPhone' i am on an ipad." Name the device it runs on.
                Text(isTop ? (library.sync.mode == .off
                              ? "Nothing is copied to this \(SyncSummarySection.device). To keep copies for when your Mac is out of reach, turn on syncing in Settings."
                              : "Nothing is on this \(SyncSummarySection.device) yet. Choose what to copy with Sync to This Device, on each folder in Lyceum Library.")
                           : "Nothing in this folder is on this \(SyncSummarySection.device).")
                    // REM  Amber 05.021 shakedown (Duo, Standard): grey secondary text on the white card was "Contrast nearly passed".
                    // REM  Primary text passes in light and dark mode.
                    .foregroundStyle(.primary)
                    // REM  Amber 05.021 shakedown (Duo, Standard): the accessibility audit said this line's font size could not be
                    // REM  changed. It took the list's scaled body font; Apple's own .body follows the text size the same way and passes.
                    .font(.body)
            }
            // REM  SYNC EVERYTHING MOVED TO SETTINGS — his word, 2026-10-21: "the sync everything toggle should be relocated to
            // REM  settings". Each folder below the top keeps its own switch here.
            if !mediaOnly, !isTop {
            Section {
                // LINE 053 — the switch shows what really comes here, and is never grayed out (DeviceSync.switchFolder).
                Toggle("Sync to This Device", isOn: Binding(
                    get: { library.sync.isSyncing(path) },
                    set: { library.sync.switchFolder(path, on: $0); library.syncNow() }))
                if library.sync.mode == .off {
                    Text("Sync is Off. Turning this on turns on Sync Only Checked Media for this folder.")
                        .foregroundStyle(.secondary)
                }
            }
            }
            #endif
            // REM  PLAY ALL / SHUFFLE ALL / SAVE FOLDER AS PLAYLIST — his words, 2026-10-14: "folders are one step away from
            // REM  being a playlist. i want to be able to save a folder as a playlist and i want to be able to play them at random
            // REM  shuffle repeat one or all". Everything in the folder and the folders inside it, as the Mac's right-click does.
            if !isTop, mediaOnly {
                Section { PlayAllButtons(paths: shownMedia) }
            }
            if !isTop, !mediaOnly {
                Section {
                    PlayAllButtons(paths: PlayOrder.media(in: folder, at: path))
                    Button {
                        library.send(CacheRequest(op: .playlistFromFolder, path: path))
                        savedAs = folder.name
                    } label: {
                        Label("Save Folder as Playlist", systemImage: "music.note.list")
                    }
                    .disabled(!macCanSaveFolder)
                    if !macCanSaveFolder {
                        Text("Your Mac needs Mediaworks build \(LibraryCache.folderRequestsBuild) or newer to save a folder as a playlist.")
                            .foregroundStyle(.secondary)
                    } else if let savedAs {
                        Text("Sent to your Mac — the playlist “\(savedAs)” appears at the top of the library.")
                            .foregroundStyle(.secondary)
                    }
                    // REM  CHECK ALL / UNCHECK ALL ON A FOLDER — his catch, 2026-10-15: "i cant do the check mark all
                    // REM  uncheckmark all within a folder only a playlist". The playlist toggle, subfolders included.
                    let media = PlayOrder.media(in: folder, at: path)
                    let allChecked = media.allSatisfy { library.isPlayable($0) }
                    Button { library.send(CacheRequest(op: allChecked ? .uncheckFolder : .checkFolder, path: path)) } label: {
                        Label(allChecked ? "Uncheck All — out of rotation" : "Check All — back in rotation",
                              systemImage: allChecked ? "square" : "checkmark.square")
                    }
                    .disabled(media.isEmpty || !macCanCheckFolder)
                    if !macCanCheckFolder {
                        Text("Your Mac needs Mediaworks build \(LibraryCache.folderCheckBuild) or newer to check or uncheck a whole folder.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            // REM  THE THUMBS UP PLAYLIST at the top of the library — every file 👍'd on any device (platforms 001c).
            // REM  EVERY PLAYLIST at the top — Thumbs Up first, then by name (platforms PL5).
            // REM  RECENTLY VIEWED first — amber A-040 (RecentlyViewedList below).
            if isTop, !mediaOnly {
                NavigationLink(value: LibraryRoute.recent) {
                    Label("Recently Viewed", systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("recentlyViewed")
                // Subscriptions was a row here until 2026-12-08; it is a module of its own now (Modules.swift).
            }
            if isTop, !mediaOnly {
                ForEach(library.playlistNames, id: \.self) { name in
                    let list = library.snapshot?.playlists?[name] ?? []
                    NavigationLink(value: LibraryRoute.playlist(name)) {
                        HStack {
                            Label(name, systemImage: LibraryCache.isThumbsUp(name) ? "hand.thumbsup.fill" : LibraryCache.isWatchlist(name) ? "eye" : "music.note.list")
                            Spacer()
                            #if os(iOS)
                            if library.sync.mode != .off && library.sync.syncsList(name) {
                                Image(systemName: "iphone").foregroundStyle(.secondary).accessibilityLabel("Syncs to this device")
                            }
                            #endif
                            Text("\(list.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    // REM  LONG PRESS ON A PLAYLIST — his catch 2026-12-13 on the Apple TV: "the thumbs up and thumbs down playlists
                    // REM  dont do anything for a long press like the others". Same actions as inside the playlist (PlaylistList).
                    .accessibleContextMenu {
                        let checked = list.allSatisfy { library.isPlayable($0) }
                        if LibraryCache.isThumbsUp(name) {
                            Button { listName = ""; savingList = name } label: { Label("Save as New Playlist…", systemImage: "plus.rectangle.on.rectangle") }
                        }
                        Button { listName = name; renamingList = name } label: { Label("Rename…", systemImage: "pencil") }
                        if !(checked && !macBuild(LibraryCache.uncheckAllBuild)) {
                            Button { library.send(CacheRequest(op: checked ? .uncheckAll : .checkAll, path: name)) } label: {
                                Label(checked ? "Uncheck All — out of rotation" : "Check All — back in rotation",
                                      systemImage: checked ? "square" : "checkmark.square")
                            }
                        }
                        if macBuild(LibraryCache.deletePlaylistBuild) {
                            // REM  NO "ARE YOU SURE" — his word 2026-12-13 ("i dont want to move to the trsh" popup): choosing Delete IS the answer.
                            Button(role: .destructive) { library.send(CacheRequest(op: .deletePlaylist, path: name)) } label: { Label("Delete Playlist", systemImage: "trash") }
                        }
                    }
                }
            }
            // LINE 012 — the way back from his own order.
            if canOrder, let names = library.snapshot?.orders?[path]?.names, !names.isEmpty {
                Button { library.setOrder(path, []) } label: { Label("Sort by Name", systemImage: "textformat") }
                    .accessibilityIdentifier("sortByName")
            }
            ForEach(shownFolders) { sub in
                NavigationLink(value: LibraryRoute.folder(join(sub.name))) {
                    HStack {
                        Label(sub.name, systemImage: "folder")
                        Spacer()
                        #if os(iOS)
                        if !mediaOnly && library.sync.mode != .off && library.sync.syncsFolder(join(sub.name)) {
                            Image(systemName: "iphone").foregroundStyle(.secondary).accessibilityLabel("Syncs to this device")
                        }
                        #endif
                        Text("\(mediaOnly ? Self.copies(in: sub, at: join(sub.name), sync: library.sync) : sub.fileCount)")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                #if os(tvOS)
                .focused(focusedFile, equals: join(sub.name))
                #else
                .listRowBackground(tvHighlight == join(sub.name) ? Color.accentColor.opacity(0.25) : nil)
                #endif
                .accessibleContextMenu {
                    if canOrder, advancedNav { MoveButtons(step: step(sub.name, in: shownFolders.map(\.name))) }
                    // REM  MOVE A FOLDER — his catch 2026-12-09 on the Apple TV: "you cant move a folder, i think all it offers is a move
                    // REM  up or down". The Mac moves it whole (LibraryCatalog.moveInLyceum). In Lyceum Library only: Lyceum Media shows
                    // REM  only part of a folder.
                    if !mediaOnly { Button("Move to Folder…") { movingFolder = join(sub.name) } }
                    // REM  LINE 052 — his note 2026-12-10 07:36: "Long pressed from ios and cand delete or bove folder." Choosing Move to
                    // REM  Trash IS the one ask, as for a file (his 2026-12-09 "redundand are you sure"); the whole folder waits 30 days
                    // REM  in the Lyceum Trash. Lyceum Library only, like Move: Lyceum Media shows only part of a folder.
                    if !mediaOnly { Button("Move to Trash", role: .destructive) { library.send(CacheRequest(op: .trash, path: join(sub.name))) } }
                }
            }
            .onMove(perform: canOrder ? { from, to in move(shownFolders.map(\.name), from, to) } : nil)
            ForEach(shownFiles) { file in
                FileLink(path: join(file.name), fallback: file, showsCheckbox: !mediaOnly, focus: focusedFile, onLeave: {
                    let gone = join(file.name)
                    if let next = neighbor(of: gone) { leaving = (gone, next) }
                }, step: canOrder && advancedNav ? step(file.name, in: shownFiles.map(\.name)) : nil)
                #if !os(tvOS)
                .listRowBackground(tvHighlight == join(file.name) ? Color.accentColor.opacity(0.25) : nil)
                #endif
            }
            .onMove(perform: canOrder ? { from, to in move(shownFiles.map(\.name), from, to) } : nil)
            // REM  Amber 05.021: not on the Media tab (mediaOnly), at any text size.
            if isTop, !mediaOnly, LibraryFoot.scrolls(textSize), let snapshot = library.snapshot {
                Section {
                    LibraryFoot(snapshot: snapshot, library: library)
                        #if os(tvOS)
                        .frame(maxWidth: .infinity)
                        .focusable()        // so the remote can scroll down to it
                        #endif
                }
            }
        }
        #if os(iOS)
        .toolbar { if canOrder, shownFolders.count > 1 || shownFiles.count > 1 { ToolbarItem(placement: .topBarTrailing) { EditButton() } } }
        #endif
        .onChange(of: shownMedia) {
            guard let leaving, !shownMedia.contains(leaving.gone) else { return }
            focusedFile.wrappedValue = leaving.next
            self.leaving = nil
        }
        .font(.lyceumBody)
        // REM  THE PAGES READ AS A SET — his words, 2026-10-18: "the first page say Lyceum Media the second page say Lyceum
        // REM  Theater and the third say Settings", then Lyceum Library between Media and Theater.
        #if os(iOS)
        // REM  Amber 05.013 (LOCKED, Michael Dec 12): "Library because lyceum is too long" (the title read "Lyceum Libr…"). Michael Dec 13: "i think
        // REM  i said use library only" — the word Lyceum comes off the titles, matching the tab names.
        .navigationTitle(isTop ? (mediaOnly ? "Media" : "Library") : folder.name)
        #else
        // The top page: the tab above already says Library. Every other page: its name is the list's first line (TVPageTitle.swift).
        .pageTitle(folder.name)
        #endif
        .sheet(isPresented: Binding(get: { movingFolder != nil }, set: { if !$0 { movingFolder = nil } })) {
            if let moving = movingFolder {
                MoveToFolderSheet(path: moving, root: library.snapshot?.root) { library.send(CacheRequest(op: .moveItem, path: moving, newName: $0)) }
            }
        }
        .alert("Rename “\(renamingList ?? "")”", isPresented: Binding(get: { renamingList != nil }, set: { if !$0 { renamingList = nil } })) {
            TextField("New name", text: $listName)
            Button("Rename") {
                let trimmed = listName.trimmingCharacters(in: .whitespaces)
                if let old = renamingList, !trimmed.isEmpty, trimmed != old {
                    library.send(CacheRequest(op: .renamePlaylist, path: old, newName: trimmed))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(LibraryCache.isThumbsUp(renamingList ?? "")
                 ? "Renaming \(renamingList ?? "") saves it as its own playlist. The next 👍 of that kind starts a new one."
                 : "Your Mac renames the playlist and its file.")
        }
        .alert("Save as New Playlist", isPresented: Binding(get: { savingList != nil }, set: { if !$0 { savingList = nil } })) {
            TextField("Playlist name", text: $listName)
            Button("Save") {
                let trimmed = listName.trimmingCharacters(in: .whitespaces)
                if let old = savingList, !trimmed.isEmpty, trimmed != old {
                    library.send(CacheRequest(op: .renamePlaylist, path: old, newName: trimmed))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything in \(savingList ?? "Thumbs Up") becomes a playlist with this name. The next 👍 starts a new Thumbs Up.")
        }
    }

    /// Whether the serving Mac is at least this Mediaworks build.
    private func macBuild(_ build: Int) -> Bool {
        (library.snapshot?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= build
    }

    private func join(_ name: String) -> String { path.isEmpty ? name : path + "/" + name }

    // REM  HIS OWN ORDER, line 012 (FolderOrder.swift): press and hold for Move Up / Move Down, or Edit and drag on iPhone and iPad.
    // REM  In Lyceum Library only: Lyceum Media shows part of a folder, and follows the order set here.
    private var canOrder: Bool { !mediaOnly && library.keepsOrders }

    private func move(_ names: [String], _ from: IndexSet, _ to: Int) {
        var names = names
        names.move(fromOffsets: from, toOffset: to)
        library.setOrder(path, FolderOrders.placing(names, in: folder, was: library.snapshot?.orders?[path]?.names ?? []))
    }

    private func step(_ name: String, in names: [String]) -> RowStep {
        let i = names.firstIndex(of: name) ?? 0
        return RowStep(up: i > 0 ? { move(names, [i], i - 1) } : nil, down: i + 1 < names.count ? { move(names, [i], i + 2) } : nil)
    }

    /// The file to land on when this one leaves: the next one down, or the one above if it was last.
    private func neighbor(of gone: String) -> String? {
        guard let i = shownMedia.firstIndex(of: gone) else { return nil }
        return i + 1 < shownMedia.count ? shownMedia[i + 1] : (i > 0 ? shownMedia[i - 1] : nil)
    }

    // REM  ONLY WHAT IS ON THE PHONE — his ask, 2026-10-18: "it showed hundreads of unchecked media files you had to scroll
    // REM  past before seeing the first checked songs. can you have it not show media files that are not on the phone?" —
    // REM  then the same morning, Lyceum Media vs Lyceum Library: the filter lives on the MEDIA page (only media files with a
    // REM  copy here, only folders holding one); the Library lists everything, because it is where checkmarks are managed.
    private var shownFiles: [CachedFile] {
        guard mediaOnly else { return folder.files }
        return folder.files.filter { $0.isMedia && library.sync.hasCopy(join($0.name), size: $0.size) }
    }

    private var shownFolders: [CachedFolder] {
        guard mediaOnly else { return folder.folders }
        return folder.folders.filter { Self.copies(in: $0, at: join($0.name), sync: library.sync) > 0 }
    }

    private var shownMedia: [String] { shownFiles.map { join($0.name) } }

    /// How many media files in a folder and below have a copy on this device.
    static func copies(in folder: CachedFolder, at path: String, sync: DeviceSync) -> Int {
        func join(_ name: String) -> String { path.isEmpty ? name : path + "/" + name }
        return folder.files.filter { $0.isMedia && sync.hasCopy(join($0.name), size: $0.size) }.count
            + folder.folders.reduce(0) { $0 + copies(in: $1, at: join($1.name), sync: sync) }
    }
}

/// Amber A-041: every watchlist as a row, ✓ when this file is on it — select a row to put it on or take it off.
/// iPhone and iPad can name a new one; the Apple TV starts the plain "Watchlist" (no typing with the remote — his 10-10 rule).
struct WatchlistSheet: View {
    let path: String
    let title: String
    @Environment(MacLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var newName = ""
    #endif

    private var lists: [String] {
        let names = library.watchlistNames
        return names.contains(LibraryCache.watchlist) ? names : [LibraryCache.watchlist] + names
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(lists, id: \.self) { name in
                        let isIn = library.isIn(name, path)
                        Button { library.watchlist(name, add: !isIn, path) } label: {
                            HStack {
                                Image(systemName: isIn ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isIn ? Color.accentColor : .secondary)
                                Text(LibraryCache.watchlistTitle(name))
                                Spacer()
                                Text("\(library.snapshot?.playlists?[name]?.count ?? 0)").foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .accessibilityLabel(isIn ? "\(LibraryCache.watchlistTitle(name)), on it" : LibraryCache.watchlistTitle(name))
                    }
                } footer: {
                    Text("Played to the end, it comes off every watchlist by itself.")
                }
                #if os(iOS)
                Section("New Watchlist") {
                    TextField("Name, like Weekend Movies", text: $newName)
                        .submitLabel(.done)
                        .onSubmit(addNew)
                    Button("Add to New Watchlist", action: addNew)
                        .disabled(!LibraryCatalogName.valid(newName))
                }
                #endif
            }
            .font(.lyceumBody)
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    #if os(iOS)
    private func addNew() {
        guard LibraryCatalogName.valid(newName) else { return }
        library.watchlist(LibraryCache.watchlistName(newName), add: true, path)
        newName = ""
    }
    #endif
}

/// The Mac's rule for a playlist name, for devices that cannot see LibraryCatalog (macOS only).
enum LibraryCatalogName {
    static func valid(_ typed: String) -> Bool {
        let name = LibraryCache.watchlistName(typed)
        return !typed.trimmingCharacters(in: .whitespaces).isEmpty && !name.contains("/") && !name.contains(":") && !name.hasPrefix(".")
    }
}

/// A playlist: the files it points to, wherever they live in the library.
/// Amber A-040: the files this device stopped partway through, newest first; each plays from its spot.
private struct RecentlyViewedList: View {
    @Environment(MacLibrary.self) private var library
    @State private var recent: [(path: String, seconds: Double, when: Date)] = []

    // REM  SAVE AS NEW PLAYLIST + REMOVE + CLEAR — his ask 2026-11-09 ~14:5x on the TV ("can you add delete or rename to
    // REM  save as new playlist" → "yes build both"). Save makes a real playlist on the Mac from these titles, in this order
    // REM  (needs the Mac on build 270+ to start a new list). Remove and Clear only hide titles here — the files and their
    // REM  saved spots stay, and a title comes back when it is played again.
    @State private var saving = false
    @State private var newName = ""

    var body: some View {
        List {
            TVListHeading(title: "Recently Viewed")
            if recent.isEmpty {
                Text("Nothing played yet. Every video or song you play, skip or stop shows here, newest first.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    Button { newName = ""; saving = true } label: { Label("Save as New Playlist…", systemImage: "plus.rectangle.on.rectangle") }
                    // REM  NO "ARE YOU SURE" — his 2026-11-09 catch: Clear took two clicks. Nothing is lost (files and spots stay).
                    Button {
                        PlayPositions.shared.clearRecent()
                        recent = PlayPositions.shared.recent()
                    } label: { Label("Clear Recently Viewed", systemImage: "clock.badge.xmark") }
                }
            }
            let paths = recent.map(\.path)
            ForEach(recent, id: \.path) { item in
                if let file = library.snapshot?.file(at: item.path) {
                    VStack(alignment: .leading, spacing: 4) {
                        FileLink(path: item.path, fallback: file, queue: paths,
                                 removal: ("Remove from Recently Viewed", {
                                     PlayPositions.shared.hideFromRecent([item.path])
                                     recent = PlayPositions.shared.recent()
                                 }))
                        Text("\(item.seconds > 0 ? "Stopped at \(PlayPositions.clock(item.seconds))" : "Played") · \(item.when.formatted(.relative(presentation: .named)))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .font(.lyceumBody)
        .pageTitle("Recently Viewed")
        .onAppear { recent = PlayPositions.shared.recent() }
        .alert("Save as New Playlist", isPresented: $saving) {
            TextField("Playlist name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.hasPrefix(".") else { return }
                for item in recent {
                    library.send(CacheRequest(op: .addToPlaylist, path: item.path, playlist: name, startsList: true))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your Mac makes a playlist of these \(recent.count) titles, in this order. Recently Viewed stays as it is.")
        }
    }
}

private struct PlaylistList: View {
    let name: String
    @Environment(MacLibrary.self) private var library
    @State private var renaming = false
    @State private var saving = false
    @State private var newName = ""
    @Environment(\.dismiss) private var dismiss

    private var paths: [String] { library.snapshot?.playlists?[name] ?? [] }

    /// Every file in the playlist is checked — the Check All toggle then offers Uncheck All.
    private var allChecked: Bool { paths.allSatisfy { library.isPlayable($0) } }

    /// The serving Mac can uncheck a whole playlist from build 189 on (LibraryCache.uncheckAllBuild).
    private var macCanUncheckAll: Bool {
        (library.snapshot?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= LibraryCache.uncheckAllBuild
    }

    /// The serving Mac can delete a playlist from build 188 on (LibraryCache.deletePlaylistBuild).
    private var macCanDelete: Bool {
        (library.snapshot?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= LibraryCache.deletePlaylistBuild
    }

    var body: some View {
        List {
            TVListHeading(title: name)
            // REM  RENAME and CHECK ALL — his rating rounds (PL2, PL6, PL8): renaming Thumbs Up saves it as its own playlist,
            // REM  and the next 👍 starts a new one. Sent to the Mac, which renames the .m3u8 file too.
            Section {
                PlayAllButtons(paths: paths)
            }
            #if os(iOS)
            // REM  A THUMBS UP LIST SYNCS LIKE A FOLDER — his ask, 2026-10-21 (DeviceSync.listChoices). Greyed when Sync
            // REM  Everything already brings every file.
            if LibraryCache.isThumbsUp(name) {
                Section {
                    Toggle("Sync to This Device", isOn: Binding(
                        get: { library.sync.syncsList(name) },
                        set: { library.sync.setList(name, on: $0); library.syncNow() }))
                        .disabled(library.sync.coversEverything)
                    if library.sync.coversEverything {
                        Text("Sync Everything is on — every file in this list already comes to this device.")
                            .foregroundStyle(.secondary)
                    } else if library.sync.mode == .off {
                        Text("Sync is Off — turn on Sync Everything or Sync Only Checked Media in Settings.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            #endif
            Section {
                // REM  SAVE AS NEW PLAYLIST — his word, 2026-10-13 (N09): he went to make a new playlist from Thumbs Up on the
                // REM  TV and couldn't find how — nothing said "new playlist", only Rename. Same action as renaming Thumbs Up.
                if LibraryCache.isThumbsUp(name) {
                    Button { newName = ""; saving = true } label: { Label("Save as New Playlist…", systemImage: "plus.rectangle.on.rectangle") }
                }
                Button { newName = name; renaming = true } label: { Label("Rename…", systemImage: "pencil") }
                // REM  CHECK ALL IS A TOGGLE — his ask, 2026-10-15: any unchecked → Check All; all checked → Uncheck All.
                Button { library.send(CacheRequest(op: allChecked ? .uncheckAll : .checkAll, path: name)) } label: {
                    Label(allChecked ? "Uncheck All — out of rotation" : "Check All — back in rotation",
                          systemImage: allChecked ? "square" : "checkmark.square")
                }
                .disabled(allChecked && !macCanUncheckAll)
                if allChecked && !macCanUncheckAll {
                    Text("Your Mac needs Mediaworks build \(LibraryCache.uncheckAllBuild) or newer to uncheck a whole playlist.")
                        .foregroundStyle(.secondary)
                }
                // REM  NO "ARE YOU SURE" — his word 2026-12-13: Delete instantly is on and this asked again. Choosing Delete IS the answer
                // REM  (as for files, his 2026-12-09 "redundand are you sure"). Only the playlist goes; its media files are not touched.
                Button(role: .destructive) { library.send(CacheRequest(op: .deletePlaylist, path: name)); dismiss() } label: { Label("Delete Playlist", systemImage: "trash") }
                    .disabled(!macCanDelete)
                if !macCanDelete {
                    Text("Your Mac needs Mediaworks build \(LibraryCache.deletePlaylistBuild) or newer to delete a playlist.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(paths, id: \.self) { path in
                    if let file = library.snapshot?.file(at: path) {
                        // REM  REMOVE FROM THIS PLAYLIST — his word 2026-11-09: "remove a song from the list and not delete it from
                        // REM  my library". A Thumbs Up list takes the 👍 back (as on the Mac); any other list just drops the title.
                        // REM  Amber 05.020 (LOCKED, Michael Dec 13: "their preview thumbnail is too small"; "subscriptions should be the model"): a
                        // REM  video in a playlist takes the Subscriptions layout — a big 16:9 poster with the title under it, no tiny second picture.
                        VStack(alignment: .leading, spacing: 10) {
                            if file.isVideo {
                                SubscriptionCover(path: path, icon: file.info?.thumbnail)
                                    .clipShape(.rect(cornerRadius: 10))
                                    .frame(maxWidth: 560, alignment: .leading)
                            }
                            FileLink(path: path, fallback: file, queue: paths,
                                     removal: ("Remove from This Playlist", {
                                         if LibraryCache.isThumbsUp(name) { library.change(.unthumb, path) }
                                         else { library.send(CacheRequest(op: .removeFromPlaylist, path: path, playlist: name)) }
                                     }),
                                     showsPreview: !file.isVideo)
                        }
                    } else {
                        Text(path).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .font(.lyceumBody)
        .pageTitle(name)
        .alert("Rename “\(name)”", isPresented: $renaming) {
            TextField("New name", text: $newName)
            Button("Rename") {
                let trimmed = newName.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, trimmed != name else { return }
                library.send(CacheRequest(op: .renamePlaylist, path: name, newName: trimmed))
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(LibraryCache.isThumbsUp(name)
                 ? "Renaming \(name) saves it as its own playlist. The next 👍 of that kind starts a new one."
                 : "Your Mac renames the playlist and its file.")
        }
        .alert("Save as New Playlist", isPresented: $saving) {
            TextField("Playlist name", text: $newName)
            Button("Save") {
                let trimmed = newName.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, trimmed != name else { return }
                library.send(CacheRequest(op: .renamePlaylist, path: name, newName: trimmed))
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything in Thumbs Up becomes a playlist with this name. The next 👍 starts a new Thumbs Up.")
        }
    }
}

/// Play All and Shuffle All for a folder or playlist (2026-10-14) — on the TV it plays there; on an iPhone or iPad, on
/// this device. Only checked files play (PL9). Shuffle All turns Shuffle on, as Apple Music's Shuffle button does.
struct PlayAllButtons: View {
    let paths: [String]
    @Environment(MacLibrary.self) private var library
    #if os(tvOS)
    @Environment(TVTheater.self) private var theater
    #else
    @Environment(PhonePlayer.self) private var phone: PhonePlayer?
    #endif

    var body: some View {
        let playable = library.playable(paths)
        Button { start(playable, shuffled: false) } label: { Label("Play All", systemImage: "play.fill") }
            .disabled(playable.isEmpty)
        Button { start(playable, shuffled: true) } label: { Label("Shuffle All", systemImage: "shuffle") }
            .disabled(playable.isEmpty)
    }

    private func start(_ playable: [String], shuffled: Bool) {
        guard let first = shuffled ? playable.randomElement() : playable.first else { return }
        #if os(tvOS)
        theater.setShuffle(shuffled)
        theater.play(first, in: playable)
        #else
        guard let phone else { return }
        phone.setShuffle(shuffled)
        phone.play(first, in: playable)
        #endif
    }
}

extension View {
    /// Apple TV: Settings and Info at the foot of this page (TVFooter). Elsewhere, nothing.
    @ViewBuilder func tvFooter() -> some View {
        #if os(tvOS)
        modifier(TVFooter())
        #else
        self
        #endif
    }
}

/// One place up or down in a folder; nil at the end of the list.
struct RowStep {
    var up: (() -> Void)?
    var down: (() -> Void)?
}

struct MoveButtons: View {
    let step: RowStep

    var body: some View {
        #if os(tvOS)
        // The TV's menu is words only.
        if let up = step.up { Button("Move Up", action: up) }
        if let down = step.down { Button("Move Down", action: down) }
        #else
        if let up = step.up { Button(action: up) { Label("Move Up", systemImage: "arrow.up") } }
        if let down = step.down { Button(action: down) { Label("Move Down", systemImage: "arrow.down") } }
        #endif
    }
}

/// One file's row: its checkmark (tap to change) and a link to its page.
struct FileLink: View {
    let path: String
    let fallback: CachedFile
    /// What Next / Previous step through — the playlist this row is in, or else the file's folder.
    var queue: [String]? = nil
    /// Off on Lyceum Media — checkmarks are managed in Lyceum Library.
    var showsCheckbox = true
    /// The folder list's focus, so it can land on the next file after this one is trashed or moved.
    var focus: FocusState<String?>.Binding? = nil
    /// Called just before this file is trashed or moved away.
    var onLeave: (() -> Void)? = nil
    /// Takes this title off the list it is shown in, never out of the library — "Remove from This Playlist" or
    /// "Remove from Recently Viewed" (his yes 2026-11-09: "remove a song from the list and not delete it from my library").
    var removal: (label: String, action: () -> Void)? = nil
    /// Mark as Watched or Mark as New, in Subscriptions (WatchMarks.swift).
    var watch: (label: String, action: () -> Void)? = nil
    /// Delete in the press-and-hold menu on iPhone and iPad, in Subscriptions (028).
    var delete: (() -> Void)? = nil
    /// Move Up and Move Down, in a folder (FolderOrder.swift).
    var step: RowStep? = nil
    /// The video preview in front of the title; off where a bigger picture already sits above the row (Subscriptions).
    var showsPreview = true
    @Environment(MacLibrary.self) private var library

    private var file: CachedFile { library.snapshot?.file(at: path) ?? fallback }
    #if os(tvOS)
    @Environment(TVTheater.self) private var theater
    @State private var showInfo = false
    @State private var editing = false
    @State private var watching = false
    #endif
    @State private var moving = false

    var body: some View {
        #if os(tvOS)
        tvRow
        #else
        phoneRow
        #endif
    }

    #if os(tvOS)
    // REM  ON THE TV A HIGHLIGHTED FILE PLAYS AT ONCE — his catch, 2026-10-10 13:23 on the Living Room TV: "if i highlight a song
    // REM  and press play pause it doesnt play and if i press center button it does a more info or inspector ... then you have
    // REM  to press play again". Center click AND Play/Pause play it (then the rest of the folder). Long-press center = the
    // REM  menu: Info, check / uncheck, and Genre, Kind, Title & Playlist.
    // REM  THE CHECKBOX IS ITS OWN BUTTON — his ask, 2026-10-15: "each individual song needs to be able to be toggle the check
    // REM  on or off". Swipe left onto the box and click: one step, like the iPhone. Clicking the song still plays it.
    private var tvRow: some View {
        HStack(spacing: 14) {
            if file.isMedia {
                Button { library.change(file.isChecked ? .uncheck : .check, path) } label: {
                    Image(systemName: file.isChecked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(file.isChecked ? Color.accentColor : .secondary)
                }
                .accessibilityLabel(file.isChecked ? "Checked — click to uncheck" : "Unchecked — click to check")
            }
            Button { play() } label: {
                HStack(spacing: 14) {
                    CachedFileRow(file: file, path: path, preview: showsPreview)
                    Spacer()
                }
                // REM  UNCHECKED = NOT SYNCHRONIZED (PL9) — dimmed; skipped when a list plays; played on purpose, it is checked first.
                .opacity(file.isMedia && !file.isChecked ? 0.45 : 1)
            }
            .modifier(FocusedPath(focus: focus, path: path))
            .onPlayPauseCommand { play() }
            .accessibleContextMenu {
                if let watch { Button(watch.label) { watch.action() } }
                if let removal { Button(removal.label) { removal.action() } }
                Button("Info") { showInfo = true }
                if file.isMedia {
                    Button(file.isChecked ? "Uncheck" : "Check") { library.change(file.isChecked ? .uncheck : .check, path) }
                    Button("Genre, Kind, Title & Playlist…") { editing = true }
                    Button("Watchlists…") { watching = true }
                }
                // REM  MOVE OR TRASH FROM THE TV — his ask, 2026-10-27: "when im browsing the media files with checkmarks and
                // REM  unchecked i would like to long press on the file name and delete or move to another folder". The Mac
                // REM  does the work (CacheRequest .moveItem / .trash). Delete is the Lyceum Trash — 30 days, undone on the
                // REM  Mac — because only the Mac deletes instantly (platforms 003b).
                // REM  ONE ASK, NOT TWO — his word 2026-12-09: "for delete or move to trash when delete perminantly is not toggled asks a
                // REM  redundand are you sure". Choosing Move to Trash here IS the answer; the file waits 30 days in the Lyceum Trash.
                // REM  This retires Instant Delete on iPhone, iPad and Apple TV (2026-12-07); before that it never asked (2026-10-28).
                if let step { MoveButtons(step: step) }
                Button("Move to Folder…") { onLeave?(); moving = true }
                Button("Move to Trash", role: .destructive) { trash() }
            }
        }
        .navigationDestination(isPresented: $showInfo) { CachedFileView(path: path, fallback: fallback).tvFooter() }
        .sheet(isPresented: $editing) { TVEditSheet(path: path, file: file).environment(library) }
        .sheet(isPresented: $moving) {
            MoveToFolderSheet(path: path, root: library.snapshot?.root) { library.send(CacheRequest(op: .moveItem, path: path, newName: $0)) }
        }
        .sheet(isPresented: $watching) { WatchlistSheet(path: path, title: file.info?.title ?? file.name).environment(library) }
    }

    private func trash() {
        onLeave?()
        library.send(CacheRequest(op: .trash, path: path))
    }

    // REM  PLAYING AN UNCHECKED SONG CHECKS IT FIRST — his ruling, 2026-10-15: "if a user highlights a media file and pressed
    // REM  play they want to check the sonh before playing and pring it back in rotation, they will see the check box turned
    // REM  back on so if they want to uncheck it again they can". PL9 holds: the Mac streams only checked files, so the
    // REM  check goes to the Mac first and the song plays once the Mac has taken it. No message either way.
    private func play() {
        guard file.isMedia else { showInfo = true; return }
        guard !file.isChecked else { start(); return }
        library.change(.check, path)
        Task {
            guard await library.waitUntilTaken(path) else { return }
            // REM  HIS ASK, 2026-10-15: "put a delay in it so it has time to process thhe checked back in song" — one more
            // REM  second after the Mac has taken the check, before the stream is asked for.
            try? await Task.sleep(for: .seconds(1))
            start()
        }
    }

    private func start() {
        theater.play(path, in: library.playable(queue ?? library.snapshot?.siblings(of: path) ?? [path]))
    }
    #endif

    private var phoneRow: some View {
        HStack(spacing: 10) {
            if file.isMedia, showsCheckbox {
                // REM  THE SYNC CHECKMARK — his iTunes "manual synchronization" (platforms 002d): unchecked files stay off a
                // REM  phone set to Manual. A tap here goes to the Mac, which passes it to every device.
                Button {
                    library.change(file.isChecked ? .uncheck : .check, path)
                } label: {
                    Image(systemName: file.isChecked ? "checkmark.square.fill" : "square")
                        .font(.title2)
                        .foregroundStyle(file.isChecked ? Color.accentColor : .secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(file.isChecked ? "Checked — tap to uncheck" : "Unchecked — tap to check")
            }
            NavigationLink {
                CachedFileView(path: path, fallback: fallback, queue: queue)
            } label: {
                HStack {
                    CachedFileRow(file: file, path: path, preview: showsPreview)
                        .opacity(file.isMedia && !file.isChecked ? 0.45 : 1)
                    Spacer()
                    if library.sync.hasCopy(path, size: file.size) {
                        Image(systemName: "iphone").foregroundStyle(.secondary)
                            .accessibilityLabel("A copy is on this device")
                    }
                }
            }
        }
        #if os(iOS)
        .swipeActions(edge: .trailing) {
            if let removal { Button(removal.label) { removal.action() }.tint(.orange) }
        }
        .accessibleContextMenu {
            if let watch { Button(watch.label) { watch.action() } }
            if let removal { Button(removal.label) { removal.action() } }
            if let step { MoveButtons(step: step) }
            // REM  MOVE TO FOLDER ON iPHONE AND iPAD — his ask 2026-12-07 (MoveToFolderSheet.swift). Your own videos are not in
            // REM  the library until they arrive, so there is nothing to move yet.
            if !MyVideos.isOwn(path) { Button { onLeave?(); moving = true } label: { Label("Move to Folder…", systemImage: "folder") } }
            if let delete { Button(role: .destructive) { delete() } label: { Label("Delete", systemImage: "trash") } }
        }
        .sheet(isPresented: $moving) {
            MoveToFolderSheet(path: path, root: library.snapshot?.root) { library.send(CacheRequest(op: .moveItem, path: path, newName: $0)) }
        }
        #endif
    }
}

/// Ties a row to the list's focus when the list gives it one.
private struct FocusedPath: ViewModifier {
    let focus: FocusState<String?>.Binding?
    let path: String

    @ViewBuilder func body(content: Content) -> some View {
        if let focus { content.focused(focus, equals: path) } else { content }
    }
}

private struct CachedFileRow: View {
    let file: CachedFile
    let path: String
    var preview = true

    // REM  A VIDEO PREVIEW IN FRONT OF EACH VIDEO — his ask 2026-12-12: "add the preview the size of continue watching is
    // REM  right now ... in front of each video", sharp. 16:9 at Continue Watching's width before it doubled (380 / 200),
    // REM  the full-size picture from the Mac (SharpPicture). Songs and other files keep the small square icon.
    #if os(tvOS)
    private let previewWidth: CGFloat = 380
    #else
    private let previewWidth: CGFloat = 200
    #endif

    var body: some View {
        HStack(spacing: 12) {
            if preview, file.isVideo {
                Color.secondary.opacity(0.15)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { SharpPicture(path: path, icon: file.info?.thumbnail) }
                    .clipShape(.rect(cornerRadius: 10))
                    .frame(width: previewWidth)
                    .accessibilityHidden(true)
            } else if !(file.isVideo && !preview) {
                // REM  Amber 05.012 (c) (LOCKED, Michael Dec 13: "lock it please"): a video whose big poster sits above the row had a tiny second
                // REM  copy of the same picture here. It is gone; the title gets the full width, two lines, then cut.
                CachedPicture(data: file.info?.thumbnail, isVideo: file.isVideo)
                    .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                // REM  Amber 05.020 (LOCKED, Michael Dec 13): "the title includes .mp4" — Apple's TV and Photos apps never show a file extension.
                Text(file.info?.title ?? (file.isMedia ? (file.name as NSString).deletingPathExtension : file.name))
                    .lineLimit(file.isVideo && !preview ? 2 : nil)
                if let line = [file.info?.artist ?? file.info?.show, file.info?.year.map(String.init)]
                    .compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                    Text(line).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// One file's picture, 👍 / 👎, and tags, as the Mac last read them.
private struct CachedFileView: View {
    let path: String
    let fallback: CachedFile
    var queue: [String]? = nil
    @Environment(MacLibrary.self) private var library

    /// The file's path now — a rename from this card moves it, and so does ◀ ▶ to the previous or next file (tvOS).
    @State private var renamedTo: String?
    @State private var editingField: MediaInfoField?
    /// The full-size picture once the Mac sends it; until then, and if it never comes, the cache's small icon.
    @State private var fullArt: Data?
    /// The card's own player while ▶ Preview runs — nil the rest of the time.
    @State private var preview: AVPlayer?
    // REM  ITEM 2, HIG OPTION 3 (his "yes option 3", 2026-12-05): the art keeps "fit" (his 10-27 design) but its frame takes
    // REM  the picture's own shape, so no bars show. The video's shape, read once its track loads; 16:9 until then.
    @State private var previewAspect: CGFloat = 16.0 / 9.0
    /// ▶ Preview is a toggle — on, it stays on as ◀ ▶ moves through the folder, until Stop Preview, Play, or leaving the card.
    @State private var previewOn = false
    @State private var previewProblem: String?
    @State private var watching = false
    private var current: String { renamedTo ?? path }
    private var picture: Data? { fullArt ?? file.info?.thumbnail }
    private var file: CachedFile { library.snapshot?.file(at: current) ?? fallback }
    private var thumbedUp: Bool { library.snapshot?.isThumbedUp(current) ?? false }

    // REM  THE NAME ACROSS THE TOP — "fit to width or a max text height ... because i dont want madonna.mp4 to take up 100%
    // REM  screen width". One line, shrinking for a long name down to the app's minimum (tvOS 29, else 18), never above the cap.
    #if os(tvOS)
    private static let nameMax: CGFloat = 76
    private static let nameMin: CGFloat = 29
    #else
    private static let nameMax: CGFloat = 34
    private static let nameMin: CGFloat = 18
    #endif
    #if os(iOS)
    @Environment(PhonePlayer.self) private var phone: PhonePlayer?
    @Environment(TVRemote.self) private var remote: TVRemote?
    #endif
    @Environment(\.dismiss) private var dismiss
    #if os(tvOS)
    @Environment(TVTheater.self) private var theater
    @State private var tvEditing = false
    #endif
    #if os(iOS)
    @State private var editing = false
    @State private var scraping = false
    @State private var moving = false
    @State private var scraped: (Data?, [TagField: String])?
    #endif

    #if os(iOS)
    private static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    #endif

    // REM  THE INFO CARD, HIS DESIGN 2026-10-27: "screen is two frames 50%/50% left frame i want the album art to be to fit.
    // REM  and the right fram to be the media information" · "most album art is in andscape so being letter boxed is ok" ·
    // REM  "this is probably good for iphones in duo or landscape too". Two frames wherever the screen is wider than tall;
    // REM  an upright phone keeps one column. The art stays while editing — his "ok keep the art".
    var body: some View {
        GeometryReader { space in
            let twoFrames = space.size.width > space.size.height
            let half = max(0, (space.size.width - 32 - 24) / 2)
            VStack(alignment: .leading, spacing: 16) {
                Text(file.name)
                    #if os(iOS)
                    .font(.largeTitle.bold())                       // 34 pt at the standard text size
                    #else
                    .font(.system(size: Self.nameMax, weight: .bold))
                    #endif
                    .lineLimit(3)
                    .minimumScaleFactor(Self.nameMin / Self.nameMax)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lyceumSelectable()
                if twoFrames {
                    HStack(alignment: .top, spacing: 24) {
                        leftFrame
                            .frame(width: half)
                            .frame(maxHeight: .infinity, alignment: .top)
                        ScrollView { details.padding(.trailing, 8) }
                            #if os(tvOS)
                            .onMoveCommand { direction in
                                if direction == .left { step(-1) } else if direction == .right { step(1) }
                            }
                            #endif
                            .frame(width: half)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            leftFrame
                                .frame(maxWidth: .infinity, maxHeight: 260)
                            details
                        }
                    }
                }
            }
            .padding(16)
        }
        .font(.lyceumBody)
        // The name is already across the top — no second, faint copy above it.
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: current) {
            endPreviewPlayer()
            if previewOn, file.isChecked { startPreview() }
            fullArt = nil
            fullArt = await MacLibrary.artwork(current)
        }
        .onDisappear { stopPreview() }
        .sheet(isPresented: $watching) { WatchlistSheet(path: current, title: file.info?.title ?? file.name).environment(library) }
        .sheet(item: $editingField) { field in
            MediaInfoEditSheet(path: current, file: file, field: field) { renamedTo = $0 }.environment(library)
        }
        #if os(tvOS)
        .sheet(isPresented: $tvEditing) { TVEditSheet(path: current, file: file).environment(library) }
        #endif
        #if os(iOS)
        .sheet(isPresented: $editing) {
            TagEditSheet(file: file, scraped: scraped) { tags, picture in
                library.send(CacheRequest(op: .setTags, path: current, tags: tags, picture: picture))
            }
        }
        .sheet(isPresented: $scraping) {
            ArtworkSearchSheet(initial: ArtworkSearch.query(fromFileName: file.name), startOn: .duckduckgo, isVideo: file.isVideo) { data, info in
                // The scraper's picks open in the tag editor to check before anything is sent.
                scraped = (data, info)
                scraping = false
                Task { try? await Task.sleep(for: .milliseconds(400)); editing = true }
            }
        }
        .sheet(isPresented: $moving) {
            MoveToFolderSheet(path: current, root: library.snapshot?.root) { folder in
                let name = (current as NSString).lastPathComponent
                library.send(CacheRequest(op: .moveItem, path: current, newName: folder))
                // The card stays on the file, at its new place.
                renamedTo = folder + "/" + name
            }
        }
        #endif
    }

    // REM  ▶ PREVIEW AND ▶ PLAY — HIS DESIGN 2026-10-27: "preview plays in the card fit the left frames width or Play in the
    // REM  theater the preview doesnt effect the last play point but the play in the theater does". Preview is "a sample
    // REM  without interfearing with the last play position in video or audio": it starts at the top, plays in the left
    // REM  frame, and never reads or writes PlayPositions. Play is the player it always was, and keeps the place.
    // REM  Unchecked files do not stream (PL9), so Preview is off for them too.

    /// The left frame: the picture, or the preview playing in its place. Audio keeps its picture while it plays.
    @ViewBuilder private var leftFrame: some View {
        if let preview, file.isVideo {
            PreviewLayer(player: preview)
                .aspectRatio(previewAspect, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            CachedPicture(data: picture, isVideo: file.isVideo)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder private var thumbButtons: some View {
        Button { library.change(.thumbsUp, current) } label: {
            Label("Thumbs Up", systemImage: thumbedUp ? "hand.thumbsup.fill" : "hand.thumbsup")
        }
        Button { library.change(.thumbsDown, current) } label: {
            Label("Thumbs Down", systemImage: file.isChecked ? "hand.thumbsdown" : "hand.thumbsdown.fill")
        }
    }

    /// 056c: the plain notice for an unchecked file; the Check button sits below it.
    private var uncheckedNotice: some View {
        Text("Unchecked — not in rotation.")
            .foregroundStyle(.secondary)
    }

    // REM  056c CHECK ON THE INFO CARD — his word Dec 23, 2026: checking an unchecked file back by tapping 👍 "That's not
    // REM  intuitive". A plain Check / Uncheck button that sends the same .check / .uncheck the row checkbox sends to the Mac.
    private var checkButton: some View {
        Button { library.change(file.isChecked ? .uncheck : .check, current) } label: {
            Label(file.isChecked ? "Uncheck" : "Check",
                  systemImage: file.isChecked ? "checkmark.square.fill" : "square")
        }
        .accessibilityLabel(file.isChecked ? "Checked — uncheck" : "Unchecked — check")
        .accessibilityIdentifier("infoCardCheck")
    }

    /// True for a library file the Mac keeps a check mark for (not one of this device's own videos).
    private var showsCheck: Bool {
        guard file.isMedia else { return false }
        #if os(iOS)
        return !MyVideos.isOwn(current)
        #else
        return true
        #endif
    }

    // REM  WATCHLISTS — amber A-041. One button on the file's card opens the list of watchlists to put it in or take it out.
    private var watchlistButton: some View {
        let count = library.watchlistNames.filter { library.isIn($0, current) }.count
        return Button { watching = true } label: {
            Label(count > 0 ? "On \(count) Watchlist\(count == 1 ? "" : "s")" : "Add to Watchlist",
                  systemImage: count > 0 ? "eye.fill" : "eye")
        }
        .accessibilityLabel("Watchlists")
    }

    private var previewButton: some View {
        Button { previewOn ? stopPreview() : startPreview() } label: {
            Label(previewOn ? "Stop Preview" : "Preview", systemImage: previewOn ? "stop.fill" : "play")
        }
    }

    private func startPreview() {
        previewOn = true
        previewProblem = nil
        let path = current
        Task {
            guard let url = await MacLibrary.streamURL(path) else { previewProblem = "Your Mac is out of reach."; return }
            guard path == current else { return }
            let player = AVPlayer(url: url)
            preview = player
            player.play()
            if let track = try? await player.currentItem?.asset.loadTracks(withMediaType: .video).first,
               let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) {
                let shown = size.applying(turn)
                if path == current, shown.height != 0 { previewAspect = abs(shown.width / shown.height) }
            }
        }
    }

    private func stopPreview() {
        previewOn = false
        endPreviewPlayer()
    }

    /// Ends this file's preview but leaves the toggle as it is — the next file previews if it is on.
    private func endPreviewPlayer() {
        preview?.pause()
        preview = nil
    }

    #if os(tvOS)
    // REM  ◀ ▶ ON THE CARD — HIS ASK 2026-10-27: "while in the card mode can i use the left and right buttons to swipe next and
    // REM  swipe previous? and if i clicked preview it stays on like a toggle?" Left and right step through the same folder
    // REM  (or the list the card was opened from), stopping at either end. Thumbs Up and Thumbs Down are stacked so left and
    // REM  right are never needed to move between buttons. On the card they only change the file's info — "thumbs up and
    // REM  thumbs down should not be hard wired to theater 'processing' mode" — no skip.
    private func step(_ by: Int) {
        let list = queue ?? library.snapshot?.siblings(of: current) ?? [current]
        guard let here = list.firstIndex(of: current), list.indices.contains(here + by) else { return }
        renamedTo = list[here + by]
    }

    // REM  MOVE TO TRASH ON THE CARD — his ask, 2026-10-28: "on the info card can it have a move to trash ?" No question after
    // REM  the button (his word 2026-12-09, one ask not two; the 30-day Lyceum Trash undoes it). The card moves on to the next file, or
    // REM  the one before if this was the last; with neither, it closes.
    private func trash() {
        let list = queue ?? library.snapshot?.siblings(of: current) ?? [current]
        let gone = current
        library.send(CacheRequest(op: .trash, path: gone))
        guard let here = list.firstIndex(of: gone) else { dismiss(); return }
        if list.indices.contains(here + 1) { renamedTo = list[here + 1] }
        else if here > 0 { renamedTo = list[here - 1] }
        else { dismiss() }
    }
    #else
    // REM  The page closes: its file has left the library (051). Before, the iPad stayed on a file that was gone.
    private func trash() {
        stopPreview()
        library.send(CacheRequest(op: .trash, path: current))
        dismiss()
    }
    #endif

    /// The right frame: play, 👍 / 👎, and every line of the file's info — each one editable.
    private var details: some View {
            VStack(alignment: .leading, spacing: 14) {
                #if os(iOS)
                // REM  PLAY — this device's copy (platforms 002c, P02). Next / Previous step through the copies in the same folder.
                if file.isMedia, phone != nil, !file.isChecked {
                    // REM  PL9: unchecked = not synchronized = not playable, on every device.
                    uncheckedNotice
                } else if file.isMedia, let phone {
                    // REM  Plays this device's copy when it has one; otherwise streams from the Mac (N05).
                    let around = library.playable(queue ?? library.snapshot?.siblings(of: current) ?? [current])
                    TextSizeRow {
                        Button {
                            stopPreview()
                            phone.play(current, in: around)
                        } label: {
                            // REM  LINE 011: Play goes where Play On says, so there is one Play button and it names the TV.
                            if let tv = remote?.target, !MyVideos.isOwn(current) {
                                Label("Play on \(tv)", systemImage: "appletv")
                            } else {
                                Label(library.sync.hasCopy(current, size: file.size) ? "Play" : "Play from Your Mac", systemImage: "play.fill")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        previewButton.buttonStyle(.bordered)
                    }
                }
                #endif
                #if os(tvOS)
                // REM  APPLE TV: Play streams from the Mac into Apple's own TV player (Siri Remote controls) — 004a, 004d.
                if file.isMedia, !file.isChecked { uncheckedNotice }
                if file.isMedia {
                    Button {
                        stopPreview()
                        theater.play(current, in: library.playable(queue ?? library.snapshot?.siblings(of: current) ?? [current]))
                    } label: { Label("Play", systemImage: "play.fill") }
                        .disabled(!file.isChecked)
                    previewButton.disabled(!file.isChecked)
                    Button { tvEditing = true } label: { Label("Genre, Kind, Title & Playlist…", systemImage: "slider.horizontal.3") }
                    watchlistButton
                }
                #endif
                if let previewProblem { Text(previewProblem).foregroundStyle(.secondary) }
                #if os(iOS)
                if Self.isPad, file.isMedia {
                    // REM  THE iPAD EDITS (platforms 003a / 003b): tags and the Web Metadata Scraper, sent to the Mac to write;
                    // REM  delete goes to the 30-day Trash only — "only the mac can instantly delete."
                    TextSizeRow {
                        Button { editing = true } label: { Label("Edit Tags…", systemImage: "tag") }
                        Button { scraping = true } label: { Label("Web Metadata Scraper…", systemImage: "globe") }
                        Button(role: .destructive) { trash() } label: { Label("Move to Trash", systemImage: "trash") }
                    }
                    .buttonStyle(.bordered)
                }
                #endif
                // REM  056c: Check / Uncheck right above 👍 / 👎, prominent while the file is unchecked.
                if showsCheck {
                    if file.isChecked {
                        checkButton.buttonStyle(.bordered)
                    } else {
                        checkButton.buttonStyle(.borderedProminent)
                    }
                }
                if file.isMedia {
                    // REM  👍 checks the file and adds it to "Thumbs Up"; 👎 unchecks it — "thats the point of thumbs downing it
                    // REM  to take it out of synch rotation." Nothing is ever deleted (platforms 001c).
                    #if os(tvOS)
                    VStack(alignment: .leading, spacing: 14) {
                        thumbButtons
                        Button(role: .destructive) { trash() } label: { Label("Move to Trash", systemImage: "trash") }
                    }
                    .buttonStyle(.bordered)
                    #else
                    // REM  One line where it fits. On the smallest iPhone the three side by side broke words in half
                    // REM  ("Thum-bs Up", seen on the 16e 2026-12-07), so Watchlist goes under them there.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { thumbButtons; watchlistButton }
                        VStack(alignment: .leading, spacing: 14) { HStack(spacing: 14) { thumbButtons }; watchlistButton }
                        VStack(alignment: .leading, spacing: 14) { thumbButtons; watchlistButton }
                    }
                    .buttonStyle(.bordered)
                    #if os(iOS)
                    if !MyVideos.isOwn(current) {
                        Button { moving = true } label: { Label("Move to Folder…", systemImage: "folder") }.buttonStyle(.bordered)
                        // REM  MOVE TO TRASH ON THE iPHONE (051) — his TestFlight feedback 2026-12-08, build 312: "Where is delete?"
                        // REM  Only the iPad (above, beside Edit Tags) and the Apple TV had it. No question after it (his word 2026-12-09).
                        if !Self.isPad {
                            Button(role: .destructive) { trash() } label: { Label("Move to Trash", systemImage: "trash") }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("moveToTrash")
                        }
                    }
                    #endif
                    #endif
                    // REM  056c: an unchecked file already says so at the top, so the line is only for a checked one.
                    if file.isChecked {
                        Text("Checked — in sync rotation")
                            .foregroundStyle(.secondary)
                    }
                }
                if file.isMedia {
                    // REM  EVERY LINE EDITABLE HERE — his "i want you to be able to edit media metadata from this screen too".
                    // REM  Select a line: shared values are picked, the file's own are typed with suggestions (MediaInfoEditor).
                    if file.info == nil {
                        Text("Your Mac has not read this file's tags yet.").foregroundStyle(.secondary)
                    }
                    ForEach(editableFields) { field in editable(field) }
                }
                if let info = file.info {
                    fact("Length", info.length.map { Duration.seconds($0).formatted(.time(pattern: .hourMinuteSecond)) })
                    fact("Resolution", info.resolution)
                }
                fact("Size", file.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) })
                fact("Modified", file.modified?.formatted(date: .abbreviated, time: .shortened))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The lines shown for editing. The TV lines only for a TV show, or a file that already has one of them.
    private var editableFields: [MediaInfoField] {
        let info = file.info
        let isShow = info?.mediaKind == "TV Show" || info?.show != nil || info?.season != nil || info?.episode != nil
        return MediaInfoField.allCases.filter { isShow || ![.show, .season, .episode].contains($0) }
    }

    /// One info line; selecting it opens its picker or its typing field.
    private func editable(_ field: MediaInfoField) -> some View {
        Button { editingField = field } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.label).foregroundStyle(.secondary)
                    if let value = field.value(of: file), !value.isEmpty {
                        Text(value)
                    } else {
                        Text("None — select to add").foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: field.isPicked ? "chevron.up.chevron.down" : "pencil").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        #if os(iOS)
        .buttonStyle(.plain)
        #endif
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(.secondary)
                Text(value).lyceumSelectable()
            }
        }
    }
}

/// The card's preview video, fit to the left frame — no system controls; the card's Stop Preview is the control.
private struct PreviewLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) { view.playerLayer.player = player }

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

private struct CachedPicture: View {
    let data: Data?
    let isVideo: Bool

    var body: some View {
        if let data, let image = DecodedPictures.image(data) {
            image.resizable().scaledToFit()
        } else {
            #if os(tvOS)
            Image(systemName: isVideo ? "film" : "music.note").font(.system(size: 48)).foregroundStyle(.secondary)
            #else
            Image(systemName: isVideo ? "film" : "music.note").font(.system(size: 28)).foregroundStyle(.secondary)
            #endif
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif

#if os(iOS)
/// The iPad's tag editor: the main text tags, prefilled with what the Mac last read. Only fields that changed are sent.
private struct TagEditSheet: View {
    let file: CachedFile
    let scraped: (Data?, [TagField: String])?
    let send: ([String: String], Data?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var values: [TagField: String] = [:]
    @State private var original: [TagField: String] = [:]
    @State private var picture: Data?

    private static let fields: [TagField] = [.title, .artist, .album, .albumArtist, .composer, .genre, .year, .track, .disc,
                                              .show, .season, .episode, .episodeID, .network, .description, .longDescription,
                                              .comment, .rating]

    var body: some View {
        NavigationStack {
            Form {
                if let picture, let image = UIImage(data: picture) {
                    Section("012 Picture (new)") { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200) }
                }
                ForEach(Self.fields) { field in
                    Section("\(field.number) \(field.label)") {
                        TextField(field.label, text: Binding(get: { values[field] ?? "" }, set: { values[field] = $0 }),
                                  axis: field == .longDescription || field == .description || field == .comment ? .vertical : .horizontal)
                    }
                }
            }
            .font(.lyceumBody)
            .navigationTitle(file.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send to Mac") {
                        let changed = Self.fields.filter { (values[$0] ?? "") != (original[$0] ?? "") }
                        send(Dictionary(uniqueKeysWithValues: changed.map { ($0.rawValue, values[$0] ?? "") }), picture)
                        dismiss()
                    }
                    .disabled(Self.fields.allSatisfy { (values[$0] ?? "") == (original[$0] ?? "") } && picture == nil)
                }
            }
        }
        .onAppear {
            let info = file.info
            original = [.title: info?.title, .artist: info?.artist, .album: info?.album, .genre: info?.genre,
                        .year: info?.year.map(String.init), .description: info?.summary, .show: info?.show,
                        .season: info?.season.map(String.init), .episode: info?.episode.map(String.init)]
                .compactMapValues { $0 }
            values = original
            if let scraped {
                for (field, value) in scraped.1 where Self.fields.contains(field) { values[field] = value }
                picture = scraped.0
            }
        }
    }
}
#endif
