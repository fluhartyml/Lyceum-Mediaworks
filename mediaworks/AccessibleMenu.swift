//
//  AccessibleMenu.swift
//  mediaworks
//
// REM  RIGHT-CLICK MENUS ANYONE CAN REACH — his ask, 2026-12-09 08:5x: "are you going to fix accesability so you can use
// REM  right click in the future without usin my mouse?" then "yes please fix". A SwiftUI .contextMenu on the Mac answers
// REM  only a real right-click: Accessibility's "Show Menu" did nothing on a Library row, so VoiceOver, Voice Control and
// REM  Claude's tools could not reach Play, Move to Folder… and the rest without his mouse.
// REM  The fix is Apple's own: the same buttons ALSO become the view's named accessibility actions (VoiceOver's Actions
// REM  rotor, Voice Control, AXPerformAction). One list of buttons feeds both, so the two can never drift apart.
//

import SwiftUI

extension View {
    /// A right-click / long-press menu whose buttons are also this view's named accessibility actions.
    /// Use it in place of `.contextMenu { … }`.
    func accessibleContextMenu<MenuItems: View>(@ViewBuilder _ menuItems: () -> MenuItems) -> some View {
        let items = menuItems()
        return contextMenu { items }.accessibilityActions { items }
    }
}
