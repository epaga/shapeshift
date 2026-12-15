import SwiftUI
import ShapeShiftKit

struct JSONStudio: Tool {
    static let info = ToolInfo(
        name: "JSON", icon: "curlybraces", tint: .orange,
        summary: "Format, minify and check JSON", keywords: ["format", "pretty", "minify", "validate"])

    enum Style: String, CaseIterable { case pretty = "Pretty", sorted = "Sorted", minified = "Minified" }

    @AppStorage("input") private var input = ""
    @AppStorage("style") private var style = Style.pretty
    @State private var output = ""
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Picker("Style", selection: $style) {
                    ForEach(Style.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).lineLimit(1)
                } else if !output.isEmpty {
                    Label("Valid", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
                Button("Paste", systemImage: "doc.on.clipboard") { input = Clipboard.text ?? input }
                CopyButton(output)
            }
            HSplitView {
                TextPane($input, placeholder: "Paste JSON").padding(.trailing, 6).frame(minWidth: 180)
                TextPane(output: output, placeholder: "Result").padding(.leading, 6).frame(minWidth: 180)
            }
        }
        .padding(20)
        .task(id: input + style.rawValue) {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let (input, style) = (input, style)
            let result = await Task.detached { Self.format(input, style) }.value
            guard !Task.isCancelled else { return }
            (output, problem) = result
        }
    }

    nonisolated static func format(_ text: String, _ style: Style) -> (String, String?) {
        guard !text.allSatisfy(\.isWhitespace) else { return ("", nil) }
        do {
            // Parsed only to validate. The text itself is reindented, so key order and numbers stay exactly as written.
            let object = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
            if style == .sorted {
                let data = try JSONSerialization.data(
                    withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])
                return (String(decoding: data, as: UTF8.self), nil)
            }
            return (reindent(text, pretty: style == .pretty), nil)
        } catch {
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            return ("", detail ?? error.localizedDescription)
        }
    }

    nonisolated static func reindent(_ text: String, pretty: Bool) -> String {
        let bytes = text.utf8.filter { _ in true }
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count * 2)
        var depth = 0, inString = false, escaped = false, index = 0
        func newline() {
            guard pretty else { return }
            out.append(10)
            out.append(contentsOf: repeatElement(32, count: max(depth, 0) * 2))
        }
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if inString {
                out.append(byte)
                if escaped { escaped = false }
                else if byte == UInt8(ascii: "\\") { escaped = true }
                else if byte == UInt8(ascii: "\"") { inString = false }
                continue
            }
            switch byte {
            case 9, 10, 13, 32: continue
            case UInt8(ascii: "\""): inString = true; out.append(byte)
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                out.append(byte)
                var next = index
                while next < bytes.count, [9, 10, 13, 32].contains(bytes[next]) { next += 1 }
                if next < bytes.count, bytes[next] == byte + 2 {  // empty: keep the pair together
                    out.append(bytes[next])
                    index = next + 1
                } else {
                    depth += 1
                    newline()
                }
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1; newline(); out.append(byte)
            case UInt8(ascii: ","): out.append(byte); newline()
            case UInt8(ascii: ":"): out.append(byte); if pretty { out.append(32) }
            default: out.append(byte)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
