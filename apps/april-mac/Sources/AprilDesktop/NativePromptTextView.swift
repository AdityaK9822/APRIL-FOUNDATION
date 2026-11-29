import SwiftUI
import AppKit

/// Native composer input.
///
/// `TextEditor` cannot express "return sends, shift-return newlines" without
/// swallowing IME commits, so this wraps `NSTextView` and intercepts the two
/// standard key-binding selectors instead.
struct NativePromptTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    var placeholder: String
    var onSend: () -> Void
    var onQueue: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let textView = PromptTextView()
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.drawsBackground = false
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: 15)
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 0, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.delegate = context.coordinator
        textView.onSend = onSend
        textView.onQueue = onQueue
        textView.onEscape = onEscape
        textView.minSize = NSSize(width: 0, height: 56)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 200)

        scroll.documentView = textView
        context.coordinator.textView = textView

        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.parent = self
        textView.onSend = onSend
        textView.onQueue = onQueue
        textView.onEscape = onEscape
        if textView.string != text {
            textView.string = text
        }
        context.coordinator.measure()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativePromptTextView
        weak var textView: PromptTextView?

        init(_ parent: NativePromptTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            parent.text = textView.string
            measure()
        }

        func measure() {
            guard let textView,
                  let layout = textView.layoutManager,
                  let container = textView.textContainer else { return }
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container).height
            let height = min(max(used + textView.textContainerInset.height * 2, 56), 200)
            if abs(parent.height - height) > 0.5 {
                DispatchQueue.main.async { [parent] in
                    if parent.height != height { parent.height = height }
                }
            }
        }
    }
}

/// Only the two bindings we need; everything else stays standard NSTextView.
final class PromptTextView: NSTextView {
    var onSend: (() -> Void)?
    var onQueue: (() -> Void)?
    var onEscape: (() -> Void)?

    override func doCommand(by selector: Selector) {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            if flags.contains(.shift) {
                super.doCommand(by: selector)
            } else if flags.contains(.command) {
                onQueue?()
            } else {
                onSend?()
            }
            return
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            onEscape?()
            return
        }
        super.doCommand(by: selector)
    }

    override func paste(_ sender: Any?) {
        super.paste(sender)
        delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: self))
    }
}
