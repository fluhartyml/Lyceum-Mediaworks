//
//  ChangeProblems.swift
//  mediaworks
//
//  iPhone, iPad and Apple TV: says so when a delete or move was not done (line 031).
//
// REM  APPLE'S OWN ALERT, shown over whatever is in front. A failure can arrive a minute later, with a sheet, an info page or the
// REM  player open; a SwiftUI .alert on the screen underneath would not appear there. So this one is presented from the
// REM  front-most screen, and waits while another question is up or the app is not in front.
//

#if !os(macOS)
import UIKit

@MainActor
final class ChangeProblems {
    private struct Problem { var deleting: Bool; var name: String; var why: String? }
    private var waiting: [Problem] = []
    private var showing = false

    /// The changes that take a file off the list at once, so a failure has to be said.
    nonisolated static func covers(_ request: CacheRequest) -> Bool { request.op == .trash || request.op == .moveItem }

    /// `why` nil = the Mac could not be reached.
    func add(_ request: CacheRequest, named name: String, why: String?) {
        waiting.append(Problem(deleting: request.op == .trash, name: name, why: why))
        guard !showing else { return }
        showing = true
        Task { await show() }
    }

    private func show() async {
        while !waiting.isEmpty {
            // A moment first: the Move to Folder sheet may still be closing, and several failures become one alert.
            try? await Task.sleep(for: .seconds(1))
            guard let screen = Self.front else { continue }
            let now = waiting
            waiting = []
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let alert = UIAlertController(title: Self.title(now), message: Self.message(now), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume() })
                screen.present(alert, animated: true)
            }
        }
        showing = false
    }

    private static func title(_ problems: [Problem]) -> String {
        let deletes = problems.filter(\.deleting).count
        let verb = deletes == problems.count ? "Deleted" : deletes == 0 ? "Moved" : "Changed"
        return problems.count == 1 ? "“\(problems[0].name)” Wasn’t \(verb)" : "\(problems.count) Items Weren’t \(verb)"
    }

    private static func message(_ problems: [Problem]) -> String {
        let one = problems.count == 1
        var lines: [String] = []
        for problem in problems {
            var line = problem.why.map(sentence)
                ?? "\(one ? "The file is" : "The files are") still in your library, because your Mac can’t be reached. Try again when your Mac is on and Mediaworks is open there."
            if !one, problem.why != nil { line = "\(problem.name): \(line)" }
            if !lines.contains(line) { lines.append(line) }
        }
        return lines.prefix(4).joined(separator: "\n")
    }

    private static func sentence(_ text: String) -> String {
        let start = text.prefix(1).uppercased() + text.dropFirst()
        return start.hasSuffix(".") ? start : start + "."
    }

    /// The front-most screen, or nil while the app is not in front, a screen is opening or closing, or another alert is up.
    private static var front: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController else { return nil }
        while let next = top.presentedViewController { top = next }
        return top.isBeingDismissed || top.isBeingPresented || top is UIAlertController ? nil : top
    }
}
#endif
