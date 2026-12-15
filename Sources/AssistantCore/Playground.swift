import Foundation
import Observation

/// A self-contained interaction surface. No frame, network or device driver is involved.
@Observable @MainActor public final class Playground {
    public enum Target: String, CaseIterable, Identifiable, Sendable {
        case note = "便签", todo = "待办", focus = "专注"
        public var id: Self { self }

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
    public private(set) var message = "试试「点击待办」或「输入 周六去海边」。"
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
        message = "虚拟桌面已重置。"
    }

    public func stop() {
        work?.cancel()
        work = nil
        running = false
        message = "已停止，保留当前虚拟桌面的内容。"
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
            message = "未识别这条指令。试试「指向专注」「点击待办」或「向下滚动」。"
        }
    }

    private func point(to target: Target) {
        pointer = target
        scrollIndex = Target.allCases.firstIndex(of: target) ?? 0
        message = "已指向\(target.rawValue)。"
    }

    private func scroll(_ delta: Int) {
        let index = scrollIndex + delta
        guard Target.allCases.indices.contains(index) else {
            message = delta > 0 ? "已经到底了。" : "已经到顶了。"
            return
        }
        let target = Target.allCases[index]
        point(to: target)
        message = "已滚动到\(target.rawValue)。"
    }

    private func activate(_ target: Target, replacingWith text: String? = nil) {
        point(to: target)
        running = true
        message = "正在点击\(target.rawValue)…"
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
                        self.message = "正在写入虚拟便签…"
                        self.note = ""
                        for character in text {
                            self.note.append(character)
                            try await Task.sleep(for: .milliseconds(45))
                            try Task.checkCancellation()
                        }
                        self.message = "已在便签写入 \(self.note.count) 个字符。"
                    } else {
                        self.message = "已选中便签。可用「输入」加文字替换内容。"
                    }
                case .todo:
                    self.todoDone.toggle()
                    self.message = self.todoDone ? "待办已勾选。" : "待办已取消勾选。"
                case .focus:
                    self.focusOn.toggle()
                    self.message = self.focusOn ? "虚拟专注开关已打开。" : "虚拟专注开关已关闭。"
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
