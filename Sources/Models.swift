// The model menus. Claude Code and Codex each say which models the account has; the same rule
// then sorts both lists: the newest of each family on top, the rest under "Other Models".

import Cocoa

struct ModelChoice {
    let value: String     // "claude:opus", "codex:gpt-…"; what Margin stores and passes on
    let name: String      // "Opus 5.6"
    let note: String      // the description that came with it, shown as a tooltip

    /// "GPT-6.3 Astra" is version 6.3 of "gpt astra"; a name without a number has no version.
    var version: [Int]? {
        name.range(of: "\\d+(\\.\\d+)*", options: .regularExpression)
            .map { name[$0].split(separator: ".").compactMap { Int($0) } }
    }
    var family: String {
        name.replacingOccurrences(of: "\\d+(\\.\\d+)*", with: " ", options: .regularExpression)
            .lowercased().split(whereSeparator: { !$0.isLetter }).joined(separator: " ")
    }
}

enum ModelList {
    static func all(_ engine: Engine) -> [ModelChoice] { engine == .claude ? ClaudeModels.choices : CodexModels.choices }

    static var current: ModelChoice? { all(Settings.engine).first { $0.value == Settings.modelValue } }

    /// Splits a list in two, keeping its order. A plain "GPT-7" has no family name of its own,
    /// so it is on top only while nothing newer exists.
    static func split(_ list: [ModelChoice]) -> (top: [ModelChoice], others: [ModelChoice]) {
        var newest: [String: [Int]] = [:]
        for m in list {
            for key in [m.family, "any"] {
                if let v = m.version, newest[key].map({ $0.lexicographicallyPrecedes(v) }) ?? true { newest[key] = v }
            }
        }
        var top: [ModelChoice] = [], others: [ModelChoice] = []
        for m in list {
            let rival = newest[m.family == "gpt" ? "any" : m.family]
            if let v = m.version, let rival, v.lexicographicallyPrecedes(rival) { others.append(m) } else { top.append(m) }
        }
        return (top, others)
    }
}

/// Claude's models, as Claude Code lists them. The last list is remembered.
enum ClaudeModels {
    private static var stored: [[String: String]] {
        get { UserDefaults.standard.array(forKey: "claudeModels") as? [[String: String]] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "claudeModels") }
    }

    /// Older models that Anthropic keeps available into 2027. Used when Claude Code lists only the
    /// newest ones. If a plan doesn't include one, Claude Code says so when it is asked.
    private static let older = ["claude-opus-5-5", "claude-opus-5", "claude-opus-4-8", "claude-fable-5-1",
                                "claude-fable-5", "claude-sonnet-5-5", "claude-sonnet-5"]

    static var choices: [ModelChoice] {
        var list = stored.map { ModelChoice(value: "claude:" + ($0["id"] ?? ""), name: $0["name"] ?? "", note: $0["note"] ?? "") }
        if list.isEmpty {
            list = ["opus", "sonnet", "haiku"].map { ModelChoice(value: "claude:" + $0, name: $0.capitalized, note: "") }
        }
        if ModelList.split(list).others.isEmpty {
            let names = Set(list.map { $0.name })
            list += older.map { ModelChoice(value: "claude:" + $0, name: name($0) ?? $0, note: "") }
                .filter { !names.contains($0.name) }
        }
        return list
    }

    /// "claude-opus-5-6" → "Opus 5.6". A date at the end is left out.
    static func name(_ id: String) -> String? {
        let parts = id.components(separatedBy: "-")
        guard parts.count >= 3, parts[0] == "claude", Int(parts[1]) == nil else { return nil }
        let numbers = parts.dropFirst(2).prefix { $0.count < 3 && Int($0) != nil }
        return numbers.isEmpty ? nil : parts[1].capitalized + " " + numbers.joined(separator: ".")
    }

    /// Asks Claude Code for its list in the background. No question is sent, so it uses nothing
    /// of the plan and leaves no transcript. `done` runs on the main queue if a list came.
    static func refresh(done: @escaping () -> Void) {
        guard let binary = findBinary(.claude, askShell: Settings.engine == .claude) else { return }
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: binary)
        p.currentDirectoryURL = Paths.work
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                       "--strict-mcp-config", "--setting-sources", "", "--tools", "", "--no-session-persistence"]
        p.environment = ClaudeSession.environment(binary)
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return }
        let ask = #"{"type":"control_request","request_id":"models","request":{"subtype":"initialize"}}"# + "\n"
        try? input.fileHandleForWriting.write(contentsOf: Data(ask.utf8))
        try? input.fileHandleForWriting.close()
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if p.isRunning { p.terminate() } }
        DispatchQueue.global().async {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            var rows: [[String: Any]] = []
            for line in data.split(separator: 0x0A) {
                let msg = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any]
                let response = msg?["response"] as? [String: Any]
                let body = response?["response"] as? [String: Any]
                if let models = body?["models"] as? [[String: Any]] { rows = models }
            }
            DispatchQueue.main.async {
                if store(rows) { done() }
            }
        }
    }

    private static func store(_ rows: [[String: Any]]) -> Bool {
        var list: [[String: String]] = [], seen: Set<String> = []
        for row in rows {
            // "default" repeats another row, and "opus[1m]" is a variant of one.
            guard let id = row["value"] as? String, id != "default", !id.contains("[") else { continue }
            let label = row["displayName"] as? String ?? id
            let title = name(row["resolvedModel"] as? String ?? id) ?? label
            guard seen.insert(title).inserted else { continue }
            list.append(["id": id, "name": title, "note": row["description"] as? String ?? ""])
        }
        guard !list.isEmpty else { return false }
        stored = list
        return true
    }
}

