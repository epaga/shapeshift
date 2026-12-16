# ShapeShift

Native SwiftUI macOS app that hosts small tools. Tools are single Swift files compiled to dylibs and hot-loaded into the running app.

- Tools are not in this repository. They live in the user's tools folder, `~/ShapeShift/Tools` by default (`SHAPESHIFT_TOOLS` at build time moves it), with their version history in `~/ShapeShift/.history`. Saving a file there reloads it live; no build needed.
- `ToolGuide.md`: how to write a tool, and the system prompt for every AI request. The app copies it into the tools folder as `CLAUDE.md` on launch.
- `Starters/`: tools copied into a new, empty tools folder.
- `Sources/ShapeShiftKit/`: the library tools import (`Tool`, `Shell`, `AI`, `Clipboard`, `Card`, `TextPane`, …). Update `ToolGuide.md` when its public API changes.
  - `AI.swift`: engines; the Claude, Codex and Gemini command line apps
  - `APIClient.swift`: API keys, streaming from Anthropic Messages, OpenAI-compatible chat, and (for web access) OpenAI Responses and Gemini
  - `Attachment.swift`: files sent with a prompt, and how each AI gets them
- `Sources/ShapeShift/`: the app.
  - `Compiler.swift`: swiftc, content-addressed cache, dlopen
  - `ToolStore.swift`: file watching, tool list, reloads, live views
  - `Forge.swift`: AI jobs: prompt, reply parsing, compile and repair loop, changes to the app itself
  - `PromptBox.swift`: the prompt field, pasted, dropped and chosen files
  - `CrashGuard.swift`: crash backtrace, relaunch, quarantine of the crashed tool
  - `History.swift`: earlier versions in `.history/`
  - `ConnectScreen.swift`: Settings, where you connect an AI
  - `RootView.swift`, `ToolScreen.swift`, `ForgeScreen.swift`, `ShapeShiftApp.swift`: interface, menus, global shortcut
- `./build.sh` builds with plain swiftc (Command Line Tools, no Xcode; `scripts/sdk.sh` picks the SDK, `scripts/sign.sh` signs with a certificate made on this Mac) and relaunches. The app goes to the folder in `.app-folder`, else `build/`. `--no-launch` only builds. New files in `Sources/` are picked up automatically.

Conventions: Swift 5 mode. The app and tools are main-actor by default; ShapeShiftKit is not. Nothing may block the main thread. Do not use packages.
- `install.sh`: the one-line installer from the README.
