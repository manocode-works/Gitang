import AppKit
import SwiftUI

extension ContentView {
    var commandLog: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "terminal")
                Text("Git Command Log").font(.caption).fontWeight(.semibold)
                Spacer()
                Button { model.showLog = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 10).frame(height: 24)
            Divider()
            CommandLogTextView(entries: model.logs)
        }
    }
}

private struct CommandLogTextView: NSViewRepresentable {
    let entries: [LogEntry]

    final class Coordinator {
        var displayedIDs: [UUID] = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true

        let textView = NSTextView(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                                       height: CGFloat.greatestFiniteMagnitude)
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let ids = entries.map(\.id)
        guard ids != context.coordinator.displayedIDs,
              let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.displayedIDs = ids

        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        let content = NSMutableAttributedString(string: "")
        func append(_ value: String, color: NSColor) {
            content.append(NSAttributedString(string: value, attributes: [
                .font: font, .foregroundColor: color
            ]))
        }
        for entry in entries {
            append("$ \(entry.command)\n", color: .systemCyan)
            if !entry.output.isEmpty {
                append(entry.output, color: .textColor)
                if !entry.output.hasSuffix("\n") { append("\n", color: .textColor) }
            }
            append("Exit \(entry.code) · \(String(format: "%.2f", entry.duration))s\n\n",
                   color: entry.code == 0 ? .secondaryLabelColor : .systemRed)
        }
        let selection = textView.selectedRange()
        textView.textStorage?.setAttributedString(content)
        if selection.length > 0 {
            let start = min(selection.location, content.length)
            textView.setSelectedRange(NSRange(location: start, length: min(selection.length, content.length - start)))
        } else {
            textView.scrollToEndOfDocument(nil)
        }
    }
}
