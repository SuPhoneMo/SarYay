// ClipboardStore.swift
// Saved clipboard items, shared between the keyboard and the app through the App Group.
// Add this file to BOTH targets.

import Foundation
#if canImport(UIKit)
import UIKit
#endif

final class ClipboardStore {
    static let shared = ClipboardStore()

    private let defaults = UserDefaults(suiteName: Config.appGroup) ?? .standard
    private let itemsKey = "clipboard.items"
    private let changeCountKey = "clipboard.lastChangeCount"
    private let maxItems = 50

    var items: [String] {
        get { defaults.stringArray(forKey: itemsKey) ?? [] }
        set { defaults.set(Array(newValue.prefix(maxItems)), forKey: itemsKey) }
    }

    /// Adds text to the top. If it is already saved, it moves to the top instead of duplicating.
    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = items.filter { $0 != text }
        list.insert(text, at: 0)
        items = list
    }

    func remove(at index: Int) {
        var list = items
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        items = list
    }

    func move(from source: Int, to destination: Int) {
        var list = items
        guard list.indices.contains(source) else { return }
        let item = list.remove(at: source)
        list.insert(item, at: min(max(destination, 0), list.count))
        items = list
    }

    func update(at index: Int, text: String) {
        var list = items
        guard list.indices.contains(index) else { return }
        list[index] = text
        items = list
    }

    #if canImport(UIKit)
    /// Keyboard only: saves whatever is currently copied, once per new copy.
    /// iOS keeps no copy history, so this catches the latest copy each time the keyboard opens.
    func captureSystemPasteboard() {
        let pasteboard = UIPasteboard.general
        guard pasteboard.changeCount != defaults.integer(forKey: changeCountKey) else { return }
        defaults.set(pasteboard.changeCount, forKey: changeCountKey)
        if pasteboard.hasStrings, let text = pasteboard.string {
            add(text)
        }
    }
    #endif
}
