import Foundation
import Observation

/// A self-contained interaction surface. No frame, network or device driver is involved.
@Observable @MainActor public final class Playground {
    public enum Target: String, CaseIterable, Identifiable, Sendable {
        case note = "便签", todo = "待办", focus = "专注"
        public var id: Self { self }

        public var displayName: String {
            switch self {
            case .note: L("Note")
            case .todo: L("Task")
            case .focus: L("Focus")
            }
        }

        fileprivate var names: [String] {
            switch self {
            case .note: [rawValue, "note"]
            case .todo: [rawValue, "todo", "to-do"]
            case .focus: [rawValue, "focus"]
            }
        }
    }

    public private(set) var pointer: Target?
    public private(set) var selected: Target?
    public private(set) var note = ""
    public private(set) var todoDone = false
    public private(set) var focusOn = false
    public private(set) var scrollIndex = 0
    public private(set) var message = L("Try “click todo” or “type Saturday at the beach”.")
    public private(set) var running = false
    @ObservationIgnored private var work: Task<Void, Never>?

    public init() {}

    public func reset() {
        stop()
        pointer = nil
        selected = nil
        note = ""
        todoDone = false
        focusOn = false
        scrollIndex = 0
        message = L("Virtual desktop reset.")
    }

    public func stop() {
        work?.cancel()
        work = nil
        running = false
        message = L("Stopped. Virtual desktop preserved.")
    }

    /// New speech or text supersedes unfinished work, even for an unknown command.
    public func submit(_ command: String) {
        let source = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return }
        stop()
        let key = source.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "。.!！"))
        switch key {
        case "停止", "停", "取消", "stop", "cancel": return
        case "向下滚动", "下滚", "scroll down": scroll(1)
        case "向上滚动", "上滚", "scroll up": scroll(-1)
        default:
            for target in Target.allCases {
                for name in target.names {
                    if ["指向" + name, "定位" + name, "point to " + name].contains(key) {
                        point(to: target)
                        return
                    }
                    if ["点击" + name, "点" + name, "click " + name].contains(key) {
                        activate(target)
                        return
                    }
                }
            }
            for prefix in ["输入", "type "] where key.hasPrefix(prefix) {
                let text = String(source.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                do {
                    try Action.type(text).validate()
                    activate(.note, replacingWith: text)
                } catch {
                    message = error.localizedDescription
                }
                return
            }
            message = L("Unknown command. Try “point to focus”, “click todo” or “scroll down”.")
        }
    }

    private func point(to target: Target) {
        pointer = target
        scrollIndex = Target.allCases.firstIndex(of: target) ?? 0
        message = L("Pointing to %@.", target.displayName)
    }

    private func scroll(_ delta: Int) {
        let index = scrollIndex + delta
        guard Target.allCases.indices.contains(index) else {
            message = delta > 0 ? L("Already at the bottom.") : L("Already at the top.")
            return
        }
        let target = Target.allCases[index]
        point(to: target)
        message = L("Scrolled to %@.", target.displayName)
    }

    private func activate(_ target: Target, replacingWith text: String? = nil) {
        point(to: target)
        running = true
        message = L("Clicking %@…", target.displayName)
        work = Task { [weak self] in
            do {
                // Leave time to see the pointer and interrupt before the click.
                try await Task.sleep(for: .milliseconds(180))
                try Task.checkCancellation()
                guard let self else { return }
                self.selected = target
                switch target {
                case .note:
                    if let text {
                        self.message = L("Writing a virtual note…")
                        self.note = ""
                        for character in text {
                            self.note.append(character)
                            try await Task.sleep(for: .milliseconds(45))
                            try Task.checkCancellation()
                        }
                        self.message = L("Note updated · %@ characters", self.note.count)
                    } else {
                        self.message = L("Note selected. Use “type” followed by text to replace it.")
                    }
                case .todo:
                    self.todoDone.toggle()
                    self.message = self.todoDone ? L("Task checked.") : L("Task unchecked.")
                case .focus:
                    self.focusOn.toggle()
                    self.message = self.focusOn ? L("Virtual Focus on.") : L("Virtual Focus off.")
                }
                self.running = false
                self.work = nil
            } catch is CancellationError {
                // stop() or a newer submission now owns all published state.
            } catch {
                guard !Task.isCancelled else { return }
                self?.running = false
                self?.work = nil
                self?.message = error.localizedDescription
            }
        }
    }
}
