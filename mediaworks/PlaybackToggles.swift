//
//  PlaybackToggles.swift
//  mediaworks
//
//  Settings → Advanced: two opt-in switches, both Off by default (his yes, Dec 24, 2026).
//  · Uncheck After Playing — a video or song that finishes playing unchecks itself, out of rotation, like a Subscriptions
//    video already does (Amber 05.003). Finished = played into the end credits (Continue Watching's credits rule) for a
//    video, or into the last 10 seconds for a song — the same "played to the end" the watchlists use (A-041).
//  · Thumbs Up When Played 100% — a video or song that plays all the way to its end gets a 👍. Only a true end counts
//    (AVPlayerItemDidPlayToEndTime); skipping, or leaving early, never does. A file already 👍 is left alone, and so is one
//    with a 👎. It only rates: nothing is unchecked or skipped by it, whatever Media File Processing is set to.
//

import SwiftUI
import UniformTypeIdentifiers

enum PlaybackToggles {
    static let uncheckKey = "uncheckAfterPlaying"
    static let thumbsUpKey = "thumbsUpWhenPlayed100"

    static var uncheckAfterPlaying: Bool { UserDefaults.standard.bool(forKey: uncheckKey) }
    static var thumbsUpWhenPlayed100: Bool { UserDefaults.standard.bool(forKey: thumbsUpKey) }

    static let uncheckExplained = "On — any video or song, in any folder, unchecks itself out of rotation once it finishes playing (into the end credits for a video). Subscriptions videos already do this. Off — only Subscriptions videos uncheck when finished."
    static let thumbsUpExplained = "On — a video or song automatically gets a 👍 when it plays all the way to the end. Skipping or leaving early never gives a 👍. Off — 👍 stays something you give yourself."

    /// A video, by its file name (a song or audio podcast is not).
    static func isVideo(_ path: String) -> Bool {
        UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .audio) != true
    }

    /// Finished playing, stopped at `seconds` of `duration`: a video in its end credits, a song in its last 10 seconds.
    static func finished(path: String, seconds: Double, duration: Double) -> Bool {
        guard duration.isFinite, duration > 0, seconds.isFinite else { return false }
        if isVideo(path) { return ContinueList.inCredits(seconds: seconds, length: duration) || seconds > duration - PlayPositions.tail }
        return seconds > duration - PlayPositions.tail
    }

    /// What the rating is now, for deciding whether an automatic 👍 is needed.
    struct Rating { var up: Bool; var down: Bool }

    /// The changes an automatic 👍 makes: none when it is already 👍 or has a 👎; otherwise 👍, then uncheck again when
    /// Uncheck After Playing already took it out of rotation (👍 checks a file).
    static func thumbsUpChanges(rating: Rating, uncheckAgain: Bool) -> [CacheRequest.Op] {
        guard !rating.up, !rating.down else { return [] }
        return uncheckAgain ? [.thumbsUp, .uncheck] : [.thumbsUp]
    }

    /// Files Uncheck After Playing took out of rotation in this play, so a 👍 at the very end leaves them out.
    @MainActor static var uncheckedByFinish: Set<String> = []

    /// A player stopped, paused or left `path` at `seconds` of `duration`.
    @MainActor static func stopped(_ path: String, seconds: Double, duration: Double) {
        guard uncheckAfterPlaying, !path.hasPrefix("/"), finished(path: path, seconds: seconds, duration: duration) else { return }
        if LibraryMarks.uncheckIfChecked(path) { uncheckedByFinish.insert(path) }
    }

    /// `path` played all the way to its end.
    @MainActor static func playedToEnd(_ path: String) {
        defer { uncheckedByFinish.remove(path) }
        guard thumbsUpWhenPlayed100, !path.hasPrefix("/") else { return }
        // Uncheck After Playing may not have heard the stop yet (the player's pause at the end): count it as finished too.
        var out = uncheckedByFinish.contains(path)
        if uncheckAfterPlaying, LibraryMarks.uncheckIfChecked(path) { out = true }
        guard let rating = LibraryMarks.rating(path) else { return }
        for op in thumbsUpChanges(rating: rating, uncheckAgain: out && uncheckAfterPlaying) { LibraryMarks.send(op, path) }
    }

    /// A file played by its address (the Mac's Theater and mini player): its place in the library, or nothing outside it.
    @MainActor static func libraryPath(_ url: URL?) -> String? {
        guard let url else { return nil }
        let key = PlayPositions.key(url)
        return key.hasPrefix("/") ? nil : key
    }
}

/// The library's marks, on the Mac itself or through the Mac from a device.
@MainActor
enum LibraryMarks {
    static func rating(_ path: String) -> PlaybackToggles.Rating? {
        #if os(macOS)
        guard let snapshot = LibraryCatalog.shared.snapshot, snapshot.file(at: path) != nil else { return nil }
        return .init(up: snapshot.isThumbedUp(path), down: snapshot.playlists?[LibraryCache.thumbsDown]?.contains(path) == true)
        #else
        guard let snapshot = MacLibrary.shared?.snapshot, snapshot.file(at: path) != nil else { return nil }
        return .init(up: snapshot.isThumbedUp(path), down: snapshot.playlists?[LibraryCache.thumbsDown]?.contains(path) == true)
        #endif
    }

    /// Unchecks `path` if it is checked now. True when it is unchecked afterward (it was, or this unchecked it).
    static func uncheckIfChecked(_ path: String) -> Bool {
        #if os(macOS)
        guard let file = LibraryCatalog.shared.snapshot?.file(at: path) else { return false }
        if file.isChecked { LibraryCatalog.shared.applyFromPlayback(.uncheck, path) }
        return true
        #else
        guard let library = MacLibrary.shared, let file = library.snapshot?.file(at: path) else { return false }
        if file.isChecked { library.change(.uncheck, path) }
        return true
        #endif
    }

    static func send(_ op: CacheRequest.Op, _ path: String) {
        #if os(macOS)
        LibraryCatalog.shared.applyFromPlayback(op, path)
        #else
        MacLibrary.shared?.change(op, path)
        #endif
    }
}

/// The two switches, the same on the Mac, iPhone, iPad and Apple TV.
struct PlaybackToggleRows: View {
    @AppStorage(PlaybackToggles.uncheckKey) private var uncheck = false
    @AppStorage(PlaybackToggles.thumbsUpKey) private var thumbsUp = false

    var body: some View {
        #if os(tvOS)
        // The Apple TV shows the words under each switch (a footer can't take focus there).
        Toggle(isOn: $uncheck) {
            Text("Uncheck After Playing")
            Text(PlaybackToggles.uncheckExplained).font(.body).foregroundStyle(Color.primary)
        }
        .accessibilityIdentifier("uncheckAfterPlaying")
        Toggle(isOn: $thumbsUp) {
            Text("Thumbs Up When Played 100%")
            Text(PlaybackToggles.thumbsUpExplained).font(.body).foregroundStyle(Color.primary)
        }
        .accessibilityIdentifier("thumbsUpWhenPlayed100")
        #else
        Toggle("Uncheck After Playing", isOn: $uncheck)
            .font(.lyceumBody)
            .info(PlaybackToggles.uncheckExplained)
            .accessibilityIdentifier("uncheckAfterPlaying")
        Toggle("Thumbs Up When Played 100%", isOn: $thumbsUp)
            .font(.lyceumBody)
            .info(PlaybackToggles.thumbsUpExplained)
            .accessibilityIdentifier("thumbsUpWhenPlayed100")
        #endif
    }
}
