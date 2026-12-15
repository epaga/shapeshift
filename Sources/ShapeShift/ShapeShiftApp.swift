import AppKit
import Carbon.HIToolbox
import SwiftUI
import ShapeShiftKit

@main
struct ShapeShiftApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("ShapeShift", id: "main") {
            RootView()
                .environment(delegate.store)
                .environment(delegate.forge)
                .environment(delegate.focus)
                .environment(delegate.ai)
        }
        .defaultSize(width: 1080, height: 720)
        .windowToolbarStyle(.unified)
        .commands { ShapeShiftCommands(store: delegate.store, focus: delegate.focus) }

        Settings {
            ConnectScreen().environment(delegate.ai)
        }
    }
}

/// Lets menu commands move keyboard focus.
@Observable
final class FocusRequests {
    var search = 0
    var shape = 0
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = ToolStore()
    let focus = FocusRequests()
    let ai = AIStatus()
    private(set) lazy var forge = Forge(store: store)
    private var hotKey: HotKey?

    func applicationWillFinishLaunching(_ notification: Notification) {
        CrashGuard.install()
        store.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [ai] _ in
            MainActor.assumeIsolated { ai.refresh() }
        }
        hotKey = HotKey(key: kVK_ANSI_T, modifiers: cmdKey | controlKey | optionKey) { [weak self] in self?.toggle() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The global shortcut: bring ShapeShift forward with search ready, or put it away.
    private func toggle() {
        if NSApp.isActive, NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            NSApp.hide(nil)
        } else {
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
            NSApp.activate()
            focus.search += 1
        }
    }
}

struct ShapeShiftCommands: Commands {
    let store: ToolStore
    let focus: FocusRequests

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tool") { store.route = .forge }.keyboardShortcut("n")
            Button("Find Tool") { focus.search += 1 }.keyboardShortcut("k")
        }
        CommandMenu("Tool") {
            Button("Change with AI") { focus.shape += 1 }
                .keyboardShortcut("e")
                .disabled(store.current == nil)
            Button("Rebuild") { if let tool = store.current { store.rebuild(tool) } }
                .keyboardShortcut("r")
                .disabled(store.current == nil)
            Button("Edit Source") { if let tool = store.current { NSWorkspace.shared.open(tool.url) } }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(store.current == nil)
            Button("Show Tools Folder") { NSWorkspace.shared.open(Compiler.tools) }
            Divider()
            Button("Undo Last Change to ShapeShift Itself") { undoAppChange() }
                .disabled(!History.hasAppSnapshot)
            Divider()
            ForEach(Array(store.tools.prefix(9).enumerated()), id: \.element.id) { index, tool in
                Button(tool.info.name) { store.route = .tool(tool.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
    }
}

private func undoAppChange() {
    Task {
        do { try await AppBuild.revert() } catch { NSAlert(error: error).runModal() }
    }
}

/// A system-wide keyboard shortcut.
final class HotKey {
    private let action: () -> Void
    private var reference: EventHotKeyRef?

    init(key: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            let hotKey = Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x54_4C_42_54, id: 1),
                            GetApplicationEventTarget(), 0, &reference)
    }
}
