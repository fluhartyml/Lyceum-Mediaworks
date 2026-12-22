//
//  ListenMode.swift
//  mediaworks
//
//  The Apple TV's Listen Mode: what the remote does while you listen instead of watch.
//
// REM  AMBER 2026-12-08 LINE 010, locked by him ("auto toggle yes"): it switches itself on when an audio-only file plays and off when a
// REM  video plays — a music video is a video (line 018). The setting is Automatic, On or Off, starting on Automatic.
// REM  PODCASTS: "audio only podcasts should turn on listening mode with visualizers or screensaver videos." Left and right skip
// REM  15 seconds back and 30 ahead instead of changing episodes; holding them still changes episodes.
//

import Foundation

enum ListenMode: String, CaseIterable, Identifiable {
    case automatic, on, off

    // REM  A new name on purpose: the old on/off switch ("tvListenMode") is left behind, so everyone starts on Automatic.
    static let key = "tvListenModeChoice"
    /// Media File Processing (Settings → Advanced). While it is on, Listen Mode counts as Off.
    static let processingKey = "tvMediaProcessing"
    static let back: Double = 15, ahead: Double = 30

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .on: "On"
        case .off: "Off"
        }
    }

    /// The mode in effect: Off while Media File Processing is on, so the two can never conflict and audio files can be
    /// processed too. The saved choice is kept, and comes back when processing is turned off.
    static func effective(_ mode: ListenMode, processing: Bool) -> ListenMode { processing ? .off : mode }

    func isListening(to file: CachedFile?) -> Bool {
        switch self {
        case .automatic: file?.kind == "audio"
        case .on: true
        case .off: false
        }
    }
}

nonisolated extension LibrarySnapshot {
    /// An audio episode: it came in through Subscriptions, or its own tag says Podcast.
    func isPodcast(_ path: String) -> Bool {
        guard let file = file(at: path), file.kind == "audio" else { return false }
        return file.info?.mediaKind == "Podcast" || subscriptions?.days.contains { $0.paths.contains(path) } == true
    }
}
