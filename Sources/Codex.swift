// ChatGPT as the assistant, through OpenAI's Codex and the user's own ChatGPT plan.
//
// Codex is run as `codex app-server`, which talks JSON-RPC over stdio. It gets a folder of its
// own inside Margin's, so the user's Codex projects, settings and history are neither read nor
// changed, and everything a chat leaves behind can be deleted with it.

import Cocoa

// MARK: - Engines

/// Which assistant answers, and the program on this Mac that Margin reaches it through.
enum Engine: String {
    case claude, codex
    var name: String { self == .claude ? "Claude" : "ChatGPT" }
    var tool: String { self == .claude ? "Claude Code" : "Codex" }

    var notFound: String {
        switch self {
        case .claude:
            return "Couldn't find Claude Code. Install it (https://claude.com/claude-code), sign in once by running `claude` in Terminal, then try again. If it is installed somewhere unusual, set its path with: defaults write local.margin.reader claudePath /path/to/claude"
        case .codex:
            return "Couldn't find Codex, which Margin uses to reach ChatGPT. Install the ChatGPT app for Mac (https://chatgpt.com/download) or Codex itself (https://developers.openai.com/codex/cli), then try again. If it is installed somewhere unusual, set its path with: defaults write local.margin.reader codexPath /path/to/codex"
        }
    }
}

/// One conversation with either assistant.
protocol ChatSession: AnyObject {
    var signature: String { get }      // the settings it was started with
    var label: String { get }          // the part of them worth telling the user about
    var sessionID: String? { get }     // what a later session needs to continue it
    var onExit: ((String) -> Void)? { get set }
    func sendUser(content: [[String: Any]])
    func interrupt()
    func close(deleting: Bool, wait: Bool)
}

extension ChatSession {
    func close() { close(deleting: false, wait: false) }
}

// MARK: - Models

