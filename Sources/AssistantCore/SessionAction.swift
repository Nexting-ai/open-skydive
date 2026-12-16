import Foundation
import ImageIO
import CoreGraphics

/// Only complete, explicit commands are eligible for local input. Natural
/// language and questions stay with the selected agent.
public enum SessionAction: Equatable, Sendable {
    public enum Color: String, Sendable { case red, green, blue }
    case label(String)
    case type(String)
    case navigation(NavigationPlan)
    case square(Color, repeatOnChange: Bool)

    public init?(_ speech: String) {
        var text = speech.trimmingCharacters(in: .whitespaces)
        if let last = text.last, "。.!！".contains(last) { text.removeLast() }
        guard !text.isEmpty, text.rangeOfCharacter(from: .controlCharacters) == nil,
              !text.contains(where: { "？?。！；;".contains($0) }) else { return nil }
        let key = text.lowercased()
        for (prefix, typing) in [("输入文字", true), ("type text ", true),
                                 ("點擊文字", false), ("輸入文字", true),
                                 ("点击文字", false), ("click label ", false)] where key.hasPrefix(prefix) {
            let value = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, value.utf16.count <= 120,
                  !["然后", "不对", "改成", "然後", "不對", " and then ", " instead "].contains(where: value.localizedCaseInsensitiveContains)
            else { return nil }
            self = typing ? .type(value) : .label(value)
            return
        }
        if let plan = NavigationPlan.spoken(key) {
            self = .navigation(plan)
            return
        }
        let condensed = key.filter { !$0.isWhitespace }
        for (color, name) in [(Color.blue, "蓝"), (.red, "红"), (.green, "绿")] {
            for repeatOnChange in [false, true] {
                let verb = repeatOnChange ? "连续点击" : "点击"
                let english = (repeatOnChange ? "keep clicking" : "click") + " the " + color.rawValue + " square"
                if condensed == verb + name + "色方块" || condensed == verb + name + "块" || key == english {
                    self = .square(color, repeatOnChange: repeatOnChange)
                    return
                }
            }
        }
        return nil
    }

    public var repeats: Bool {
        if case .square(_, true) = self { return true }
        return false
    }

    public func resolve(_ jpeg: Data) throws -> Action {
        if case .type(let text) = self {
            let action = Action.type(text)
            try action.validate()
            return action
        }
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width <= 4096, image.height <= 4096 else { throw AssistantError(L("Screenshot preview unavailable.")) }
        switch self {
        case .label(let label):
            let items = try LocalTextReader.read(image).filter {
                $0.label.compare(label, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
            }
            guard items.count == 1, let box = items.first?.box, !box.isEmpty else { throw Self.ambiguous }
            return .click(try Position(x: box.midX, y: 1 - box.midY))
        case .square(let color, _):
            return .click(try Self.squareCenter(image, color: color))
        case .type, .navigation: throw Self.ambiguous
        }
    }

    private static var ambiguous: AssistantError { AssistantError(L("No unique target. No click sent.")) }

    /// Connected components, never an average of separate candidate positions.
    static func squareCenter(_ image: CGImage, color: Color) throws -> Position {
        let w = image.width, h = image.height
        guard w >= 8, h >= 8, w <= 4096, h <= 4096,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { throw ambiguous }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var mask = [Bool](repeating: false, count: w * h)
        for i in mask.indices {
            let r = Int(pixels[4*i]), g = Int(pixels[4*i+1]), b = Int(pixels[4*i+2])
            switch color {
            case .blue: mask[i] = b > 160 && b > max(r,g) + 52
            case .red: mask[i] = r > 160 && r > max(g,b) + 52
            case .green: mask[i] = g > 120 && g > max(r,b) + 44
            }
        }
        var result: Position?
        var queue = [Int]()
        for i in mask.indices where mask[i] {
            var left = i % w, right = left, top = i / w, bottom = top
            queue.removeAll(keepingCapacity: true)
            queue.append(i)
            mask[i] = false
            var index = 0
            while index < queue.count {
                let j = queue[index], x = j % w, y = j / w
                index += 1
                if index & 4095 == 0 { try Task.checkCancellation() }
                left = min(x,left); right = max(x,right); top = min(y,top); bottom = max(y,bottom)
                for k in [j-w, j+w, x > 0 ? j-1 : j, x+1 < w ? j+1 : j] where k >= 0 && k < mask.count && mask[k] {
                    mask[k] = false
                    queue.append(k)
                }
            }
            let width = right-left+1, height = bottom-top+1
            guard min(width,height) >= 10, abs(width-height) <= max(2,width/10),
                  queue.count * 100 >= width * height * 90 else { continue }
            let mx = (right+left)/2, my = (bottom+top)/2
            guard result == nil, queue.contains(my*w+mx) else { throw ambiguous }
            result = try Position(x: Double(mx)/Double(w), y: Double(my)/Double(h))
        }
        guard let result else { throw ambiguous }
        return result
    }
}
