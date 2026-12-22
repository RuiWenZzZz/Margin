# Changelog

## 0.4.0

**Work mode**
- Margin can now change your own notes. Switch on the pencil, say what to change, and Claude or ChatGPT finds the LaTeX source of the PDF you are reading, edits it and compiles it in the background. If the compile fails, it repairs what it broke.
- Every change is shown line by line, with Undo.
- Off in every new chat. It works only in folders you allow, compiles in a macOS sandbox without network, and asks before changing code or running any other command.
- `Margin --check-work` tests all this on your Mac.

**Ask from anywhere**
- Click the menu-bar icon, or press ⌥⌘J, and a small bar appears over the page. Type a question straight away, or drag over an equation or figure first to attach it. The region stays marked while you type.
- The bar sends to the open chat, a new one or a starred one. Esc closes it.
- The menu is now under a right-click on the menu-bar icon.

**Also**
- `./build.sh --preview` installs a test copy next to the Margin you use.

## 0.3.0

**ChatGPT**
- Margin now works with ChatGPT as well as Claude, on your own ChatGPT plan: reading and searching papers, page images, screenshots, web search, memory, About you and saved chats. It runs on OpenAI's Codex, which the ChatGPT app for Mac includes.
- The model menu lists both the same way: the newest model of each family with its version, and earlier ones under Other Models. A chat stays with the assistant it was started with; picking one from the other company offers a new chat.
- Sign in from the panel, sign out from the menu.
- If Codex is installed and Claude Code isn't, Margin starts with ChatGPT.

**Also**
- Deleting a saved chat now deletes its transcript at once, instead of at the next launch.
- Starting a new chat during a reply no longer leaves the bubble spinning.

## 0.2.1

- New look, matching [ruiwenzzzz.github.io](https://ruiwenzzzz.github.io/): STIX Two type, a solid blue band, coral for highlights. The bubble, the app icon and the project page follow it. Everything works as before.

## 0.2.0

**Reading**
- PDFs are no longer sent whole. Claude searches the paper, reads the pages it needs, or reads on to the end, which uses far fewer tokens.
- Claude can look at a page as an image, for exact formulas, figures and scanned papers.
- Several attached papers can be discussed together.
- Web pages keep their formulas as TeX (Wikipedia, nLab, arXiv-style HTML, KaTeX, WordPress), and pages behind a login work in Safari.
- A recompiled PDF is read afresh, and changing the model or effort no longer loses the reading position.
- Inline math that wraps over a line now renders.

**Memory and privacy**
- Optional memory: short notes about you or about a paper, kept on your Mac, visible and deletable. Off by default.
- The debug log is off by default; the old one is deleted. Unsaved chats now leave nothing behind, even after a crash.
- Claude Code's telemetry and error reports are switched off for Margin's sessions.
- The chat shows what Claude read, searched or looked at.

**Panel**
- An app icon.
- New look: one compact box for typing, attaching and settings, and one-click starting points.
- Copy button for answers, the open document's name at the top, and a hint when a chat gets expensive.

## 0.1.1

- **About you**: a new menu item where you describe your field and background in a sentence or two. Margin adds it to Claude's instructions, so answers are pitched at your level without editing the instructions file. It applies from your next message. The empty chat shows a hint until you set it.
- Edit Instructions… now opens the file in TextEdit when no app is set for `.md` files.
- New Conversation shows the start-up help again.

## 0.1.0

First public release.

- Floating bubble that expands into a chat panel (`⌥⌘K`), minimizes when you click outside, and fades when the mouse leaves (adjustable opacity).
- Region and screen screenshots (`⌥⌘J`), plus at most one automatic screenshot per question by Claude.
- Reads the PDF or web page you are viewing (Preview, Skim, Safari, Chromium browsers; arXiv pages read as the PDF).
- Markdown and KaTeX rendering.
- Model, effort and web search controls; editable instructions.
- Saved conversations (☆) that can be reopened and continued.
- Runs on Claude Code with your Claude subscription; universal build for Apple Silicon and Intel.