/// The models Codex offers this account. The list comes from Codex, so new models appear by
/// themselves; the last one is remembered for the menus.
enum CodexModels {
    /// Each has id, name, efforts and isDefault.
    static var all: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: "codexModels") as? [[String: Any]] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "codexModels") }
    }

    static func store(_ data: [[String: Any]]) {
        let list = data.compactMap { m -> [String: Any]? in
            guard let id = m["id"] as? String, m["hidden"] as? Bool != true else { return nil }
            if let kinds = m["inputModalities"] as? [String], !kinds.contains("image") { return nil }
            let efforts = (m["supportedReasoningEfforts"] as? [[String: Any]] ?? []).compactMap { $0["reasoningEffort"] as? String }
            return ["id": id, "name": m["displayName"] as? String ?? id, "efforts": efforts,
                    "isDefault": m["isDefault"] as? Bool ?? false]
        }
        guard !list.isEmpty else { return }
        all = list
        // A model that was chosen and has since been retired: back to the default.
        if !Settings.codexModel.isEmpty && find(Settings.codexModel) == nil { Settings.codexModel = "" }
    }

    static func find(_ id: String) -> [String: Any]? { all.first { $0["id"] as? String == id } }

    /// The chosen model, or Codex's default when none was chosen. Nil until the list is known.
    static var current: [String: Any]? {
        find(Settings.codexModel) ?? all.first { $0["isDefault"] as? Bool == true }
    }

    /// For the menus: (value, name). An empty value follows Codex's default as it changes.
    static var choices: [(id: String, name: String)] {
        guard !all.isEmpty else { return [("", "ChatGPT")] }
        return all.map { m -> (id: String, name: String) in
            let id = m["id"] as? String ?? "", name = m["name"] as? String ?? id
            return (m["isDefault"] as? Bool == true ? "" : id, name)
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

// MARK: - Codex's folder

enum CodexHome {
    /// Holds the ChatGPT sign-in, Margin's settings for Codex, and the transcripts of open and
    /// starred chats. Codex's usual folder, ~/.codex, is not used.
    static let url: URL = {
        let u = Paths.support.appendingPathComponent("codex", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return u
    }()
    static var auth: URL { url.appendingPathComponent("auth.json") }
    static var sessions: URL { url.appendingPathComponent("sessions") }
    /// One folder per running Codex for its databases, which also hold text from the chat.
    static var runs: URL { url.appendingPathComponent("run") }

    /// Everything Codex can do beyond answering is switched off here: running commands, looking
    /// at files, apps, plugins, sub-agents. What is left is Margin's own tools and web search.
    /// File edits can't be switched off by name, so the read-only sandbox blocks them.
    static func writeConfig() throws {
        var mcpArgs = ["--mcp"]
        if Settings.autoScreenshots { mcpArgs.append("--screenshots") }
        if Settings.memory { mcpArgs.append("--memory") }
        let me = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let config = """
        # Written by Margin each time it starts Codex. Changes here are lost.
        web_search = "\(Settings.webTools ? "live" : "disabled")"
        approval_policy = "never"
        sandbox_mode = "read-only"
        forced_login_method = "chatgpt"
        cli_auth_credentials_store = "file"
        check_for_update_on_startup = false
        project_doc_max_bytes = 0
        tool_output_token_limit = 25000
        include_permissions_instructions = false
        include_environment_context = false
        include_apps_instructions = false
        include_collaboration_mode_instructions = false

        [history]
        persistence = "none"
        [analytics]
        enabled = false
        [feedback]
        enabled = false
        [otel]
        metrics_exporter = "none"
        [agents]
        enabled = false
        [skills]
        include_instructions = false
        [skills.bundled]
        enabled = false

        [features]
        shell_tool = false
        unified_exec = false
        shell_snapshot = false
        view_image = false
        image_generation = false
        multi_agent_v2 = false
        goals = false
        apps = false
        plugins = false
        remote_plugin = false
        plugin_sharing = false
        tool_suggest = false
        skill_mcp_dependency_install = false
        hooks = false
        memories = false
        browser_use = false
        browser_use_external = false
        in_app_browser = false
        computer_use = false
        workspace_dependencies = false
        sleep_tool = false
        model_catalog_in_context = false
        model_catalog_lookup = false
        deferred_tool_world_state = false
        daemon_auto_start = false
        daemon_updates = false
        code_mode_host = \(Settings.webTools)

        [mcp_servers.margin]
        command = \(quoted(me))
        args = [\(mcpArgs.map { quoted($0) }.joined(separator: ", "))]
        default_tools_approval_mode = "approve"
        omit_tools_from = ["deferred", "code_mode"]
        required = true
        tool_timeout_sec = 120
        """
        try (config + "\n").write(to: url.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
    }

    /// A TOML string.
    private static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Deletes the transcripts for which `gone` is true. Their names end with the chat's id.
    private static func deleteTranscripts(where gone: (String) -> Bool) {
        let files = FileManager.default.enumerator(at: sessions, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for f in files where f.lastPathComponent.contains(".jsonl") && gone(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    static func deleteTranscript(_ id: String?) {
        guard let id, !id.isEmpty else { return }
        deleteTranscripts { $0.contains(id) }
    }

    /// At launch, when no Codex is running: leftovers of a crash or a forced quit.
    static func sweep(keeping ids: Set<String>) {
        try? FileManager.default.removeItem(at: runs)
        deleteTranscripts { name in !ids.contains { name.contains($0) } }
    }
}

// MARK: - The Codex process

/// A running `codex app-server`: requests with an answer each, and notifications.
final class CodexServer {
    private let process = Process()
    private let stdin = Pipe()
    private let stdout = Pipe()
    private let stderr = Pipe()
    private var buffer = Data()
    private var errTail = ""
    private var nextID = 0
    private var waiting: [Int: ([String: Any]?, String?) -> Void] = [:]
    private let run = CodexHome.runs.appendingPathComponent(UUID().uuidString)

    // Both are called on the main queue.
    var onNotification: ((String, [String: Any]) -> Void)?
    var onExit: ((String) -> Void)?

    /// Older versions ignore some of the settings in writeConfig, so they are refused.
    static let oldest = (0, 150)

    init(binary: String) throws {
        try CodexHome.writeConfig()
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        process.executableURL = URL(fileURLWithPath: binary)
        process.currentDirectoryURL = Paths.work
        process.arguments = ["app-server"]
        // Only the ChatGPT sign-in is used, never an API key that happens to be around.
        var env = ProcessInfo.processInfo.environment
        for key in ["OPENAI_API_KEY", "OPENAI_BASE_URL", "CODEX_API_KEY", "CODEX_ACCESS_TOKEN"] {
            env.removeValue(forKey: key)
        }
        env["CODEX_HOME"] = CodexHome.url.path
        env["CODEX_SQLITE_HOME"] = run.path
        env["PATH"] = searchPath(for: binary)
        process.environment = env
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            DispatchQueue.main.async { self?.consume(chunk) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] h in
            let s = String(decoding: h.availableData, as: UTF8.self)
            DispatchQueue.main.async {
                guard let self else { return }
                self.errTail = String((self.errTail + s).suffix(2000))
                if !s.isEmpty { ClaudeSession.log("[stderr] " + s) }
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.stdout.fileHandleForReading.readabilityHandler = nil
                self.stderr.fileHandleForReading.readabilityHandler = nil
                try? FileManager.default.removeItem(at: self.run)
                self.onExit?(self.errTail)
            }
        }
        ClaudeSession.log("=== start \(Date()) \(binary) app-server")
        try process.run()
    }

    private func consume(_ chunk: Data) {
        if let s = String(data: chunk, encoding: .utf8), !s.isEmpty { ClaudeSession.log(s) }
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<nl])
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let msg = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            if let method = msg["method"] as? String {
                if let id = msg["id"] {
                    // Codex asking for something, such as an approval. Margin grants nothing.
                    write(["id": id, "error": ["code": -32601, "message": "Not available in Margin"] as [String: Any]])
                } else {
                    onNotification?(method, msg["params"] as? [String: Any] ?? [:])
                }
            } else if let id = msg["id"] as? Int, let done = waiting.removeValue(forKey: id) {
                let error = msg["error"] as? [String: Any]
                done(msg["result"] as? [String: Any], error.map { $0["message"] as? String ?? "Unknown error" })
            }
        }
    }

    private func write(_ obj: [String: Any]) {
        guard process.isRunning, var data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        data.append(0x0A)
        try? stdin.fileHandleForWriting.write(contentsOf: data)
    }

    /// `done` gets either a result or an error text, on the main queue.
    func request(_ method: String, _ params: [String: Any] = [:],
                 done: @escaping ([String: Any]?, String?) -> Void = { _, _ in }) {
        nextID += 1
        waiting[nextID] = done
        write(["id": nextID, "method": method, "params": params])
    }

    /// The opening exchange. `ready` gets nil once Codex can be used, or what is wrong.
    func hello(_ ready: @escaping (String?) -> Void) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        request("initialize", ["clientInfo": ["name": "margin", "title": "Margin", "version": version]]) { [weak self] result, error in
            guard let self else { return }
            guard let result else { ready(error); return }
            // "margin/0.179.0 (Mac OS …": the number is Codex's own version.
            let agent = result["userAgent"] as? String ?? ""
            let numbers = agent.components(separatedBy: " ")[0].components(separatedBy: "/").last?
                .split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) } ?? []
            if numbers.count >= 2 && (numbers[0], numbers[1]) < CodexServer.oldest {
                ready("Your Codex is version \(numbers[0]).\(numbers[1]); Margin needs \(CodexServer.oldest.0).\(CodexServer.oldest.1) or later. Update Codex (or the ChatGPT app), then try again.")
                return
            }
            self.write(["method": "initialized"])
            ready(nil)
        }
    }

    /// Ends Codex and waits for it, normally a few hundredths of a second: it won't reopen a
    /// chat that another Codex still has open. Its databases are deleted with it.
    func close() {
        onNotification = nil
        onExit = nil
        waiting = [:]
        try? stdin.fileHandleForWriting.close()
        let start = Date()
        while process.isRunning && Date().timeIntervalSince(start) < 3 {
            if Date().timeIntervalSince(start) > 1 { process.terminate() }
            usleep(10_000)
        }
        try? FileManager.default.removeItem(at: run)
    }
}

