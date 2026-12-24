//
//  LibraryCatalog.swift
//  mediaworks
//
//  Mac only: builds the library cache (LibraryCache.swift) and hands it to iPhones and iPads on the home network.
//
// REM  The Mac is the source of truth (platforms line 002, 2026-10-10). It walks the library, writes the cache, and
// REM  announces itself on the home network as a Lyceum library ("_lyceum._tcp"); a phone or iPad that finds it
// REM  connects and receives the whole cache in one piece. The walk repeats every five minutes while the app is open,
// REM  so folders moved on Nineveh by any means show up on the phone without anyone pressing anything.
//

#if os(macOS)
import Foundation
import Network
import Observation
import ImageIO
import AVFoundation

@MainActor
@Observable
final class LibraryCatalog {
    static let shared = LibraryCatalog()

    /// The copy the phones and iPads receive.
    private(set) var snapshot: LibrarySnapshot?
    /// Tags already read, by path + date + size — kept on disk, so each file is read once, ever.
    @ObservationIgnored private var infos: [String: CachedInfo] = [:]
    @ObservationIgnored private var running: URL?
    /// The open library — the iPad's tag edits are saved through it, exactly as the Mac's own Inspector saves.
    @ObservationIgnored private weak var store: LibraryStore?
    @ObservationIgnored private var listener: NWListener?
    /// The keep-current loop, owned HERE and not by a window — his ask, 2026-10-11: "we need to have it minimize or work in
    /// the background so the window can be closed". It ran from the main window's .task, so closing the window stopped it.
    @ObservationIgnored private var keepTask: Task<Void, Never>?
    @ObservationIgnored private var keepRoot: URL?
    /// The port the library exchange and streaming answer on.
    var listenerPort: UInt16? { listener?.port?.rawValue }
    /// For the menu-bar status ("waiting for caller"): true once announced on the network.
    private(set) var isServing = false
    /// Deletes from a device that never reached the drive since this copy started — the morning check reads it (MorningRestart).
    private(set) var failedDeletes = 0
    /// Video streams open right now, and the last device that called and when.
    private(set) var activeStreams = 0
    /// The network address of the last caller — kept for matching; people see `lastCaller`.
    private(set) var lastCallerAddress: String?
    private(set) var lastCallAt: Date?
    // REM  "LAST CONNECTION" SAYS WHO, NOT AN ADDRESS — his word, 2026-11-11 21:4x, looking at Lab B's board showing
    // REM  "fe80::89a:55e7:202b:6072": "it should use the network or computer name not the mac or cryptic name it should be
    // REM  human readble". The name a device gave in its own requests first, then a ticked server's name; an address
    // REM  nobody has named yet reads "A device not yet named", never the raw address.
    /// The last caller by name: the device's own name, a server's name, or "A device not yet named".
    var lastCaller: String? {
        guard let address = lastCallerAddress else { return nil }
        return clientName(at: address) ?? LibraryPartner.shared.serverName(at: address) ?? "A device not yet named"
    }
    // REM  WHO CALLS, BY NAME — for the Network window (his ask, 2026-10-17: "shows the clients and import activity").
    // REM  A device names itself in its requests; a video player only has an address, matched to the name it last used.
    struct SeenClient: Identifiable, Hashable {
        var name: String
        var address: String?
        var lastSeen: Date
        var lastWhat: String
        var id: String { name }
    }
    private(set) var clients: [String: SeenClient] = [:]
    /// Streams open now, by the caller's address.
    private(set) var streamsByAddress: [String: Int] = [:]
    @ObservationIgnored private var payload = Data()
    /// Line 031: the devices' deletes and moves that failed, by request id. Kept an hour, for a move that fails late.
    @ObservationIgnored private var refusals: [String: (why: String, when: Date)] = [:]
    /// THIS Mac's own listing, before the partner mini's half is merged in (N16) — what `getOwn` answers.
    @ObservationIgnored private var ownSnapshot: LibrarySnapshot?
    @ObservationIgnored private var ownPayload = Data()
    /// Files offered to the partner by the Import Drive, by one-time token (I01a).
    @ObservationIgnored fileprivate var outbox: [String: URL] = [:]
    /// The last walk, so a checkmark or 👍 can republish at once without walking Nineveh again.
    @ObservationIgnored private var lastFound: Found?
    @ObservationIgnored private var report: (String) -> Void = { _ in }
    /// Files whose sync checkmark is OFF, relative to the library. Everything else is checked (iTunes' default).
    @ObservationIgnored private var unchecked: Set<String> = []
    /// Playlists by name — paths relative to the library. 👍 adds to "Thumbs Up".
    @ObservationIgnored private var playlists: [String: [String]] = [:]

