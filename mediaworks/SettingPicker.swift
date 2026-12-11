//
//  SettingPicker.swift
//  mediaworks
//
//  A choice in a Form: Apple's Picker, and on Apple TV Apple's menu of the same choices.
//
// REM  NO BLANK PAGE ON THE APPLE TV — his bug 2026-12-11, Living Room TV, build 364: "the screen is blue with no options except
// REM  three tabs on top ... settings is empty and stuck on the settings tab, i cant navigate". A plain Picker in a tvOS Form opens
// REM  a page of its choices; in our Settings that page came up with no rows (tvOS 27 simulator: Repeat, Listen Mode and Behind a
// REM  song all did it). With nothing to focus, the remote landed on the tabs and Back left the app. He had met it on 2026-10-13
// REM  too ("it doesnt let you choose the mac"). A Menu opens over the page it is on, so there is no page to come up empty.
// REM  ON THE TV, USE THIS FOR EVERY CHOICE IN A FORM, never a bare Picker.
//

import SwiftUI

struct SettingPicker<Value: Hashable, Choices: View>: View {
    let title: String
    /// The current choice in words, shown at the end of the row.
    let shown: String
    @Binding var selection: Value
    @ViewBuilder let choices: () -> Choices

    init(_ title: String, shown: String, selection: Binding<Value>, @ViewBuilder choices: @escaping () -> Choices) {
        self.title = title
        self.shown = shown
        _selection = selection
        self.choices = choices
    }

    var body: some View {
        #if os(tvOS)
        Menu {
            Picker(title, selection: $selection, content: choices).pickerStyle(.inline)
        } label: {
            LabeledContent(title, value: shown)
        }
        #else
        Picker(title, selection: $selection, content: choices)
        #endif
    }
}
