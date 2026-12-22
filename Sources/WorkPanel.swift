// Work mode in the app: the switch, the questions the tools ask, what changed and Undo.
// The tools themselves are in Work.swift.

import Cocoa

extension AppDelegate {
    // MARK: Switching on and off

    @objc func toggleWork() {
        guard !busy else {
            send(["type": "notice", "text": "Wait for the current reply to finish (or press Stop) before switching Work mode."])
            pushConfig()
            return
        }
        Settings.work.toggle()
        refreshMenus()
        send(["type": "notice", "text": Settings.work
              ? "Work mode is on for this chat. Ask for a change, and \(Settings.engine.name) edits the LaTeX source of what you are reading and compiles it. It asks before using a new folder or running a command."
              : "Work mode is off. Nothing on your Mac can be changed."])
    }

    func workFoldersMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let folders = Work.folders
        let head = NSMenuItem(title: folders.isEmpty ? "No folders allowed yet" : "Allowed. Click one to remove it:", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for f in folders {
            let i = NSMenuItem(title: Work.short(f), action: #selector(removeWorkFolder(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = f
            menu.addItem(i)
        }
        menu.addItem(.separator())
        let add = NSMenuItem(title: "Add Folder…", action: #selector(addWorkFolder), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        let old = NSMenuItem(title: "Show Earlier Versions in Finder", action: #selector(showVersions), keyEquivalent: "")
        old.target = self
        old.isEnabled = FileManager.default.fileExists(atPath: Work.changesURL.path)
        menu.addItem(old)
        return menu
    }

    @objc func addWorkFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Allow"
        panel.message = "In Work mode, Margin may change the notes in this folder and everything inside it."
        capturing = true        // keeps the panel from minimizing meanwhile
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] answer in
            guard let self else { return }
            self.capturing = false
            guard answer == .OK, let url = panel.url else { return }
            let problem = Work.allow(url.path)
            self.expand()
            self.send(["type": problem == nil ? "notice" : "error",
                       "text": problem ?? "Work mode may now change notes in \(Work.short(Work.real(url.path)))."])
            self.refreshMenus()
        }
    }

    @objc func removeWorkFolder(_ s: NSMenuItem) {
        guard let f = s.representedObject as? String else { return }
        Work.remove(f)
        refreshMenus()
        send(["type": "notice", "text": "Margin can no longer change anything in \(Work.short(f))."])
    }

    @objc func showVersions() { NSWorkspace.shared.open(Work.changesURL) }

    // MARK: While the assistant works

    /// Looks for questions from the tools, which run in another process.
    func startWork() {
        workTimer?.invalidate()
        askedID = ""
        workTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            let q = Work.question
            let id = q?["id"] as? String ?? ""
            guard id != self.askedID else { return }
            self.askedID = id
            guard var q, !id.isEmpty, q["turn"] as? Int == self.turnCounter else {
                self.send(["type": "questionDone"])
                return
            }
            let subject = q["subject"] as? String ?? ""
            q["type"] = "question"
            q["who"] = Settings.engine.name
            if q["kind"] as? String != "command" { q["subject"] = Work.short(subject) }
            q["folder"] = Work.short(q["folder"] as? String ?? "")
            self.send(q)
            if !self.chat.isVisible { self.bubbleView.unread = true }
        }
    }

    func answerWork(_ id: String, allow: Bool) {
        Work.answer(id, allow: allow)
        refreshMenus()      // a folder may have been added
    }

    /// The reply is over: shows what was changed for it.
    func finishWork() {
        workTimer?.invalidate()
        workTimer = nil
        askedID = ""
        send(["type": "questionDone"])
        let files = Changes.load(turnCounter)
        guard !files.isEmpty else { return }
        let base = Changes.project(turnCounter)?.dir ?? ""
        let shown = files.map { f -> [String: Any] in
            let path = f["path"] as? String ?? ""
            let hunks = (f["hunks"] as? [[String: Any]] ?? []).prefix(20).map { h -> [String: Any] in
                ["line": h["line"] as? Int ?? 1, "all": h["all"] as? Bool ?? false,
                 "old": String((h["old"] as? String ?? "").prefix(1500)), "new": String((h["new"] as? String ?? "").prefix(1500))]
            }
            return ["name": !base.isEmpty && path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : Work.short(path),
                    "new": f["new"] as? Bool ?? false, "hunks": Array(hunks)]
        }
        let item: [String: Any] = ["role": "changes", "turn": turnCounter, "files": shown, "undone": false]
        uiLog.append(item)
        var event = item
        event["type"] = "changes"
        send(event)
    }

    func undoWork(_ turn: Int) {
        guard !busy else {
            send(["type": "notice", "text": "Wait for the current reply to finish (or press Stop) first."])
            return
        }
        guard !Changes.load(turn).isEmpty else {
            send(["type": "error", "text": "The earlier version is no longer kept (Margin keeps it for two weeks)."])
            return
        }
        let result = Changes.undo(turn)
        func names(_ paths: [String]) -> String { paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ") }
        if !result.kept.isEmpty {
            send(["type": "error", "text": "\(names(result.kept)) changed again since, so Margin left it alone. The earlier version is under ⋯ → Work Folders → Show Earlier Versions in Finder."])
        }
        guard !result.undone.isEmpty else { return }
        workNews.append("The user undid your changes to \(names(result.undone)).")
        if let i = uiLog.firstIndex(where: { $0["role"] as? String == "changes" && $0["turn"] as? Int == turn }) {
            uiLog[i]["undone"] = result.kept.isEmpty
            if let id = savedID { persistSaved(id) }
        }
        send(["type": "undone", "turn": turn, "all": result.kept.isEmpty])
        guard let project = Changes.project(turn), FileManager.default.fileExists(atPath: project.pdf) else { return }
        DispatchQueue.global().async {
            let outcome = TeX.compile(project)
            DispatchQueue.main.async {
                self.send(["type": outcome.ok ? "notice" : "error", "text": "Undone. \(outcome.summary)."])
                if outcome.ok { self.reloadReader(project.pdf) }
            }
        }
    }

    /// Skim shows the new PDF at once, on the same page. Preview does so by itself.
    func reloadReader(_ pdf: String? = nil) {
        guard let pdf = pdf ?? Work.project?.pdf,
              !NSRunningApplication.runningApplications(withBundleIdentifier: "net.sourceforge.skim-app.skim").isEmpty else { return }
        let path = pdf.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        _ = runAppleScript("""
            tell application id "net.sourceforge.skim-app.skim"
              repeat with d in (get documents)
                if (path of d) is "\(path)" then revert d
              end repeat
            end tell
            """)
    }
}
