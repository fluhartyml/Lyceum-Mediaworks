//
//  AdvancedNavigation.swift
//  mediaworks
//
//  iPhone, iPad and Apple TV: simple navigation by default; Advanced Navigation for folders that open and for Move Up / Move Down.
//
// REM  SIMPLE BY DEFAULT — his words 2026-12-09, during his Apple TV shakedown: "settings could have a 'power users' section" ·
// REM  "advanced is mac power users is PC :) the navigation changes for power / advanced users maybe advanced Navigation" ·
// REM  "probably yes, simple by default". Off (the default): Move to Folder lists every folder at once and one press moves it;
// REM  menus have no Move Up / Move Down. On: Move to Folder's folders open (Open ›), and press and hold offers Move Up / Move Down.
// REM  The Mac has neither switch nor need: its picker is Apple's folder tree, and Commander is its power tool.
//

import SwiftUI

enum AdvancedNavigation {
    static let key = "advancedNavigation"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// The switch, with what it does underneath (Apple's Toggle subtitle).
struct AdvancedNavigationToggle: View {
    @AppStorage(AdvancedNavigation.key) private var on = false

    var body: some View {
        Toggle(isOn: $on) {
            Text("Advanced Navigation")
            Text("""
                On: in Move to Folder, folders open to show the folders inside them. Press and hold also offers Move Up and Move Down, to put things in your own order.
                Off: Move to Folder lists every folder at once, and one press moves it there.
                """)
                #if os(tvOS)
                .font(.body)
                .foregroundStyle(Color.primary)
                #else
                .font(.lyceumBody)
                .foregroundStyle(.secondary)
                #endif
        }
        .accessibilityIdentifier("advancedNavigation")
    }
}
