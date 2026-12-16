# ShapeShift

**A Mac app full of your own small tools. Describe a tool in plain words, and it is built and running a few seconds later. Then keep changing it while you use it.**

![Demo: typing “a tip calculator” builds it in about ten seconds; asking for a round-up toggle adds it while the numbers stay filled in](docs/demo.gif)

<sub>Real time, recorded with Claude Sonnet through a Claude subscription. Only pauses between steps were shortened. [Watch it as a video](docs/demo.mp4).</sub>

![A tip calculator in ShapeShift, with a change just made by AI and marked Live](docs/screenshot.png)

> “A tool that shrinks the images I drop on it.”
> “Add a button that copies the result.”
> “Make the text bigger and remember my last folder.”

Each tool is a real, native Mac app screen, not a web page. ShapeShift writes it with the AI you already use (Claude, ChatGPT, Gemini, or almost any other), checks that it works, and swaps it in without a restart. If a change goes wrong, the previous version keeps running, and one click undoes it.

---

> [!WARNING]
> **ShapeShift is powerful, so be careful what you make and run with it.** Tools are real programs written by an AI, and they can do anything you can do on your Mac, including deleting files and running commands. Please read [Be careful](#be-careful) first.

## Install

You need a Mac with **macOS 26 (Tahoe) or later**. You do **not** need any programming experience, and usually not Xcode either (the installer tells you if you do).

1. Open **Terminal**: press ⌘Space, type `Terminal`, and press Return.
2. Copy this line, paste it into Terminal, and press Return:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/epaga/shapeshift/main/install.sh | bash
   ```

3. If Apple asks to install the **Command Line Tools**, click **Install** and wait. They are free and ShapeShift needs them to build tools. This takes 5 to 20 minutes, once.

ShapeShift opens when it is done. From then on, find it like any other app: ⌘Space, then type “ShapeShift”.

<details>
<summary>What the installer does</summary>

- Installs Apple's Command Line Tools if they are missing (Apple's own dialog).
- Makes a `ShapeShift` folder in your home folder. Your tools live in `ShapeShift/Tools`; the app's own source code goes in `ShapeShift/Source`.
- Builds the app on your Mac and puts it in the Applications folder inside your home folder.

Nothing is installed system-wide and no password is needed. You can [read the script](install.sh) before running it.
</details>

---

## Connect an AI

The first time, ShapeShift asks you to connect an AI. You can also do it any time in **ShapeShift → Settings** (⌘,). Pick whichever you already have:

| You have | Choose | Cost |
|---|---|---|
| **Claude Pro or Max** | Claude → **Set Up** | Included in your plan |
| **ChatGPT Plus or Pro** | ChatGPT → **Set Up** | Included in your plan |
| **A Google account** | Gemini → **Set Up** (needs [Node.js](https://nodejs.org) or [Homebrew](https://brew.sh)) | Free tier |
| **No subscription** | **Google Gemini API** with a free key from [Google AI Studio](https://aistudio.google.com/apikey) | Free tier |
| An Anthropic API key | **Anthropic API** | Pay per use |
| An OpenAI API key | **OpenAI API** | Pay per use |
| An OpenRouter key | **OpenRouter** (hundreds of models) | Pay per use |
| Privacy, no internet | **Local model** with [Ollama](https://ollama.com) or [LM Studio](https://lmstudio.ai) | Free |

**Subscriptions:** **Set Up** opens a Terminal window that installs the official app (Claude Code, OpenAI Codex or Gemini CLI) and signs you in through your browser. When it says “All done”, go back to ShapeShift. The row turns green.

**API keys:** click **Get a key**, create one on the provider's site, paste it into ShapeShift, and press **Save**. ShapeShift picks a good model for you; change it in the menu next to **Test**.

**Local models:** install Ollama, then in Terminal run `ollama pull qwen3-coder`. In ShapeShift, click **Find Models**. Smaller models write weaker tools.

You can connect several at once. The menu next to the send button picks which one does the work.

---

## Use it

- **Make a tool:** press ⌘N, describe what you want, and press Return. Or click one of the ideas.
- **Change a tool:** open it and type in the bar at the bottom (⌘E), for example “add a dark background option”. The change shows up while you watch.
- **Write more than one line:** Shift-Return starts a new line. Return sends.
- **Attach files:** click the paperclip, or drop or paste images, PDFs, Word documents or text files into the box, for example a sketch of what you want.
- **Let the AI browse the web:** turn it on in Settings (⌘,). It is off at first. Works with every AI except local models and custom commands.
- **Undo:** each change has an **Undo** button. Every version that ever ran is under **⋯ → Earlier Versions**.
- **Change ShapeShift itself:** in the Forge (⌘N), switch from **New tool** to **ShapeShift itself**. It changes the app's own code, rebuilds and restarts. Needs Claude or ChatGPT. **Tool → Undo Last Change to ShapeShift Itself** reverts it.

| Shortcut | |
|---|---|
| **⌃⌥T** | Show or hide ShapeShift from anywhere |
| **⌘K** | Find a tool. If nothing matches, Return builds what you typed |
| **⌘N** | Make a new tool |
| **⌘E** | Change the tool you are looking at |
| **⇧⌘E** | Open its source code. Saving the file reloads the tool |
| **⌘1 … ⌘9** | Jump to a tool |
| **⌘,** | Settings: connect an AI |

If a tool crashes, ShapeShift restarts within a second with that tool switched off, and offers **Fix with AI**.

---

## Be careful

Tools are real programs, not sandboxed web pages. A tool can do anything you can do on your Mac: read and delete files, run commands, use the internet. That is what makes them useful, and it is also the risk.

- ShapeShift tells the AI to ask before deleting anything and to prefer the Trash, but AI can make mistakes. Look at what a tool does before you trust it with important files.
- Think before you ask for tools that delete, move or rename files, run commands, change system settings, or send things to other people. Try them on copies first, and keep a backup, for example with Time Machine.
- Only give a tool passwords, keys or private data if you would trust any other program you just downloaded with them.
- What you type and attach goes to the AI you picked, unless it is a local model. So does whatever a tool sends to the AI.
- With web browsing on, the AI also reads pages written by strangers, and a page can try to mislead it. Turn it on when you need it.
- Only add tool files from people you trust. A tool file is a program.

When a tool first uses something private, such as the camera, your calendar or your Documents folder, macOS asks you. The permission then counts for all of ShapeShift, so for every tool in it. You can take it back in System Settings → Privacy & Security. So that macOS remembers your answer after an update, the first build makes a signing certificate just for your Mac, in `~/ShapeShift/.signing`.

API keys are kept in a file on your Mac that only your user account can read, and each is sent only to its own provider.

---

## Update

Run the install line again. It rebuilds ShapeShift; your tools are in their own folder and are never touched. To get the newest version from GitHub, first run:

```bash
cd ~/ShapeShift/Source && git pull
```

If you have changed ShapeShift itself, `git pull` may report a conflict. `git stash` puts your changes aside first.

## Uninstall

Quit ShapeShift, then delete these. The first two remove the app; the rest are your tools and settings.

- `~/Applications/ShapeShift.app`
- `~/Library/Caches/com.epaga.shapeshift`
- `~/ShapeShift` (your tools are in `Tools/` inside it, so keep a copy if you want them)
- `~/Library/Application Support/com.epaga.shapeshift` (saved API keys)
- Settings: run `defaults delete com.epaga.shapeshift` in Terminal

Apps you set up from Settings (Claude Code, Codex, Gemini CLI) stay installed; they are separate programs.

---

## Troubleshooting

**“Command Line Tools are missing”**: run `xcode-select --install` in Terminal, finish Apple's installer, then reopen ShapeShift.

**“Command Line Tools for macOS 27 lack a part”** or **“plugin for module 'SwiftUIMacros' not found”**: first update with `git -C ~/ShapeShift/Source pull` and run the install line again. If the message stays, install Xcode from the App Store, open it once, run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, then run the install line again.

**The AI says it is not signed in**: open Settings (⌘,) and click **Sign In Again** on that row.

**“did not accept the API key”**: the key was mistyped or revoked. Click **Remove Key**, then paste a new one.

**“rate limit or out of credit”**: the provider's account needs a payment method or has hit its limit. Add credit on their website, or switch to another AI in the menu next to the send button.

**A tool shows “This version does not compile”**: click **Fix with AI**. The last working version keeps running meanwhile.

**ShapeShift does not open after changing itself**: run `~/ShapeShift/Source/build.sh` in Terminal. If that fails too, use **Tool → Undo Last Change to ShapeShift Itself**, or run the install line again.

---

## For developers

ShapeShift is under 3,000 lines of Swift with no dependencies, no Xcode project and no package manager.

```bash
git clone https://github.com/epaga/shapeshift.git && cd shapeshift && ./build.sh
```

`./build.sh` builds `build/ShapeShift.app` in a few seconds and launches it (`--no-launch` only builds). It needs only the Command Line Tools, as long as they include a macOS 26 SDK (see `scripts/sdk.sh`); otherwise Xcode. It uses the same tools folder as an installed copy; to keep a development build apart, run `SHAPESHIFT_TOOLS=~/ShapeShift-dev/Tools SHAPESHIFT_BUNDLE_ID=com.epaga.shapeshift.dev ./build.sh`.

**How it works.** A tool is one Swift file in your tools folder (`~/ShapeShift/Tools`, outside the repository): a SwiftUI view conforming to `Tool`. When a file changes, ShapeShift compiles it with `swiftc` into a small library, under a module name unique to that version, and loads it with `dlopen` into the running app. Builds are cached by content, so switching back to an old version is instant. Each tool's live view stays in memory, so moving between tools keeps their state. Tools import `ShapeShiftKit`, a shared library that is shipped with a module interface so tools still compile after a Swift update.

AI requests are stateless: the guide in [`ToolGuide.md`](ToolGuide.md) is the system prompt, and the current source and any compiler errors are in the message. Replies are either a complete file or search-and-replace edits. Every candidate is compiled before it is saved, and compiler errors go back to the AI up to three times. Edit `ToolGuide.md` to change how tools are written; it is read fresh for every request.

| Path | What |
|---|---|
| `ToolGuide.md` | How tools are written: the AI's instructions |
| `Starters/` | The tools a new tools folder starts with |
| `Sources/ShapeShiftKit/` | The library tools use: `Tool`, `Shell`, `AI`, `Clipboard`, `Card`, `TextPane`… |
| `Sources/ShapeShift/` | The app: compiler, live reload, AI jobs, crash recovery, interface |
| `build.sh` | The build. `SHAPESHIFT_BUNDLE_ID` and `SHAPESHIFT_SIGN` customize it |
| `install.sh` | The one-line installer |

The [CLAUDE.md](CLAUDE.md) in the root explains the architecture to coding agents. You can work on ShapeShift with Claude Code or Codex in this folder, or let ShapeShift change itself.

## License

[MIT](LICENSE)