// MARK: - Signing in

/// The ChatGPT sign-in. Codex runs it in the user's browser and keeps the result in CodexHome;
/// Margin never sees a password.
enum CodexAccount {
    private static var server: CodexServer?
    /// Set when OpenAI turned the stored sign-in down.
    static var rejected = false

    static var signedIn: Bool { !rejected && FileManager.default.fileExists(atPath: CodexHome.auth.path) }
    static var signingIn: Bool { server != nil }

    /// `done` gets who signed in, or an error text, or neither if it was cancelled.
    static func signIn(binary: String, done: @escaping (String?, String?) -> Void) {
        cancel()
        func finish(_ who: String?, _ error: String?) {
            cancel()
            if who != nil { rejected = false }
            done(who, error)
        }
        do {
            let s = try CodexServer(binary: binary)
            server = s
            s.onExit = { tail in finish(nil, "Codex stopped before the sign-in was finished. \(tail.suffix(200))") }
            s.onNotification = { [weak s] method, params in
                guard method == "account/login/completed", let s else { return }
                guard params["success"] as? Bool == true else {
                    finish(nil, params["error"] as? String ?? "The sign-in didn't go through.")
                    return
                }
                s.request("account/read") { result, _ in
                    let account = result?["account"] as? [String: Any] ?? [:]
                    s.request("model/list") { result, _ in
                        CodexModels.store(result?["data"] as? [[String: Any]] ?? [])
                        finish(account["email"] as? String ?? "your ChatGPT account", nil)
                    }
                }
            }
            s.hello { [weak s] problem in
                if let problem { finish(nil, problem); return }
                s?.request("account/login/start", ["type": "chatgpt"]) { result, error in
                    guard let link = result?["authUrl"] as? String, let url = URL(string: link), url.scheme == "https" else {
                        finish(nil, error ?? "Codex didn't start the sign-in.")
                        return
                    }
                    NSWorkspace.shared.open(url)
                }
            }
        } catch {
            finish(nil, error.localizedDescription)
        }
    }

