# Margin

**A floating Claude window for reading papers on the Mac.** Margin sits beside your PDF viewer or browser as a small bubble. Click it (or press `⌥⌘K`) to ask a question about what you are reading: an equation, a lemma, a figure, or the whole paper. Answers render LaTeX properly. Click anywhere else and it shrinks back to a bubble.

Margin runs on [Claude Code](https://claude.com/claude-code) with your existing Claude subscription, so there is no API key to set up and no per-token billing.

<!-- Screenshot or short GIF goes here, e.g.:
![Margin next to a paper in Preview](docs/screenshot.png)
-->

## What it does

- **Floats over anything.** A bubble that stays on top of Preview, Skim, Safari, Chrome or any other app. It expands into a chat panel and minimizes back when you click outside it. While the panel is open, it fades almost to transparent when your mouse leaves it, so the page underneath stays readable. The fade level is adjustable.
- **Sees what you see.** Drag over a region of the screen (`⌥⌘J`) to attach an equation or paragraph, or attach the whole screen. Claude can also take one screenshot of your reading window by itself when a question needs it. This is limited to one per question so it doesn't use up your quota.
- **Reads the whole paper when needed.** Margin can extract the text of the PDF open in Preview or Skim, or of the page or PDF open in your browser (arXiv abstract pages are read as the PDF). Claude decides how much to read: a few pages for a local question, the whole paper for a summary.
- **Math that renders.** Replies are Markdown with KaTeX, so `$\pi_*(\mathrm{MU})$` comes out as typeset math, not raw TeX.
- **Quick settings.** Model (Opus, Sonnet or Haiku), thinking effort and web search are one click away above the text box.
- **Keep the chats you care about.** Conversations are discarded by default. Click ☆ to save one, and reopen it later from History to continue it.
- **Drop files in.** Drop or paste PDFs and images onto the panel or the bubble.
- **Tell it who you are.** Write a sentence or two about your field and background (menu → **About You…**), for example "PhD student in number theory, new to physics", and answers are pitched at your level.
- **Your own instructions.** The default style is short and precise answers for researchers. For full control, rewrite the instructions in plain text (menu → Edit Instructions…).

## Is it for you?

**Pros**

- No context switching: ask about the passage in front of you without copying it into a browser tab.
- Uses the Claude subscription you already have. Under the hood it is the same Claude Code you would run in a terminal, with a small set of reading tools.
- It can read a full paper, not only the visible page, and is careful about how much it reads and screenshots.
- Proper math rendering. The default instructions are tuned for research reading: short, anchored to the passage, no unrequested "checking" of the paper.
- Free, open source (MIT), small (about 1 MB download), native Mac app.

**Cons and limitations**

- **macOS only** (macOS 13 Ventura or later, Apple Silicon or Intel).
- **Requires Claude Code and a Claude plan that includes it** (Pro, Max, or a Team/Enterprise seat with Claude Code). Questions count against your usual Claude usage limits. Reading a long paper in full uses a sizeable share of them.
- **Not notarized by Apple** (that costs $99/year). The first launch needs one extra click in System Settings, see [Install](#install).
- **No OCR.** Scanned PDFs without a text layer can only be read through screenshots.
- **Finding "the current document" automatically** works with Preview, Skim, Safari and Chromium-based browsers (Chrome, Arc, Brave, Edge, Vivaldi). For other apps, use screenshots or drop the PDF onto the panel.
- It is a reading companion, not a reference manager: no library, annotations or citation export.
- Margin is an independent project. It is not made or endorsed by Anthropic.

## Requirements

1. A Mac with macOS 13 or later.
2. **Claude Code**, installed and signed in once. Follow the instructions at [claude.com/claude-code](https://claude.com/claude-code). Then open Terminal, run `claude`, and sign in with your Claude account. Margin finds Claude Code automatically whether you installed it with the native installer, Homebrew or npm, or only have the VS Code / Cursor extension.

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
./build.sh            # builds and installs to ~/Applications/Margin.app
open ~/Applications/Margin.app
```

## First run

Margin lives in the menu bar (speech-bubble icon) and as a floating bubble. It has no Dock icon.

macOS asks for two permissions the first time each feature is used. Both are optional:

| Permission | Needed for | If you decline |
|---|---|---|
| **Screen Recording** (System Settings → Privacy & Security) | Region and screen screenshots, and Claude's own screenshot | Use the Document button or drop files instead |
| **Automation** (control of Preview, Safari, Chrome…) | Finding which PDF or web page you are reading | Drop the PDF onto the panel instead |

After granting Screen Recording, quit and reopen Margin (macOS requires this).

Then tell Margin about yourself: open the menu (⋯ in the panel, or the menu-bar icon) and choose **About You…**. A sentence about your field and what you are comfortable with is enough. You can change it any time; it applies from your next message.

## Using it

| | |
|---|---|
| `⌥⌘K` | Show or hide the panel |
| `⌥⌘J` | Screenshot a region straight into the chat (press Space to pick a whole window) |
| `Esc` | Minimize to the bubble |
| `Enter` / `Shift-Enter` | Send / new line |
| **Region**, **Screen** | Attach a screenshot |
| **Document** | Attach the paper or page you are reading |
| ☆ | Save this conversation; **History** lists saved ones |
| ⋯ menu | Model, thinking effort, fading and its opacity, minimize-on-click-outside, automatic screenshots, web search, About You…, Edit Instructions… |

The bubble can be dragged anywhere and remembers its position. Right-click it for the menu.

Tips:

- "Summarize this paper" reads the document as far as needed. Follow-up questions use what Claude has already read, so it doesn't re-read the whole paper.
- For a question about one equation, a region screenshot (`⌥⌘J`) is the fastest and cheapest.
- Haiku with low effort is quick for small questions. Opus with higher effort is better for hard ones.

## Cost and usage

Margin itself is free. Each question is a normal Claude Code request on your subscription and counts toward the same usage limits as Claude Code in your terminal. Margin keeps that usage down: it starts Claude Code with its own short instructions and only three tools (document reader, screenshot, optional web search), not your projects or Claude Code's full toolset. It also limits automatic screenshots to one per question.

Margin deliberately ignores any `ANTHROPIC_API_KEY` in your environment, so it never bills an API account by accident.

## Privacy

- Margin has no server, account, analytics or telemetry.
- Your questions, and the screenshots and documents you attach or that Claude reads, are sent to Anthropic through your own Claude Code, exactly as if you had used Claude Code yourself. Anthropic's privacy terms for your plan apply.
- Locally, Margin keeps its settings (including your "About you" text), your instructions (`~/Library/Application Support/Margin/instructions.md`), saved chats (`…/Margin/saved/`) and a debug log of Claude Code's output (`…/Margin/claude-code.log`). Unsaved conversations are deleted when you start a new chat or quit.

## Troubleshooting

- **"Claude Code not found"**: install Claude Code and run `claude` once in Terminal. If it lives somewhere unusual, point Margin at it:
  `defaults write local.margin.reader claudePath /full/path/to/claude`
- **An error about logging in or the API key**: run `claude` in Terminal and sign in (`/login`).
- **Screenshots come out blank or only show the desktop**: grant Screen Recording, then quit and reopen Margin.
- **Document button does nothing**: allow Margin to control your reader under System Settings → Privacy & Security → Automation.
- **Anything else**: look at `~/Library/Application Support/Margin/claude-code.log` and [open an issue](https://github.com/RuiWenZzZz/Margin/issues).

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

- **App**: a single Swift/AppKit file (`Sources/main.swift`) with a floating `NSPanel` hosting a WKWebView chat UI (`web/`: plain HTML/CSS/JS with vendored KaTeX, marked and DOMPurify). There is no Xcode project; `build.sh` calls `swiftc` directly.
- **Backend**: one long-running `claude -p --input-format stream-json --output-format stream-json` process per conversation. It uses its own working directory, its own system prompt (`instructions.md`, then your "About you" text, then a few rules about the tools; print it with `Margin.app/Contents/MacOS/Margin --print-system-prompt`), and `--setting-sources ""` so your Claude Code projects, CLAUDE.md files and other MCP servers are not loaded. Changing the model or effort restarts the process with `--resume`, so the conversation continues.
- **Tools**: Margin's own binary doubles as an MCP server (`Margin --mcp`) providing:
  - `read_document`: text extraction with PDFKit, in pieces small enough for Claude Code to accept whole, with a reading cursor so "continue" picks up where it stopped;
  - `screenshot`: the front window of your reading app, at most one per question.
- **Current document detection**: AppleScript asks Preview, Skim, Safari or the Chromium-based browser for the open file or URL.

## License

[MIT](LICENSE). Bundled third-party libraries are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Margin is an independent project and is not affiliated with or endorsed by Anthropic. "Claude" and "Claude Code" are trademarks of Anthropic.
