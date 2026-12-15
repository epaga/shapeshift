import AppKit
import SwiftUI

public enum Clipboard {
    public static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    public static var text: String? { NSPasteboard.general.string(forType: .string) }
}

/// The rounded, tinted symbol that represents a tool.
public struct ToolIcon: View {
    let symbol: String
    let tint: ToolTint
    let size: CGFloat

    public init(_ symbol: String, tint: ToolTint, size: CGFloat = 24) {
        self.symbol = symbol
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.color.gradient, in: .rect(cornerRadius: size * 0.27))
            .accessibilityHidden(true)
    }
}

/// A titled, softly filled surface that groups related content.
public struct Card<Content: View, Accessory: View>: View {
    let title: String?
    let content: Content
    let accessory: Accessory

    public init(_ title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.content = content()
        self.accessory = accessory()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack {
                    if let title { Text(title).font(.headline) }
                    Spacer(minLength: 8)
                    accessory
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quinary, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator.opacity(0.5)) }
    }
}

extension Card where Accessory == EmptyView {
    public init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, content: content, accessory: { EmptyView() })
    }
}

/// Copies text and briefly confirms it.
public struct CopyButton: View {
    let text: String
    @State private var copied = false

    public init(_ text: String) { self.text = text }

    public var body: some View {
        Button {
            Clipboard.copy(text)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
        }
        .disabled(text.isEmpty)
    }
}

/// A big number with a caption.
public struct Stat: View {
    let value: String
    let label: String

    public init(_ value: String, label: String) {
        self.value = value
        self.label = label
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A fast plain-text editor: handles very large text, never substitutes quotes or dashes, has undo and ⌘F find.
public struct TextPane: View {
    @Binding var text: String
    let placeholder: String
    let monospaced: Bool
    let editable: Bool

    public init(_ text: Binding<String>, placeholder: String = "", monospaced: Bool = true) {
        _text = text
        self.placeholder = placeholder
        self.monospaced = monospaced
        editable = true
    }

    /// Read-only, selectable output.
    public init(output: String, placeholder: String = "", monospaced: Bool = true) {
        _text = .constant(output)
        self.placeholder = placeholder
        self.monospaced = monospaced
        editable = false
    }

    public var body: some View {
        NativeTextView(text: $text, monospaced: monospaced, editable: editable)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 13, design: monospaced ? .monospaced : .default))
                        .foregroundStyle(.tertiary)
                        .padding(12)
                        .allowsHitTesting(false)
                }
            }
            .background(.background.secondary, in: .rect(cornerRadius: 12))
            .clipShape(.rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.6)) }
    }
}

private struct NativeTextView: NSViewRepresentable {
    @Binding var text: String
    let monospaced: Bool
    let editable: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.isIncrementalSearchingEnabled = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.textContainerInset = NSSize(width: 7, height: 12)
        view.textColor = .labelColor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        view.isEditable = editable
        let font = monospaced ? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular) : .systemFont(ofSize: 13)
        if view.font != font { view.font = font }
        if view.string != text { view.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeTextView
        init(_ parent: NativeTextView) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }
}
