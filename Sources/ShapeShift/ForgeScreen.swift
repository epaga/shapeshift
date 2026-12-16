import SwiftUI
import ShapeShiftKit

struct ForgeScreen: View {
    @Environment(ToolStore.self) private var store
    @Environment(Forge.self) private var forge
    @Environment(AIStatus.self) private var ai
    @Environment(\.openSettings) private var openSettings
    @AppStorage("forgeDraft") private var prompt = ""
    @State private var toolchainMissing = false
    @State private var reshaping = false
    @State private var focused = false
    @State private var attachments = Attachments()
    @State private var ideaScroll = ScrollPosition()
    @State private var ideaOffset: CGFloat = 0
    @State private var ideaMaxOffset: CGFloat = 0
    private var ideasAtStart: Bool { ideaOffset <= 1 }
    private var ideasAtEnd: Bool { ideaOffset >= ideaMaxOffset - 1 }

    /// Shown in a random order each launch, so the row stays fresh.
    private static let ideas: [(icon: String, title: String, prompt: String)] = allIdeas.shuffled()
    private static let allIdeas: [(icon: String, title: String, prompt: String)] = [
        ("eyedropper", "Color picker", "Pick a color anywhere on screen and show it as hex, RGB, HSL and SwiftUI code, each with a copy button. Keep a history of picked colors."),
        ("photo.stack", "Shrink images", "Drop images in, choose format, quality and maximum size, and save compressed copies next to the originals. Show the space saved."),
        ("character.magnify", "Regex tester", "Test a regular expression live against sample text, highlight the matches and list the capture groups."),
        ("calendar.badge.clock", "Time converter", "Convert between Unix timestamps, ISO 8601 and readable dates in several time zones, live as I type."),
        ("text.badge.checkmark", "Rewrite text", "Paste text and have AI fix the grammar, shorten it, or make it friendlier. Show the result next to the original."),
        ("timer", "Focus timer", "A focus timer: 25-minute work sessions and 5-minute breaks, a big countdown ring, a notification when time is up, and a count of today's sessions."),
        ("doc.on.clipboard", "Clipboard history", "Keep the last 100 things I copied, text and images, searchable, with one click to copy any of them again. Let me pin favorites."),
        ("qrcode", "QR codes", "Make a QR code from text or a link as I type, with size and color options, and copy it or save it as PNG. Also read the QR code in an image I drop in."),
        ("internaldrive", "Disk space", "Scan a folder I pick and show the biggest files and folders, sorted, with size bars. Buttons to reveal in Finder or move to the Trash."),
        ("ruler", "Unit converter", "Convert length, weight, temperature, volume, speed and data sizes live as I type, with my most-used conversions one click away."),
        ("dollarsign.arrow.circlepath", "Currency converter", "Convert between currencies with today's rates from the free Frankfurter API (no key needed). Remember my usual currencies."),
        ("key", "Password generator", "Generate strong passwords and easy-to-remember passphrases, with length and character options, a strength meter and a copy button. Store nothing."),
        ("doc.richtext", "Markdown preview", "Write Markdown on the left and see it rendered on the right, live. Copy the result as HTML or as rich text."),
        ("arrow.left.arrow.right.square", "Diff checker", "Paste two versions of a text and show what changed, line by line, with added and removed parts highlighted."),
        ("textformat.abc", "Word counter", "Count words, characters, sentences and reading time as I type, and list the words I use most."),
        ("number.square", "Encode & hash", "Show Base64, URL-encoded, hex, and MD5, SHA-1 and SHA-256 hashes of whatever I paste, all at once, each with a copy button. Decode too."),
        ("key.viewfinder", "JWT decoder", "Paste a JWT and show its header and payload as pretty JSON, with dates as readable times and a clear note if it has expired."),
        ("clock.arrow.circlepath", "Cron explainer", "Explain a cron expression in plain English and list the next 10 times it will run. Help me build one with pickers."),
        ("pencil.and.list.clipboard", "Batch rename", "Drop files and rename them all at once: find and replace, numbering, dates, upper or lower case. Preview every new name before renaming, with undo."),
        ("camera.viewfinder", "Screenshot tidy", "Show my recent screenshots from the Desktop as thumbnails, with buttons to copy, rename, sort into dated folders or move to the Trash."),
        ("text.viewfinder", "Text from image", "Drop an image or screenshot and pull out all of its text with Apple's Vision framework, ready to copy. Also works on what is on the clipboard."),
        ("film", "Video to GIF", "Drop a short video, trim it, pick size and frame rate, and save it as a GIF using AVFoundation, with no extra installs."),
        ("doc.on.doc", "PDF toolkit", "Drop PDFs to combine them, reorder or remove pages using thumbnails, and save the result, using PDFKit."),
        ("hourglass", "Countdowns", "Countdowns to dates that matter to me, like trips, launches and birthdays, in days and hours, soonest first."),
        ("globe", "World clock", "A world clock for cities I pick, with a slider to find a meeting time that works for everyone."),
        ("checkmark.circle", "Habit tracker", "Track daily habits with a grid of days for each habit and my current streak. One click checks off today."),
        ("note.text", "Quick notes", "A scratchpad with several notes in a sidebar, saved automatically, searchable, with Markdown checkboxes."),
        ("creditcard", "Subscriptions", "List my subscriptions with price and billing cycle. Show what I spend per month and per year, and what renews next."),
        ("person.2", "Split expenses", "Track shared costs for a trip or a flat: who paid what, and the fewest payments needed to settle up."),
        ("person.3", "Meeting cost", "Enter how many people are in a meeting and an average hourly rate, then watch the cost tick up live while it runs."),
        ("cup.and.saucer", "Keep awake", "Keep my Mac awake with caffeinate for 30 minutes, 1 hour, 2 hours or until I stop it, with a countdown."),
        ("wifi", "Network info", "Show my local and public IP, Wi-Fi name, router and DNS servers, each with a copy button, plus a quick ping test."),
        ("gauge.with.dots.needle.33percent", "System monitor", "Live graphs of CPU, memory, disk and network for the last few minutes, and the top processes by CPU."),
        ("battery.100percent", "Battery health", "Show battery health, cycle count and charge, plus how long it has been since the last full charge, using ioreg and pmset."),
        ("gearshape.2", "Startup items", "List everything that starts automatically (login items, LaunchAgents and LaunchDaemons) with what it runs and where it lives. Reveal in Finder."),
        ("mug", "Homebrew", "List my Homebrew packages with descriptions, show which ones are outdated, and upgrade them one at a time or all together."),
        ("arrow.triangle.branch", "Git overview", "Find the git repositories in a folder and show each one's branch, uncommitted changes, and whether it is ahead of or behind its remote."),
        ("network", "API tester", "Send HTTP requests with method, headers and body, and show the status, time and a pretty-printed response. Keep a history. Accept a pasted curl command."),
        ("tablecells", "CSV viewer", "Open a CSV file as a table I can sort and filter, show a summary of each column, and export the filtered rows."),
        ("paintpalette", "Color palettes", "Make color palettes from a base color (complementary, analogous, triadic), with contrast ratios and hex codes to copy."),
        ("circle.lefthalf.filled", "Contrast checker", "Check a text color against a background color for WCAG contrast, with a live preview of the text."),
        ("app.badge", "App icon maker", "Drop a large square image and export every app icon size for macOS and iOS, including an .icns file."),
        ("face.smiling", "Emoji & symbols", "Search emoji and SF Symbols by name and click to copy. Remember the ones I use most."),
        ("text.append", "Summarize", "Paste text or drop a PDF and have AI give me a short summary, the key points and any action items."),
        ("envelope", "Email writer", "Tell AI in a few words what I want to say and get a clear email in the tone I pick, ready to copy."),
        ("character.bubble", "Translate", "Translate text with AI, keeping the tone, shown next to the original. Remember my language pairs."),
        ("terminal", "Explain a command", "Paste a Terminal command and have AI explain each part in plain English, with a warning if it could do damage."),
        ("text.bubble", "Commit messages", "Pick a git repository and have AI write a commit message from the staged changes. Copy it, or commit with one click."),
        ("rectangle.on.rectangle.angled", "Flashcards", "Paste my notes and have AI turn them into flashcards, then quiz me with spaced repetition and track what I know."),
        ("fork.knife", "Recipe scaler", "Paste a recipe, change the number of servings, and see every amount scaled, with unit conversions."),
        ("dial.medium", "Decision wheel", "Type some options and spin a wheel to pick one, with a satisfying animation. Remember my lists."),
        ("wind", "Breathe", "A calm breathing exercise (box breathing or 4-7-8) with a smoothly growing and shrinking circle."),
        ("square.on.square", "Duplicate finder", "Find files in a folder with the same content, group them, and let me move the extra copies to the Trash."),
        ("speaker.wave.2", "Read aloud", "Read pasted text aloud with the Mac's voices at a speed I choose, and save it as an audio file."),
        ("function", "Math notepad", "A notepad calculator: write math line by line in plain words, like \"rent 1200 / 3\", and see each result on the right. Supports variables."),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text(reshaping ? "Reshape ShapeShift" : "What do you need?")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .contentTransition(.opacity)
                    Text(reshaping ? "Change the app itself. It rebuilds and relaunches."
                                   : "Describe a tool. It is written, compiled and running in seconds.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 48)

                if toolchainMissing { toolchainCard }
                if ai.available.isEmpty { connectCard }
                promptBox

                if !reshaping { ideas }

                VStack(spacing: 12) {
                    ForEach(forge.jobs) { JobCard(job: $0) }
                }
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.25), value: forge.jobs.map(\.id))
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Forge")
        .navigationSubtitle("")
        .onAppear { focused = true }
        .task { toolchainMissing = !(await Compiler.hasToolchain()) }
    }

    private var connectCard: some View {
        Card {
            HStack(spacing: 14) {
                ToolIcon("bolt.horizontal.circle", tint: .purple, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Connect an AI to get started").font(.headline)
                    Text("Use your Claude, ChatGPT or Google account, an API key, or a model on this Mac.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Connect…") { openSettings() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var toolchainCard: some View {
        Card {
            HStack(spacing: 14) {
                ToolIcon("hammer", tint: .orange, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Apple’s Command Line Tools are missing").font(.headline)
                    Text("ShapeShift needs them to build tools. They are free; install them, then relaunch ShapeShift.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Install…") { Task { await Shell.exec("/usr/bin/xcode-select", ["--install"]) } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var promptBox: some View {
        VStack(alignment: .leading, spacing: 14) {
            PromptField(placeholder: reshaping ? "Add a menu bar icon that lists my tools…" : "A tool that…", text: $prompt,
                        focused: $focused, attachments: attachments, size: 15, lines: 3...10, onSubmit: send)
            AttachmentStrip(attachments: attachments)
            HStack(spacing: 10) {
                Picker("Target", selection: $reshaping.animation(.snappy(duration: 0.2))) {
                    Text("New tool").tag(false)
                    Text("ShapeShift itself").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                AttachButton(attachments: attachments)
                EnginePicker()
                SendButton(enabled: !prompt.isEmpty && !ai.available.isEmpty && attachments.loading == 0, action: send)
            }
            if reshaping, !AIEngine.current.canEditFiles || ai.available.isEmpty {
                Label("Changing ShapeShift itself needs Claude or ChatGPT (Codex). Connect one in Settings.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .dropDestination(for: URL.self) { urls, _ in attachments.add(urls); return true }
        .tint(.purple)
    }

    private var ideas: some View {
        HStack(spacing: 6) {
            scrollIdeasButton("chevron.left", by: -1).opacity(ideasAtStart ? 0 : 1)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Self.ideas, id: \.title) { idea in
                        Button(idea.title, systemImage: idea.icon) {
                            prompt = idea.prompt
                            focused = true
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .help(idea.prompt)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.never)
            .scrollPosition($ideaScroll)
            .onScrollGeometryChange(for: [CGFloat].self) {
                [$0.contentOffset.x.rounded(), max(0, $0.contentSize.width - $0.containerSize.width).rounded()]
            } action: { _, new in
                ideaOffset = new[0]
                ideaMaxOffset = new[1]
            }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: ideasAtStart ? 0 : 28)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: ideasAtEnd ? 0 : 28)
                }
            }
            scrollIdeasButton("chevron.right", by: 1).opacity(ideasAtEnd ? 0 : 1)
        }
        .animation(.easeOut(duration: 0.15), value: ideasAtStart)
        .animation(.easeOut(duration: 0.15), value: ideasAtEnd)
    }

    /// Mouse wheels only scroll vertically, so the idea row gets arrows too.
    private func scrollIdeasButton(_ symbol: String, by direction: CGFloat) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.35)) {
                ideaScroll.scrollTo(x: min(ideaMaxOffset, max(0, ideaOffset + direction * 480)))
            }
        } label: {
            Image(systemName: symbol).frame(width: 14, height: 14)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help("More ideas")
    }

    private func send() {
        guard attachments.loading == 0 else { return }
        if forge.start(prompt, attachments: attachments.items, target: reshaping ? .app : .newTool) != nil {
            prompt = ""
            attachments.clear()
        }
    }
}

/// Picks which connected AI does the work, or opens Settings to connect one.
struct EnginePicker: View {
    @Environment(AIStatus.self) private var status
    @Environment(\.openSettings) private var openSettings
    @AppStorage(AIEngine.defaultsKey) private var stored = ""

    var body: some View {
        let available = status.available
        if let selected = AIEngine(rawValue: stored).flatMap({ available.contains($0) ? $0 : nil }) ?? available.first {
            Menu {
                Picker("AI", selection: Binding { selected } set: { stored = $0.rawValue }) {
                    ForEach(available) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Button("Connect Another AI…") { openSettings() }
            } label: {
                Text(selected.title)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Which AI does the work")
        } else {
            Button("Connect AI…") { openSettings() }
        }
    }
}

struct SendButton: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(enabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("Send")
    }
}

private struct JobCard: View {
    let job: ForgeJob

    var body: some View {
        Card {
            Text(job.prompt).font(.headline).lineLimit(3)
            if !job.attachments.isEmpty {
                Label(job.attachments.map(\.name).joined(separator: ", "), systemImage: "paperclip")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            JobStatus(job: job)
        }
    }
}

/// Progress, live code and outcome of one request.
struct JobStatus: View {
    @Environment(ToolStore.self) private var store
    @Environment(Forge.self) private var forge
    let job: ForgeJob

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                icon
                Text(title).fontWeight(.medium)
                elapsed
                Spacer()
                actions
            }
            if job.stage.isRunning, !job.tail.isEmpty {
                Text(job.tail.split(separator: "\n", omittingEmptySubsequences: false).suffix(7).joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 92, alignment: .bottomLeading)
                    .clipped()
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .center))
            }
            if case .failed(let message) = job.stage {
                ScrollView {
                    Text(message).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
            } else if case .live = job.stage, !job.summary.isEmpty {
                Text(LocalizedStringKey(job.summary)).foregroundStyle(.secondary).lineLimit(3)
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch job.stage {
        case .writing, .compiling, .fixing: ProgressView().controlSize(.small)
        case .live: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .cancelled: Image(systemName: "stop.circle.fill").foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch job.stage {
        case .writing: "\(job.engine.title) is writing"
        case .compiling: "Compiling"
        case .fixing: "Fixing compile errors"
        case .live: "Live"
        case .failed: "That did not work"
        case .cancelled: "Stopped"
        }
    }

    @ViewBuilder private var elapsed: some View {
        Group {
            if let finished = job.finished {
                let seconds = finished.timeIntervalSince(job.started).formatted(.number.precision(.fractionLength(1)))
                if case .live(let milliseconds) = job.stage, milliseconds > 0 {
                    Text("\(seconds) s, compiled in \(milliseconds) ms")
                } else {
                    Text("\(seconds) s")
                }
            } else {
                Text(job.started, style: .timer)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private var actions: some View {
        if job.stage.isRunning {
            Button("Stop") { job.cancel() }
        } else {
            if let id = job.resultID, job.target == .newTool, store.tool(id) != nil {
                Button("Open") { store.route = .tool(id) }
            }
            if case .live = job.stage, job.previousSource != nil {
                Button("Undo") { forge.undo(job) }
            }
            if case .failed = job.stage {
                Button("Retry") {
                    forge.dismiss(job)
                    forge.start(job.prompt, attachments: job.attachments, target: job.target)
                }
            }
            Button("Dismiss", systemImage: "xmark") { forge.dismiss(job) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }
}