/// ChatGPT's models, as Codex lists them. The last list is remembered.
enum CodexModels {
    /// Each has id, name, note, efforts and isDefault.
    static var all: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: "codexModels") as? [[String: Any]] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "codexModels") }
    }

    static func store(_ data: [[String: Any]]) {
        let list = data.compactMap { m -> [String: Any]? in
            guard let id = m["id"] as? String, m["hidden"] as? Bool != true else { return nil }
            if let kinds = m["inputModalities"] as? [String], !kinds.contains("image") { return nil }
            let efforts = (m["supportedReasoningEfforts"] as? [[String: Any]] ?? []).compactMap { $0["reasoningEffort"] as? String }
            return ["id": id, "name": m["displayName"] as? String ?? id, "note": m["description"] as? String ?? "",
                    "efforts": efforts, "isDefault": m["isDefault"] as? Bool ?? false]
        }
        guard !list.isEmpty else { return }
        all = list
        // A chosen model that has since been retired, or become the default: follow the default.
        if find(Settings.codexModel)?["isDefault"] as? Bool != false { Settings.codexModel = "" }
    }

    static func find(_ id: String) -> [String: Any]? { all.first { $0["id"] as? String == id } }

    /// The chosen model, or Codex's default when none was chosen. Nil until the list is known.
    static var current: [String: Any]? {
        find(Settings.codexModel) ?? all.first { $0["isDefault"] as? Bool == true }
    }

    /// The default has an empty id, so that it follows Codex's default as that changes.
    static var choices: [ModelChoice] {
        guard !all.isEmpty else { return [ModelChoice(value: "codex:", name: "ChatGPT", note: "")] }
        return all.map { m -> ModelChoice in
            let id = m["id"] as? String ?? ""
            // Codex writes both "GPT-6.1 Terra" and "GPT-6.1-Sol".
            let name = (m["name"] as? String ?? id)
                .replacingOccurrences(of: "(\\d)-(?=[A-Z])", with: "$1 ", options: .regularExpression)
            return ModelChoice(value: "codex:" + (m["isDefault"] as? Bool == true ? "" : id), name: name,
                               note: m["note"] as? String ?? "")
        }
    }

    /// The chosen thinking effort, or the nearest lower one that the model has.
    static var effort: String {
        let order = ["low", "medium", "high", "xhigh", "max"]
        let wanted = order.firstIndex(of: Settings.effort) ?? 1
        guard let has = current?["efforts"] as? [String], !has.isEmpty else { return order[min(wanted, 2)] }
        return order[0...wanted].last { has.contains($0) } ?? has[0]
    }
}

extension AppDelegate {
    /// The model menu, for the button under the text box and for Margin's own menu.
    func modelMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ m: ModelChoice, to menu: NSMenu) {
            let paid = m.note.lowercased().contains("usage credits")
            let i = NSMenuItem(title: m.name + (paid ? " (uses credits)" : ""), action: #selector(setModel(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = m.value
            i.toolTip = m.note.isEmpty ? nil : m.note
            i.state = m.value == Settings.modelValue ? .on : .off
            menu.addItem(i)
        }
        for engine in [Engine.claude, .codex] {
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            menu.addItem(NSMenuItem(title: engine.name, action: nil, keyEquivalent: ""))
            let (top, others) = ModelList.split(ModelList.all(engine))
            for m in top { add(m, to: menu) }
            guard !others.isEmpty else { continue }
            let more = NSMenu()
            for m in others { add(m, to: more) }
            let i = NSMenuItem(title: "Other Models", action: nil, keyEquivalent: "")
            i.submenu = more
            i.state = others.contains { $0.value == Settings.modelValue } ? .on : .off
            menu.addItem(i)
        }
        return menu
    }

    /// Opens it at a point of the page, in CSS pixels from the top left.
    func showModelMenu(x: Double, y: Double) {
        modelMenu().popUp(positioning: nil, at: NSPoint(x: x, y: web.isFlipped ? y : web.bounds.height - y), in: web)
    }
}
