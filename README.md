<img src="docs/icon.png" width="112" alt="Margin app icon">

# Margin

**A floating Claude or ChatGPT window for reading papers on the Mac.** Margin sits beside your PDF viewer or browser as a small bubble. Click it (or press `⌥⌘K`) to ask a question about what you are reading: an equation, a lemma, a figure, or the whole paper. Answers render LaTeX properly. Click anywhere else and it shrinks back to a bubble.

Margin uses the subscription you already have: Claude, through [Claude Code](https://claude.com/claude-code), or ChatGPT, through OpenAI's [Codex](https://developers.openai.com/codex). There is no API key to set up and no per-token billing. You need only one of the two, and with both you can pick for each chat.

![Demo: opening Margin beside a page of notes, asking about a theorem, then dragging over an example to ask about it](docs/demo.gif)

<sub>A demo of Margin's panel with sample notes and a sample conversation. Waiting times are shortened.</sub>

## What's new in 0.4.0

- **Work mode: Margin can edit your own notes.** Click the pencil under the text box and say what to change. It finds the LaTeX source of the PDF you are reading, edits it and compiles it in the background. Every change is listed line by line, with **Undo**. It is off in every new chat and works only in folders you allow. See [Work mode](#work-mode).
- **Ask from a bar over the page.** Click the menu-bar icon or press `⌥⌘J`, then type a question straight away, or drag over an equation or figure first. The question goes to the open chat, a new one or a starred one.
- **Changed from 0.3.0:** `⌥⌘J` used to take a region screenshot only, and now opens this bar. Margin's menu has moved to a right-click on the menu-bar icon.

Earlier versions are in the [changelog](CHANGELOG.md).

## What it does

- **Floats over anything.** A bubble that stays on top of Preview, Skim, Safari, Chrome or any other app. It expands into a chat panel and minimizes back when you click outside it. While the panel is open, it fades almost to transparent when your mouse leaves it, so the page underneath stays readable. The fade level is adjustable.
- **Sees what you see.** Click the menu-bar icon (or press `⌥⌘J`) and drag over a region of the screen to attach an equation or paragraph, or attach the whole screen. The assistant can also take one screenshot of your reading window by itself when a question needs it. This is limited to one per question so it doesn't use up your quota.
- **Reads only what the question needs.** Margin opens the PDF in Preview or Skim, or the page or PDF in your browser (arXiv pages are read as the PDF), on your Mac. The assistant then searches it for a phrase, reads a few pages, or reads through to the end for a summary. When exact formulas or a figure matter, it looks at that page as an image, which also works for scans.
- **Shows what it read.** A line in the chat says each time which pages were read, searched or looked at.
- **Math that renders.** Replies are Markdown with KaTeX, so `$\pi_*(\mathrm{MU})$` comes out as typeset math, not raw TeX.
- **Claude or ChatGPT.** Everything here works with both. Choose a model from either in the menu under the text box: the newest of each family first, earlier versions under **Other Models**. A chat stays with the assistant it was started with.
- **Edits your own notes, if you let it.** Switch on Work mode (the pencil) and say what to change: it finds the LaTeX source of the PDF you are reading, edits it and compiles it while you read on. See [Work mode](#work-mode).
- **Quick settings.** Model, thinking effort and web search are one click away under the text box.
- **Keep the chats you care about.** Conversations are discarded by default. Click ☆ to save one, and reopen it later from History to continue it.
- **Drop files in.** Drop or paste PDFs and images onto the panel or the bubble. You can attach several papers and ask about them together.
- **Tell it who you are.** Write a sentence or two about your field and background (menu → **About You & Memory…**), for example "PhD student in number theory, new to physics", and answers are pitched at your level.
- **Memory, if you want it.** Off by default. When on, the assistant may keep a short note about your background, or about where you got to in a paper, for later chats. You can read and delete every note.
- **Your own instructions.** The default style is short and precise answers for researchers. For full control, rewrite the instructions in plain text (menu → Edit Instructions…).

![The start screen, a chat in dark mode, and the About you and Memory page](docs/panels.png)

<sub>The start screen, a chat in dark mode, and "About you" with memory switched on (it is off by default). Sample content.</sub>

## Is it for you?

**Pros**

- No context switching: ask about the passage in front of you without copying it into a browser tab.
- Uses the Claude or ChatGPT subscription you already have. Under the hood it is the same Claude Code or Codex you would run in a terminal, with a small set of reading tools.
- It can read a full paper, not only the visible page, and is careful about how much it reads.
- Proper math rendering. The default instructions are tuned for research reading: short, anchored to the passage, no unrequested "checking" of the paper.
- Free, open source (MIT), small (about 2 MB download), native Mac app.

**Cons and limitations**

- **macOS only** (macOS 13 Ventura or later, Apple Silicon or Intel).
- **Requires one of these:** Claude Code and a Claude plan that includes it (Pro, Max, or a Team/Enterprise seat with Claude Code), or Codex and a ChatGPT plan. Codex comes with every ChatGPT plan, but the Free and Go allowances are small. Questions count against your usual limits, and reading a long paper in full uses a noticeable share of them.
- **Not notarized by Apple** (that costs $99/year). The first launch needs one extra click in System Settings, see [Install](#install).
- **Scanned PDFs** can't be searched; their pages are viewed as images, a few per question.
- **Papers behind a login** in the browser: web pages work in Safari as they are. In Chromium browsers, turn on View → Developer → Allow JavaScript from Apple Events. PDFs behind a login have to be saved and opened in Preview, or dropped onto Margin.
- **Finding "the current document" automatically** works with Preview, Skim, Safari and Chromium-based browsers (Chrome, Arc, Brave, Edge, Vivaldi). For other apps, use screenshots or drop the PDF onto the panel.
- It is a reading companion, not a reference manager: no library, annotations or citation export.
- Margin is an independent project. It is not made or endorsed by Anthropic or OpenAI.

## Requirements

1. A Mac with macOS 13 or later.
2. **For Claude: Claude Code**, installed and signed in once. Follow the instructions at [claude.com/claude-code](https://claude.com/claude-code). Then open Terminal, run `claude`, and sign in with your Claude account. Margin finds Claude Code automatically whether you installed it with the native installer, Homebrew or npm, or only have the VS Code / Cursor extension.
3. **For ChatGPT: Codex**, version 0.150 (August 2026) or later. The current [ChatGPT app for Mac](https://chatgpt.com/download) includes it. Otherwise install [Codex itself](https://developers.openai.com/codex/cli) or its VS Code / Cursor extension. Then choose a ChatGPT model in Margin and click **Sign in with ChatGPT**, which opens your browser. You do this once, even if you already use Codex, because Margin keeps its sign-in separate.

You need 2 or 3, not both.

## Install

### Download (recommended)

1. Download `Margin-x.y.z.zip` from the [latest release](https://github.com/RuiWenZzZz/Margin/releases/latest) and double-click it to unzip.
2. Drag **Margin.app** into your **Applications** folder.
3. Open Margin. macOS will say it "cannot verify" the app, because the app isn't notarized. Click **Done**.
4. Open **System Settings → Privacy & Security**, scroll down to the Security section and click **Open Anyway** next to "Margin was blocked…". Confirm with your password.

You only do this once. On macOS 14 or earlier you can instead right-click Margin.app, choose **Open**, then click **Open**.

<details>
<summary>Prefer Terminal?</summary>

After moving the app to Applications, this removes the "downloaded from the internet" flag so it opens normally:

```sh
xattr -dr com.apple.quarantine /Applications/Margin.app
```
</details>

### Build from source

Building it yourself avoids the security prompt altogether. You need the Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

```sh
git clone https://github.com/RuiWenZzZz/Margin.git
cd Margin
./build.sh            # installs to ~/Applications, or updates Margin in /Applications if it is there
open ~/Applications/Margin.app
```

## First run

Margin lives in the menu bar (speech-bubble icon) and as a floating bubble. It has no Dock icon.

macOS asks for two permissions the first time each feature is used. Both are optional:

| Permission | Needed for | If you decline |
|---|---|---|
| **Screen Recording** (System Settings → Privacy & Security) | Region and screen screenshots, and the assistant's own screenshot | The document itself can still be read |
| **Automation** (control of Preview, Safari, Chrome…) | Finding which PDF or web page you are reading, and reloading Skim | Drop the PDF onto the panel instead |

After granting Screen Recording, quit and reopen Margin (macOS requires this).

Then tell Margin about yourself: open the menu (⋯ in the panel, or right-click the menu-bar icon) and choose **About You & Memory…**. A sentence about your field and what you are comfortable with is enough. You can change it any time; it applies from your next message.

## Using it

| | |
|---|---|
| `⌥⌘K` | Show or hide the panel |
| `⌥⌘J`, or click the menu-bar icon | Ask from a bar over the page: type, or drag over an equation or figure first. `Esc` closes it |
| `Esc` | Minimize to the bubble |
| `Enter` / `Shift-Enter` | Send / new line |
| Buttons under the text box | Screenshot a region (press Space to pick a whole window), screenshot the screen, attach the document you are reading, web search on or off |
| ☆ | Save this conversation; the clock button lists saved ones |
| **Copy** under an answer | Copies its Markdown and TeX source |
| ⋯ menu | Model, thinking effort, fading and its opacity, minimize-on-click-outside, automatic screenshots, memory, web search, About You & Memory…, Edit Instructions… |

You don't need to attach the paper you are reading: Margin finds it. The top line of the panel shows which one. Attach it if you want the chat to stay with that paper while you switch windows.

The bubble can be dragged anywhere and remembers its position. Right-click it, or the menu-bar icon, for the menu.

Tips:

- "Summarize this paper" reads the document as far as needed. Follow-up questions use what has already been read, so it doesn't re-read the whole paper.
- For a question about one equation, a region screenshot (`⌥⌘J`) is the fastest and cheapest.
- Fable, the largest Claude model, may draw on paid usage credits instead of your plan, depending on the plan. Claude Code's own `/model` menu shows whether it does for you.
- Haiku or a small ChatGPT model with low effort is quick for small questions. Opus or the top ChatGPT model with higher effort is better for hard ones.

## Work mode

For your own notes and drafts. Open the PDF as usual, click the pencil under the text box, and ask for a change: "in Lemma 2.3, assume $G$ is finite and adjust the proof". Then click away and read on. The bubble spins while the assistant works and shows a dot when it is done or has a question.

- **Finding the source.** It looks for the `.tex` file of the same name next to the PDF or one folder up, then at what SyncTeX recorded. If that fails it asks you. A `% !TEX root` line is followed to the main file.
- **Compiling** uses your own TeX: `latexmk` with pdfLaTeX, or XeLaTeX or LuaLaTeX if the source asks for them. If a change breaks the document, the assistant reads the error and repairs it. Skim shows the new PDF at once.
- **What changed** is listed under the answer, line by line, with an **Undo** button that restores the files and compiles again. Undo leaves a file alone if you have edited it since.

What it may do:

| | |
|---|---|
| Read and change LaTeX, BibTeX and plain text files, and create new ones and folders for them | In folders you have allowed. It asks the first time; ⋯ → **Work Folders** lists and removes them |
| Compile | In those folders, in a macOS sandbox that can write only there and has no network |
| Change code or other text files | Asks for each file |
| Run any other command | Shows you the command each time, and runs it in the same sandbox if you agree |
| Hidden files, latexmk's settings, your home folder as a whole, system folders | Never |

Work mode is off in every new chat, and without it Margin can't change anything, so papers by others stay read-only. Save your file in your editor before asking: Margin can't see unsaved changes. A project on Overleaf has to be synced to your Mac first.

To check the sandbox and your TeX on your Mac: `/Applications/Margin.app/Contents/MacOS/Margin --check-work`.

## Cost and usage

Margin itself is free. Each question is a normal Claude Code or Codex request on your subscription and counts toward the same usage limits as using them in your terminal. Margin keeps that usage down:

- PDFs are never sent whole. The assistant searches or reads the pages it needs, and long bibliographies are skipped.
- Claude Code and Codex start with Margin's own short instructions and a few small tools, not your projects or their full toolset. Codex still adds a few thousand tokens of its own to each chat; turning web search off makes that smaller.
- Screenshots are limited to one per question and page images to four, and images are scaled to a size that keeps formulas legible.
- With Claude, the conversation stays cached for an hour, so a pause while you read doesn't mean paying for the paper again.
- Once a chat is long enough to matter, the panel shows how much each question re-reads. Start a new chat when you change topic.

Margin deliberately ignores any `ANTHROPIC_API_KEY` or `OPENAI_API_KEY` in your environment, so it never bills an API account by accident.

## Privacy

- Margin has no server, account, analytics or telemetry, and it switches off the telemetry of Claude Code and Codex for its own sessions.
- Your questions, the screenshots you attach, and the parts of a document that the assistant reads are sent to the company whose assistant you chose: to Anthropic through Claude Code, or to OpenAI through Codex, exactly as if you had used those yourself. That company's privacy terms for your plan apply. Nothing from a chat with one is sent to the other. The chat shows each time what was read.
- With web search on, the assistant can also send search terms and fetch pages. Turn it off with the globe button.
- A chat you don't star is deleted when you start a new one or quit: the transcript kept by Claude Code or Codex, copies of files you dropped, everything. Leftovers from a crash are removed at the next launch.
- On your Mac, in `~/Library/Application Support/Margin` (readable only by your account), Margin keeps your instructions, the chats you starred, and, only if you turn on Memory, the notes. The notes and "About you" are shared by both assistants. "About you" and other settings are in the app's preferences.
- In Work mode, the parts of your source files that the assistant reads are sent to it like the parts of a paper. With web search on it could also put words from them into a search, though it is told not to; turn web search off for a private draft. Earlier versions of changed files are kept in the same folder on your Mac for two weeks, also when the chat isn't saved.
- The ChatGPT sign-in is done by Codex in your browser; Margin never sees your password. Codex keeps the resulting key in that same folder, in `codex/auth.json`, which only your account can read. **Sign Out of ChatGPT** in the menu ends it and deletes the file. Your usual Codex settings and history in `~/.codex` are not read or changed.
- Margin asks your reading app for the document only when you open the panel or ask a question. For web pages it takes the page your browser already has, including pages behind a login, but the assistant only gets it if your question needs it.
- Documents and web pages can contain text that tries to give the assistant orders. Margin tells it to treat that as content, and unless you switch on Work mode it can't change anything on your Mac except adding a note to Margin's memory when that is on. In Work mode the limits are the ones [above](#work-mode); they are enforced by Margin and macOS, not left to the assistant. In Codex, running commands is switched off, and its file-editing tool, which can't be removed, is blocked by a read-only sandbox.

## Troubleshooting

- **"Claude Code not found"**: install Claude Code and run `claude` once in Terminal. If it lives somewhere unusual, point Margin at it:
  `defaults write local.margin.reader claudePath /full/path/to/claude`
- **"Codex not found"**: install the ChatGPT app for Mac or Codex. If it lives somewhere unusual:
  `defaults write local.margin.reader codexPath /full/path/to/codex`
- **ChatGPT asks you to sign in again**: click **Sign in with ChatGPT** above the text box. If the browser page can't connect back, close any other Codex sign-in that is still waiting and try again.
- **With Claude, an error about logging in or the API key**: run `claude` in Terminal and sign in (`/login`).
- **Screenshots come out blank or only show the desktop**: grant Screen Recording, then quit and reopen Margin.
- **Document button does nothing**: allow Margin to control your reader under System Settings → Privacy & Security → Automation.
- **Anything else**: turn on the debug log with `defaults write local.margin.reader debugLog -bool true`, reopen Margin and try again. The log is `~/Library/Application Support/Margin/claude-code.log`. It contains your conversation, so check it before sharing, and turn it off again with `-bool false`, which deletes it at the next launch. Then [open an issue](https://github.com/RuiWenZzZz/Margin/issues).

## Uninstall

Quit Margin from its menu, then:

```sh
rm -rf /Applications/Margin.app ~/Applications/Margin.app
rm -rf ~/Library/Application\ Support/Margin
defaults delete local.margin.reader
```

You can also reset its permissions in System Settings → Privacy & Security.

## How it works

For the curious and for contributors:

- **App**: Swift/AppKit, seven files. `Sources/main.swift` is the app: a floating `NSPanel` hosting a WKWebView chat UI (`web/`: plain HTML/CSS/JS with vendored KaTeX, marked and DOMPurify). `Sources/Reader.swift` is everything the assistant can call. `Sources/Quick.swift` is the bar over the page, `Sources/Codex.swift` the ChatGPT side, `Sources/Models.swift` the model menu, `Sources/Work.swift` Work mode's tools and limits, and `Sources/WorkPanel.swift` its part of the panel. There is no Xcode project; `build.sh` calls `swiftc` directly.
- **Claude**: one long-running `claude -p --input-format stream-json --output-format stream-json` process per conversation. It uses its own working directory, its own system prompt (`instructions.md`, then your "About you" text, then a few rules about the tools; print it with `Margin.app/Contents/MacOS/Margin --print-system-prompt`), and `--setting-sources ""` so your Claude Code projects, CLAUDE.md files and other MCP servers are not loaded. Changing the model or effort restarts the process with `--resume`, so the conversation continues.
- **ChatGPT**: one `codex app-server` process per conversation, spoken to in JSON-RPC, with the same instructions and tools. It gets its own `CODEX_HOME` inside Margin's folder and a `config.toml` that Margin writes, which switches off everything but Margin's tools and web search. Codex's databases go to a folder that is deleted when the process ends; a starred chat is reopened from its transcript.
- **Models**: both lists come from Claude Code and Codex themselves, so new models appear without an update of Margin.
- **Tools**: Margin's own binary doubles as an MCP server (`Margin --mcp`) providing:
  - `read_document`: search, page ranges, page images, or reading on from a remembered position, using PDFKit. A PDF that changed on disk, such as a draft you recompiled, is read again;
  - `screenshot`: the front window of your reading app, at most one per question;
  - `remember`: adds a note, only offered when Memory is on;
  - `open_source`, `read_file`, `search_files`, `edit_file`, `compile`, `run_command`: only offered in Work mode. These are Margin's own rather than Claude Code's or Codex's, so both have the same limits and the same Undo.
- **Preview builds**: `./build.sh --preview` installs "Margin Preview" next to the Margin you use, with its own settings, permissions and data. Quit one before using the other, since they share the keyboard shortcuts.
- **Current document detection**: AppleScript asks Preview, Skim, Safari or the Chromium-based browser for the open file or URL.

## License

[MIT](LICENSE). Bundled third-party libraries are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Margin is an independent project and is not affiliated with or endorsed by Anthropic or OpenAI. "Claude" and "Claude Code" are trademarks of Anthropic; "ChatGPT" and "Codex" are trademarks of OpenAI.
