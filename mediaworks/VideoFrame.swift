//
//  VideoFrame.swift
//  mediaworks
//
//  A PICTURE FOR A VIDEO THAT CARRIES NONE — his word, 2026-12-12: "yes grab a frame from the video" (a net@night
//  podcast episode showed only a gray box in Subscriptions).
//
// REM  One frame, 10% of the way in (past most intros and black openings), as Apple's TV app does. It is used where the
// REM  file's own picture would be: the cached row icon (Columns.swift) and the full-size /art/ answer (LibraryCatalog).
// REM  The file is never written to — the frame lives only in the cache and in the answer (his rule: originals are left
// REM  alone). A file Apple's frameworks can't open (MKV), or with no video, gets no frame.
//

import Foundation
import AVFoundation
import ImageIO

nonisolated enum VideoFrame {
    /// A frame from 10% into the video, no larger than `maxPixel` on its long side. Nil for sound only or an unreadable file.
    static func grab(_ url: URL, maxPixel: CGFloat) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty,
              let length = try? await asset.load(.duration), length.isNumeric, length.seconds > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        // Any frame within two seconds of the spot: much faster than an exact one, and nobody can tell.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
        return try? await generator.image(at: CMTimeMultiplyByFloat64(length, multiplier: 0.1)).image
    }

    /// The frame as image file bytes (JPEG, or PNG for the small row icon).
    static func data(_ image: CGImage, png: Bool) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, (png ? "public.png" : "public.jpeg") as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, png ? nil : [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