    static func cancel() {
        let s = server
        server = nil
        s?.close()
    }

    /// Asks OpenAI to end the sign-in, then deletes it here whatever the answer.
    static func signOut(done: @escaping () -> Void) {
        cancel()
        var finished = false
        func finish() {
            guard !finished else { return }
            finished = true
            cancel()
            try? FileManager.default.removeItem(at: CodexHome.auth)
            rejected = false
            done()
        }
        guard let binary = findBinary(.codex), let s = try? CodexServer(binary: binary) else { finish(); return }
        server = s
        s.onExit = { _ in finish() }
        s.hello { [weak s] _ in s?.request("account/logout") { _, _ in finish() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { finish() }
    }
}

// MARK: - Conversation

/// One conversation with ChatGPT.
final class CodexSession: ChatSession {
    enum Event {
        case block                        // a new piece of the answer begins
        case delta(String)
        case status(String)
        case read([[String: Any]])        // what one of Margin's tools returned
        case context(Int)                 // tokens the last step read
        case models                       // the list of models has arrived
        case startedOver                  // Codex no longer has the earlier messages
        case signIn                       // the sign-in is missing or no longer accepted
        case finished(String)             // the turn is over; a note unless it went normally
    }

    let signature = Settings.signature
    let label = Settings.label
    private(set) var sessionID: String?   // Codex's thread id

    var onEvent: ((Event) -> Void)?       // called on the main queue
    var onExit: ((String) -> Void)?

    private let server: CodexServer
    private(set) var open = false         // the thread can take a question
    private var question: [[String: Any]]?
    private var turnID: String?
    private var stopping = false
    private var textItem = ""             // the piece of the answer being written

    init(binary: String, resume: String? = nil) throws {
        server = try CodexServer(binary: binary)
        sessionID = resume
        server.onNotification = { [weak self] method, params in self?.handle(method, params) }
        server.onExit = { [weak self] tail in self?.onExit?(tail) }
        server.hello { [weak self] problem in
            if let problem { self?.fail(problem) } else { self?.checkAccount(resume) }
        }
    }

    private func checkAccount(_ resume: String?) {
        server.request("account/read") { [weak self] result, _ in
            guard let self else { return }
            guard (result?["account"] as? [String: Any])?["type"] as? String == "chatgpt" else {
                self.onEvent?(.signIn)
                self.fail("Sign in with ChatGPT below, then ask again.")
                return
            }
            self.server.request("model/list") { [weak self] result, _ in
                CodexModels.store(result?["data"] as? [[String: Any]] ?? [])
                self?.onEvent?(.models)
                self?.openThread(resume)
            }
        }
    }

    private func openThread(_ resume: String?) {
        var params: [String: Any] = ["baseInstructions": systemPrompt(), "cwd": Paths.work.path,
                                     "approvalPolicy": "never", "sandbox": "read-only"]
        if let id = CodexModels.current?["id"] as? String { params["model"] = id }
        if let resume {
            params["threadId"] = resume
            params["excludeTurns"] = true
        }
        server.request(resume == nil ? "thread/start" : "thread/resume", params) { [weak self] result, error in
            guard let self else { return }
            if resume != nil, let error, error.contains("no rollout found") {
                // Nothing was recorded, for example because the first question never went out.
                self.onEvent?(.startedOver)
                self.openThread(nil)
                return
            }
            guard let id = (result?["thread"] as? [String: Any])?["id"] as? String else {
                self.fail("Codex couldn't open the chat: \(error ?? "no answer")")
                return
            }
            self.sessionID = id
            self.open = true
            self.startTurn()
        }
    }

    func sendUser(content: [[String: Any]]) {
        question = content.compactMap { CodexSession.input($0) }
        stopping = false
        if open { startTurn() }
    }

    /// From the form Margin keeps attachments in to Codex's.
    private static func input(_ block: [String: Any]) -> [String: Any]? {
        let source = block["source"] as? [String: Any] ?? [:]
        switch block["type"] as? String {
        case "text":
            return ["type": "text", "text": block["text"] as? String ?? ""]
        case "image":
            guard let media = source["media_type"] as? String, let data = source["data"] as? String else { return nil }
            return ["type": "image", "url": "data:\(media);base64,\(data)"]
        case "document":
            return ["type": "text", "text": "[Attached text “\(block["title"] as? String ?? "")”]\n\(source["data"] as? String ?? "")"]
        default:
            return nil
        }
    }

    private func startTurn() {
        guard let input = question, let id = sessionID else { return }
        question = nil
        textItem = ""
        server.request("turn/start", ["threadId": id, "input": input, "effort": CodexModels.effort,
                                      "summary": "none"]) { [weak self] result, error in
            guard let self else { return }
            guard let turn = (result?["turn"] as? [String: Any])?["id"] as? String else {
                self.fail(error ?? "Codex didn't start an answer.")
                return
            }
            self.turnID = turn
            if self.stopping { self.interrupt() }
        }
    }

    func interrupt() {
        stopping = true
        if let turnID, let sessionID {
            server.request("turn/interrupt", ["threadId": sessionID, "turnId": turnID])
        } else if question != nil {   // still starting up: nothing was sent yet
            fail("Stopped.")
        }
    }

    private func fail(_ note: String) {
        question = nil
        turnID = nil
        onEvent?(.finished(note))
    }

    private func handle(_ method: String, _ p: [String: Any]) {
        if let thread = p["threadId"] as? String, thread != sessionID { return }
        let item = p["item"] as? [String: Any] ?? [:]
        switch method {
        case "item/started":
            switch item["type"] as? String ?? "" {
            case "reasoning": onEvent?(.status("Thinking…"))
            case "webSearch": onEvent?(.status("Searching the web…"))
            case "mcpToolCall": onEvent?(.status(toolStatus(item["tool"] as? String ?? "")))
            default: break
            }
        case "item/agentMessage/delta":
            write(p["delta"] as? String ?? "", item: p["itemId"] as? String ?? "")
        case "item/completed":
            switch item["type"] as? String ?? "" {
            case "agentMessage":
                // Short messages can come whole instead of in pieces.
                let id = item["id"] as? String ?? ""
                if id != textItem { write(item["text"] as? String ?? "", item: id) }
            case "mcpToolCall":
                onEvent?(.read((item["result"] as? [String: Any])?["content"] as? [[String: Any]] ?? []))
            default: break
            }
        case "thread/tokenUsage/updated":
            let last = (p["tokenUsage"] as? [String: Any])?["last"] as? [String: Any]
            onEvent?(.context(last?["inputTokens"] as? Int ?? 0))
        case "error":
            if p["willRetry"] as? Bool == true { onEvent?(.status("Reconnecting…")) }
        case "turn/completed":
            turnID = nil
            finish(p["turn"] as? [String: Any] ?? [:])
        default: break
        }
    }

    private func write(_ text: String, item: String) {
        guard !text.isEmpty else { return }
        if item != textItem {
            textItem = item
            onEvent?(.block)
        }
        onEvent?(.delta(text))
    }

    private func finish(_ turn: [String: Any]) {
        switch turn["status"] as? String {
        case "interrupted":
            onEvent?(.finished("Stopped."))
        case "failed":
            let error = turn["error"] as? [String: Any] ?? [:]
            let http = (error["codexErrorInfo"] as? [String: Any])?.values.first as? [String: Any]
            if error["codexErrorInfo"] as? String == "unauthorized" || http?["httpStatusCode"] as? Int == 401 {
                CodexAccount.rejected = true
                onEvent?(.signIn)
                onEvent?(.finished("ChatGPT asks you to sign in again. Use the button below, then ask again."))
                return
            }
            var text = error["message"] as? String ?? "Codex reported an error."
            // Some errors arrive as the server's raw JSON.
            if let raw = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
               let inner = (raw["error"] as? [String: Any])?["message"] as? String ?? raw["detail"] as? String {
                text = inner
            }
            onEvent?(.finished(text))
        default:
            onEvent?(.finished(""))
        }
    }

    func close(deleting: Bool, wait: Bool) {
        onEvent = nil
        onExit = nil
        server.close()
        if deleting { CodexHome.deleteTranscript(sessionID) }
    }
}

// MARK: - In the app

extension AppDelegate {
    func handle(_ event: CodexSession.Event) {
        switch event {
        case .block:
            send(["type": "textBlock", "separate": sawText])
            sawText = true
            send(["type": "status", "text": ""])
        case .delta(let text): send(["type": "delta", "text": text])
        case .status(let text): send(["type": "status", "text": text])
        case .read(let parts): showRead(parts)
        case .context(let tokens): send(["type": "context", "tokens": tokens])
        case .models: refreshMenus()
        case .startedOver:
            if uiLog.filter({ $0["role"] as? String == "user" }).count > 1 {
                send(["type": "notice", "text": "ChatGPT no longer has the earlier messages of this chat, so it can't refer to them."])
            }
        case .signIn:
            CodexAccount.rejected = true
            refreshMenus()
        case .finished(let note):
            guard busy else { return }
            busy = false
            // It never got as far as taking questions: the next message starts it again.
            if let codex = session as? CodexSession, !codex.open {
                lastSessionID = codex.sessionID
                codex.close()
                session = nil
            }
            send(["type": "assistantEnd", "stopped": !note.isEmpty, "note": note])
        }
    }

    @objc func signInToChatGPT() {
        guard let binary = findBinary(.codex) else {
            send(["type": "error", "text": Engine.codex.notFound])
            return
        }
        CodexAccount.signIn(binary: binary) { [weak self] who, error in
            guard let self else { return }
            if let who {
                // A running Codex doesn't notice the new sign-in; the next message starts another.
                if Settings.engine == .codex, let old = self.session, !self.busy {
                    self.lastSessionID = old.sessionID
                    old.close()
                    self.session = nil
                }
                self.send(["type": "notice", "text": "Signed in as \(who)."])
                self.expand()
            } else if let error {
                self.send(["type": "error", "text": "Couldn't sign in to ChatGPT: \(error)"])
            }
            self.refreshMenus()
        }
        refreshMenus()
    }

    @objc func signOutOfChatGPT() {
        guard !busy else {
            send(["type": "notice", "text": "Wait for the current reply to finish (or press Stop) before signing out."])
            return
        }
        if Settings.engine == .codex, let old = session {
            lastSessionID = old.sessionID
            old.close()
            session = nil
        }
        CodexAccount.signOut { [weak self] in
            self?.send(["type": "notice", "text": "Signed out of ChatGPT."])
            self?.refreshMenus()
        }
    }

    /// Chooses a model by its value in the menus, "claude:opus" or "codex:gpt-…". A chat can't
    /// move from one company to the other, so that offers a new chat instead.
    func choose(model value: String, startNewChat: Bool = false) {
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let engine = Engine(rawValue: parts[0]) else { return }
        if engine != Settings.engine {
            if !uiLog.isEmpty && !startNewChat {
                expand()
                send(["type": "switchEngine", "value": value, "from": Settings.engine.name, "to": engine.name,
                      "saved": savedID != nil])
                pushConfig()   // the picker goes back to the model in use
                return
            }
            if !uiLog.isEmpty { newChat() }   // before the switch, so the old chat is closed as what it was
            Settings.engine = engine
        }
        if engine == .claude { Settings.model = parts[1] } else { Settings.codexModel = parts[1] }
        refreshMenus()
        if findBinary(engine) == nil { send(["type": "error", "text": engine.notFound]) }
    }
}