    private static var infosURL: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "TagCache.json") }
    private static var marksURL: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "Marks.json") }

    private struct Marks: Codable { var unchecked: Set<String>; var playlists: [String: [String]] }
    /// Following a master: the marks as last agreed — what a change here is measured against (MasterMarks).
    @ObservationIgnored private var followedMarks: (unchecked: Set<String>, playlists: [String: [String]])?

    /// Every change a phone or iPad made, newest first — "Changes from Devices" on the Mac, each with Undo.
    private(set) var deviceChanges: [DeviceChange] = []
    private static var changesURL: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "DeviceChanges.json") }

    private init() {
        if let data = try? Data(contentsOf: Self.infosURL),
           let saved = try? LibraryCache.decoder.decode([String: CachedInfo].self, from: data) { infos = saved }
        // REM  MKV POSTERS, ONCE: MKVs read before MKVPicture.swift existed were saved with no picture, and an unchanged
        // REM  file is never read again (the key is path + date + size). Forget just those, one time, so the next walk
        // REM  reads their posters. His ask 2026-12-12: "finish the mkv posters".
        // REM  And once more for VIDEO FRAMES (2026-12-12, "yes grab a frame from the video"): every video saved with no
        // REM  picture is read again, so it gets a frame (or its MKV poster). Sound files are left as they are.
        let rereadKey = "videoFramesReread1"
        if !UserDefaults.standard.bool(forKey: rereadKey) {
            let videos: Set<String> = ["mkv", "mp4", "m4v", "mov", "avi", "webm", "ts", "m2ts", "mpg", "mpeg", "wmv", "flv", "3gp"]
            infos = infos.filter { key, info in
                let path = key.components(separatedBy: "#").first ?? ""
                return !(info.thumbnail == nil && videos.contains((path as NSString).pathExtension.lowercased()))
            }
            UserDefaults.standard.set(true, forKey: rereadKey)
        }
        if let data = try? Data(contentsOf: Self.marksURL), let marks = try? LibraryCache.decoder.decode(Marks.self, from: data) {
            unchecked = marks.unchecked
            playlists = marks.playlists
        }
        if let data = try? Data(contentsOf: Self.changesURL),
           let saved = try? LibraryCache.decoder.decode([DeviceChange].self, from: data) { deviceChanges = saved }
        snapshot = LibraryCache.load()
        if let snapshot { payload = (try? LibraryCache.encoder.encode(snapshot)) ?? Data() }
        // A file this Mac plays to the end leaves the watchlists (A-041).
        PlayPositions.shared.onFinished = { LibraryCatalog.shared.watched($0) }
    }

    /// Start keeping `root` current, in the background, for as long as the app runs — windows may close. A second call
    /// for the same folder does nothing; a different folder replaces the first.
    func start(_ root: URL, store: LibraryStore, report: @escaping (String) -> Void) {
        guard keepRoot != root else { return }
        keepTask?.cancel()
        keepRoot = root
        keepTask = Task { await keep(root, store: store, report: report) }
    }

    /// Keeps the cache current for this library while the app is open. Runs until cancelled (see `start`).
    func keep(_ root: URL, store: LibraryStore, report: @escaping (String) -> Void) async {
        running = root
        self.store = store
        self.report = report
        loadPlaylistFiles()
        ManualOrder.shareOld()
        if LibraryPartner.shared.thisMacServes { announce() }
        SubscriptionKeeper.shared.resume(library: root)
        while !Task.isCancelled {
            let feed = SubscriptionKeeper.shared.folder(in: root)
            let tree = await Task.detached { Self.walk(root, subscriptions: feed) }.value
            guard !Task.isCancelled else { return }
            publish(tree)
            PodcastKeeper.shared.checkIfDue(folder: feed)
            await readMissingTags(in: tree, under: root, report: report)
            sortOldThumbsUp()
            renameOldNoMediaKindList()
            await SubscriptionKeeper.shared.tidy(library: store)   // line 020 (KeepSubscriptions.swift)
            try? await Task.sleep(for: .seconds(300))
        }
    }

    // MARK: Walking the library

    private struct Found: Sendable {
        var folder: CachedFolder
        /// Media files and their cache keys, for the tag pass.
        var media: [(url: URL, key: String)]
        /// The subscriptions folder's day playlists (Subscriptions.swift).
        var days: [SubscriptionDay] = []
    }

    nonisolated private static func walk(_ root: URL, subscriptions: URL?) -> Found {
        var media: [(URL, String)] = []
        let dayLists = subscriptions?.appending(path: SubscriptionFolder.playlists).standardizedFileURL.path
        func folder(_ url: URL) -> CachedFolder {
            var node = CachedFolder(name: url.lastPathComponent)
            for entry in FolderListing.entries(in: url) {
                // REM  The Playlists folder holds .m3u8 files, not media — the playlists show at the top instead.
                if entry.isFolder, url == root, entry.name == LibraryCatalog.playlistsFolderName { continue }
                // The subscriptions' day playlists show under Subscriptions, not as a folder of .m3u files.
                if entry.isFolder, let dayLists, entry.url.standardizedFileURL.path == dayLists { continue }
                if entry.isFolder {
                    node.folders.append(folder(entry.url))
                } else {
                    node.files.append(CachedFile(name: entry.name, size: entry.size, modified: entry.modified,
                                                 kind: entry.isVideo ? "video" : entry.isAudio ? "audio" : "other"))
                    if entry.isMedia { media.append((entry.url, key(entry))) }
                }
            }
            return node
        }
        let tree = folder(root)
        // REM  The playlists are read AFTER the walk: a list written meanwhile could otherwise name a video the tree lacks.
        let days = subscriptions.map { SubscriptionFolder.days(in: $0, library: root) } ?? []
        return Found(folder: tree, media: media.map { (url: $0.0, key: $0.1) }, days: days)
    }

    nonisolated private static func key(_ entry: FolderEntry) -> String {
        entry.url.standardizedFileURL.path + "#" + String(entry.modified?.timeIntervalSince1970 ?? 0) + "#" + String(entry.size ?? 0)
    }

    // MARK: Tags

    /// Reads the tags of media files not read before, four at a time, republishing as they land.
    private func readMissingTags(in found: Found, under root: URL, report: @escaping (String) -> Void) async {
        let missing = found.media.filter { infos[$0.key] == nil }
        guard !missing.isEmpty else { return }
        var done = 0
        var index = 0
        while index < missing.count, !Task.isCancelled {
            let batch = Array(missing[index..<min(index + 4, missing.count)])
            index += batch.count
            let read = await withTaskGroup(of: (String, CachedInfo).self) { group in
                for item in batch {
                    let url = item.url, key = item.key
                    group.addTask {
                        var info = CachedInfo(await MediaInfo.read(url))
                        // REM  No picture inside: a frame from the video, for the devices' cache only (VideoFrame.swift).
                        if info.thumbnail == nil, let frame = await VideoFrame.grab(url, maxPixel: 192) {
                            info.thumbnail = VideoFrame.data(frame, png: true)
                        }
                        return (key, info)
                    }
                }
                return await group.reduce(into: [(String, CachedInfo)]()) { $0.append($1) }
            }
            for (key, info) in read { infos[key] = info }
            done += read.count
            // REM  Every 40 files the phones get the tags read so far, and the work is saved — a quit loses at most 40.
            if done % 40 == 0 || index >= missing.count {
                saveInfos()
                publish(found)
                report("Library for iPhone and iPad: tags read for \(done) of \(missing.count) files")
            }
        }
    }

    private func saveInfos() {
        if let data = try? LibraryCache.encoder.encode(infos) { try? data.write(to: Self.infosURL, options: .atomic) }
    }

    /// Fills the tree with the tags known so far, writes the cache, and serves it.
    private func publish(_ found: Found) {
        lastFound = found
        let keys = Dictionary(found.media.map { ($0.url.standardizedFileURL.path, $0.key) }, uniquingKeysWith: { a, _ in a })
        let base = running?.standardizedFileURL.path ?? ""
        func fill(_ folder: CachedFolder, _ path: String) -> CachedFolder {
            var folder = folder
            folder.folders = folder.folders.map { fill($0, path + "/" + $0.name) }
            folder.files = folder.files.map { file in
                var file = file
                if let key = keys[path + "/" + file.name] { file.info = infos[key] }
                let relative = String((path + "/" + file.name).dropFirst(base.count + 1))
                file.checked = unchecked.contains(relative) ? false : nil
                return file
            }
            return folder
        }
        var own = LibrarySnapshot(made: .now, macName: Host.current().localizedName ?? "Mac",
                                  root: fill(found.folder, base), playlists: playlists)
        own.serverBuild = "\(BuildStamp.number) · \(BuildStamp.commit)"
        own.deleteInstantly = UserDefaults.standard.bool(forKey: "instantDelete")
        own.claimsMaster = LibraryPartner.shared.thisMacIsMaster ? true : nil
        own.subscriptions = SubscriptionKeeper.shared.feed(found.days, library: running)
        own.orders = FolderOrderStore.shared.all
        own.shown = FolderShownStore.shared.all.isEmpty ? nil : FolderShownStore.shared.all
        ownSnapshot = own
        ownPayload = (try? LibraryCache.encoder.encode(own)) ?? Data()
        republishMerged()
        saveToCloudSoon()
    }

    /// The listing every device gets: this Mac's own, with the partner mini's half merged in when there is one (N16).
    func republishMerged() {
        guard let own = ownSnapshot else { return }
        let partner = LibraryPartner.shared
        var merged = PartnerMerge.merge(own, partner.slices)
        // REM  Tell the devices which ticked servers are not answering (his word 2026-11-08; LibrarySnapshot.missing).
        let down = partner.servers.filter { partner.snapshots[$0] == nil }.sorted()
        merged.missing = down.isEmpty ? nil : down
        // THE MASTER'S ORDERS over every file — this Mac's copy of the whole library's marks (MasterMarks).
        if partner.masterMode {
            merged.root = Self.marking(merged.root, "", unchecked)
            merged.playlists = playlists.isEmpty ? nil : playlists
            if partner.isMasterHere { merged.marksFrom = partner.me; merged.marksMade = .now }
            else if partner.following { merged.marksFrom = partner.masterName; merged.marksMade = partner.ordersMade }
        }
        // E-012.1 — his music-over-video tags go to every device with the listing (MusicOverVideo.swift).
        let pairing = ScreensaverPairing.shared.saved
        merged.pairing = pairing.tags.isEmpty && pairing.pruned.isEmpty ? nil : pairing
        // LINE 012 — the newest order for each folder, from every server, kept here too so one server down loses none.
        for slice in partner.slices { FolderOrderStore.shared.take(slice.snapshot.orders ?? [:]) }
        let orders = FolderOrderStore.shared.all
        merged.orders = orders
        merged.root = FolderOrders.applied(orders, to: merged.root)
        // LINE 049 — the folders turned off for the other devices, from every server; each device leaves them out itself.
        for slice in partner.slices { FolderShownStore.shared.take(slice.snapshot.shown ?? [:]) }
        merged.shown = FolderShownStore.shared.all.isEmpty ? nil : FolderShownStore.shared.all
        snapshot = merged
        guard let data = try? LibraryCache.encoder.encode(merged) else { return }
        payload = data
        try? data.write(to: LibraryCache.fileURL, options: .atomic)
    }

    // MARK: His own order for a folder (line 012, FolderOrder.swift)

    /// The stored orders changed: the other servers and every device get them.
    private func ordersChanged() {
        if var own = ownSnapshot {
            own.orders = FolderOrderStore.shared.all
            ownSnapshot = own
            ownPayload = (try? LibraryCache.encoder.encode(own)) ?? Data()
        }
        republishMerged()
        saveToCloudSoon()
    }

    // MARK: Show on Other Devices (line 049, FolderShown.swift)

    /// The stored settings changed: the other servers and every device get them.
    private func shownChanged() {
        if var own = ownSnapshot {
            own.shown = FolderShownStore.shared.all.isEmpty ? nil : FolderShownStore.shared.all
            ownSnapshot = own
            ownPayload = (try? LibraryCache.encoder.encode(own)) ?? Data()
        }
        republishMerged()
        saveToCloudSoon()
    }

    /// True unless the folder was turned off for iPhone, iPad and Apple TV — this Mac's settings with every server's.
    func isShownOnDevices(_ path: String) -> Bool {
        let all = LibraryPartner.shared.slices.reduce(FolderShownStore.shared.all) { FolderVisibility.newest($0, $1.snapshot.shown ?? [:]) }
        return all[path]?.shown ?? true
    }

    /// Turned on or off on this Mac. A Mac that is not a server passes it to the servers.
    func setShownOnDevices(_ path: String, _ shown: Bool) {
        let setting = FolderShown(shown: shown, changed: .now)
        guard FolderShownStore.shared.take([path: setting]) else { return }
        shownChanged()
        let partner = LibraryPartner.shared
        guard !partner.thisMacServes else { return }
        let request = CacheRequest(op: .setShown, path: path, device: Host.current().localizedName ?? "Mac", picture: try? JSONEncoder().encode(setting))
        Task {
            for server in partner.servers where await partner.ask(request, to: server) == nil {
                report("\(server) did not respond, so “\((path as NSString).lastPathComponent)” is not \(shown ? "back on" : "off") the other devices yet")
            }
        }
    }

    /// The library path of a folder shown in a Mac pane, on the drive or under the Lyceum — nil outside the library.
    func orderPath(_ folder: URL) -> String? {
        if LyceumPlace.isInside(folder) { return LyceumPlace.relative(folder) }
        if let running, folder.standardizedFileURL.path == running.standardizedFileURL.path { return "" }
        return relative(folder)
    }

    /// A new order made on this Mac. A Mac that is not a server passes it to the servers.
    func setOrder(_ path: String, _ names: [String]) {
        let order = FolderOrder(names: names, changed: .now)
        guard FolderOrderStore.shared.take([path: order]) else { return }
        ordersChanged()
        let partner = LibraryPartner.shared
        guard !partner.thisMacServes else { return }
        let request = CacheRequest(op: .setOrder, path: path, device: Host.current().localizedName ?? "Mac", picture: try? JSONEncoder().encode(order))
        Task {
            for server in partner.servers where await partner.ask(request, to: server) == nil {
                report("\(server) did not respond, so it does not have the new order of “\((path as NSString).lastPathComponent)” yet")
            }
        }
    }

    // MARK: The iCloud copy (platforms 002a)

    @ObservationIgnored private var cloudTask: Task<Void, Never>?
    @ObservationIgnored private var lastCloudSave: Date = .distantPast
    @ObservationIgnored private var cloudProblem: String?

    /// Saves the current cache to iCloud — at most every ten minutes, always the newest copy.
    private func saveToCloudSoon() {
        // REM  Only the master writes the iCloud copy — "the icloud carries the leading servers standing orders".
        guard LibraryPartner.shared.writesCloud, cloudTask == nil else { return }
        cloudTask = Task {
            let wait = 600 - Date.now.timeIntervalSince(lastCloudSave)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            let problem = await LibraryCloud.upload(payload, made: snapshot?.made ?? .now)
            lastCloudSave = .now
            // REM  One line per new problem, not one every ten minutes — a Mac with no iCloud account is a fact, not news.
            if problem != cloudProblem {
                report(problem.map { "Library copy to iCloud failed: \($0)" } ?? "Library copy saved to iCloud")
            }
            cloudProblem = problem
            cloudTask = nil
        }
    }

    // MARK: The checkmark on the Mac itself

    /// Goes up on every mark change, so the Mac's lists redraw their checkboxes.
    private(set) var marksVersion = 0

    /// The Mac's own Library view: a folder's media, subfolders included, as a playlist named after it — the same change a
    /// device sends (2026-10-14). Nil when it went through; otherwise why not.
    func playlistFromFolder(_ folder: URL) async -> String? {
        guard let path = relative(folder) else {
            return "“\(folder.lastPathComponent)” is not inside the library this Mac serves, so it cannot become a playlist here."
        }
        let before = playlists[folder.lastPathComponent]?.count ?? 0
        await carryOut(CacheRequest(op: .playlistFromFolder, path: path, device: Host.current().localizedName ?? "Mac"))
        let after = playlists[folder.lastPathComponent]?.count ?? 0
        return after > before ? nil : "Nothing was added — “\(folder.lastPathComponent)” has no media files that are not already in that playlist."
    }

    /// The file's path inside the library, the key the marks use.
    func relative(_ url: URL) -> String? {
        guard let base = running?.standardizedFileURL.path else { return nil }
        let path = url.standardizedFileURL.path
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : nil
    }

    func isChecked(_ url: URL) -> Bool {
        _ = marksVersion
        return relative(url).map { !unchecked.contains($0) } ?? true
    }

    /// 👍 / 👎 pressed on the Mac's Apple TV remote — the same marks a phone sets, but not a "device" change.
    func thumbFromMac(_ up: Bool, _ path: String) {
        apply(CacheRequest(op: up ? .thumbsUp : .thumbsDown, path: path))
    }

    /// A file's path inside the library — what the Apple TV is told to play.
    func libraryPath(_ url: URL) -> String? { relative(url) }

    /// Checks or unchecks a file from the Mac's own Library list — the same mark a phone's checkbox or 👍/👎 sets.
    func setChecked(_ url: URL, _ checked: Bool) {
        guard let path = relative(url) else { return }
        apply(CacheRequest(op: checked ? .check : .uncheck, path: path))
    }

    // MARK: Changes from the phones and iPads — the Mac is the gatekeeper (platforms 002b)

    // REM  HIS DESIGN, 2026-10-10 (platforms 001c / 002d): "it checks or unchecks the media file and a thumbs up also adds to
    // REM  a thumbs up playlist" · "thats the point of thumbs downing it to take it out of synch rotation". The Mac keeps
    // REM  the marks (Marks.json), puts them in the cache, and every device sees them on its next look. Nothing is deleted.
    private func apply(_ request: CacheRequest) {
        guard let path = request.path, !path.isEmpty,
              ![.get, .file, .setTags, .trash, .getOwn, .takeIn, .renameFolder, .playlistFromFolder, .sendCheck, .sendIn, .sendReplace, .marksPatch, .importRegister, .importList, .importHold, .renameFile, .newFolder, .moveItem, .refreshSubscriptions, .addPodcast, .removePodcast, .setOrder, .setShown, .restartServer].contains(request.op) else { return }
        if request.op == .renamePlaylist {
            // REM  A bad or taken name is refused before anything is recorded.
            guard let newName = request.newName?.trimmingCharacters(in: .whitespaces), Self.validName(newName),
                  playlists[path] != nil, playlists[newName] == nil else { return }
        }
        if request.op == .deletePlaylist {
            // REM  DELETE PLAYLIST — the .m3u8 goes to the library's Trash first; if it cannot, nothing is deleted.
            // REM  The media files in it are never touched — a playlist only points at them (026).
            guard playlists[path] != nil, trashPlaylistFile(path) else { return }
        }
        // REM  CHECK / UNCHECK A FOLDER (2026-10-15) — this Mac's own files under it; a partner does its own half.
        let folderFiles: [String] = [.checkFolder, .uncheckFolder].contains(request.op)
            ? snapshot.flatMap { DLNAContent.folder($0.root, path) }.map { Self.ownMedia(in: $0, at: path) } ?? []
            : []
        // REM  A DEVICE'S CHANGE IS RECORDED WITH WHAT IT WAS BEFORE — his rule, 2026-10-10 (platforms 002e/f): "the change should
        // REM  need to be able to be reversed if the mac (user) disaproves." The Mac's own checkbox is not a device change.
        if let device = request.device {
            var change = DeviceChange(when: .now, device: device, op: request.op, path: path,
                                      wasChecked: !unchecked.contains(path),
                                      wasThumbedUp: thumbedUp(path))
            change.wasThumbedDown = thumbedDown(path)
            if request.op == .renamePlaylist { change.newName = request.newName?.trimmingCharacters(in: .whitespaces) }
            if request.op == .deletePlaylist { change.deletedList = playlists[path] }
            if request.op == .uncheckAll { change.checkedBefore = (playlists[path] ?? []).filter { !unchecked.contains($0) } }
            if request.op == .checkAll { change.wasUnchecked = (playlists[path] ?? []).filter { unchecked.contains($0) } }
            if request.op == .uncheckFolder { change.checkedBefore = folderFiles.filter { !unchecked.contains($0) } }
            if request.op == .checkFolder { change.wasUnchecked = folderFiles.filter { unchecked.contains($0) } }
            if [.addToPlaylist, .removeFromPlaylist].contains(request.op) {
                // REM  Only a real change is recorded — already in (or already out of) the playlist is nothing to undo.
                // REM  A watchlist a device is starting counts as an empty one (A-041).
                guard let name = request.playlist,
                      let list = playlists[name] ?? (request.op == .addToPlaylist && (LibraryCache.isWatchlist(name) || request.startsList == true) ? [] : nil),
                      list.contains(path) == (request.op == .removeFromPlaylist) else { return }
                if playlists[name] == nil { change.playlistWasNew = true }
                change.playlist = name
            }
            deviceChanges.insert(change, at: 0)
            if deviceChanges.count > 1000 { deviceChanges.removeLast(deviceChanges.count - 1000) }
            saveChanges()
        }
        switch request.op {
        case .get, .file, .setTags, .trash, .getOwn, .takeIn, .renameFolder, .playlistFromFolder, .sendCheck, .sendIn, .sendReplace, .marksPatch, .importRegister, .importList, .importHold, .renameFile, .newFolder, .moveItem, .setPairing, .refreshSubscriptions, .addPodcast, .removePodcast, .setOrder, .setShown, .restartServer: return
        case .check: unchecked.remove(path)
        case .uncheck: unchecked.insert(path)
        case .thumbsUp:
            unchecked.remove(path)
            let name = thumbsUpList(for: path)
            var list = playlists[name] ?? []
            if !list.contains(path) { list.append(path) }
            playlists[name] = list
            // REM  👍 takes it out of Thumbs Down — a file is in one or the other (Claude's call, 2026-11-09).
            takeOutOfThumbsDown(path)
        case .thumbsDown:
            unchecked.insert(path)
            // REM  ONE Thumbs Down list for every kind (his word 2026-11-09); 👎 takes it out of Thumbs Up.
            var list = playlists[LibraryCache.thumbsDown] ?? []
            if !list.contains(path) { list.append(path) }
            playlists[LibraryCache.thumbsDown] = list
            takeOutOfThumbsUp(path)
        case .unthumb:
            takeOutOfThumbsUp(path)
        case .renamePlaylist:
            // REM  RENAMING IS SAVING — his rule, 2026-10-10 (PL2): "after renamed, its no longer a thumbs up playlist so the
            // REM  next song thumbs upped needs to make a new thumbs up playlist." Thumbs Up renamed = gone; the next 👍 starts one.
            guard let newName = request.newName?.trimmingCharacters(in: .whitespaces), let list = playlists[path] else { return }
            playlists[newName] = list
            playlists[path] = nil
            renamePlaylistFile(path, to: newName)
        case .deletePlaylist:
            playlists[path] = nil
        case .checkAll:
            for file in playlists[path] ?? [] { unchecked.remove(file) }
        case .uncheckAll:
            for file in playlists[path] ?? [] { unchecked.insert(file) }
        case .checkFolder:
            for file in folderFiles { unchecked.remove(file) }
        case .uncheckFolder:
            for file in folderFiles { unchecked.insert(file) }
        // REM  MOVING A FILE BETWEEN PLAYLISTS — his words, 2026-10-10 (004c): "just mantenance and upkeep. moving from one
        // REM  playlist to another." Out of one, into another; the file itself never moves (026). Only playlists that exist.
        case .addToPlaylist:
            // REM  WATCHLISTS (A-041): any device may start one by adding to it; other playlists must already exist.
            guard let name = request.playlist,
                  var list = playlists[name] ?? ((LibraryCache.isWatchlist(name) || request.startsList == true) && Self.validName(name) ? [] : nil) else { return }
            if !list.contains(path) { list.append(path) }
            playlists[name] = list
        case .removeFromPlaylist:
            guard let name = request.playlist, var list = playlists[name] else { return }
            list.removeAll { $0 == path }
            playlists[name] = list.isEmpty && LibraryCache.goesWhenEmpty(name) ? nil : list
        }
        saveMarksAndPublish()
    }

    /// Adds files to a playlist, making it if it is new — the Import Drive's folders become playlists (026b).
    /// Each file is listed once; a file outside the library is skipped.
    func addToPlaylist(_ name: String, _ urls: [URL]) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard Self.validName(name) else { return }
        var list = playlists[name] ?? []
        for url in urls { if let path = relative(url), !list.contains(path) { list.append(path) } }
        guard list != (playlists[name] ?? []) else { return }
        playlists[name] = list
        saveMarksAndPublish()
    }

    // REM  WATCHED TO THE END LEAVES THE WATCHLIST — amber A-041, Claude's call 2026-11-09: a watchlist is what is still
    // REM  to watch. A file this Mac plays to the end (PlayPositions.onFinished) is taken out of every watchlist holding it —
    // REM  this Mac's own lists here, a partner's through the partner. Played partway, it stays (and shows in Recently Viewed).
    /// A file this Mac played to the end: out of every watchlist.
    func watched(_ path: String) {
        uncheckWatchedSubscription(path)
        let partner = LibraryPartner.shared
        let lists = (snapshot?.playlists ?? playlists).filter { LibraryCache.isWatchlist($0.key) && $0.value.contains(path) }.map(\.key)
        for name in lists {
            let request = CacheRequest(op: .removeFromPlaylist, path: path, playlist: name)
            if playlists[name] != nil {
                apply(request)
            } else if let holder = partner.slices.first(where: { $0.snapshot.playlists?[name] != nil })?.name {
                Task { _ = await partner.ask(request, to: holder); await partner.refresh() }
            }
        }
    }

    // REM  Amber 05.003 (LOCKED, Michael Dec 13): "not remove automatically, i am more partial to unchecking after you watch a
    // REM  subscription so you cn know whats been seen before you delete". A subscription video played to the end unchecks itself
    // REM  (the Remove Watched Videos picker is gone); playing an unchecked one checks it again at the start (his Oct 15 rule).
    /// A mark this Mac's own playing sets (the Advanced playback toggles, PlaybackToggles.swift) — as its own checkbox does.
    func applyFromPlayback(_ op: CacheRequest.Op, _ path: String) {
        apply(CacheRequest(op: op, path: path))
    }

    /// A subscription video played to the end: unchecked, so what has been seen is plain before anything is deleted.
    func uncheckWatchedSubscription(_ path: String) {
        guard snapshot?.subscriptions?.allPaths.contains(path) == true, snapshot?.file(at: path)?.checked != false else { return }
        apply(CacheRequest(op: .uncheck, path: path))
    }

    /// The Thumbs Up list for a file — by its Media Kind, from the tags read so far.
    func thumbsUpList(for path: String) -> String { LibraryCache.thumbsUp(forKind: snapshot?.file(at: path)?.info?.mediaKind) }

    func thumbedUp(_ path: String) -> Bool { playlists.contains { LibraryCache.isThumbsUp($0.key) && $0.value.contains(path) } }

    func thumbedDown(_ path: String) -> Bool { playlists[LibraryCache.thumbsDown]?.contains(path) == true }

    /// Out of Thumbs Down; an emptied list goes away (the next 👎 starts it again).
    private func takeOutOfThumbsDown(_ path: String) {
        guard var list = playlists[LibraryCache.thumbsDown], list.contains(path) else { return }
        list.removeAll { $0 == path }
        playlists[LibraryCache.thumbsDown] = list.isEmpty ? nil : list
    }

    /// Out of every Thumbs Up list; an emptied one goes away (the next 👍 of that kind starts it again).
    private func takeOutOfThumbsUp(_ path: String) {
        for name in playlists.keys where LibraryCache.isThumbsUp(name) {
            var list = playlists[name] ?? []
            list.removeAll { $0 == path }
            playlists[name] = list.isEmpty ? nil : list
        }
    }

    /// The single "Thumbs Up" of builds before 175, sorted into the per-kind lists once the tags have been read.
    func sortOldThumbsUp() {
        guard let old = playlists[LibraryCache.thumbsUp], !old.isEmpty else { return }
        for path in old {
            let name = thumbsUpList(for: path)
            if !(playlists[name] ?? []).contains(path) { playlists[name, default: []].append(path) }
        }
        playlists[LibraryCache.thumbsUp] = nil
        report("Thumbs Up sorted by Media Kind: \(old.count) file\(old.count == 1 ? "" : "s")")
        saveMarksAndPublish()
    }

    /// "Thumbs Up — No Media Kind" became "Thumbs Up — Other" (05.013): the list, and its file, are renamed once.
    func renameOldNoMediaKindList() {
        let old = LibraryCache.thumbsUpPrefix + LibraryCache.oldNoMediaKind, new = LibraryCache.thumbsUpPrefix + LibraryCache.noMediaKind
        guard playlists[old] != nil, playlists[new] == nil else { return }
        apply(CacheRequest(op: .renamePlaylist, path: old, newName: new))
    }

    /// Renames or checks-all from the Mac's own Playlists window — the same as a device asking, but not recorded as one.
    func playlistAction(_ op: CacheRequest.Op, _ name: String, newName: String? = nil) {
        apply(CacheRequest(op: op, path: name, newName: newName))
    }

    // REM  ORGANIZING MOVES FILES (SortingEngine / LibraryOrganizer, 2026-10-12). Checkmarks and playlists are kept by
    // REM  path, so a move must carry them along or the file silently drops out of every playlist. A copy (a duet's
    // REM  second folder, 021b) gets the original's checkmark but joins no playlist — playlists point at ONE file (026).
    /// Re-points checkmarks and playlist entries after files moved; gives each copy its original's checkmark.
    func filesMoved(_ moves: [(from: URL, to: URL)], copies: [(from: URL, to: URL)] = []) {
        var changed = false
        for (from, to) in moves {
            guard let old = relative(from), let new = relative(to) else { continue }
            if FolderOrderStore.shared.replace(FolderOrders.itemRenamed(FolderOrderStore.shared.all, from: old, to: new)) { changed = true }
            PlayPositions.shared.moved(from: old, to: new)
            if unchecked.remove(old) != nil { unchecked.insert(new); changed = true }
            for (name, list) in playlists where list.contains(old) {
                playlists[name] = list.map { $0 == old ? new : $0 }
                changed = true
            }
        }
        for (from, to) in copies {
            guard let old = relative(from), let new = relative(to), unchecked.contains(old) else { continue }
            unchecked.insert(new); changed = true
        }
        if changed { saveMarksAndPublish() }
    }

    /// A playlist's files in a new order — the same files, nothing added or dropped (016: sort by the ticked tags).
    func reorderPlaylist(_ name: String, to paths: [String]) {
        guard let list = playlists[name], Set(list) == Set(paths), list.count == paths.count else { return }
        playlists[name] = paths
        saveMarksAndPublish()
    }

    /// The library folder this catalog is keeping — the root a library-relative path is under.
    var libraryRoot: URL? { running }

    /// The playlists, Thumbs Up first, then by name.
    var playlistNames: [String] {
        _ = marksVersion
        return playlists.keys.sorted { a, b in
            LibraryCache.playlistOrder(a, b)
        }
    }

    func playlist(_ name: String) -> [String] { _ = marksVersion; return playlists[name] ?? [] }

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains(":") && !name.hasPrefix(".")
    }

    // MARK: Playlists as portable files (platforms PL3)

    // REM  HIS RULE, 2026-10-10: "the playlists should be saved and portable." Each playlist is <library>/Playlists/<name>.m3u8
    // REM  — plain M3U, one "../<library path>" per line — so Infuse, VLC or any player reads it, and it travels with the
    // REM  library. The FILES are the record; Marks.json keeps only the checkmarks. Files Lyceum did not write are read
    // REM  (they become playlists) but never deleted.
    static let playlistsFolderName = "Playlists"
    @ObservationIgnored private var writtenPlaylists: Set<String> = []

    private var playlistsFolder: URL? { running?.appending(path: Self.playlistsFolderName, directoryHint: .isDirectory) }

    private func playlistFile(_ name: String) -> URL? { playlistsFolder?.appending(path: name + ".m3u8") }

    private func loadPlaylistFiles() {
        guard let folder = playlistsFolder else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var found: [String: [String]] = [:]
        for file in files where ["m3u8", "m3u"].contains(file.pathExtension.lowercased()) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            found[file.deletingPathExtension().lastPathComponent] = text.split(whereSeparator: \.isNewline).compactMap { line in
                let line = line.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
                return line.hasPrefix("../") ? String(line.dropFirst(3)) : line
            }
        }
        if found.isEmpty, !playlists.isEmpty {
            // REM  First run with files: the playlists kept in Marks.json so far are written out as files.
            writePlaylistFiles()
        } else {
            playlists = found
            writtenPlaylists = Set(found.keys)
        }
    }

    private func writePlaylistFiles() {
        guard let folder = playlistsFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, list) in playlists {
            let text = "#EXTM3U\n" + list.map { "../" + $0 }.joined(separator: "\n") + "\n"
            if let file = playlistFile(name) { try? text.write(to: file, atomically: true, encoding: .utf8) }
        }
        // Only files this Mac wrote are ever removed — an emptied Thumbs Up, a renamed playlist's old name.
        for gone in writtenPlaylists.subtracting(playlists.keys) {
            if let file = playlistFile(gone) { try? FileManager.default.removeItem(at: file) }
        }
        writtenPlaylists = Set(playlists.keys)
    }

    /// Moves a playlist's file into the library's Trash. True when it went, or when there was no file to move.
    private func trashPlaylistFile(_ name: String) -> Bool {
        guard let file = playlistFile(name), FileManager.default.fileExists(atPath: file.path) else { return true }
        guard let root = running, let trash = store?.trashFolder,
              (try? LibraryStore.moveToTrash([file], libraryRoot: root, trash: trash)) != nil else { failedDeletes += 1; return false }
        writtenPlaylists.remove(name)
        return true
    }

    // REM  THE 5 AM CHECK'S DRIVE TEST — his ask, 2026-11-08 09:2x: "can it check if it actually needs to restart instead of
    // REM  a blanket restart for the deletes from an apple tv". It runs the SAME Move to Trash the Apple TV's delete uses
    // REM  (running root + store's .Lyceum Trash), on a small file of its own, then removes only that file — and the day
    // REM  folder only if it is left empty. nil = the delete path works, or this Mac has no folder of its own to test.
    func trashPathProblem() -> String? {
        guard let root = running else { return nil }
        guard let trash = store?.trashFolder else { return "the library's Trash cannot be reached" }
        let fm = FileManager.default
        let probe = root.appending(path: ".lyceum-morning-check-\(UUID().uuidString)")
        do { try Data("Lyceum Mediaworks morning check".utf8).write(to: probe) } catch { return "cannot write to the library drive" }
        guard let moved = (try? LibraryStore.moveToTrash([probe], libraryRoot: root, trash: trash))?.first?.1 else {
            try? fm.removeItem(at: probe)
            return "Move to Trash is not reaching the drive"
        }
        try? fm.removeItem(at: moved)
        let day = moved.deletingLastPathComponent()
        if (try? fm.contentsOfDirectory(atPath: day.path))?.isEmpty == true { try? fm.removeItem(at: day) }
        return nil
    }

    private func renamePlaylistFile(_ old: String, to new: String) {
        guard let from = playlistFile(old), let to = playlistFile(new), FileManager.default.fileExists(atPath: from.path) else { return }
        try? FileManager.default.moveItem(at: from, to: to)
        writtenPlaylists.remove(old)
        writtenPlaylists.insert(new)
    }

    /// Puts the file back the way it was before a device's change, and passes that to every device.
    func undo(_ change: DeviceChange) {
        guard let index = deviceChanges.firstIndex(where: { $0.id == change.id }), deviceChanges[index].undone == nil else { return }
        if change.op == .playlistFromFolder, let name = change.playlist, let added = change.added {
            var list = playlists[name] ?? []
            list.removeAll { added.contains($0) }
            playlists[name] = list.isEmpty && change.playlistWasNew == true ? nil : list
            deviceChanges[index].undone = .now
            saveChanges()
            saveMarksAndPublish()
            return
        }
        if change.op == .setTags || change.op == .trash || change.op == .renameFolder {
            Task {
                if await undoTagsOrTrash(change), let i = deviceChanges.firstIndex(where: { $0.id == change.id }) {
                    deviceChanges[i].undone = .now
                    saveChanges()
                }
            }
            return
        }
        if change.op == .renamePlaylist, let newName = change.newName {
            guard let list = playlists[newName], playlists[change.path] == nil else { return }
            playlists[change.path] = list
            playlists[newName] = nil
            renamePlaylistFile(newName, to: change.path)
            deviceChanges[index].undone = .now
            saveChanges()
            saveMarksAndPublish()
            return
        }
        if change.op == .deletePlaylist, let list = change.deletedList {
            // REM  Undo puts the playlist back from what was recorded, and writes its file again.
            guard playlists[change.path] == nil else { return }
            playlists[change.path] = list
            deviceChanges[index].undone = .now
            saveChanges()
            saveMarksAndPublish()
            return
        }
        if [.addToPlaylist, .removeFromPlaylist].contains(change.op), let name = change.playlist {
            var list = playlists[name] ?? []
            if change.op == .addToPlaylist { list.removeAll { $0 == change.path } }
            else if !list.contains(change.path) { list.append(change.path) }
            playlists[name] = list.isEmpty && (LibraryCache.goesWhenEmpty(name) || change.playlistWasNew == true) ? nil : list
            deviceChanges[index].undone = .now
            saveChanges()
            saveMarksAndPublish()
            return
        }
        if change.op == .uncheckAll || change.op == .uncheckFolder {
            for file in change.checkedBefore ?? [] { unchecked.remove(file) }
            deviceChanges[index].undone = .now
            saveChanges()
            saveMarksAndPublish()
            return
        }
        if change.op == .checkAll || change.op == .checkFolder {
            for file in change.wasUnchecked ?? [] { unchecked.insert(file) }
            deviceChanges[index].undone = .now
            saveChanges()
            saveMarksAndPublish()
            return
        }
        if change.wasChecked { unchecked.remove(change.path) } else { unchecked.insert(change.path) }
        if !change.wasThumbedUp { takeOutOfThumbsUp(change.path) }
        else if !thumbedUp(change.path) {
            let name = thumbsUpList(for: change.path)
            playlists[name, default: []].append(change.path)
        }
        // REM  Thumbs Down back as it was (changes from before build 260 didn't record it: left alone).
        if let wasDown = change.wasThumbedDown {
            if !wasDown { takeOutOfThumbsDown(change.path) }
            else if !thumbedDown(change.path) { playlists[LibraryCache.thumbsDown, default: []].append(change.path) }
        }
        deviceChanges[index].undone = .now
        saveChanges()
        saveMarksAndPublish()
    }

    // MARK: The iPad's tag edits and Trash moves (platforms 003a / 003b)

    /// The library file a device named — only ever inside the library.
    private func libraryFile(_ path: String?) -> URL? {
        guard let root = running?.standardizedFileURL, let path else { return nil }
        let url = root.appending(path: path).standardizedFileURL
        return url.path.hasPrefix(root.path + "/") ? url : nil
    }

    /// Notes why a device's delete or move was not done; the device reads it in its next answer (line 031).
    private func refuse(_ request: CacheRequest, _ why: String) {
        refusals = refusals.filter { Date.now.timeIntervalSince($0.value.when) < 3600 }
        if let id = request.id { refusals[id] = (why, .now) }
    }

    /// Why a request made on this Mac was not done (LyceumPlace).
    func refusal(of request: CacheRequest) -> String? { request.id.flatMap { refusals[$0]?.why } }

    /// The listing as devices get it: `payload`, with the refusals added when there are any.
    // REM  Added to the end of the JSON already made, so a big library is not encoded again for every device that asks.
    private var answerPayload: Data {
        let recent = refusals.filter { Date.now.timeIntervalSince($0.value.when) < 3600 }.mapValues(\.why)
        guard !recent.isEmpty, payload.last == UInt8(ascii: "}"), let more = try? LibraryCache.encoder.encode(recent) else { return payload }
        return payload.dropLast() + Data(",\"refusals\":".utf8) + more + Data("}".utf8)
    }

    /// Carries out an iPad's tag edit or Trash move, records it with what it was before, then refreshes the cache.
    // REM  HIS DESIGN, 2026-10-10: the iPad "can edit tags and send changes to the mac it can use the meadiaworks web scraper
    // REM  tools" (003a) · "the ipad can delete but maybe they only delter to the trasgcan and only the mac can instantly
    // REM  delete" (003b). The tags are written by TagWriter — the same code the Mac's Inspector uses — and a delete is
    // REM  ALWAYS a move into the 30-day Lyceum Trash, whatever the Mac's own instant-delete setting says.
    func carryOut(_ request: CacheRequest) async {
        // A new folder at the very top of the library (a new trunk) has the library itself as its place.
        let place = libraryFile(request.path) ?? (request.op == .newFolder && request.path == "" ? running : nil)
        guard let url = place, let path = request.path, let store, let root = running else {
            // REM  A device's delete that could not even start (no open library here) counts for the 5 AM check.
            if request.op == .trash { failedDeletes += 1 }
            refuse(request, "The library is not open on “\(LibraryPartner.shared.me)”")
            return
        }
        let who = request.device ?? "A device"
        var change = DeviceChange(when: .now, device: who, op: request.op, path: path,
                                  wasChecked: !unchecked.contains(path),
                                  wasThumbedUp: thumbedUp(path))
        switch request.op {
        case .setTags:
            guard let entry = FolderListing.entries(in: url.deletingLastPathComponent())
                    .first(where: { $0.url.standardizedFileURL == url }) else { return }
            let before = await TagReader.read(entry)
            let edits = Dictionary(uniqueKeysWithValues: (request.tags ?? [:]).compactMap { key, value in
                TagField(rawValue: key).map { ($0, value) }
            })
            var picture: PictureEdit?
            if let data = request.picture { picture = .replace(data, isPNG: data.starts(with: [0x89, 0x50, 0x4E, 0x47])) }
            if picture != nil, let old = before.artwork, let png = Self.png(old) {
                let name = "picture-\(change.id.uuidString).png"
                try? png.write(to: Self.changesURL.deletingLastPathComponent().appending(path: name))
                change.beforePicture = name
            }
            do {
                try await TagWriter.save(url, edits: edits, picture: picture, before: before, instantDelete: false, library: store)
            } catch {
                report("\(who): tags for “\(url.lastPathComponent)” were not saved — \(error.localizedDescription)")
                return
            }
            change.tags = request.tags
            change.beforeTags = Dictionary(uniqueKeysWithValues: edits.keys.map { ($0.rawValue, before.tags[$0] ?? "") })
            report("\(who) changed the tags of “\(url.lastPathComponent)”")
        case .renameFolder:
            // REM  Only this Mac's own folder is renamed — a partner's half of the same folder is renamed by the partner.
            var isFolder: ObjCBool = false
            guard let newName = request.newName?.trimmingCharacters(in: .whitespaces), Self.validName(newName),
                  newName != url.lastPathComponent,
                  FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return }
            let target = url.deletingLastPathComponent().appending(path: newName, directoryHint: .isDirectory)
            guard !FileManager.default.fileExists(atPath: target.path) else {
                report("\(who): “\(newName)” already exists — the folder “\(url.lastPathComponent)” was not renamed"); return
            }
            do { try FileManager.default.moveItem(at: url, to: target) } catch {
                report("\(who): the folder “\(url.lastPathComponent)” was not renamed — \(error.localizedDescription)"); return
            }
            folderMoved(from: path, to: Self.sibling(path, newName))
            change.newName = newName
            report("\(who) renamed the folder “\(url.lastPathComponent)” to “\(newName)”")
        case .playlistFromFolder:
            // REM  Every media file under the folder, subfolders included (his "include subfolders"), named after the folder.
            // REM  Only this Mac's own files — the partner adds its own half to the same-named list.
            let name = url.lastPathComponent
            guard Self.validName(name), let folder = snapshot.flatMap({ DLNAContent.folder($0.root, path) }) else { return }
            let wasNew = playlists[name] == nil
            var list = playlists[name] ?? []
            let added = Self.ownMedia(in: folder, at: path).filter { !list.contains($0) }
            guard !added.isEmpty else { return }
            list += added
            playlists[name] = list
            change.playlist = name
            change.added = added
            change.playlistWasNew = wasNew
            deviceChanges.insert(change, at: 0)
            saveChanges()
            saveMarksAndPublish()
            report("\(who) made the playlist “\(name)” from its folder — \(added.count) file\(added.count == 1 ? "" : "s")")
            return
        // REM  COMMANDER IN THE LYCEUM — his "you are not supposed to do coming soon placeholders", 2026-10-17. Rename,
        // REM  new folder and move are carried out by the server holding the item; checkmarks and playlists follow it.
        case .renameFile:
            var isFolder: ObjCBool = false
            guard let newName = request.newName?.trimmingCharacters(in: .whitespaces), Self.validName(newName),
                  newName != url.lastPathComponent,
                  FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { return }
            let target = url.deletingLastPathComponent().appending(path: newName)
            guard !FileManager.default.fileExists(atPath: target.path) else {
                report("\(who): “\(newName)” already exists — “\(url.lastPathComponent)” was not renamed"); return
            }
            do { try FileManager.default.moveItem(at: url, to: target) } catch {
                report("\(who): “\(url.lastPathComponent)” was not renamed — \(error.localizedDescription)"); return
            }
            filesMoved([(from: url, to: target)])
            change.newName = newName
            report("\(who) renamed “\(url.lastPathComponent)” to “\(newName)”")
        case .newFolder:
            guard let newName = request.newName?.trimmingCharacters(in: .whitespaces), Self.validName(newName) else { return }
            let target = url.appending(path: newName, directoryHint: .isDirectory)
            guard !FileManager.default.fileExists(atPath: target.path) else { report("\(who): “\(newName)” already exists"); return }
            do { try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false) } catch {
                report("\(who): the folder “\(newName)” was not made — \(error.localizedDescription)"); return
            }
            change.newName = newName
            report("\(who) made the folder “\(newName)” in “\(url.lastPathComponent)”")
        case .moveItem:
            guard let destination = request.newName, !destination.isEmpty else { return }
            if let problem = await moveInLyceum(url, path: path, to: destination, root: root, store: store) {
                refuse(request, problem)
                report("\(who): “\(url.lastPathComponent)” was not moved — \(problem)"); return
            }
            change.newName = destination
            report("\(who) moved “\(url.lastPathComponent)” to “\(destination)”")
        case .trash:
            // REM  ALREADY GONE, with the library there: what the device asked for is so. It happens when the first answer was
            // REM  lost and the device asks again (MacLibrary.fetchOnce). Nothing to record; the listing drops it below.
            if FileManager.default.fileExists(atPath: root.path), !FileManager.default.fileExists(atPath: url.path) {
                drop(request)
                return
            }
            do {
                guard let trash = store.trashFolder,
                      let moved = try LibraryStore.moveToTrash([url], libraryRoot: root, trash: trash).first else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let base = root.standardizedFileURL.path + "/"
                change.trashedTo = String(moved.1.standardizedFileURL.path.dropFirst(base.count))
            } catch {
                failedDeletes += 1
                refuse(request, error.localizedDescription)
                report("\(who): “\(url.lastPathComponent)” was not moved to the Trash — \(error.localizedDescription)")
                return
            }
            report("\(who) moved “\(url.lastPathComponent)” to the Trash")
        default:
            return
        }
        deviceChanges.insert(change, at: 0)
        saveChanges()
        drop(request)
    }

    /// Puts a change just carried out into the listings, then reads the drive again.
    private func drop(_ request: CacheRequest) {
        // REM  This Mac's own half too: the other servers ask for that one (.getOwn), and until the walk ended they were told the
        // REM  file was still in its old place — a delete or move there looked undone (found 2026-12-07).
        if let own = ownSnapshot?.applying(request), let data = try? LibraryCache.encoder.encode(own) {
            ownSnapshot = own
            ownPayload = data
        }
        // The answer goes back with the change already in it; the full walk follows in the background.
        if let current = snapshot {
            let changed = current.applying(request)
            snapshot = changed
            if let data = try? LibraryCache.encoder.encode(changed) {
                payload = data
                try? data.write(to: LibraryCache.fileURL, options: .atomic)
            }
        }
        Task { await rescan() }
    }

    /// A path with its last part replaced — "Movies and Shows/Sci-Fi" + "Science Fiction".
    private static func sibling(_ path: String, _ name: String) -> String {
        let parent = (path as NSString).deletingLastPathComponent
        return parent.isEmpty ? name : parent + "/" + name
    }

    /// This Mac's own media files under a folder, at every depth, as library paths.
    private static func ownMedia(in folder: CachedFolder, at path: String) -> [String] {
        folder.files.filter { $0.isMedia && $0.host == nil }.map { path + "/" + $0.name }
            + folder.folders.flatMap { ownMedia(in: $0, at: path + "/" + $0.name) }
    }

    /// A folder renamed: checkmarks and playlist entries inside it follow it, or its files would drop out of every playlist.
    private func folderMoved(from old: String, to new: String) {
        func moved(_ p: String) -> String { p.hasPrefix(old + "/") ? new + String(p.dropFirst(old.count)) : p }
        unchecked = Set(unchecked.map(moved))
        for (name, list) in playlists { playlists[name] = list.map(moved) }
        FolderOrderStore.shared.replace(FolderOrders.folderMoved(FolderOrderStore.shared.all, from: old, to: new))
        FolderShownStore.shared.replace(FolderVisibility.folderMoved(FolderShownStore.shared.all, from: old, to: new))
        saveMarksAndPublish()
    }

    /// Walks the library again now, so a change shows on every device without waiting for the five-minute walk.
    private func rescan() async {
        guard let root = running else { return }
        let feed = SubscriptionKeeper.shared.folder(in: root)
        let tree = await Task.detached { Self.walk(root, subscriptions: feed) }.value
        publish(tree)
        await readMissingTags(in: tree, under: root, report: report)
    }

    // MARK: Subscriptions (Subscriptions.swift)

    /// Asks for new subscription videos: on this Mac when the folder is its own, otherwise on the server that holds it.
    /// Returns a problem, or nil.
    func refreshSubscriptions(device: String?) async -> String? {
        let keeper = SubscriptionKeeper.shared
        if keeper.folder(in: running) != nil {
            keeper.refresh(library: running)
            if let device, keeper.problem == nil { report("\(device) asked for new subscription videos") }
            return keeper.problem
        }
        guard let host = snapshot?.subscriptions?.host else { return "No server has a subscriptions folder." }
        let partner = LibraryPartner.shared
        guard await partner.ask(CacheRequest(op: .refreshSubscriptions, device: device), to: host) != nil else { return "\(host) did not respond." }
        await partner.refresh()
        return nil
    }

    /// Adds or removes a podcast: on this Mac when the subscriptions folder is its own, otherwise on the server that holds it.
    /// Returns a problem, or nil.
    func changePodcast(_ op: CacheRequest.Op, _ show: PodcastShow, device: String?) async -> String? {
        if let folder = SubscriptionKeeper.shared.folder(in: running) {
            if op == .addPodcast { PodcastKeeper.shared.add(show, folder: folder) } else { PodcastKeeper.shared.remove(show.feed) }
            if let device { report("\(device) \(op == .addPodcast ? "added" : "removed") the podcast \(show.title)") }
            republishSubscriptions()
            return nil
        }
        guard let host = snapshot?.subscriptions?.host else { return "No server has a subscriptions folder." }
        let partner = LibraryPartner.shared
        guard await partner.ask(CacheRequest(op: op, device: device, picture: try? JSONEncoder().encode(show)), to: host) != nil else {
            return "\(host) did not respond."
        }
        await partner.refresh()
        return nil
    }

    /// The refresh started, ended or failed — the devices are told without walking the library.
    func republishSubscriptions() { if let lastFound { publish(lastFound) } }

    /// The downloading tool finished: the new files and lists go out now; their tags follow.
    func readSubscriptionsAgain() async {
        guard let root = running else { return }
        let feed = SubscriptionKeeper.shared.folder(in: root)
        let tree = await Task.detached { Self.walk(root, subscriptions: feed) }.value
        publish(tree)
        Task { await readMissingTags(in: tree, under: root, report: report) }
    }

    /// Another folder was chosen in Settings, or none.
    func subscriptionsFolderChanged() {
        SubscriptionKeeper.shared.resume(library: running)
        Task { await readSubscriptionsAgain() }
    }

    private func undoTagsOrTrash(_ change: DeviceChange) async -> Bool {
        guard let store, let root = running else { return false }
        if change.op == .renameFolder, let newName = change.newName {
            let renamed = Self.sibling(change.path, newName)
            guard let from = libraryFile(renamed), let to = libraryFile(change.path),
                  FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) else {
                report("Undo: the folder “\(newName)” is gone, or “\((change.path as NSString).lastPathComponent)” exists again — left as it is")
                return false
            }
            do { try FileManager.default.moveItem(at: from, to: to) } catch { report("Undo failed: \(error.localizedDescription)"); return false }
            folderMoved(from: renamed, to: change.path)
            await rescan()
            return true
        }
        if let trashedTo = change.trashedTo, let from = libraryFile(trashedTo), let to = libraryFile(change.path) {
            guard !FileManager.default.fileExists(atPath: to.path) else {
                report("Undo: “\(to.lastPathComponent)” is back already, or another file has its name — left as it is")
                return false
            }
            do { try FileManager.default.moveItem(at: from, to: to) } catch { report("Undo failed: \(error.localizedDescription)"); return false }
            await rescan()
            return true
        }
        if let beforeTags = change.beforeTags, let url = libraryFile(change.path),
           let entry = FolderListing.entries(in: url.deletingLastPathComponent()).first(where: { $0.url.standardizedFileURL == url }) {
            let before = await TagReader.read(entry)
            let edits = Dictionary(uniqueKeysWithValues: beforeTags.compactMap { key, value in TagField(rawValue: key).map { ($0, value) } })
            var picture: PictureEdit?
            if let name = change.beforePicture,
               let data = try? Data(contentsOf: Self.changesURL.deletingLastPathComponent().appending(path: name)) {
                picture = .replace(data, isPNG: true)
            }
            do { try await TagWriter.save(url, edits: edits, picture: picture, before: before, instantDelete: false, library: store) }
            catch { report("Undo failed: \(error.localizedDescription)"); return false }
            _ = root
            await rescan()
            return true
        }
        return false
    }

    private static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private func saveChanges() {
        if let data = try? LibraryCache.encoder.encode(deviceChanges) { try? data.write(to: Self.changesURL, options: .atomic) }
    }

    private func saveMarksAndPublish() {
        marksVersion += 1
        // REM  A FOLLOWER NEVER WRITES ITS OWN MARK FILES — the change goes to the other Macs as adds and removes, and this
        // REM  Mac's own Marks.json and .m3u8 files stay exactly as they were (his "fail safe", 2026-10-17).
        if LibraryPartner.shared.following {
            if let base = followedMarks {
                let patch = MarksPatch.diff(unchecked: base.unchecked, unchecked, playlists: base.playlists, playlists)
                if !patch.isEmpty { LibraryPartner.shared.send(patch) }
            }
            followedMarks = (unchecked, playlists)
            if let lastFound { publish(lastFound) } else { republishMerged() }
            return
        }
        writePlaylistFiles()
        if let data = try? LibraryCache.encoder.encode(Marks(unchecked: unchecked, playlists: playlists)) {
            try? data.write(to: Self.marksURL, options: .atomic)
        }
        if let lastFound { publish(lastFound) }
    }

    // MARK: Sending a file for a device's synced copy (platforms 002c)

    // REM  The file goes in 1 MB pieces, each sent when the last has gone — a 250 MB video is never held in memory whole.
    // REM  Only a file inside the library can be asked for: the path is resolved and must stay under the library root.
    func sendFile(_ path: String?, on connection: NWConnection) {
        guard let root = running?.standardizedFileURL, let path,
              case let url = root.appending(path: path).standardizedFileURL,
              url.path.hasPrefix(root.path + "/") else {
            connection.send(content: Framing.frame(Data()), completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        sendFile(url: url, on: connection)
    }

    /// The bytes of one file, length first — a library file, or a partner file's finished buffer copy.
    func sendFile(url: URL, on connection: NWConnection) {
        guard let handle = try? FileHandle(forReadingFrom: url),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            connection.send(content: Framing.frame(Data()), completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        var length = UInt64(size).bigEndian
        connection.send(content: Data(bytes: &length, count: 8), completion: .contentProcessed { _ in })
        func next() {
            let chunk = (try? handle.read(upToCount: 1 << 20)) ?? nil
            guard let chunk, !chunk.isEmpty else {
                try? handle.close()
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            // REM  E-007: count each piece as it leaves (Throughput.swift).
            connection.send(content: chunk, completion: .contentProcessed { [count = chunk.count] error in
                if error != nil { try? handle.close(); connection.cancel() } else { Throughput.shared.add(count); next() }
            })
        }
        next()
    }

    // MARK: Serving it on the home network

    /// Announces "_lyceum._tcp". Each connection sends one request (framed JSON); the Mac applies it and answers with
    /// the whole cache, framed — so a phone that made a change sees the result at once.
    /// This Mac ticked or unticked as a server (N20): offered to devices, or not.
    func servingChanged() {
        if LibraryPartner.shared.thisMacServes { announce() } else { listener?.cancel(); listener = nil; isServing = false }
    }

    /// A Mac with no library folder of its own (N20): it shows — and, if ticked as a server, serves — the servers' slices.
    func startWithoutLibrary(store: LibraryStore, report: @escaping (String) -> Void) {
        guard running == nil, ownSnapshot == nil || ownSnapshot?.root.fileCount == 0 else { return }
        self.store = store
        self.report = report
        var own = LibrarySnapshot(made: .now, macName: Host.current().localizedName ?? "Mac", root: CachedFolder(name: "Lyceum"), playlists: nil)
        own.serverBuild = "\(BuildStamp.number) · \(BuildStamp.commit)"
        own.deleteInstantly = UserDefaults.standard.bool(forKey: "instantDelete")
        own.claimsMaster = LibraryPartner.shared.thisMacIsMaster ? true : nil
        ownSnapshot = own
        ownPayload = (try? LibraryCache.encoder.encode(own)) ?? Data()
        LibraryPartner.shared.start()
        republishMerged()
        if LibraryPartner.shared.thisMacServes { announce() }
    }

    private func announce() {
        guard listener == nil, let listener = try? NWListener(using: .tcp) else { return }
        listener.service = NWListener.Service(name: Host.current().localizedName, type: LibraryCache.serviceType)
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated { LibraryCatalog.shared.serve(connection) }
        }
        listener.start(queue: .main)
        self.listener = listener
        isServing = true
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .main)
        if case .hostPort(let host, _) = connection.endpoint {
            lastCallerAddress = "\(host)".components(separatedBy: "%").first
        }
        lastCallAt = Date()
        // REM  ONE PORT, TWO KINDS OF CALLER: a request starting "GET " / "HEAD" is a video player streaming a file (platforms
        // REM  N05, MediaStreaming below); anything else is the library exchange — an 8-byte length, then a request.
        connection.receive(minimumIncompleteLength: 8, maximumLength: 8) { first, _, _, _ in
            guard let first, first.count == 8 else { connection.cancel(); return }
            if first.starts(with: Data("GET ".utf8)) || first.starts(with: Data("HEAD".utf8)) {
                DispatchQueue.main.async { MainActor.assumeIsolated { LibraryCatalog.shared.streamHTTP(connection, first: first) } }
                return
            }
            Framing.readBody(connection, length: Framing.length(first)) { data in
                LibraryCatalog.shared.answer(connection, data)
            }
        }
    }

    nonisolated private func answer(_ connection: NWConnection, _ data: Data?) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                LibraryCatalog.shared.answerOnMain(connection, data)
            }
        }
    }

    private func answerOnMain(_ connection: NWConnection, _ data: Data?) {
        if let data, let request = try? LibraryCache.decoder.decode(CacheRequest.self, from: data) {
            noteCaller(connection, request)
            // N16 — the partner mini asks for this Mac's own half only.
            if request.op == .getOwn {
                connection.send(content: Framing.frame(ownPayload), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            if request.op == .takeIn { takeIn(request, on: connection); return }
            if request.op == .marksPatch { receivePatch(request, on: connection); return }
            if [.importRegister, .importList, .importHold].contains(request.op) { receiveImport(request, on: connection); return }
            if [.sendCheck, .sendIn, .sendReplace].contains(request.op) { receiveSend(request, on: connection); return }
            // E-012.1 — a device's music-over-video tags: kept on this Mac, answered with the listing that carries them.
            if request.op == .setPairing {
                if let data = request.picture, let pairing = try? JSONDecoder().decode(MusicPairing.self, from: data) {
                    ScreensaverPairing.shared.replace(pairing)
                }
                connection.send(content: Framing.frame(payload), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            if request.op == .setShown {
                if let path = request.path, let setting = request.picture.flatMap({ try? JSONDecoder().decode(FolderShown.self, from: $0) }),
                   FolderShownStore.shared.take([path: setting]) { shownChanged() }
                connection.send(content: Framing.frame(payload), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            if request.op == .setOrder {
                if let path = request.path, let order = request.picture.flatMap({ try? JSONDecoder().decode(FolderOrder.self, from: $0) }),
                   FolderOrderStore.shared.take([path: order]) { ordersChanged() }
                connection.send(content: Framing.frame(payload), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            if request.op == .restartServer {
                let reply = MorningRestart.restart(askedBy: request.device ?? "a device")
                connection.send(content: Framing.frame((try? JSONEncoder().encode(reply)) ?? Data()), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            if request.op == .refreshSubscriptions {
                Task { @MainActor in
                    _ = await refreshSubscriptions(device: request.device)
                    connection.send(content: Framing.frame(payload), completion: .contentProcessed { _ in connection.cancel() })
                }
                return
            }
            if request.op == .addPodcast || request.op == .removePodcast {
                Task { @MainActor in
                    if let show = request.picture.flatMap({ try? JSONDecoder().decode(PodcastShow.self, from: $0) }) {
                        _ = await changePodcast(request.op, show, device: request.device)
                    }
                    connection.send(content: Framing.frame(payload), completion: .contentProcessed { _ in connection.cancel() })
                }
                return
            }
            if routeToPartner(request, on: connection) { return }
            if request.op == .file { sendFile(request.path, on: connection); return }
            if [.setTags, .trash, .renameFolder, .playlistFromFolder, .renameFile, .newFolder, .moveItem].contains(request.op) {
                Task { @MainActor in
                    await carryOut(request)
                    connection.send(content: Framing.frame(answerPayload), completion: .contentProcessed { _ in connection.cancel() })
                }
                return
            }
            apply(request)
        }
        connection.send(content: Framing.frame(answerPayload), completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: Streaming a file to a video player (platforms N05)

    // REM  The iPad Theater, the iPhone player and the Apple TV play straight from the Mac: AVPlayer asks for
    // REM  http://<mac>:<port>/media/<library path> with "Range" headers, and gets just those bytes back (206) — that is
    // REM  how it starts quickly and skips around. Only files inside the library; one response per connection.
    private func streamHTTP(_ connection: NWConnection, first: Data) {
        // Counted while open, for the menu-bar status and the Network window (by caller).
        activeStreams += 1
        var address: String?
        if case .hostPort(let host, _) = connection.endpoint { address = "\(host)".components(separatedBy: "%").first }
        if let address { streamsByAddress[address, default: 0] += 1 }
        // REM  E-009: a stream opened counts as the device being seen, under the name that address last used.
        if let address, let name = clientName(at: address) { DeviceSessions.shared.streamOpened(name) }
        connection.stateUpdateHandler = { state in
            switch state {
            case .cancelled, .failed:
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let catalog = LibraryCatalog.shared
                        catalog.activeStreams = max(0, catalog.activeStreams - 1)
                        if let address { catalog.streamsByAddress[address] = max(0, (catalog.streamsByAddress[address] ?? 1) - 1) }
                    }
                }
            default: break
            }
        }
        var header = first
        func readHeader() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { chunk, _, complete, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let chunk { header.append(chunk) }
                        if let end = header.range(of: Data("\r\n\r\n".utf8)) {
                            LibraryCatalog.shared.respond(connection, String(decoding: header[..<end.lowerBound], as: UTF8.self))
                        } else if complete || header.count > 65536 {
                            connection.cancel()
                        } else { readHeader() }
                    }
                }
            }
        }
        readHeader()
    }

    /// Takes back the "stream open" count streamHTTP added, for a request that isn't a video.
    private func uncount(_ connection: NWConnection) {
        connection.stateUpdateHandler = nil
        activeStreams = max(0, activeStreams - 1)
        if case .hostPort(let host, _) = connection.endpoint, let address = "\(host)".components(separatedBy: "%").first {
            streamsByAddress[address] = max(0, (streamsByAddress[address] ?? 1) - 1)
            if streamsByAddress[address] == 0 { streamsByAddress[address] = nil }
        }
    }

    /// A smart TV asking for a file through DLNA (DLNAServer.swift) — the same streaming, plus the DLNA headers.
    func streamForDLNA(_ connection: NWConnection, request: String) {
        activeStreams += 1
        connection.stateUpdateHandler = { state in
            if case .cancelled = state { DispatchQueue.main.async { MainActor.assumeIsolated { LibraryCatalog.shared.activeStreams = max(0, LibraryCatalog.shared.activeStreams - 1) } } }
        }
        respond(connection, request, dlna: true)
    }

    private func respond(_ connection: NWConnection, _ request: String, dlna: Bool = false) {
        let lines = request.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        func fail(_ status: String) {
            let reply = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
        // REM  NOT A VIDEO — /log, /now and /status arrive on the streaming path and were counted as a video playing while
        // REM  open, which also made the 5 AM check see "a video is playing" (found 2026-11-09 via /status). Uncounted here.
        if !dlna, parts.count >= 2, ["/log?", "/now?", "/status", "/restart"].contains(where: { parts[1].hasPrefix($0) }) { uncount(connection) }
        // REM  /log — A DEVICE'S PLAYBACK EVENT for the Playback Log (PlaybackLog.swift, his "yes build the playback log on
        // REM  lab b", 2026-11-09). Kept on this Mac; answered with no body.
        if parts.count >= 2, parts[1].hasPrefix("/log?") {
            guard let line = PlaybackLog.line(fromQuery: String(parts[1].dropFirst("/log?".count))) else { fail("400 Bad Request"); return }
            PlaybackLog.shared.add(line)
            fail("204 No Content")
            return
        }
        // REM  /now — A DEVICE'S 5-SECOND "WHAT'S PLAYING" REPORT (NowPlaying.swift, his "yes build the tv status too", 11-09).
        if parts.count >= 2, parts[1].hasPrefix("/now?") {
            fail(NowPlayingBoard.take(query: String(parts[1].dropFirst("/now?".count))) ? "204 No Content" : "400 Bad Request")
            return
        }
        // REM  /status — EVERYTHING THIS MAC KNOWS, as JSON, read-only (StatusReport.swift, his "yes build the status address",
        // REM  2026-11-09). For Claude to read with no screen and no clicks.
        if parts.count >= 2, parts[1] == "/status" || parts[1].hasPrefix("/status?") {
            let query = parts[1].split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init)
            let body = StatusReport.json(query: query)
            let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        // REM  /restart — THE TERMINAL HALF OF RESTART SERVER (line 044, Scripts/restart-server.sh). Only from this Mac itself,
        // REM  and only with its own header, which a web page can't send here.
        if parts.count >= 2, parts[1] == "/restart" {
            var here = false
            if case .hostPort(let host, _) = connection.endpoint { here = ["127.0.0.1", "::1"].contains("\(host)".components(separatedBy: "%").first ?? "") }
            guard here, lines.contains(where: { $0.lowercased() == "mediaworks: restart" }) else { fail("403 Forbidden"); return }
            let body = Data((MorningRestart.restart(askedBy: "Terminal").sentence).utf8)
            let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        // I01a — a file this Mac's Import Drive is handing to the partner, at its one-time address.
        if parts.count >= 2, parts[1].hasPrefix("/outbox/"), let url = outbox[String(parts[1].dropFirst("/outbox/".count))] {
            serveOutbox(connection, url: url, lines: lines)
            return
        }
        // REM  /art/ — THE FULL-SIZE EMBEDDED PICTURE for the info card. His report 2026-10-27: "the album art is fuzzy" on
        // REM  the Apple TV. The cache carries only the 96 px row icon (Columns.swift), and the card stretched it across half
        // REM  a 4K screen. The card now asks for the picture itself, as it is in the file; a file this Mac does not hold
        // REM  answers 404 and the card keeps the icon.
        if parts.count >= 2, parts[1].hasPrefix("/art/"),
           let wanted = String(parts[1].dropFirst("/art/".count)).removingPercentEncoding {
            guard let url = libraryFile(wanted), FileManager.default.fileExists(atPath: url.path) else { fail("404 Not Found"); return }
            Task {
                guard let art = await Self.artworkOrFrame(of: url) else { fail("404 Not Found"); return }
                let head = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \(art.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + art, contentContext: .finalMessage, isComplete: true,
                                completion: .contentProcessed { _ in connection.cancel() })
            }
            return
        }
        // REM  E-013 — /which and /live/: a file above 1080p, converted live to a smaller size, in memory only
        // REM  (LiveConvert.swift). Same rules as /media/: only this Mac's own files, and unchecked = not streamed (PL9).
        if !dlna, parts.count >= 2, parts[1].hasPrefix("/which?") || parts[1].hasPrefix("/live/") || parts[1].hasPrefix("/area?") {
            if parts[1].hasPrefix("/which?") || parts[1].hasPrefix("/area?") { uncount(connection) }
            LiveConvert.shared.answer(connection, target: String(parts[1]), isHead: parts[0] == "HEAD") { path in
                guard !self.unchecked.contains(path), let url = self.libraryFile(path),
                      FileManager.default.fileExists(atPath: url.path) else { return nil }
                return url
            }
            return
        }
        // N16 — a file the partner mini holds: served here through the buffer (N17).
        if parts.count >= 2, parts[1].hasPrefix("/media/"),
           let wanted = String(parts[1].dropFirst("/media/".count)).removingPercentEncoding,
           libraryFile(wanted).map({ !FileManager.default.fileExists(atPath: $0.path) }) ?? true,
           let file = snapshot?.file(at: wanted), file.host != nil {
            servePartner(connection, path: wanted, file: file, lines: lines, isHead: parts[0] == "HEAD", dlna: dlna)
            return
        }
        // REM  /preview/ — the same bytes for Commander on another Mac, WHATEVER THE CHECKMARK: maintenance has to hear an
        // REM  unchecked file (his "commander panes have mini players and quicklooks", 2026-10-17). Only for the servers
        // REM  and devices he approved; phones and TVs keep /media/, where unchecked = not streamed (PL9).
        var preview = false
        if parts.count >= 2, parts[1].hasPrefix("/preview/") {
            var caller: String?
            if case .hostPort(let host, _) = connection.endpoint { caller = "\(host)".components(separatedBy: "%").first }
            guard let caller, previewAllowed(caller) else {
                if let caller, let name = clientName(at: caller) { SendApprovals.shared.asked(name) }
                fail("403 Forbidden"); return
            }
            preview = true
        }
        let prefix = preview ? "/preview/" : "/media/"
        guard parts.count >= 2, parts[1].hasPrefix(prefix),
              let path = String(parts[1].dropFirst(prefix.count)).removingPercentEncoding,
              let url = libraryFile(path),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else { fail("404 Not Found"); return }
        // REM  UNCHECKED = NOT SYNCHRONIZED = NOT STREAMED — his rule, 2026-10-10 (PL9): "the apple tv does not physically
        // REM  synchronize media only streaming and if you cant stream an unchecked file then it is 'not synchronized'."
        guard preview || !unchecked.contains(path) else { fail("403 Forbidden"); return }
        guard let handle = try? FileHandle(forReadingFrom: url) else { fail("404 Not Found"); return }
        var start = 0, end = size - 1, partial = false
        if let range = lines.first(where: { $0.lowercased().hasPrefix("range:") }),
           let spec = range.split(separator: "=").last {
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
            if let a = Int(bounds.first ?? "") { start = a }
            if bounds.count > 1, let b = Int(bounds[1]) { end = min(b, size - 1) }
            partial = true
        }
        guard start <= end, start < size else { try? handle.close(); fail("416 Range Not Satisfiable"); return }
        let type = DLNAContent.mime(url.lastPathComponent) ?? "video/mp4"
        var head = partial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: \(type)\r\nAccept-Ranges: bytes\r\nContent-Length: \(end - start + 1)\r\n"
        if partial { head += "Content-Range: bytes \(start)-\(end)/\(size)\r\n" }
        // REM  Samsung and LG TVs will not play — or will not seek — without these two (DLNA 1.5).
        if dlna { head += "transferMode.dlna.org: Streaming\r\ncontentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n" }
        head += "Connection: close\r\n\r\n"
        let isHead = parts[0] == "HEAD"
        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        guard !isHead else {
            try? handle.close()
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        try? handle.seek(toOffset: UInt64(start))
        var left = end - start + 1
        func next() {
            guard left > 0, let chunk = try? handle.read(upToCount: min(1 << 20, left)), !chunk.isEmpty else {
                try? handle.close()
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            left -= chunk.count
            // REM  E-007: count each piece as it leaves (Throughput.swift).
            connection.send(content: chunk, completion: .contentProcessed { [count = chunk.count] error in
                if error != nil { try? handle.close(); connection.cancel() } else { Throughput.shared.add(count); next() }
            })
        }
        next()
    }
}

extension LibraryCatalog {
    /// The picture embedded in a media file, untouched — the bytes the file carries.
    nonisolated static func artwork(of url: URL) async -> Data? {
        if MKVPicture.isMKV(url) { return MKVPicture.read(url) }
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork) {
            if let data = try? await item.load(.dataValue), !data.isEmpty { return data }
        }
        return nil
    }

    /// The file's own picture, or else a frame from the video (VideoFrame.swift) — what /art/ answers with.
    nonisolated static func artworkOrFrame(of url: URL) async -> Data? {
        if let art = await artwork(of: url) { return art }
        guard let frame = await VideoFrame.grab(url, maxPixel: 1920) else { return nil }
        return VideoFrame.data(frame, png: false)
    }
}

// MARK: - The partner mini's files (N16, N17)

extension LibraryCatalog {
    /// Whether a device's request is about the partner's file or playlist — passed on to the partner, or to both.
    /// Returns true when it has answered the device itself.
    fileprivate func routeToPartner(_ request: CacheRequest, on connection: NWConnection) -> Bool {
        let partner = LibraryPartner.shared
        // With a master, every Mac keeps the whole library's marks — a mark is changed here and goes out from here.
        if partner.masterMode && Self.markOps.contains(request.op) { return false }
        guard !partner.servers.isEmpty, let path = request.path else { return false }
        let host = snapshot?.file(at: path)?.host
        let isPartnerFile: Bool = {
            let local = libraryFile(path).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            return !local && snapshot?.file(at: path)?.host != nil
        }()
        func answer() { connection.send(content: Framing.frame(answerPayload), completion: .contentProcessed { _ in connection.cancel() }) }
        switch request.op {
        case .check, .uncheck, .thumbsUp, .thumbsDown, .unthumb, .setTags, .trash:
            // REM  LINE 052 — A FOLDER TO THE TRASH goes to every server holding part of it (a folder can have a half on each).
            // REM  This Mac trashes its own part, if it has one, and answers; a server that refuses is in the device's next answer.
            if request.op == .trash, snapshot?.file(at: path) == nil, snapshot?.folder(at: path) != nil {
                let holders = partner.slices.filter { $0.name != partner.me && $0.snapshot.folder(at: path) != nil }.map(\.name)
                guard !holders.isEmpty else { return false }
                Task {
                    for holder in holders { noteRefusal(of: request, from: holder, await partner.ask(request, to: holder)) }
                    await partner.refresh()
                }
                return false
            }
            guard isPartnerFile else { return false }
            // Shown at once in the answer; the partner's own copy follows from its answer.
            if let current = snapshot { snapshot = current.applying(request) }
            guard let host else { return false }
            Task {
                let reply = await partner.ask(request, to: host)
                if request.op == .trash { noteRefusal(of: request, from: host, reply) }
                await partner.refresh()
                answer()
            }
            return true
        case .file:
            guard isPartnerFile, let host, let size = snapshot?.file(at: path)?.size else { return false }
            // A device's synced copy of a partner file goes out of the buffer once the buffer copy is whole.
            Task {
                guard let copy = await PartnerBuffer.shared.copy(path, size: size, from: host) else {
                    report("A device asked for “\((path as NSString).lastPathComponent)” — no room in the buffer; it will ask again.")
                    connection.send(content: Framing.frame(Data()), completion: .contentProcessed { _ in connection.cancel() }); return
                }
                var waited = 0
                while !copy.complete(), waited < 3600 { try? await Task.sleep(for: .seconds(1)); waited += 1 }
                if copy.complete() { sendFile(url: copy.url, on: connection) }
                else { connection.send(content: Framing.frame(Data()), completion: .contentProcessed { _ in connection.cancel() }) }
            }
            return true
        case .moveItem:
            // REM  A MOVE GOES TO THE SERVER HOLDING THE FILE, as a delete does. Before 2026-12-07 it was tried here, where the
            // REM  file is not, and failed. The device waits 5 seconds at most: between servers a big video takes a while to copy.
            // REM  A move that fails after that is in the device's next answer, within a minute (line 031).
            guard isPartnerFile, let host else { return false }
            if let current = snapshot {
                let changed = current.applying(request)
                snapshot = changed
                if let data = try? LibraryCache.encoder.encode(changed) { payload = data }
            }
            let once = OnceFlag()
            Task {
                let reply = await partner.ask(request, to: host, timeout: 3600)
                if reply == nil { report("“\((path as NSString).lastPathComponent)” may not have moved — \(host) did not respond") }
                noteRefusal(of: request, from: host, reply)
                await partner.refresh()
                if once.first() { answer() }
            }
            Task {
                try? await Task.sleep(for: .seconds(5))
                if once.first() { answer() }
            }
            return true
        case .renamePlaylist, .checkAll, .uncheckAll, .deletePlaylist, .checkFolder, .uncheckFolder:
            // A playlist or a folder can hold files from both minis — each does its own part.
            Task { for name in partner.servers { _ = await partner.ask(request, to: name) }; await partner.refresh() }
            return false
        case .addToPlaylist, .removeFromPlaylist:
            guard let name = request.playlist, playlists[name] == nil,
                  let holder = partner.slices.first(where: { $0.snapshot.playlists?[name] != nil })?.name else { return false }
            Task { _ = await partner.ask(request, to: holder); await partner.refresh(); answer() }
            return true
        default:
            return false
        }
    }

    /// Line 031: what the server holding the file said about a delete or move passed on to it.
    private func noteRefusal(of request: CacheRequest, from host: String, _ reply: Data?) {
        guard let reply, let listing = try? LibraryCache.decoder.decode(LibrarySnapshot.self, from: reply) else {
            refuse(request, "“\(host)”, which holds it, did not respond")
            return
        }
        if let why = listing.refusal(of: request) { refuse(request, why) }
    }

    /// Streams a partner file: from the buffer copy as it fills, or straight from the partner when the guard says no room
    /// or the player jumps past what has arrived.
    fileprivate func servePartner(_ connection: NWConnection, path: String, file: CachedFile, lines: [String], isHead: Bool, dlna: Bool) {
        func fail(_ status: String) {
            connection.send(content: Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8),
                            completion: .contentProcessed { _ in connection.cancel() })
        }
        guard file.isChecked else { fail("403 Forbidden"); return }
        guard let total = file.size, total > 0 else { fail("404 Not Found"); return }
        var start: Int64 = 0, end = total - 1, partial = false
        if let range = lines.first(where: { $0.lowercased().hasPrefix("range:") }), let spec = range.split(separator: "=").last {
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
            if let a = Int64(bounds.first ?? "") { start = a }
            if bounds.count > 1, let b = Int64(bounds[1]) { end = min(b, total - 1) }
            partial = true
        }
        guard start <= end, start < total else { fail("416 Range Not Satisfiable"); return }
        var head = partial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: \(DLNAContent.mime(path) ?? "video/mp4")\r\nAccept-Ranges: bytes\r\nContent-Length: \(end - start + 1)\r\n"
        if partial { head += "Content-Range: bytes \(start)-\(end)/\(total)\r\n" }
        if dlna { head += "transferMode.dlna.org: Streaming\r\ncontentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n" }
        head += "Connection: close\r\n\r\n"
        Task {
            let host = file.host ?? ""
            let copy = isHead ? nil : await PartnerBuffer.shared.copy(path, size: total, from: host)
            connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            if isHead {
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            // No room (N19), or a jump well past what has arrived: straight from the partner.
            if copy == nil || (!copy!.complete() && start > copy!.have() + (8 << 20)) {
                guard let source = await LibraryPartner.shared.mediaURL(path, on: host) else { connection.cancel(); return }
                RangeRelay(connection).start(source, from: start, to: end)
                return
            }
            guard let copy, let handle = try? FileHandle(forReadingFrom: copy.url) else { connection.cancel(); return }
            defer { try? handle.close() }
            var offset = start
            var idle = 0
            while offset <= end {
                let available = copy.complete() ? total : copy.have()
                if available > offset {
                    try? handle.seek(toOffset: UInt64(offset))
                    let count = Int(min(Int64(1 << 20), available - offset, end + 1 - offset))
                    guard let chunk = try? handle.read(upToCount: count), !chunk.isEmpty else { break }
                    let ok = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                        connection.send(content: chunk, completion: .contentProcessed { done.resume(returning: $0 == nil) })
                    }
                    guard ok else { connection.cancel(); return }
                    Throughput.shared.add(chunk.count)   // E-007
                    offset += Int64(chunk.count); idle = 0
                } else {
                    // Waiting on the copy — a minute without a byte and the copy has stalled.
                    idle += 1
                    if idle > 600 { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

// MARK: - The Import Drive across two minis (I01a)

extension LibraryCatalog {
    /// This Mac's address and port for the partner to download from.
    var ownBase: String? {
        guard let port = listenerPort, let ip = DLNAServer.localAddress() else { return nil }
        return "http://\(ip):\(port)"
    }

    /// Offers a file at a one-time address; withdrawn with `withdraw`.
    func offer(_ url: URL) -> String { let token = UUID().uuidString; outbox[token] = url; return token }
    func withdraw(_ token: String) { outbox[token] = nil }

    /// Send to Server: the sending Mac's private listener hands an /outbox/ request here (SendToServer.swift).
    func serveOutboxRequest(_ connection: NWConnection, header: String) {
        let lines = header.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2, parts[1].hasPrefix("/outbox/"), let url = outbox[String(parts[1].dropFirst("/outbox/".count))] else {
            connection.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        serveOutbox(connection, url: url, lines: lines)
    }

    /// Adds library-relative paths (this Mac's or the partner's) to a playlist, making it if new.
    func addToPlaylist(_ name: String, paths: [String]) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard Self.validName(name) else { return }
        var list = playlists[name] ?? []
        for p in paths where !list.contains(p) { list.append(p) }
        guard list != (playlists[name] ?? []) else { return }
        playlists[name] = list
        saveMarksAndPublish()
    }

    fileprivate func serveOutbox(_ connection: NWConnection, url: URL, lines: [String]) {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, let handle = try? FileHandle(forReadingFrom: url) else {
            connection.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        let head = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \(size)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        func next() {
            guard let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty else {
                try? handle.close()
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            // REM  E-007: count each piece as it leaves (Throughput.swift).
            connection.send(content: chunk, completion: .contentProcessed { [count = chunk.count] error in
                if error != nil { try? handle.close(); connection.cancel() } else { Throughput.shared.add(count); next() }
            })
        }
        next()
    }

    /// The partner's Import Drive handing a file to this Mac: downloaded into place, never overwriting — the same file is a
    /// duplicate; same name, different file → the bigger is kept and the smaller goes to the Trash (020).
    fileprivate func takeIn(_ request: CacheRequest, on connection: NWConnection) {
        func reply(_ problem: String?) {
            let body = (try? JSONSerialization.data(withJSONObject: ["ok": problem == nil, "problem": problem ?? ""])) ?? Data()
            connection.send(content: Framing.frame(body), completion: .contentProcessed { _ in connection.cancel() })
        }
        guard let path = request.path, let address = request.newName, let source = URL(string: address),
              let target = libraryFile(path), let store else { reply("Not a place in this library."); return }
        // Only from the partner, and only from the partner's own address.
        var caller: String?
        if case .hostPort(let host, _) = connection.endpoint { caller = "\(host)".components(separatedBy: "%").first }
        Task {
            guard let sourceHost = source.host(), await LibraryPartner.shared.isServerAddress(sourceHost),
                  let caller, await LibraryPartner.shared.isServerAddress(caller) else {
                reply("This Mac only takes files from the Macs ticked as its servers."); return
            }
            do {
                let (temp, response) = try await URLSession.shared.download(from: source)
                let expected = response.expectedContentLength
                if expected > 0, FileJob.size(temp) != expected { try? FileManager.default.removeItem(at: temp); reply("The file arrived incomplete."); return }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) {
                    if LibraryIntake.sameBytes(temp, target) || FileJob.size(temp) <= FileJob.size(target) {
                        try? FileManager.default.removeItem(at: temp)       // the library already has it, or a bigger one
                        reply(nil); return
                    }
                    if let trash = store.trashFolder, let root = running { _ = try LibraryStore.moveToTrash([target], libraryRoot: root, trash: trash) }
                }
                try FileManager.default.moveItem(at: temp, to: target)
                store.journal("taken in from the partner's Import Drive", from: source, to: target)
                report("Took in “\(target.lastPathComponent)” from the partner's Import Drive")
                await rescan()
                reply(nil)
            } catch {
                reply(error.localizedDescription)
            }
        }
    }
}

// MARK: - Send to Server, the receiving end (SendToServer.swift)

extension LibraryCatalog {
    // REM  HIS ASK, 2026-10-17: "i want the app to take the queued media files i select on my macbook and have media works
    // REM  transfer them to the designated servers remote library so all the imported songs get processed and filed away".
    // REM  A file comes in only from a Mac he approved here, and only downloaded from THAT Mac's own address — never from an
    // REM  address someone else names. It lands in this Mac's Import Drive, and intake files it by its tags as usual.
    fileprivate func receiveSend(_ request: CacheRequest, on connection: NWConnection) {
        func reply(_ fields: [String: Any]) {
            let body = (try? JSONSerialization.data(withJSONObject: fields)) ?? Data()
            connection.send(content: Framing.frame(body), completion: .contentProcessed { _ in connection.cancel() })
        }
        func fail(_ problem: String) { reply(["ok": false, "problem": problem]) }
        let me = Host.current().localizedName ?? "this Mac"
        guard let sender = request.device, !sender.isEmpty else { fail("The sending Mac did not say who it is."); return }
        guard SendApprovals.shared.isApproved(sender) else {
            SendApprovals.shared.asked(sender)
            fail("Waiting for you to approve “\(sender)” on \(me): Settings → General → Devices That May Send Files.")
            return
        }
        var caller: String?
        if case .hostPort(let host, _) = connection.endpoint { caller = "\(host)".components(separatedBy: "%").first }

        if request.op == .sendCheck {
            guard let url = libraryFile(request.path), FileManager.default.fileExists(atPath: url.path) else {
                fail("\(me) does not hold that file."); return
            }
            Task {
                let digest = await Task.detached { SendHash.sha256(url) }.value
                reply(["ok": true, "sha": digest ?? ""])
            }
            return
        }

        guard let address = request.newName, let source = URL(string: address), let sourceHost = source.host(),
              let caller, sourceHost == caller || caller.hasSuffix(sourceHost) else {
            fail("\(me) only downloads a file from the Mac that is sending it."); return
        }
        let target: URL
        if request.op == .sendReplace {
            guard let place = libraryFile(request.path), FileManager.default.fileExists(atPath: place.path) else {
                fail("\(me) does not hold the file to replace."); return
            }
            target = place
        } else {
            guard let drop = LibraryIntake.shared.drop else { fail("\(me) has no Import Drive chosen (Settings → General)."); return }
            guard let name = request.path.map({ ($0 as NSString).lastPathComponent }), !name.isEmpty else { fail("No file name."); return }
            let folder = drop.appending(path: "Sent from \(sender)", directoryHint: .isDirectory)
            var candidate = folder.appending(path: name)
            var n = 2
            while FileManager.default.fileExists(atPath: candidate.path) {
                let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
                candidate = folder.appending(path: ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
                n += 1
            }
            target = candidate
        }
        Task {
            do {
                let (temp, response) = try await URLSession.shared.download(from: source)
                let expected = response.expectedContentLength
                if expected > 0, LibraryIntake.size(temp) != Int(expected) {
                    try? FileManager.default.removeItem(at: temp); fail("The file arrived incomplete."); return
                }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                // REM  Written under a .partial name and renamed when whole — intake never takes a half-written file.
                let partial = target.appendingPathExtension("partial")
                try? FileManager.default.removeItem(at: partial)
                try FileManager.default.moveItem(at: temp, to: partial)
                if request.op == .sendReplace, let trash = store?.trashFolder, let root = running {
                    _ = try LibraryStore.moveToTrash([target], libraryRoot: root, trash: trash)
                }
                try FileManager.default.moveItem(at: partial, to: target)
                store?.journal(request.op == .sendReplace ? "replaced by Send to Server from \(sender)" : "sent from \(sender)",
                               from: source, to: target)
                report("Received “\(target.lastPathComponent)” from \(sender)")
                if request.op == .sendReplace { await rescan() }
                reply(["ok": true])
            } catch {
                fail(error.localizedDescription)
            }
        }
    }
}

// MARK: - The master (his design, 2026-10-17 — see LibraryPartner)

extension LibraryCatalog {
    static let markOps: Set<CacheRequest.Op> = [.check, .uncheck, .thumbsUp, .thumbsDown, .unthumb, .renamePlaylist, .checkAll,
                                                 .addToPlaylist, .removeFromPlaylist, .deletePlaylist, .uncheckAll,
                                                 .checkFolder, .uncheckFolder, .playlistFromFolder]

    /// Every file's checkmark from a set of unchecked paths.
    static func marking(_ folder: CachedFolder, _ path: String, _ unchecked: Set<String>) -> CachedFolder {
        var folder = folder
        folder.files = folder.files.map { file in
            var file = file
            file.checked = unchecked.contains(path.isEmpty ? file.name : path + "/" + file.name) ? false : nil
            return file
        }
        folder.folders = folder.folders.map { marking($0, path.isEmpty ? $0.name : path + "/" + $0.name, unchecked) }
        return folder
    }

    /// Every unchecked file in a listing, by path.
    static func uncheckedPaths(_ folder: CachedFolder, _ path: String = "") -> Set<String> {
        var out = Set(folder.files.filter { $0.checked == false }.map { path.isEmpty ? $0.name : path + "/" + $0.name })
        for sub in folder.folders { out.formUnion(uncheckedPaths(sub, path.isEmpty ? sub.name : path + "/" + sub.name)) }
        return out
    }

    /// A copy of this Mac's own marks file, before anything about the master touches them.
    private func backUpMarks(_ why: String) {
        let stamp = Date.now.formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
        let copy = Self.marksURL.deletingLastPathComponent().appending(path: "Marks.before-\(why)-\(stamp).json")
        try? FileManager.default.copyItem(at: Self.marksURL, to: copy)
    }

    /// The first time this Mac follows a master: its own marks are backed up, and changes are measured from here on.
    func startFollowing() {
        backUpMarks("following")
        followedMarks = (unchecked, playlists)
    }

    /// The master's orders taken in: its marks for every file it knows, this Mac's own for files it does not know yet,
    /// then this Mac's changes still waiting for the master laid back on top. Nothing waiting is lost.
    func adoptOrders(_ orders: LibrarySnapshot, waiting: [MarksPatch]) {
        guard LibraryPartner.shared.following else { return }
        var u = Self.uncheckedPaths(orders.root)
        u.formUnion(unchecked.filter { orders.file(at: $0) == nil })
        var p = orders.playlists ?? [:]
        for patch in waiting { patch.apply(unchecked: &u, playlists: &p) }
        guard u != unchecked || p != playlists || followedMarks == nil else { return }
        unchecked = u
        playlists = p
        followedMarks = (u, p)
        marksVersion += 1
        if let lastFound { publish(lastFound) } else { republishMerged() }
    }

    /// Another Mac's change. The master saves it to its own files; a follower lays it on its copy without sending it on.
    fileprivate func receivePatch(_ request: CacheRequest, on connection: NWConnection) {
        let partner = LibraryPartner.shared
        if partner.masterMode, let data = request.picture, let patch = try? JSONDecoder().decode(MarksPatch.self, from: data) {
            patch.apply(unchecked: &unchecked, playlists: &playlists)
            if partner.following {
                followedMarks = (unchecked, playlists)
                marksVersion += 1
                if let lastFound { publish(lastFound) } else { republishMerged() }
            } else {
                saveMarksAndPublish()
            }
        }
        connection.send(content: Framing.frame(payload), completion: .contentProcessed { _ in connection.cancel() })
    }

    /// Ticked as the master: its own marks are backed up, then the other servers' marks are merged in.
    func becomeMaster() {
        backUpMarks("master")
        followedMarks = nil
        mergeFromServers()
        saveMarksAndPublish()
    }

    // REM  MERGING ONLY ADDS — a file unchecked on any server stays unchecked; every playlist entry is kept. Once per server,
    // REM  the first time the master hears it, so a server that was off at the time is merged when it comes back.
    func mergeFromServers() {
        guard LibraryPartner.shared.isMasterHere else { return }
        var done = Set(UserDefaults.standard.stringArray(forKey: "masterMergedFrom") ?? [])
        var changed = false
        for (name, slice) in LibraryPartner.shared.slices where !done.contains(name) {
            let before = (unchecked, playlists)
            unchecked.formUnion(Self.uncheckedPaths(slice.root))
            for (list, paths) in slice.playlists ?? [:] {
                var mine = playlists[list] ?? []
                for path in paths where !mine.contains(path) { mine.append(path) }
                playlists[list] = mine
            }
            if before.0 != unchecked || before.1 != playlists { changed = true; report("Master: took in \(name)'s checkmarks and playlists") }
            done.insert(name)
        }
        UserDefaults.standard.set(Array(done), forKey: "masterMergedFrom")
        if changed { saveMarksAndPublish() }
    }

    /// The master ticked or unticked: this Mac's own listing says so.
    func masterChanged() {
        if let lastFound { publish(lastFound) }
        else if var own = ownSnapshot {
            own.claimsMaster = LibraryPartner.shared.thisMacIsMaster ? true : nil
            ownSnapshot = own
            ownPayload = (try? LibraryCache.encoder.encode(own)) ?? Data()
            republishMerged()
        }
    }

    /// Back to this Mac's own marks, exactly as its files on disk hold them.
    func reloadOwnMarks() {
        followedMarks = nil
        if let data = try? Data(contentsOf: Self.marksURL), let marks = try? LibraryCache.decoder.decode(Marks.self, from: data) {
            unchecked = marks.unchecked
            playlists = marks.playlists
        }
        loadPlaylistFiles()
        marksVersion += 1
        if let lastFound { publish(lastFound) } else { republishMerged() }
    }
}

// MARK: - Imports through the master (ImportJobs.swift)

extension LibraryCatalog {
    func importReport(_ line: String) { report(line) }

    // REM  The master holds the list; any other server passes the request on to it, so an iPhone talking to Lab B and a
    // REM  MacBook talking to Lab A see the same list. With no master decided, the server asked keeps the list itself.
    fileprivate func receiveImport(_ request: CacheRequest, on connection: NWConnection) {
        func reply(_ r: ImportReply) {
            connection.send(content: Framing.frame((try? JSONEncoder().encode(r)) ?? Data()), completion: .contentProcessed { _ in connection.cancel() })
        }
        let partner = LibraryPartner.shared
        if let master = partner.decidedMaster, master != partner.me {
            Task {
                if let data = await partner.ask(request, to: master, timeout: 30) {
                    connection.send(content: Framing.frame(data), completion: .contentProcessed { _ in connection.cancel() })
                } else {
                    reply(ImportReply(ok: false, problem: "\(master), the master, is not responding — nothing is deleted until it does."))
                }
            }
            return
        }
        let me = partner.me
        guard let sender = request.device, !sender.isEmpty else { reply(ImportReply(ok: false, problem: "The device did not say who it is.")); return }
        guard SendApprovals.shared.isApproved(sender) else {
            SendApprovals.shared.asked(sender)
            reply(ImportReply(ok: false, problem: "Waiting for you to approve “\(sender)” on \(me): Settings → General → Devices That May Send Files."))
            return
        }
        let desk = ImportMaster.shared
        switch request.op {
        case .importRegister:
            guard let data = request.picture, let jobs = try? JSONDecoder().decode([ImportJob].self, from: data) else {
                reply(ImportReply(ok: false, problem: "The list of files could not be read.")); return
            }
            guard LibraryIntake.shared.drop != nil else { reply(ImportReply(ok: false, problem: "\(me) has no Import Drive chosen (Settings → General).")); return }
            desk.register(jobs)
            reply(ImportReply(ok: true, jobs: desk.jobs))
        case .importHold:
            if let id = request.path { desk.hold(id, by: sender) }
            reply(ImportReply(ok: true, jobs: desk.jobs))
        default:
            reply(ImportReply(ok: true, jobs: desk.jobs))
        }
    }
}

// MARK: - Callers by name (NetworkView.swift)

extension LibraryCatalog {
    fileprivate func noteCaller(_ connection: NWConnection, _ request: CacheRequest) {
        var address: String?
        if case .hostPort(let host, _) = connection.endpoint { address = "\(host)".components(separatedBy: "%").first }
        // REM  THE BUILD COUNTS EVEN WITHOUT A NAME — found 2026-11-09 17:5x through the new /status: Lab B's newest-build-seen
        // REM  was still 0 at build 275. Everyday library requests carry the build but no device name, and this used to return
        // REM  before noting the build, so the 5 AM build check (267) and the update band (273) never learned of newer builds.
        if let build = request.build {
            let who = request.device.flatMap { $0.isEmpty ? nil : $0 } ?? clientName(at: address ?? "") ?? address ?? "a device"
            MorningRestart.saw(build: build, on: who)
        }
        guard let name = request.device, !name.isEmpty else { return }
        clients[name] = SeenClient(name: name, address: address, lastSeen: .now, lastWhat: DeviceChangesView.what(request.op))
        DeviceSessions.shared.saw(name)   // E-009
    }

    /// A server ticked here, or a device he approved, calling from this address.
    func previewAllowed(_ address: String) -> Bool {
        if let name = clientName(at: address), SendApprovals.shared.isApproved(name) || LibraryPartner.shared.servers.contains(name) { return true }
        return LibraryPartner.shared.isKnownServerAddress(address)
    }

    /// The name a streaming address last called under, if any.
    func clientName(at address: String) -> String? {
        clients.values.filter { $0.address == address }.max { $0.lastSeen < $1.lastSeen }?.name
    }

    /// This Mac's own top folders — its part of the Lyceum.
    var ownFolders: [String] { ownSnapshot?.root.folders.map(\.name) ?? [] }
    var ownFileCount: Int { ownSnapshot?.root.fileCount ?? 0 }
}

// MARK: - An import into a chosen Lyceum folder (Commander, 2026-10-17)

extension LibraryCatalog {
    /// Puts an arrived file into `folder` (Lyceum-relative): here if this Mac holds that folder's trunk, else handed to the
    /// server that does. Never overwrites — a name already there gets " 2". Nil when it went; otherwise why not.
    func placeImported(_ file: URL, into folder: String, name: String) async -> String? {
        let trunk = folder.split(separator: "/").first.map(String.init) ?? ""
        if let root = running, !trunk.isEmpty, FileManager.default.fileExists(atPath: root.appending(path: trunk).path) {
            let dir = root.appending(path: folder, directoryHint: .isDirectory)
            guard dir.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else { return "Not a place in this library." }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                var target = dir.appending(path: name)
                var n = 2
                while FileManager.default.fileExists(atPath: target.path) {
                    let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
                    target = dir.appending(path: ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
                    n += 1
                }
                try FileManager.default.moveItem(at: file, to: target)
                store?.journal("imported into \(folder)", from: file, to: target)
                await rescan()
                return nil
            } catch { return error.localizedDescription }
        }
        guard let holder = LibraryPartner.shared.server(holding: trunk) else { return "No server holds “\(trunk)”." }
        if let problem = await LibraryPartner.shared.sendIntake(file, to: folder + "/" + name, server: holder) { return problem }
        try? FileManager.default.removeItem(at: file)
        return nil
    }
}

// MARK: - Moving inside the Lyceum (Commander, 2026-10-17)

extension LibraryCatalog {
    /// Moves a file or folder of this server to `destination` (a Lyceum folder): here if this server holds that folder's
    /// trunk; otherwise each file is handed to the server that does, and this server's copy goes to its Lyceum Trash only
    /// once the other server's listing shows the file there (fail-safe). Nil when done; otherwise why not.
    fileprivate func moveInLyceum(_ url: URL, path: String, to destination: String, root: URL, store: LibraryStore) async -> String? {
        let name = url.lastPathComponent
        let trunk = destination.split(separator: "/").first.map(String.init) ?? ""
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
        if !trunk.isEmpty, FileManager.default.fileExists(atPath: root.appending(path: trunk).path) {
            let dir = root.appending(path: destination, directoryHint: .isDirectory)
            let target = dir.appending(path: name, directoryHint: isFolder.boolValue ? .isDirectory : .notDirectory)
            guard target.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else { return "not a place in this library" }
            guard !target.standardizedFileURL.path.hasPrefix(url.standardizedFileURL.path + "/") else { return "a folder cannot go inside itself" }
            guard !FileManager.default.fileExists(atPath: target.path) else { return "“\(name)” is already in “\(destination)”" }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: url, to: target)
            } catch { return error.localizedDescription }
            store.journal("move", from: url, to: target)
            if isFolder.boolValue { folderMoved(from: path, to: destination + "/" + name) } else { filesMoved([(from: url, to: target)]) }
            return nil
        }
        guard let holder = LibraryPartner.shared.server(holding: trunk) else { return "no server holds “\(trunk)”" }
        // Another server: file by file, each one trashed here only after it shows there.
        let files: [URL] = isFolder.boolValue
            ? (FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])?
                .compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true } ?? [])
            : [url]
        let base = url.deletingLastPathComponent().standardizedFileURL.path
        var problems: [String] = []
        for file in files {
            let inner = String(file.standardizedFileURL.path.dropFirst(base.count + 1))
            let there = destination + "/" + inner
            if let problem = await LibraryPartner.shared.sendIntake(file, to: there, server: holder) { problems.append(problem); continue }
            guard let trash = store.trashFolder, (try? LibraryStore.moveToTrash([file], libraryRoot: root, trash: trash)) != nil else {
                problems.append("“\(file.lastPathComponent)” reached \(holder) but the copy here could not go to the Trash"); continue
            }
            if let old = relative(file) { remapMark(old, there) }
        }
        return problems.isEmpty ? nil : problems.prefix(3).joined(separator: "; ")
    }

    /// Checkmark and playlist entries re-pointed from one Lyceum path to another (a file that changed servers).
    fileprivate func remapMark(_ old: String, _ new: String) {
        var changed = false
        if unchecked.remove(old) != nil { unchecked.insert(new); changed = true }
        for (name, list) in playlists where list.contains(old) { playlists[name] = list.map { $0 == old ? new : $0 }; changed = true }
        if changed { saveMarksAndPublish() }
    }
}
#endif
