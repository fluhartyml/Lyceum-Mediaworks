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
    /// Media File Processing, now the Processing choice of Remote Mode (Settings → Advanced).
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

/// Settings → Advanced → Remote Mode: one choice in place of the Listen Mode picker and the Media File Processing switch.
/// It is kept in the same two settings, so the player and the remote read what they always did:
/// Automatic = Listen Mode Automatic, processing off · Listen = Listen Mode On, processing off · Processing = processing on.
enum RemoteMode: String, CaseIterable, Identifiable {
    case automatic, listen, processing

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .listen: "Listen"
        case .processing: "Processing"
        }
    }

    /// Processing wins when both were on before, as the player does for a video only when it is not listening; so Listen Mode On
    /// with processing on reads as Listen. The old Listen Mode Off reads as Automatic.
    static func current(listen: ListenMode, processing: Bool) -> RemoteMode {
        if listen == .on { return .listen }
        return processing ? .processing : .automatic
    }

    var listen: ListenMode { self == .listen ? .on : .automatic }
    var processing: Bool { self == .processing }
}
