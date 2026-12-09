//
//  Modules.swift
//  mediaworks
//
//  The app's modules — which ones show on this device, and in what order.
//
// REM  AMBER 2026-12-08 LINE 003, locked by him: "MediaWorks is made of modules you can add, remove, and rearrange, using Apple's
// REM  standard customizable tab bar and sidebar." · iPhone: a switch for each module and drag to reorder, in Settings · iPad:
// REM  Apple's own tab bar and sidebar customization · Apple TV: a switch for each, and a long press for Move Up and Move Down.
// REM  · FIVE TABS AT MOST on the iPhone (Apple's guideline). A sixth would make iOS add its own "More" tab, and he wants no
// REM    "…" menus (2026-11-05) — so Settings is a gear button on every module, not a tab.
// REM  · EACH DEVICE keeps its own choice. Turning a module off hides it; nothing in it is deleted.

#if !os(macOS)
import SwiftUI

enum AppModule: String, CaseIterable, Identifiable, Codable {
    #if os(iOS)
    case media
    #endif
    case library, subscriptions
    #if os(iOS)
    case theater
    #endif
    case appleMusic

    var id: String { rawValue }

    var title: String {
        switch self {
        #if os(iOS)
        case .media: "Media"
        case .theater: "Theater"
        #endif
        case .library: "Library"
        case .subscriptions: "Subscriptions"
        case .appleMusic: "Apple Music"
        }
    }

    var symbol: String {
        switch self {
        #if os(iOS)
        case .media: "play.square"
        case .theater: "play.rectangle"
        #endif
        case .library: "books.vertical"
        case .subscriptions: "play.square.stack"
        case .appleMusic: "music.note.tv"
        }
    }
}

/// This device's modules: their order, and the ones turned off. Kept across launches.
@MainActor
@Observable
final class ModuleStore {
    static let shared = ModuleStore()
    private static let orderKey = "moduleOrder", hiddenKey = "modulesHidden"

    private(set) var order: [AppModule]
    private(set) var hidden: Set<AppModule>
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = (defaults.stringArray(forKey: Self.orderKey) ?? []).compactMap(AppModule.init)
        // A module added in a later build joins at the end; a name saved twice counts once.
        var all: [AppModule] = []
        for module in saved + AppModule.allCases where !all.contains(module) { all.append(module) }
        order = all
        let off = Set((defaults.stringArray(forKey: Self.hiddenKey) ?? []).compactMap(AppModule.init))
        hidden = off.count < all.count ? off : []
    }

    /// The modules that show, in order. Never empty.
    var shown: [AppModule] { order.filter { !hidden.contains($0) } }

    func isOn(_ module: AppModule) -> Bool { !hidden.contains(module) }

    /// The last module showing can't be turned off — the app would have nothing to open to.
    func canTurnOff(_ module: AppModule) -> Bool { shown != [module] }

    func set(_ module: AppModule, on: Bool) {
        if on { hidden.remove(module) } else if canTurnOff(module) { hidden.insert(module) }
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        order.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// One place up (-1) or down (+1).
    func move(_ module: AppModule, by step: Int) {
        guard let i = order.firstIndex(of: module), order.indices.contains(i + step) else { return }
        order.swapAt(i, i + step)
        save()
    }

    func canMove(_ module: AppModule, by step: Int) -> Bool {
        order.firstIndex(of: module).map { order.indices.contains($0 + step) } ?? false
    }

    private func save() {
        defaults.set(order.map(\.rawValue), forKey: Self.orderKey)
        defaults.set(hidden.map(\.rawValue).sorted(), forKey: Self.hiddenKey)
    }
}

/// Settings → Modules: a switch for each, and the order they show in.
struct ModulesSettingsView: View {
    @State private var modules = ModuleStore.shared

    var body: some View {
        List {
            Section {
                ForEach(modules.order) { module in
                    Toggle(isOn: Binding(get: { modules.isOn(module) }, set: { modules.set(module, on: $0) })) {
                        Label(module.title, systemImage: module.symbol)
                    }
                    .disabled(modules.isOn(module) && !modules.canTurnOff(module))
                    .accessibilityIdentifier("module-\(module.rawValue)")
                    // Press and hold — the Apple TV's way to reorder, and an easier one than dragging on the iPhone.
                    .accessibleContextMenu {
                        Button { modules.move(module, by: -1) } label: { Label("Move Up", systemImage: "arrow.up") }
                            .disabled(!modules.canMove(module, by: -1))
                        Button { modules.move(module, by: 1) } label: { Label("Move Down", systemImage: "arrow.down") }
                            .disabled(!modules.canMove(module, by: 1))
                    }
                }
                .onMove { modules.move(from: $0, to: $1) }
            } footer: {
                #if os(tvOS)
                Text("Press and hold a module to move it up or down. Turning one off hides it and deletes nothing.")
                #else
                Text("Tap Edit and drag to change the order, or press and hold for Move Up and Move Down. Turning a module off hides it and deletes nothing.")
                    .font(.lyceumBody)
                #endif
            }
        }
        .font(.lyceumBody)
        .navigationTitle("Modules")
        #if os(iOS)
        .toolbar { EditButton() }
        #endif
    }
}
#endif

#if os(macOS)
import SwiftUI

enum MacModules { static let key = "tabCustomization" }

/// Settings → Modules on the Mac: a checkbox for each. The order is dragged in the sidebar itself.
struct MacModulesSettings: View {
    @AppStorage(MacModules.key) private var customization: TabViewCustomization

    private func isOn(_ mode: AppMode) -> Bool { customization[tab: mode.rawValue].sidebarVisibility != .hidden }

    var body: some View {
        Form {
            Section {
                ForEach(AppMode.allCases) { mode in
                    Toggle(isOn: Binding(get: { isOn(mode) },
                                         set: { customization[tab: mode.rawValue].sidebarVisibility = $0 ? .visible : .hidden })) {
                        Label(mode.title, systemImage: mode.symbol)
                    }
                    .toggleStyle(.checkbox)
                    // The last one showing stays on — the window would have nothing to open to.
                    .disabled(isOn(mode) && AppMode.allCases.filter(isOn).count == 1)
                    .lyceumHelp(mode.help)
                }
            } footer: {
                Text("Drag a module in the sidebar to change the order. Turning one off hides it and deletes nothing.")
            }
        }
        .formStyle(.grouped)
        .font(.lyceumBody)
    }
}
#endif
