import AppKit
import Foundation
import SwiftUI

private enum LineKind { case context, added, removed, hunk, information }

private struct DiffLine {
    let old: Int?
    let new: Int?
    let content: String
    let kind: LineKind
}

private enum DiffFormatter {
    private static let hunk = try! NSRegularExpression(pattern: #"^@@ -(\d+)(?:,\d+)? \+(\d+)"#)

    static func lines(_ text: String) -> [DiffLine] {
        guard !text.isEmpty else { return [] }
        let source = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let isPatch = source.contains { $0.hasPrefix("diff --git ") || $0.hasPrefix("@@ ") }
        var output: [DiffLine] = []
        var old = 0
        var new = 0
        var inHunk = false
        for (index, line) in source.enumerated() {
            if index == source.count - 1 && line.isEmpty { continue }
            if line.hasPrefix("diff --git ") { inHunk = false; continue }
            if line.hasPrefix("@@ ") {
                let string = line as NSString
                if let match = hunk.firstMatch(in: line, range: NSRange(location: 0, length: string.length)),
                   let a = Int(string.substring(with: match.range(at: 1))),
                   let b = Int(string.substring(with: match.range(at: 2))) {
                    old = a
                    new = b
                }
                inHunk = true
                output.append(DiffLine(old: nil, new: nil, content: line, kind: .hunk))
                continue
            }
            if isPatch && !inHunk {
                if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
                    output.append(DiffLine(old: nil, new: nil, content: line, kind: .information))
                }
                continue
            }
            if line.hasPrefix("\\ No newline at end of file") {
                output.append(DiffLine(old: nil, new: nil, content: line, kind: .information))
            } else if inHunk && line.hasPrefix("+") {
                output.append(DiffLine(old: nil, new: new, content: String(line.dropFirst()), kind: .added))
                new += 1
            } else if inHunk && line.hasPrefix("-") {
                output.append(DiffLine(old: old, new: nil, content: String(line.dropFirst()), kind: .removed))
                old += 1
            } else if inHunk && line.hasPrefix(" ") {
                output.append(DiffLine(old: old, new: new, content: String(line.dropFirst()), kind: .context))
                old += 1
                new += 1
            } else if isPatch {
                output.append(DiffLine(old: nil, new: nil, content: line, kind: .information))
            } else {
                // Untracked files arrive as plain text.
                new += 1
                output.append(DiffLine(old: nil, new: new, content: line, kind: .added))
            }
        }
        return output
    }
}

private final class DiffTextView: NSTextView {
    var kinds: [LineKind] = []
    var starts: [Int] = []
    var gutterWidth: CGFloat = 82

    override func layout() {
        super.layout()
        if let width = enclosingScrollView?.contentSize.width, frame.width < width {
            setFrameSize(NSSize(width: width, height: frame.height))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        if let layoutManager, let textContainer, !starts.isEmpty {
            let origin = textContainerOrigin
            let visible = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
            let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, range, _ in
                guard range.length > 0 else { return }
                let character = layoutManager.characterIndexForGlyph(at: range.location)
                let row = self.row(for: character)
                guard row < self.kinds.count else { return }
                let background = NSRect(x: 0, y: rect.minY + origin.y,
                                        width: self.bounds.width, height: rect.height)
                switch self.kinds[row] {
                case .added: NSColor.systemGreen.withAlphaComponent(0.20).setFill()
                case .removed: NSColor.systemRed.withAlphaComponent(0.20).setFill()
                case .hunk: NSColor.controlBackgroundColor.setFill()
                case .context, .information: NSColor.textBackgroundColor.setFill()
                }
                background.fill()
                NSColor.controlBackgroundColor.withAlphaComponent(0.35).setFill()
                NSRect(x: 0, y: background.minY, width: self.gutterWidth, height: background.height).fill()
            }
            NSColor.separatorColor.setFill()
            NSRect(x: gutterWidth, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()
        }
        super.draw(dirtyRect)
    }

    private func row(for character: Int) -> Int {
        var low = 0
        var high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= character { low = middle + 1 }
            else { high = middle }
        }
        return max(0, low - 1)
    }
}

struct DiffPreview: NSViewRepresentable {
    let text: String
    private static let keywords = try! NSRegularExpression(pattern: #"\b(?:async|await|class|const|enum|export|func|function|guard|if|import|let|return|struct|var)\b"#)
    private static let strings = try! NSRegularExpression(pattern: #"(?:(?:"(?:\\.|[^"\\])*")|(?:'(?:\\.|[^'\\])*'))"#)

    final class Coordinator { var displayedText: String? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = .textBackgroundColor
        let view = DiffTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textContainerInset = NSSize(width: 0, height: 4)
        view.isHorizontallyResizable = true
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.lineBreakMode = .byClipping
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard context.coordinator.displayedText != text,
              let view = scroll.documentView as? DiffTextView else { return }
        context.coordinator.displayedText = text
        let lines = DiffFormatter.lines(text)
        let numberWidth = max(4, lines.reduce(0) { current, line in
            max(current, String(line.old ?? 0).count, String(line.new ?? 0).count)
        })
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width
        view.gutterWidth = CGFloat(numberWidth * 2 + 3) * digitWidth + 2
        let rendered = NSMutableAttributedString()
        var starts: [Int] = []
        for line in lines {
            starts.append(rendered.length)
            let old = line.old.map(String.init) ?? ""
            let new = line.new.map(String.init) ?? ""
            let numbers = String(repeating: " ", count: numberWidth - old.count) + old + " "
                + String(repeating: " ", count: numberWidth - new.count) + new + "  "
            rendered.append(NSAttributedString(string: numbers, attributes: [
                .font: font,
                .foregroundColor: NSColor.secondaryLabelColor
            ]))
            let color: NSColor = line.kind == .hunk || line.kind == .information ? .secondaryLabelColor : .labelColor
            let code = NSMutableAttributedString(string: line.content + "\n", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: color
            ])
            if line.kind == .context || line.kind == .added || line.kind == .removed {
                let range = NSRange(location: 0, length: (line.content as NSString).length)
                for match in Self.keywords.matches(in: line.content, range: range) {
                    code.addAttribute(.foregroundColor, value: NSColor.systemBlue, range: match.range)
                }
                for match in Self.strings.matches(in: line.content, range: range) {
                    code.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: match.range)
                }
            }
            rendered.append(code)
        }
        view.kinds = lines.map(\.kind)
        view.starts = starts
        view.textStorage?.setAttributedString(rendered)
        view.sizeToFit()
        view.setFrameSize(NSSize(width: max(view.frame.width, scroll.contentSize.width), height: view.frame.height))
        view.needsDisplay = true
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
