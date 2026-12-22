<img src="docs/icon.png" width="112" alt="Margin app icon">

# Margin

**A floating Claude window for reading papers on the Mac.** Margin sits beside your PDF viewer or browser as a small bubble. Click it (or press `⌥⌘K`) to ask a question about what you are reading: an equation, a lemma, a figure, or the whole paper. Answers render LaTeX properly. Click anywhere else and it shrinks back to a bubble.

Margin runs on [Claude Code](https://claude.com/claude-code) with your existing Claude subscription, so there is no API key to set up and no per-token billing.

![Demo: opening Margin beside a page of notes, asking about a theorem, then dragging over an example to ask about it](docs/demo.gif)

<sub>A demo of Margin's panel with sample notes and a sample conversation. Waiting times are shortened.</sub>

## What it does

- **Floats over anything.** A bubble that stays on top of Preview, Skim, Safari, Chrome or any other app. It expands into a chat panel and minimizes back when you click outside it. While the panel is open, it fades almost to transparent when your mouse leaves it, so the page underneath stays readable. The fade level is adjustable.
- **Sees what you see.** Drag over a region of the screen (`⌥⌘J`) to attach an equation or paragraph, or attach the whole screen. Claude can also take one screenshot of your reading window by itself when a question needs it. This is limited to one per question so it doesn't use up your quota.
- **Reads only what the question needs.** Margin opens the PDF in Preview or Skim, or the page or PDF in your browser (arXiv pages are read as the PDF), on your Mac. Claude then searches it for a phrase, reads a few pages, or reads through to the end for a summary. When exact formulas or a figure matter, it looks at that page as an image, which also works for scans.
- **Shows what it read.** A line in the chat says each time which pages Claude read, searched or looked at.
- **Math that renders.** Replies are Markdown with KaTeX, so `$\pi_*(\mathrm{MU})$` comes out as typeset math, not raw TeX.
- **Quick settings.** Model (Opus, Sonnet or Haiku), thinking effort and web search are one click away above the text box.
- **Keep the chats you care about.** Conversations are discarded by default. Click ☆ to save one, and reopen it later from History to continue it.
- **Drop files in.** Drop or paste PDFs and images onto the panel or the bubble. You can attach several papers and ask about them together.
- **Tell it who you are.** Write a sentence or two about your field and background (menu → **About You & Memory…**), for example "PhD student in number theory, new to physics", and answers are pitched at your level.
- **Memory, if you want it.** Off by default. When on, Claude may keep a short note about your background, or about where you got to in a paper, for later chats. You can read and delete every note.
- **Your own instructions.** The default style is short and precise answers for researchers. For full control, rewrite the instructions in plain text (menu → Edit Instructions…).

![The start screen, a chat in dark mode, and the About you and Memory page](docs/panels.png)

<sub>The start screen, a chat in dark mode, and "About you" with memory switched on (it is off by default). Sample content.</sub>

## Is it for you?

**Pros**

- No context switching: ask about the passage in front of you without copying it into a browser tab.
- Uses the Claude subscription you already have. Under the hood it is the same Claude Code you would run in a terminal, with a small set of reading tools.
- It can read a full paper, not only the visible page, and is careful about how much it reads.
- Proper math rendering. The default instructions are tuned for research reading: short, anchored to the passage, no unrequested "checking" of the paper.
- Free, open source (MIT), small (about 2 MB download), native Mac app.

**Cons and limitations**

- **macOS only** (macOS 13 Ventura or later, Apple Silicon or Intel).
- **Requires Claude Code and a Claude plan that includes it** (Pro, Max, or a Team/Enterprise seat with Claude Code). Questions count against your usual Claude usage limits. Reading a long paper in full uses a noticeable share of them.
- **Not notarized by Apple** (that costs $99/year). The first launch needs one extra click in System Settings, see [Install](#install).
- **Scanned PDFs** can't be searched; Claude views their pages as images, a few per question.
- **Papers behind a login** in the browser: web pages work in Safari as they are. In Chromium browsers, turn on View → Developer → Allow JavaScript from Apple Events. PDFs behind a login have to be saved and opened in Preview, or dropped onto Margin.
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
./build.sh            # installs to ~/Applications, or updates Margin in /Applications if it is there
open ~/Applications/Margin.app
```

## First run

Margin lives in the menu bar (speech-bubble icon) and as a floating bubble. It has no Dock icon.

macOS asks for two permissions the first time each feature is used. Both are optional:

| Permission | Needed for | If you decline |
|---|---|---|
| **Screen Recording** (System Settings → Privacy & Security) | Region and screen screenshots, and Claude's own screenshot | Claude can still read the document itself |
| **Automation** (control of Preview, Safari, Chrome…) | Finding which PDF or web page you are reading | Drop the PDF onto the panel instead |

After granting Screen Recording, quit and reopen Margin (macOS requires this).

Then tell Margin about yourself: open the menu (⋯ in the panel, or the menu-bar icon) and choose **About You & Memory…**. A sentence about your field and what you are comfortable with is enough. You can change it any time; it applies from your next message.

## Using it

| | |
|---|---|
| `⌥⌘K` | Show or hide the panel |
| `⌥⌘J` | Screenshot a region straight into the chat (press Space to pick a whole window) |
| `Esc` | Minimize to the bubble |
| `Enter` / `Shift-Enter` | Send / new line |
| Buttons under the text box | Screenshot a region, screenshot the screen, attach the document you are reading, web search on or off |
| ☆ | Save this conversation; the clock button lists saved ones |
| **Copy** under an answer | Copies its Markdown and TeX source |
| ⋯ menu | Model, thinking effort, fading and its opacity, minimize-on-click-outside, automatic screenshots, memory, web search, About You & Memory…, Edit Instructions… |

You don't need to attach the paper you are reading: Margin finds it. The top line of the panel shows which one. Attach it if you want the chat to stay with that paper while you switch windows.

The bubble can be dragged anywhere and remembers its position. Right-click it for the menu.

Tips:

- "Summarize this paper" reads the document as far as needed. Follow-up questions use what Claude has already read, so it doesn't re-read the whole paper.
- For a question about one equation, a region screenshot (`⌥⌘J`) is the fastest and cheapest.
- Haiku with low effort is quick for small questions. Opus with higher effort is better for hard ones.

## Cost and usage

Margin itself is free. Each question is a normal Claude Code request on your subscription and counts toward the same usage limits as Claude Code in your terminal. Margin keeps that usage down:

- PDFs are never sent whole. Claude searches or reads the pages it needs, and long bibliographies are skipped.
- Claude Code starts with Margin's own short instructions and a few small tools, not your projects or its full toolset. Tools that are switched off cost nothing.
- Screenshots are limited to one per question and page images to four, and images are scaled to the size Claude can use.
- The conversation stays cached for an hour, so a pause while you read doesn't mean paying for the paper again.
- Once a chat is long enough to matter, the panel shows how much each question re-reads. Start a new chat when you change topic.

Margin deliberately ignores any `ANTHROPIC_API_KEY` in your environment, so it never bills an API account by accident.

## Privacy

- Margin has no server, account, analytics or telemetry, and it switches off Claude Code's telemetry and error reports for its own sessions.
- Your questions, the screenshots you attach, and the parts of a document that Claude reads are sent to Anthropic through your own Claude Code, exactly as if you had used Claude Code yourself. Anthropic's privacy terms for your plan apply. The chat shows each time what was read.
- With web search on, Claude can also send search terms and fetch pages. Turn it off with the globe button.
- A chat you don't star is deleted when you start a new one or quit: Claude Code's transcript, copies of files you dropped, everything. Leftovers from a crash are removed at the next launch.
- On your Mac, in `~/Library/Application Support/Margin` (readable only by your account), Margin keeps your instructions, the chats you starred, and, only if you turn on Memory, Claude's notes. "About you" and other settings are in the app's preferences.
- Margin asks your reading app for the document only when you open the panel or ask a question. For web pages it takes the page your browser already has, including pages behind a login, but Claude only gets it if your question needs it.
- Documents and web pages can contain text that tries to give Claude orders. Margin tells Claude to treat it as content, and Claude has no tools that change anything on your Mac except adding a note to Margin's memory when that is on.

## Troubleshooting

- **"Claude Code not found"**: install Claude Code and run `claude` once in Terminal. If it lives somewhere unusual, point Margin at it:
  `defaults write local.margin.reader claudePath /full/path/to/claude`
- **An error about logging in or the API key**: run `claude` in Terminal and sign in (`/login`).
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

- **App**: Swift/AppKit, two files. `Sources/main.swift` is the app: a floating `NSPanel` hosting a WKWebView chat UI (`web/`: plain HTML/CSS/JS with vendored KaTeX, marked and DOMPurify). `Sources/Reader.swift` is everything Claude can call. There is no Xcode project; `build.sh` calls `swiftc` directly.
- **Backend**: one long-running `claude -p --input-format stream-json --output-format stream-json` process per conversation. It uses its own working directory, its own system prompt (`instructions.md`, then your "About you" text, then a few rules about the tools; print it with `Margin.app/Contents/MacOS/Margin --print-system-prompt`), and `--setting-sources ""` so your Claude Code projects, CLAUDE.md files and other MCP servers are not loaded. Changing the model or effort restarts the process with `--resume`, so the conversation continues.
- **Tools**: Margin's own binary doubles as an MCP server (`Margin --mcp`) providing:
  - `read_document`: search, page ranges, page images, or reading on from a remembered position, using PDFKit. A PDF that changed on disk, such as a draft you recompiled, is read again;
  - `screenshot`: the front window of your reading app, at most one per question;
  - `remember`: adds a note, only offered when Memory is on.
- **Current document detection**: AppleScript asks Preview, Skim, Safari or the Chromium-based browser for the open file or URL.

## License

[MIT](LICENSE). Bundled third-party libraries are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Margin is an independent project and is not affiliated with or endorsed by Anthropic. "Claude" and "Claude Code" are trademarks of Anthropic.
