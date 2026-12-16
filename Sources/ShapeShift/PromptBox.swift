import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ShapeShiftKit

/// The files added to one prompt.
@Observable
final class Attachments {
    private(set) var items: [AIAttachment] = []
    private(set) var loading = 0
    var problem: String?
    private static let limit = 10

    func add(_ urls: [URL]) {
        load(urls.filter(\.isFileURL).map { url in { try await AIAttachment.load(url) } })
    }

    func add(image: Data) { load([{ try await AIAttachment.load(image: image) }]) }

    func remove(_ item: AIAttachment) { items.removeAll { $0.id == item.id } }

    func clear() {
        items = []
        problem = nil
    }

    /// One after the other, so they keep their order.
    private func load(_ reads: [() async throws -> AIAttachment]) {
        problem = nil
        guard items.count + loading + reads.count <= Self.limit else { return problem = "You can attach up to \(Self.limit) files." }
        loading += reads.count
        Task {
            for read in reads {
                do { items.append(try await read()) } catch { problem = error.localizedDescription }
                loading -= 1
            }
        }
    }

    /// Takes files or a picture from the clipboard or a drag. Copied text is left to the text field.
    func take(from pasteboard: NSPasteboard) -> Bool {
        guard Self.canTake(from: pasteboard) else { return false }
        let urls = Self.files(on: pasteboard)
        if !urls.isEmpty { add(urls) } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) { add(image: data) }
        return true
    }

    static func canTake(from pasteboard: NSPasteboard) -> Bool {
        !files(on: pasteboard).isEmpty
            || pasteboard.availableType(from: [.string]) == nil && pasteboard.availableType(from: [.png, .tiff]) != nil
    }

    private static func files(on pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}

struct AttachButton: View {
    let attachments: Attachments
    @State private var choosing = false

    var body: some View {
        Button("Attach Files", systemImage: "paperclip") { choosing = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Attach images, PDFs, documents or text files. You can also drop or paste them.")
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { attachments.add(urls) }
            }
    }
}

/// The attached files, each with a button to remove it. Takes no space when there are none.
struct AttachmentStrip: View {
    let attachments: Attachments

    var body: some View {
        if !attachments.items.isEmpty || attachments.loading > 0 {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(attachments.items) { item in
                        HStack(spacing: 6) {
                            if let image = item.image {
                                Image(nsImage: image).resizable().scaledToFill().frame(width: 24, height: 24).clipShape(.rect(cornerRadius: 5))
                            } else {
                                Image(systemName: item.symbol).foregroundStyle(.secondary)
                            }
                            Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160)
                            Button("Remove \(item.name)", systemImage: "xmark.circle.fill") { attachments.remove(item) }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                        }
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .frame(height: 34)
                        .background(.fill.tertiary, in: .rect(cornerRadius: 9))
                    }
                    if attachments.loading > 0 { ProgressView().controlSize(.small) }
                }
            }
            .scrollIndicators(.never)
        }
        if let problem = attachments.problem {
            Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
        }
    }
}

/// Where you tell the AI what to do. Return sends, Shift-Return starts a new line, and files can be pasted or dropped in.
/// It grows with its text, from the first to the last number in `lines`.
struct PromptField: View {
    let placeholder: String
    @Binding var text: String
    @Binding var focused: Bool
    let attachments: Attachments
    var size: CGFloat = NSFont.systemFontSize
    let lines: ClosedRange<CGFloat>
    let onSubmit: () -> Void

    var body: some View {
        PromptEditor(field: self)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder).font(.system(size: size)).foregroundStyle(.tertiary).lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

private struct PromptEditor: NSViewRepresentable {
    let field: PromptField

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let view = PromptTextView(frame: .zero)
        view.field = field
        view.delegate = view
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.font = .systemFont(ofSize: field.size)
        view.textColor = .labelColor
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.updateDragTypeRegistration()
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? PromptTextView else { return }
        view.field = field
        view.setAccessibilityLabel(field.placeholder)
        if view.string != field.text { view.string = field.text }
        // Focus changes are applied after this update, because they write back to the binding.
        if field.focused != view.hasFocus { DispatchQueue.main.async { [weak view] in view?.applyFocus() } }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let font = NSFont.systemFont(ofSize: field.size)
        let line = NSLayoutManager().defaultLineHeight(for: font)
        // The extra character gives an empty last line its height.
        let height = NSAttributedString(string: field.text + " ", attributes: [.font: font])
            .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        return CGSize(width: width, height: min(max(height, line * field.lines.lowerBound), line * field.lines.upperBound).rounded(.up))
    }
}

private final class PromptTextView: NSTextView, NSTextViewDelegate {
    var field: PromptField?
    var hasFocus: Bool { window != nil && window?.firstResponder === self }

    // MARK: Text

    func textDidChange(_ notification: Notification) { field?.text = string }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { insertNewlineIgnoringFieldEditor(nil) } else { field?.onSubmit() }
        case #selector(insertLineBreak(_:)): insertNewlineIgnoringFieldEditor(nil)
        case #selector(insertTab(_:)): window?.selectNextKeyView(nil)
        case #selector(insertBacktab(_:)): window?.selectPreviousKeyView(nil)
        case #selector(cancelOperation(_:)): window?.makeFirstResponder(nil)
        default: super.doCommand(by: selector)
        }
    }

    // MARK: Focus

    func applyFocus() {
        guard let field, let window, field.focused != hasFocus else { return }
        window.makeFirstResponder(field.focused ? self : nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.applyFocus() }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted, field?.focused == false { field?.focused = true }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted, window != nil, field?.focused == true { field?.focused = false }
        return accepted
    }

    // MARK: Pasted and dropped files

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { super.readablePasteboardTypes + [.fileURL, .png, .tiff] }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL, .png, .tiff] }

    override func paste(_ sender: Any?) {
        if field?.attachments.take(from: .general) != true { pasteAsPlainText(sender) }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        Attachments.canTake(from: sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        Attachments.canTake(from: sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        field?.attachments.take(from: sender.draggingPasteboard) == true || super.performDragOperation(sender)
    }
}
