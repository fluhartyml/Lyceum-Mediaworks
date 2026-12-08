//
//  InstantDelete.swift
//  mediaworks
//
//  iPhone, iPad and Apple TV: whether Delete and Move to Trash ask first.
//
// REM  HIS WORDS, 2026-12-07 (relayed by Grok), about the Apple TV's press-and-hold Move to Trash: "Instant if instant delete is
// REM  toggled on." Off (the default), every Delete and Move to Trash on these devices asks first. On, none of them ask.
// REM  This replaces "remove the are you sure" (2026-10-28) for the press-and-hold menu and the Info card.
// REM  IT ONLY SKIPS THE QUESTION. The file always goes to the Lyceum Trash for 30 days — "only the mac can instantly delete"
// REM  (platforms 003b). NOT the Mac's "Delete instantly (skip the 30-day Trash)", which deletes for good, so it has its own key.
//

#if !os(macOS)
import SwiftUI

enum InstantDelete {
    static let key = "deviceInstantDelete"
}

/// The Instant Delete switch, with what it does underneath (Apple's Toggle subtitle).
struct InstantDeleteToggle: View {
    @AppStorage(InstantDelete.key) private var instant = false

    var body: some View {
        Toggle(isOn: $instant) {
            Text("Instant Delete")
            Text("""
                On: Delete and Move to Trash don't ask first.
                Off: they ask first.
                Either way, files stay in your library's Trash for 30 days.
                """)
                #if os(tvOS)
                .font(.body)
                .foregroundStyle(Color.primary)   // readable on the focused row, as in Media File Processing
                #else
                .font(.lyceumBody)
                .foregroundStyle(.secondary)
                #endif
        }
        .accessibilityIdentifier("instantDelete")
    }
}

extension View {
    /// Apple's alert before a file goes to the library's Trash. `name` is what the question calls it.
    func askBeforeTrash(_ name: String, isPresented: Binding<Bool>, trash: @escaping () -> Void) -> some View {
        alert("Move “\(name)” to the Trash?", isPresented: isPresented) {
            Button("Move to Trash", role: .destructive, action: trash)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It stays in your library's Trash for 30 days.")
        }
    }
}
#endif
