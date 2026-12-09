//
//  Typography.swift
//  mediaworks
//
//  ⚠️ 18 pt IS THE FLOOR for every piece of text in this app — Michael's standing rule.
//  SwiftUI's semantic fonts (.body, .caption, .headline) render at 11–13 pt on the Mac,
//  so every view uses these explicit sizes instead.
//

import SwiftUI

extension Font {
    // REM  APPLE TV: 29 pt IS THE TV FLOOR, and a floor is not the size (his words 2026-10-11: "the fontsizes are tooo
    // REM  small" · "minimum font size does not imply it is the maximum size either"). The TV sizes are the ones Tally
    // REM  Matrix Clock already uses on his TVs: 36 for text, 44 for headings, 60 for titles.
    #if os(tvOS)
    static let lyceumBody = Font.system(size: 36)
    static let lyceumDetail = Font.system(size: 36)
    static let lyceumHeadline = Font.system(size: 44, weight: .semibold)
    static let lyceumTitle = Font.system(size: 60, weight: .semibold)
    #elseif os(iOS)
    // REM  TEXT FOLLOWS THE TEXT SIZE SET ON THE DEVICE (line 023). His rule of 2026-11-21: Apple's guidelines win, 18 pt is the
    // REM  starting size, and the user's setting wins. These are Apple's text styles, so they grow and shrink by themselves;
    // REM  at the standard setting they are the same 18, 20 and 28 points as before. Body is 17 in Apple's table, so it is scaled.
    static let lyceumBody = Font.body.scaled(by: 18.0 / 17.0)
    static let lyceumDetail = Font.body.scaled(by: 18.0 / 17.0)
    static let lyceumHeadline = Font.title3.weight(.semibold)
    static let lyceumTitle = Font.title.weight(.semibold)
    #else
    /// Ordinary text — the minimum size anywhere in the app.
    static let lyceumBody = Font.system(size: 18)

    /// Secondary details (length, size). Same size as body; it is de-emphasised by color, never by shrinking.
    static let lyceumDetail = Font.system(size: 18)

    /// Section headers and tile names.
    static let lyceumHeadline = Font.system(size: 20, weight: .semibold)

    /// Large titles (empty states, About).
    static let lyceumTitle = Font.system(size: 28, weight: .semibold)
    #endif
}

/// A row's name and what goes beside it: side by side, or one under the other at the accessibility text sizes (line 023).
struct TextSizeRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder var content: Content
    var body: some View {
        if size.isAccessibilitySize { VStack(alignment: .leading, spacing: 8) { content } } else { HStack { content } }
    }
}

extension View {
    /// Selectable text where the platform has it — Apple TV has no text selection.
    @ViewBuilder
    func lyceumSelectable() -> some View {
        #if os(tvOS)
        self
        #else
        self.textSelection(.enabled)
        #endif
    }
}
