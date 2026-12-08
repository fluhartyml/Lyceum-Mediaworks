//
//  ModuleTests.swift
//  mediaworksTests
//
// REM  Amber 2026-12-08 line 003: modules turn off, move, and are kept (Modules.swift).

#if !os(macOS)
import Testing
import Foundation
@testable import mediaworks

@MainActor
struct ModuleTests {
    private func fresh() -> UserDefaults {
        let name = "ModuleTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func everyModuleShowsAtFirst() {
        #expect(ModuleStore(defaults: fresh()).shown == AppModule.allCases)
    }

    @Test func offAndOrderAreKept() {
        let defaults = fresh()
        let store = ModuleStore(defaults: defaults)
        store.set(.appleMusic, on: false)
        store.move(.subscriptions, by: -1)
        let again = ModuleStore(defaults: defaults)
        #expect(again.order == store.order)
        #expect(!again.isOn(.appleMusic))
        #expect(again.order.firstIndex(of: .subscriptions)! < again.order.firstIndex(of: .library)!)
    }

    @Test func theLastModuleStaysOn() {
        let store = ModuleStore(defaults: fresh())
        for module in AppModule.allCases { store.set(module, on: false) }
        #expect(store.shown.count == 1)
    }

    @Test func unknownAndRepeatedNamesAreIgnored() {
        let defaults = fresh()
        defaults.set(["library", "gone", "library"], forKey: "moduleOrder")
        let store = ModuleStore(defaults: defaults)
        #expect(store.order.first == .library)
        #expect(store.order.count == AppModule.allCases.count)
    }
}
#endif
