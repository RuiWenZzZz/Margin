// Margin — a floating reading companion for macOS, backed by Claude Code
// (runs under your Claude subscription login; no API key).
//
// Collapsed: a small draggable bubble that floats above every window.
// Expanded: a chat panel (WKWebView UI with Markdown + KaTeX) that can attach
// a region screenshot, a full-screen screenshot, or the PDF / web page that is
// open in the app you are reading in.

import Cocoa
import WebKit
import Carbon.HIToolbox
import UniformTypeIdentifiers
import PDFKit

// MARK: - Settings

enum Settings {
    private static let d = UserDefaults.standard
    static var model: String {
        get { d.string(forKey: "ccModel") ?? "opus" }   // Claude Code alias: opus | sonnet | haiku
        set { d.set(newValue, forKey: "ccModel") }
    }
    static var effort: String {
        get { d.string(forKey: "effort") ?? "medium" }
        set { d.set(newValue, forKey: "effort") }
    }
    /// Opacity of the panel while faded (0.03–0.7).
    /// The user's own description of their field and background ("About You…"), added to the
    /// system prompt so answers are pitched at the right level. Empty means not set.
    static var aboutUser: String {
        get { UserDefaults.standard.string(forKey: "aboutUser") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aboutUser") }
    }
    static var fadedAlpha: Double {
        get { UserDefaults.standard.object(forKey: "fadedAlpha") as? Double ?? 0.1 }
        set { UserDefaults.standard.set(newValue, forKey: "fadedAlpha") }
    }
    static var fadeOnLeave: Bool {
        get { UserDefaults.standard.object(forKey: "fadeOnLeave") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "fadeOnLeave") }
    }
    static var autoHide: Bool {
        get { UserDefaults.standard.object(forKey: "autoHide") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoHide") }
    }
    static var autoScreenshots: Bool {
        get { UserDefaults.standard.object(forKey: "autoScreenshots") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoScreenshots") }
    }
    static var webTools: Bool {
        get { d.object(forKey: "webTools") as? Bool ?? true }
        set { d.set(newValue, forKey: "webTools") }
    }
    static var bubbleOrigin: NSPoint? {
        get {
            guard let a = d.array(forKey: "bubbleOrigin") as? [Double], a.count == 2 else { return nil }
            return NSPoint(x: a[0], y: a[1])
        }
        set {
            if let p = newValue { d.set([Double(p.x), Double(p.y)], forKey: "bubbleOrigin") }
        }
    }
}

/// Finds the Claude Code executable. Resolved again for every new conversation,
/// because VS Code extension updates replace the versioned folder.
/// Finds the Claude Code executable. Checked in order: the `claudePath` override, the usual
/// install locations (native installer, Homebrew, npm/bun/volta globals, nvm), the binary bundled
/// with the VS Code / Cursor / Windsurf extension (newest version), and finally the user's login
/// shell (`command -v claude`), which also covers custom PATH setups. The result is cached.
private var cachedClaudePath: String?
func findClaudeBinary() -> String? {
    let fm = FileManager.default
    if let p = UserDefaults.standard.string(forKey: "claudePath"), fm.isExecutableFile(atPath: p) { return p }
    if let p = cachedClaudePath, fm.isExecutableFile(atPath: p) { return p }
    let home = fm.homeDirectoryForCurrentUser.path
    var candidates = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude",
                      "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                      "\(home)/.npm-global/bin/claude", "\(home)/.bun/bin/claude",
                      "\(home)/.volta/bin/claude", "\(home)/Library/pnpm/claude"]
    // nvm: every installed Node version, newest first.
    let nvm = "\(home)/.nvm/versions/node"
    let nodes = ((try? fm.contentsOfDirectory(atPath: nvm)) ?? []).sorted {
        $0.compare($1, options: .numeric) == .orderedDescending
    }
    candidates += nodes.map { "\(nvm)/\($0)/bin/claude" }
    if let p = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) {
        cachedClaudePath = p
        return p
    }
    // The binary bundled with the editor extension: pick the newest version.
    var best: (version: [Int], path: String)?
    for root in ["\(home)/.vscode/extensions", "\(home)/.vscode-insiders/extensions",
                 "\(home)/.cursor/extensions", "\(home)/.windsurf/extensions"] {
        for dir in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where dir.hasPrefix("anthropic.claude-code-") {
            let path = "\(root)/\(dir)/resources/native-binary/claude"
            guard fm.isExecutableFile(atPath: path) else { continue }
            let ver = dir.dropFirst("anthropic.claude-code-".count)
                .split(separator: "-").first?.split(separator: ".").map { Int($0) ?? 0 } ?? []
            if best == nil || ver.lexicographicallyPrecedes(best!.version) == false { best = (ver, path) }
        }
    }
    if let p = best?.path {
        cachedClaudePath = p
        return p
    }
    // Last resort: ask the user's login shell, which knows their PATH.
    if let p = claudeFromLoginShell(), fm.isExecutableFile(atPath: p) {
        cachedClaudePath = p
        return p
    }
    return nil
}

private var loginShellChecked = false
private func claudeFromLoginShell() -> String? {
    if loginShellChecked { return nil }   // only try once per launch: it is slow
    loginShellChecked = true
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: shell)
    p.arguments = ["-lc", "command -v claude"]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let deadline = Date().addingTimeInterval(3)
    while p.isRunning && Date() < deadline { usleep(20_000) }
    if p.isRunning { p.terminate(); return nil }
    let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let path = s.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
    return path.hasPrefix("/") ? path : nil
}

enum Paths {
    static let support: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Margin", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static var instructions: URL { support.appendingPathComponent("instructions.md") }
    /// Neutral working directory for Claude Code (no project CLAUDE.md, separate memory).
    static let work: URL = {
        let u = support.appendingPathComponent("work", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
}

let defaultInstructions = """
You are Margin, a reading companion that floats beside whatever the user is reading: usually a research paper (PDF), sometimes a web page or notes. The user may attach a screenshot, the PDF itself, or the page they are viewing.

Assume the user is a researcher reading closely. Answer precisely and without padding; do not re-explain standard background unless asked.

Do what the user asked and nothing more. Do not verify computations, check the paper's claims, or audit it unless the user asks for that. If you happen to notice a clear error while answering, mention it in one line at the end. When a question is about a specific passage, anchor the answer to it (name the lemma, theorem, figure or equation). If you are unsure, say so rather than guessing.

Length: keep replies short by default. A summary of a paper is about 150 to 300 words: the setting, the main results, the key idea of the method, and how it fits with earlier work. Go deeper only when asked.

Formatting: your reply is rendered as Markdown with KaTeX. Write inline math as $...$ and display math as $$...$$. KaTeX has no tikz-cd; for diagrams use \\begin{CD}...\\end{CD}, an array, or words.
"""

/// True when the user has changed instructions.md from the shipped default.
func instructionsCustomized() -> Bool {
    loadInstructions().trimmingCharacters(in: .whitespacesAndNewlines)
        != defaultInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// The full system prompt: the user's instructions, their "About you" text, and the tool rules.
func systemPrompt() -> String {
    var parts = [loadInstructions()]
    let about = Settings.aboutUser.trimmingCharacters(in: .whitespacesAndNewlines)
    if !about.isEmpty {
        parts.append("About the user, in their own words. Pitch explanations to this background; do not mention it unless it is relevant:\n" + about)
    }
    parts.append(toolRules)
    return parts.joined(separator: "\n\n")
}

func loadInstructions() -> String {
    if let s = try? String(contentsOf: Paths.instructions, encoding: .utf8),
       !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return s
    }
    try? defaultInstructions.write(to: Paths.instructions, atomically: true, encoding: .utf8)
    return defaultInstructions
}

// MARK: - Windows

final class FloatingPanel: NSPanel {
    var keyable = true
    override var canBecomeKey: Bool { keyable }
    override var canBecomeMain: Bool { keyable }
}

// MARK: - Look

enum Look {
    static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    static let orbColors = [rgb(0x8B5CF6), rgb(0x6366F1), rgb(0x22D3EE)]
    static let glow = rgb(0x7C6CFF)
    static let orbDiameter: CGFloat = 44
    static let bubbleWindow: CGFloat = 72
    /// Matches the chat page background (web/style.css).
    static func panelColor(dark: Bool) -> CGColor { dark ? rgb(0x1E1F22) : rgb(0xFBFBFA) }
    static let ease = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.0)
}

/// The minimized state: a glowing gradient orb with a sparkle. Shows a spinning ring
/// while Claude is answering and a dot when a reply arrived while minimized.
final class BubbleView: NSView {
    var onClick: (() -> Void)?
    var onMoved: ((NSPoint) -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    private let container = CALayer()      // carries the glow and hover/press scale
    private let orb = CAGradientLayer()
    private let shine = CAGradientLayer()
    private let glyph = CALayer()
    private let ring = CAGradientLayer()
    private let dot = CALayer()
    private var downPoint = NSPoint.zero
    private var startOrigin = NSPoint.zero
    private var dragged = false

    var busy = false {
        didSet {
            guard busy != oldValue else { return }
            if busy {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = -2 * Double.pi
                spin.duration = 1.1
                spin.repeatCount = .infinity
                ring.add(spin, forKey: "spin")
            }
            fade(ring, to: busy ? 1 : 0) { [weak self] in
                if self?.busy == false { self?.ring.removeAnimation(forKey: "spin") }
            }
        }
    }
    var unread = false {
        didSet { if unread != oldValue { fade(dot, to: unread ? 1 : 0); if unread { pop(dot) } } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
        layer?.masksToBounds = false
        let d = Look.orbDiameter
        let orbRect = CGRect(x: (frame.width - d) / 2, y: (frame.height - d) / 2, width: d, height: d)

        container.frame = orbRect
        container.shadowColor = Look.glow
        container.shadowOpacity = 0.55
        container.shadowRadius = 9
        container.shadowOffset = .zero
        container.shadowPath = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: d, height: d), transform: nil)
        layer?.addSublayer(container)

        // Busy ring: a conic gradient clipped to a thin circle just outside the orb.
        let rr = d + 10
        ring.type = .conic
        ring.colors = [Look.rgb(0x22D3EE), Look.rgb(0x8B5CF6), Look.rgb(0x8B5CF6, 0), Look.rgb(0x22D3EE)]
        ring.startPoint = CGPoint(x: 0.5, y: 0.5)
        ring.endPoint = CGPoint(x: 1, y: 0.5)
        ring.frame = CGRect(x: -5, y: -5, width: rr, height: rr)
        let ringMask = CAShapeLayer()
        ringMask.path = CGPath(ellipseIn: CGRect(x: 1.5, y: 1.5, width: rr - 3, height: rr - 3), transform: nil)
        ringMask.fillColor = nil
        ringMask.strokeColor = .black
        ringMask.lineWidth = 2.5
        ring.mask = ringMask
        ring.opacity = 0
        container.addSublayer(ring)

        orb.frame = CGRect(x: 0, y: 0, width: d, height: d)
        orb.colors = Look.orbColors
        orb.startPoint = CGPoint(x: 0, y: 1)
        orb.endPoint = CGPoint(x: 1, y: 0)
        orb.cornerRadius = d / 2
        orb.masksToBounds = true
        orb.borderWidth = 1
        orb.borderColor = Look.rgb(0xFFFFFF, 0.28)
        container.addSublayer(orb)

        // Slow drift of the gradient so the orb feels alive without being distracting.
        let drift = CAKeyframeAnimation(keyPath: "startPoint")
        drift.values = [CGPoint(x: 0, y: 1), CGPoint(x: 0.6, y: 1), CGPoint(x: 0, y: 0.4), CGPoint(x: 0, y: 1)]
        let drift2 = CAKeyframeAnimation(keyPath: "endPoint")
        drift2.values = [CGPoint(x: 1, y: 0), CGPoint(x: 0.4, y: 0), CGPoint(x: 1, y: 0.6), CGPoint(x: 1, y: 0)]
        for a in [drift, drift2] {
            a.duration = 9
            a.repeatCount = .infinity
            a.calculationMode = .cubic
            orb.add(a, forKey: a.keyPath)
        }

        // Glassy highlight on the upper half.
        shine.colors = [Look.rgb(0xFFFFFF, 0.42), Look.rgb(0xFFFFFF, 0)]
        shine.startPoint = CGPoint(x: 0.5, y: 1)
        shine.endPoint = CGPoint(x: 0.5, y: 0)
        shine.frame = CGRect(x: d * 0.14, y: d * 0.46, width: d * 0.72, height: d * 0.46)
        let shineMask = CAShapeLayer()
        shineMask.path = CGPath(ellipseIn: shine.bounds, transform: nil)
        shine.mask = shineMask
        orb.addSublayer(shine)

        let cfg = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        if let img = NSImage(systemSymbolName: "sparkle", accessibilityDescription: "Margin")?
            .withSymbolConfiguration(cfg) {
            let s = img.size
            glyph.frame = CGRect(x: (d - s.width) / 2, y: (d - s.height) / 2, width: s.width, height: s.height)
            glyph.contents = img
            glyph.contentsGravity = .resizeAspect
            glyph.shadowColor = Look.rgb(0x1E1B4B)
            glyph.shadowOpacity = 0.35
            glyph.shadowRadius = 2
            glyph.shadowOffset = CGSize(width: 0, height: -1)
            orb.addSublayer(glyph)
        }

        // "Reply ready" dot.
        dot.frame = CGRect(x: d - 12, y: d - 12, width: 12, height: 12)
        dot.cornerRadius = 6
        dot.backgroundColor = Look.rgb(0x34D399)
        dot.borderColor = .white
        dot.borderWidth = 2
        dot.opacity = 0
        container.addSublayer(dot)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func viewDidChangeBackingProperties() {
        let scale = window?.backingScaleFactor ?? 2
        for l in [glyph, orb, shine, ring, dot, container] { l.contentsScale = scale }
    }

    // MARK: Animation helpers

    private func fade(_ l: CALayer, to value: Float, done: (() -> Void)? = nil) {
        CATransaction.begin()
        CATransaction.setCompletionBlock(done)
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = l.presentation()?.opacity ?? l.opacity
        a.toValue = value
        a.duration = 0.25
        l.opacity = value
        l.add(a, forKey: "fade")
        CATransaction.commit()
    }

    private func pop(_ l: CALayer) {
        let a = CASpringAnimation(keyPath: "transform.scale")
        a.fromValue = 0.3
        a.toValue = 1
        a.damping = 9
        a.initialVelocity = 6
        a.duration = a.settlingDuration
        l.add(a, forKey: "pop")
    }

    private func scale(to s: CGFloat) {
        let a = CASpringAnimation(keyPath: "transform.scale")
        a.fromValue = container.presentation()?.value(forKeyPath: "transform.scale") ?? 1
        a.toValue = s
        a.damping = 14
        a.stiffness = 260
        a.duration = a.settlingDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.transform = CATransform3DMakeScale(s, s, 1)
        CATransaction.commit()
        container.add(a, forKey: "scale")
    }

    /// Plays when the panel shrinks back into the bubble.
    func landed() {
        let a = CASpringAnimation(keyPath: "transform.scale")
        a.fromValue = 1.12
        a.toValue = 1
        a.damping = 10
        a.stiffness = 300
        a.duration = a.settlingDuration
        container.add(a, forKey: "land")
    }

    /// Orb rectangle in screen coordinates (where the morph starts and ends).
    var orbScreenRect: NSRect {
        guard let w = window else { return .zero }
        let d = Look.orbDiameter
        return NSRect(x: w.frame.midX - d / 2, y: w.frame.midY - d / 2, width: d, height: d)
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: container.frame.insetBy(dx: -4, dy: -4),
                                       options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { scale(to: 1.1) }
    override func mouseExited(with event: NSEvent) { scale(to: 1) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { scale(to: 1.18); return .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { scale(to: 1) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        scale(to: 1)
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Only the orb itself is clickable; the glow margin lets clicks fall through.
        let p = convert(point, from: superview)
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        return hypot(p.x - c.x, p.y - c.y) <= Look.orbDiameter / 2 + 4 ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        startOrigin = window?.frame.origin ?? .zero
        dragged = false
        scale(to: 0.92)
    }
    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downPoint.x, dy = p.y - downPoint.y
        if abs(dx) + abs(dy) > 3 { dragged = true }
        if dragged { window?.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)) }
    }
    override func mouseUp(with event: NSEvent) {
        scale(to: 1.1)
        if dragged { onMoved?(window?.frame.origin ?? .zero) } else { onClick?() }
    }
}

/// A window macOS won't push back onto the screen (the overlay may extend past the menu bar).
final class UnconstrainedWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A transparent overlay that morphs a rounded shape between the orb and the panel,
/// animated on the GPU with Core Animation.
final class Morph {
    private let window: NSWindow
    private let shape = CAGradientLayer()
    private(set) var running = false

    init() {
        window = UnconstrainedWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let v = NSView()
        v.wantsLayer = true
        window.contentView = v
        shape.startPoint = CGPoint(x: 0, y: 1)
        shape.endPoint = CGPoint(x: 1, y: 0)
        shape.masksToBounds = false
        shape.shadowColor = Look.glow
        shape.shadowOffset = .zero
        v.layer?.addSublayer(shape)
    }

    struct State { var rect: NSRect; var colors: [CGColor]; var radius: CGFloat; var glow: Float }

    func run(from a: State, to b: State, duration: CFTimeInterval, below: NSWindow? = nil,
             completion: @escaping () -> Void) {
        running = true
        window.setFrame(a.rect.union(b.rect).insetBy(dx: -40, dy: -40), display: false)
        // Measure from where the window actually is, in case it was moved anyway.
        let canvas = window.frame
        func local(_ r: NSRect) -> CGRect { r.offsetBy(dx: -canvas.minX, dy: -canvas.minY) }
        let ra = local(a.rect), rb = local(b.rect)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = ra
        shape.colors = a.colors
        shape.cornerRadius = a.radius
        shape.shadowOpacity = a.glow
        shape.shadowRadius = 12
        shape.contentsScale = window.backingScaleFactor
        CATransaction.commit()
        if let below, below.isVisible {
            window.order(.below, relativeTo: below.windowNumber)
        } else {
            window.orderFrontRegardless()
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(Look.ease)
        CATransaction.setCompletionBlock { [weak self] in
            completion()
            // Let the real window draw before the overlay disappears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                self?.window.orderOut(nil)
                self?.running = false
            }
        }
        let anims: [(String, Any, Any)] = [
            ("bounds", NSValue(rect: CGRect(origin: .zero, size: ra.size)), NSValue(rect: CGRect(origin: .zero, size: rb.size))),
            ("position", NSValue(point: CGPoint(x: ra.midX, y: ra.midY)), NSValue(point: CGPoint(x: rb.midX, y: rb.midY))),
            ("cornerRadius", a.radius, b.radius),
            ("colors", a.colors, b.colors),
            ("shadowOpacity", a.glow, b.glow),
        ]
        for (key, from, to) in anims {
            let an = CABasicAnimation(keyPath: key)
            an.fromValue = from
            an.toValue = to
            shape.add(an, forKey: key)
        }
        shape.frame = rb
        shape.colors = b.colors
        shape.cornerRadius = b.radius
        shape.shadowOpacity = b.glow
        CATransaction.commit()
    }
}

/// Menu row: "Faded opacity  [slider]  10%".
final class OpacitySliderView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let slider: NSSlider

    init(target: AnyObject, action: Selector) {
        slider = NSSlider(value: Settings.fadedAlpha, minValue: 0.03, maxValue: 0.7, target: target, action: action)
        super.init(frame: NSRect(x: 0, y: 0, width: 250, height: 46))
        let title = NSTextField(labelWithString: "Faded opacity")
        title.font = .menuFont(ofSize: 0)
        title.frame = NSRect(x: 20, y: 25, width: 150, height: 17)
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.alignment = .right
        label.frame = NSRect(x: 180, y: 25, width: 52, height: 17)
        slider.isContinuous = true
        slider.controlSize = .small
        slider.frame = NSRect(x: 18, y: 4, width: 216, height: 20)
        [title, label, slider].forEach(addSubview)
        update()
    }
    required init?(coder: NSCoder) { fatalError() }

    func update() { label.stringValue = "\(Int((Settings.fadedAlpha * 100).rounded()))%" }
}

// MARK: - Global hot keys (Carbon; needs no Accessibility permission)

final class HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var installed = false
    private var refs: [EventHotKeyRef?] = []

    func register(id: UInt32, keyCode: Int, modifiers: Int, handler: @escaping () -> Void) {
        if !HotKeys.installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let id = hk.id
                DispatchQueue.main.async { HotKeys.handlers[id]?() }
                return noErr
            }, 1, &spec, nil, nil)
            HotKeys.installed = true
        }
        HotKeys.handlers[id] = handler
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers),
                            EventHotKeyID(signature: OSType(0x4D52_474E), id: id),
                            GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

// MARK: - Attachments

struct Attachment {
    let id = UUID().uuidString
    let kind: String          // image | pdf | text | link
    let name: String
    let block: [String: Any]  // the API content block
    let thumb: String?        // data: URL for image previews

    var forJS: [String: Any] { ["id": id, "kind": kind, "name": name, "thumb": thumb ?? ""] }
}

/// A small JPEG data URL for previews in the chat (and in saved chats).
func smallThumb(_ data: Data, maxPixels: Int = 360) -> String? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                 kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                                 kCGImageSourceCreateThumbnailWithTransform: true]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
          let jpg = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.75])
    else { return nil }
    return "data:image/jpeg;base64," + jpg.base64EncodedString()
}

func makeImageAttachment(data: Data, name: String) -> Attachment? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 2000,
        kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    let rep = NSBitmapImageRep(cgImage: cg)
    var media = "image/png"
    guard var out = rep.representation(using: .png, properties: [:]) else { return nil }
    if out.count > 3_500_000, let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
        out = jpg
        media = "image/jpeg"
    }
    let b64 = out.base64EncodedString()
    return Attachment(kind: "image", name: name,
                      block: ["type": "image", "source": ["type": "base64", "media_type": media, "data": b64]],
                      thumb: smallThumb(out) ?? "data:\(media);base64,\(b64)")
}

func makePDFAttachment(data: Data, name: String) throws -> Attachment {
    guard data.count < 30_000_000 else {
        throw NSError(domain: "Margin", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "\(name) is over 30 MB, too large to send. Use a screenshot instead."])
    }
    return Attachment(kind: "pdf", name: name,
                      block: ["type": "document", "title": name,
                              "source": ["type": "base64", "media_type": "application/pdf",
                                         "data": data.base64EncodedString()]],
                      thumb: nil)
}

func makeTextAttachment(text: String, name: String) -> Attachment {
    Attachment(kind: "text", name: name,
               block: ["type": "document", "title": name,
                       "source": ["type": "text", "media_type": "text/plain", "data": text]],
               thumb: nil)
}

// MARK: - Saved chats

/// Chats the user starred. Each is a JSON file with what the panel showed plus Claude Code's
/// session id; a backup of Claude Code's transcript sits next to it so the chat can still be
/// resumed after Claude Code's own cleanup (about 30 days) removes the original.
enum SavedChats {
    static let dir: URL = {
        let u = Paths.support.appendingPathComponent("saved", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static func url(_ id: String) -> URL { dir.appendingPathComponent("\(id).json") }
    static func backup(_ id: String) -> URL { dir.appendingPathComponent("\(id).jsonl") }

    static func load(_ id: String) -> [String: Any]? {
        guard let d = try? Data(contentsOf: url(id)) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    static func write(_ chat: [String: Any]) {
        guard let id = chat["id"] as? String,
              let d = try? JSONSerialization.data(withJSONObject: chat) else { return }
        try? d.write(to: url(id), options: .atomic)
        if let sid = chat["sessionID"] as? String, let t = ClaudeSession.transcriptURL(sid) {
            try? FileManager.default.removeItem(at: backup(id))
            try? FileManager.default.copyItem(at: t, to: backup(id))
        }
    }

    static func delete(_ id: String) {
        try? FileManager.default.removeItem(at: url(id))
        try? FileManager.default.removeItem(at: backup(id))
    }

    /// Newest first: id, title, updated (seconds since 1970).
    static func list() -> [[String: Any]] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return files.filter { $0.hasSuffix(".json") }
            .compactMap { load(String($0.dropLast(5))) }
            .map { ["id": $0["id"] ?? "", "title": $0["title"] ?? "Untitled", "updated": $0["updated"] ?? 0] }
            .sorted { ($0["updated"] as? Double ?? 0) > ($1["updated"] as? Double ?? 0) }
    }

    /// Puts the transcript back where Claude Code looks for it, if its cleanup removed it.
    static func restoreTranscript(_ chat: [String: Any]) {
        guard let id = chat["id"] as? String, let sid = chat["sessionID"] as? String,
              ClaudeSession.transcriptURL(sid) == nil,
              FileManager.default.fileExists(atPath: backup(id).path) else { return }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let projectDir = ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .first { $0.hasSuffix("Margin-work") } ?? "-" + Paths.work.path.dropFirst()
                .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: " ", with: "-")
        let target = root.appendingPathComponent(projectDir)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: backup(id), to: target.appendingPathComponent("\(sid).jsonl"))
    }
}

// MARK: - Conversation state

/// Fixed rules about Margin's tools, appended to the user's editable instructions.
let toolRules = """
Reading the user's document: decide for yourself how much of it you need. For a question about \
one passage, a screenshot or a targeted page range is enough; for a summary or a question about \
the whole paper, read as much as the answer needs (read_document with no arguments continues \
where the last call stopped). If you answer from only part of a long document, say in one line \
which part. Reading the document does not mean checking it: answer what was asked.
"""

/// One conversation = one long-running `claude -p` process speaking stream-json on
/// stdin/stdout. It runs under the user's Claude Code login (their subscription).
final class ClaudeSession {
    let process = Process()
    private let stdin = Pipe()
    private let stdout = Pipe()
    private let stderr = Pipe()
    private var buffer = Data()
    private var errTail = ""
    let webTools: Bool
    let signature: String          // settings this process was started with
    var sessionID: String?         // Claude Code's id, from the init event

    static var currentSignature: String {
        "\(Settings.model)|\(Settings.effort)|\(Settings.webTools)|\(Settings.autoScreenshots)|\(Settings.aboutUser)"
    }

    var onEvent: (([String: Any]) -> Void)?   // called on the main queue
    var onExit: ((String) -> Void)?           // called on the main queue with a stderr tail

    init(binary: String, resume: String? = nil) throws {
        webTools = Settings.webTools
        signature = ClaudeSession.currentSignature
        sessionID = resume
        process.executableURL = URL(fileURLWithPath: binary)
        process.currentDirectoryURL = Paths.work
        var args = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json",
            "--verbose", "--include-partial-messages",
            "--model", Settings.model, "--effort", Settings.effort,
            "--system-prompt", systemPrompt(),
            "--strict-mcp-config", "--setting-sources", "",
            "--permission-mode", "dontAsk",
        ]
        var allowed: [String] = []
        if webTools {
            args += ["--tools", "WebFetch,WebSearch"]
            allowed += ["WebFetch", "WebSearch"]
        } else {
            args += ["--tools", ""]
        }
        if let me = Bundle.main.executablePath {
            // Margin's own binary doubles as a small MCP server: read_document, and
            // screenshot when automatic screenshots are on.
            let mcpArgs = ["--mcp"] + (Settings.autoScreenshots ? ["--screenshots"] : [])
            let cfg: [String: Any] = ["mcpServers": ["margin": ["command": me, "args": mcpArgs]]]
            if let data = try? JSONSerialization.data(withJSONObject: cfg), let json = String(data: data, encoding: .utf8) {
                args += ["--mcp-config", json]
                allowed.append("mcp__margin__read_document")
                if Settings.autoScreenshots { allowed.append("mcp__margin__screenshot") }
            }
        }
        if !allowed.isEmpty { args += ["--allowedTools"] + allowed }
        // Settings changed mid-conversation: restart Claude Code on the same conversation.
        if let resume { args += ["--resume", resume] }
        process.arguments = args
        // Make sure Claude Code uses the subscription login, never an API key that
        // happens to be in the environment.
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "ANTHROPIC_API_KEY")
        env.removeValue(forKey: "ANTHROPIC_AUTH_TOKEN")
        env["MAX_MCP_OUTPUT_TOKENS"] = "100000"   // room for a full paper from read_document
        // Apps opened from Finder get a minimal PATH. An npm-installed `claude` is a Node script,
        // so put its own folder (where nvm/Homebrew keep `node`) and the usual bin folders first.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = [URL(fileURLWithPath: binary).resolvingSymlinksInPath().deletingLastPathComponent().path,
                     URL(fileURLWithPath: binary).deletingLastPathComponent().path,
                     "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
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
                self.onExit?(self.errTail)
            }
        }
        ClaudeSession.log("=== start \(Date()) \(binary) \(args.filter { !$0.contains("\n") }.joined(separator: " "))")
        try process.run()
    }

    /// Everything Claude Code prints, for diagnosing problems.
    static let logURL = Paths.support.appendingPathComponent("claude-code.log")
    private static var logHandle: FileHandle? = {
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        return try? FileHandle(forWritingTo: logURL)
    }()
    static func log(_ s: String) {
        logHandle?.write(Data((s.hasSuffix("\n") ? s : s + "\n").utf8))
    }

    private func consume(_ chunk: Data) {
        if let s = String(data: chunk, encoding: .utf8), !s.isEmpty { ClaudeSession.log(s) }
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                if obj["type"] as? String == "system", let id = obj["session_id"] as? String { sessionID = id }
                onEvent?(obj)
            }
        }
    }

    private func write(_ obj: [String: Any]) {
        guard process.isRunning, var data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        data.append(0x0A)
        try? stdin.fileHandleForWriting.write(contentsOf: data)
    }

    func sendUser(content: [[String: Any]]) {
        write(["type": "user", "message": ["role": "user", "content": content]])
    }

    func interrupt() {
        write(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]])
    }

    /// Where Claude Code keeps the transcript of a Margin conversation, if it exists.
    static func transcriptURL(_ id: String) -> URL? {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        for dir in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] where dir.hasSuffix("Margin-work") {
            let u = root.appendingPathComponent(dir).appendingPathComponent("\(id).jsonl")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// Deletes Claude Code's saved copy of a finished conversation (it can hold images and PDFs).
    static func deleteTranscript(_ id: String?) {
        guard let id, let u = transcriptURL(id) else { return }
        try? FileManager.default.removeItem(at: u)
    }

    func close() {
        onEvent = nil
        onExit = nil
        try? stdin.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler,
                         WKNavigationDelegate, NSWindowDelegate {
    var bubble: FloatingPanel!
    var chat: FloatingPanel!
    var web: WKWebView!
    var statusItem: NSStatusItem!
    let hotKeys = HotKeys()

    var session: ClaudeSession?
    var busy = false
    var sawText = false
    var capturing = false
    var stopRequested = false
    var lastSessionID: String?
    var savedID: String?                 // set when the current chat is starred
    var uiLog: [[String: Any]] = []      // what the panel shows, for saving
    var streamingText = ""
    var currentSessionID: String? { session?.sessionID ?? lastSessionID }
    var turnCounter = Int(Date().timeIntervalSince1970)   // unique across restarts
    var bubbleView: BubbleView!
    let morph = Morph()
    var pending: [Attachment] = []
    var lastExternalApp: NSRunningApplication?

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMainMenu()
        buildBubble()
        buildChat()
        buildStatusItem()

        lastExternalApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                self?.lastExternalApp = app
            }
        }

        // ⌥⌘K toggles the panel; ⌥⌘J captures a region straight into the chat.
        hotKeys.register(id: 1, keyCode: kVK_ANSI_K, modifiers: cmdKey | optionKey) { [weak self] in self?.toggle() }
        startHoverWatch()
        hotKeys.register(id: 2, keyCode: kVK_ANSI_J, modifiers: cmdKey | optionKey) { [weak self] in
            self?.capture(region: true)
        }

        bubble.orderFrontRegardless()
    }

    func applicationWillTerminate(_ note: Notification) {
        let sid = currentSessionID
        session?.close()
        if let id = savedID { persistSaved(id) } else { ClaudeSession.deleteTranscript(sid) }
    }

    func buildMainMenu() {
        // An LSUIElement app still needs an Edit menu so ⌘C/⌘V/⌘A/⌘Z reach the web view.
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Margin", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    func buildBubble() {
        let size = Look.bubbleWindow
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = Settings.bubbleOrigin ?? NSPoint(x: screen.maxX - size - 16, y: screen.midY)
        if !NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: origin.x + size / 2, y: origin.y + size / 2)) }) {
            origin = NSPoint(x: screen.maxX - size - 16, y: screen.midY)
        }
        bubble = FloatingPanel(contentRect: NSRect(origin: origin, size: NSSize(width: size, height: size)),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        bubble.keyable = false
        bubble.isOpaque = false
        bubble.backgroundColor = .clear
        bubble.hasShadow = false   // the orb draws its own glow
        bubble.level = .floating
        bubble.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        bubble.hidesOnDeactivate = false
        let v = BubbleView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        bubbleView = v
        v.onClick = { [weak self] in self?.expand() }
        v.onMoved = { Settings.bubbleOrigin = $0 }
        v.onDropFiles = { [weak self] urls in
            guard let self else { return }
            for u in urls { self.addFile(url: u) }
            self.expand()
        }
        v.toolTip = "Margin — click to open (⌥⌘K)"
        bubble.contentView = v
    }

    func buildChat() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = NSRect(x: screen.maxX - 460, y: screen.minY + 60, width: 440, height: min(680, screen.height - 120))
        chat = FloatingPanel(contentRect: frame,
                             styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        chat.title = "Margin"
        chat.level = .floating
        chat.isFloatingPanel = true
        chat.hidesOnDeactivate = false
        chat.becomesKeyOnlyIfNeeded = false
        chat.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        chat.minSize = NSSize(width: 320, height: 360)
        chat.delegate = self
        chat.setFrameAutosaveName("MarginChat")

        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(self, name: "bridge")
        cfg.preferences.setValue(true, forKey: "developerExtrasEnabled")
        web = WKWebView(frame: chat.contentView!.bounds, configuration: cfg)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        chat.contentView!.addSubview(web)

        let res = Bundle.main.resourceURL!.appendingPathComponent("web")
        web.loadFileURL(res.appendingPathComponent("index.html"), allowingReadAccessTo: res)
    }

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Margin")
        statusItem.menu = makeMenu()
        bubble.contentView?.menu = makeMenu()
    }

    func makeMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        func item(_ t: String, _ a: Selector, _ key: String = "", mods: NSEvent.ModifierFlags = []) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = self
            return i
        }
        m.addItem(item("Show / Hide Margin", #selector(toggleAction), "k", mods: [.command, .option]))
        m.addItem(item("Capture Region…", #selector(captureRegionAction), "j", mods: [.command, .option]))
        m.addItem(item("New Conversation", #selector(newChatAction)))
        m.addItem(.separator())

        let modelMenu = NSMenu()
        for (title, id) in [("Opus", "opus"), ("Sonnet", "sonnet"), ("Haiku", "haiku")] {
            let i = item(title, #selector(setModel(_:)))
            i.representedObject = id
            i.state = Settings.model == id ? .on : .off
            modelMenu.addItem(i)
        }
        let mi = NSMenuItem(title: "Model", action: nil, keyEquivalent: ""); mi.submenu = modelMenu
        m.addItem(mi)

        let effortMenu = NSMenu()
        for e in ["low", "medium", "high", "xhigh", "max"] {
            let i = item(e.capitalized, #selector(setEffort(_:)))
            i.representedObject = e
            i.state = Settings.effort == e ? .on : .off
            effortMenu.addItem(i)
        }
        let ei = NSMenuItem(title: "Thinking Effort", action: nil, keyEquivalent: ""); ei.submenu = effortMenu
        m.addItem(ei)

        let fi = item("Fade When Mouse Leaves", #selector(toggleFade))
        fi.state = Settings.fadeOnLeave ? .on : .off
        m.addItem(fi)
        let slider = NSMenuItem()
        slider.view = OpacitySliderView(target: self, action: #selector(fadedAlphaChanged(_:)))
        m.addItem(slider)
        let ah = item("Minimize When Clicking Outside", #selector(toggleAutoHide))
        ah.state = Settings.autoHide ? .on : .off
        m.addItem(ah)
        let si = item("Let Claude Take Screenshots", #selector(toggleAutoScreenshots))
        si.state = Settings.autoScreenshots ? .on : .off
        m.addItem(si)
        let wi = item("Web Search & Fetch", #selector(toggleWebTools))
        wi.state = Settings.webTools ? .on : .off
        m.addItem(wi)
        m.addItem(.separator())
        m.addItem(item("About You…", #selector(openAbout)))
        m.addItem(item("Edit Instructions…", #selector(editInstructions)))
        m.addItem(.separator())
        m.addItem(item("Quit Margin", #selector(quit), "q"))
        return m
    }

    func refreshMenus() {
        statusItem.menu = makeMenu()
        bubble.contentView?.menu = makeMenu()
        pushConfig()
    }

    // MARK: Show / hide

    var isDark: Bool { chat.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    var panelState: Morph.State {
        let bg = Look.panelColor(dark: isDark)
        return .init(rect: chat.frame, colors: [bg, bg, bg], radius: 12, glow: 0.18)
    }
    var orbState: Morph.State {
        .init(rect: bubbleView.orbScreenRect, colors: Look.orbColors, radius: Look.orbDiameter / 2, glow: 0.55)
    }

    func expand() {
        bubbleView.unread = false
        if chat.isVisible && !morph.running {
            chat.makeKeyAndOrderFront(nil)
            send(["type": "focus"])
            return
        }
        guard !morph.running else { return }
        let from = orbState
        bubble.orderOut(nil)
        resetFade()
        morph.run(from: from, to: panelState, duration: 0.34) { [self] in
            chat.alphaValue = 0
            chat.makeKeyAndOrderFront(nil)
            chat.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                chat.animator().alphaValue = 1
            }
            send(["type": "focus"])
        }
    }

    // MARK: Fade when the mouse leaves

    var faded = false
    var fadeArmed = false             // set once the mouse has been in the panel or clearly moved away
    var armAnchor: NSPoint?
    var outsideSince: Date?
    var hoverTimer: Timer?

    func startHoverWatch() {
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.hoverTick() }
        // Typing brings the panel back and keeps it visible until the mouse moves away again.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if let self, self.chat.isKeyWindow { self.resetFade() }
            return e
        }
    }

    /// Back to fully visible; don't fade again until the mouse visits the panel or moves away.
    func resetFade() {
        if faded { setFaded(false) }
        fadeArmed = false
        armAnchor = NSEvent.mouseLocation
        outsideSince = nil
    }

    func setFaded(_ on: Bool) {
        faded = on
        chat.ignoresMouseEvents = on   // click/scroll through to the paper while faded
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = on ? 0.45 : 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            chat.animator().alphaValue = on ? CGFloat(Settings.fadedAlpha) : 1
        }
    }

    func hoverTick() {
        guard Settings.fadeOnLeave, chat.isVisible, !morph.running, !capturing else {
            if faded && !morph.running { setFaded(false) }
            return
        }
        if !faded && NSEvent.pressedMouseButtons != 0 { return }   // dragging or resizing the panel
        let p = NSEvent.mouseLocation
        if chat.frame.insetBy(dx: -8, dy: -8).contains(p) {
            fadeArmed = true
            outsideSince = nil
            if faded { setFaded(false) }
            return
        }
        if !fadeArmed {
            if let a = armAnchor, hypot(p.x - a.x, p.y - a.y) > 40 { fadeArmed = true } else { return }
        }
        if outsideSince == nil { outsideSince = Date() }
        if !faded, Date().timeIntervalSince(outsideSince!) > 0.4 { setFaded(true) }
    }

    func collapse() {
        guard chat.isVisible, !morph.running else {
            if !chat.isVisible && !morph.running { bubble.orderFrontRegardless() }
            return
        }
        let from = panelState
        faded = false
        chat.ignoresMouseEvents = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.1
            chat.animator().alphaValue = 0
        }, completionHandler: { [self] in
            chat.orderOut(nil)
            chat.alphaValue = 1
        })
        morph.run(from: from, to: orbState, duration: 0.3, below: chat) { [self] in
            bubble.orderFrontRegardless()
            bubbleView.landed()
        }
    }

    func toggle() {
        if chat.isVisible && faded {
            resetFade()
            chat.makeKeyAndOrderFront(nil)
            send(["type": "focus"])
            return
        }
        if chat.isVisible {
            if chat.isKeyWindow { collapse() } else { chat.makeKeyAndOrderFront(nil); send(["type": "focus"]) }
        } else {
            expand()
        }
    }

    /// Minimize to the bubble when focus moves to another window (e.g. a click on the paper).
    func windowDidResignKey(_ notification: Notification) {
        guard Settings.autoHide, !capturing else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if Settings.autoHide && !self.capturing && self.chat.isVisible && !self.chat.isKeyWindow {
                self.collapse()
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        collapse()
        return false
    }

    // MARK: Menu actions

    @objc func toggleAction() { toggle() }
    @objc func captureRegionAction() { capture(region: true) }
    @objc func newChatAction() { newChat() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func setModel(_ s: NSMenuItem) { Settings.model = s.representedObject as! String; refreshMenus() }
    @objc func setEffort(_ s: NSMenuItem) { Settings.effort = s.representedObject as! String; refreshMenus() }
    var previewRestore: DispatchWorkItem?

    @objc func fadedAlphaChanged(_ sender: NSSlider) {
        Settings.fadedAlpha = sender.doubleValue
        (sender.superview as? OpacitySliderView)?.update()
        guard chat.isVisible else { return }
        // Preview the faded look while dragging, then return to the current state.
        chat.alphaValue = CGFloat(sender.doubleValue)
        previewRestore?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.chat.isVisible else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                self.chat.animator().alphaValue = self.faded ? CGFloat(Settings.fadedAlpha) : 1
            }
        }
        previewRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    @objc func toggleFade() { Settings.fadeOnLeave.toggle(); refreshMenus() }
    @objc func toggleAutoHide() { Settings.autoHide.toggle(); refreshMenus() }
    @objc func toggleAutoScreenshots() { Settings.autoScreenshots.toggle(); refreshMenus() }
    @objc func toggleWebTools() { Settings.webTools.toggle(); refreshMenus() }
    @objc func editInstructions() {
        _ = loadInstructions()
        let url = Paths.instructions
        // No app registered for .md files on a fresh Mac: open it as plain text in TextEdit.
        if NSWorkspace.shared.urlForApplication(toOpen: url) == nil,
           let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
        send(["type": "notice", "text": "Instructions opened in your editor. Changes apply to the next new conversation."])
    }

    /// Opens the "About you" box in the panel (expanding or un-fading it first).
    @objc func openAbout() {
        if chat.isVisible {
            if faded { resetFade() }
            chat.makeKeyAndOrderFront(nil)
        } else {
            expand()
        }
        send(["type": "openAbout", "text": Settings.aboutUser])
    }

    // MARK: JS bridge

    func send(_ obj: [String: Any]) {
        switch obj["type"] as? String {
        case "userMessage":
            uiLog.append(["role": "user", "text": obj["text"] ?? "", "attachments": obj["attachments"] ?? []])
        case "assistantStart":
            bubbleView.busy = true
            streamingText = ""
        case "textBlock":
            if obj["separate"] as? Bool == true { streamingText += "\n\n" }
        case "delta":
            streamingText += obj["text"] as? String ?? ""
        case "autoShot":
            uiLog.append(["role": "shot", "thumb": obj["thumb"] ?? "", "caption": obj["caption"] ?? ""])
        case "assistantEnd":
            bubbleView.busy = false
            if !chat.isVisible { bubbleView.unread = true }
            uiLog.append(["role": "assistant", "text": streamingText,
                          "note": obj["note"] ?? "", "stopped": obj["stopped"] ?? false])
            streamingText = ""
            if let id = savedID { persistSaved(id) }
            DispatchQueue.main.async { self.pushSavedState() }
        default: break
        }
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.App && App.on(\(s))", completionHandler: nil)
    }

    func pushConfig() {
        send(["type": "config", "model": Settings.model.capitalized,
              "effort": Settings.effort, "found": findClaudeBinary() != nil,
              "about": Settings.aboutUser, "customized": instructionsCustomized(),
              "modelID": Settings.model, "web": Settings.webTools,
              "footerHeight": UserDefaults.standard.double(forKey: "footerHeight")])
    }

    func pushAttachments() {
        send(["type": "attachments", "items": pending.map { $0.forJS }])
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let action = m["action"] as? String else { return }
        switch action {
        case "ready": pushConfig(); pushAttachments(); pushSavedState()
        case "toggleSaved": toggleSaved()
        case "listSaved": send(["type": "savedList", "items": SavedChats.list(), "current": savedID ?? ""])
        case "openSaved": if let id = m["id"] as? String { openSaved(id) }
        case "deleteSaved":
            if let id = m["id"] as? String {
                SavedChats.delete(id)
                if id == savedID { savedID = nil; pushSavedState() }
                send(["type": "savedList", "items": SavedChats.list(), "current": savedID ?? ""])
            }
        case "send": sendMessage(text: m["text"] as? String ?? "")
        case "stop": stopReply()
        case "newChat": newChat()
        case "collapse": collapse()
        case "captureRegion": capture(region: true)
        case "captureScreen": capture(region: false)
        case "attachCurrent": attachCurrentDocument()
        case "removeAttachment":
            pending.removeAll { $0.id == m["id"] as? String }
            pushAttachments()
        case "addFile":
            addFile(name: m["name"] as? String ?? "file", mime: m["mime"] as? String ?? "",
                    b64: m["b64"] as? String ?? "")
        case "setSetting":
            switch m["key"] as? String {
            case "model": if let v = m["value"] as? String { Settings.model = v }
            case "effort": if let v = m["value"] as? String { Settings.effort = v }
            case "web": Settings.webTools = m["value"] as? Bool ?? Settings.webTools
            default: break
            }
            refreshMenus()
        case "openAbout": openAbout()
        case "saveAbout":
            let text = String((m["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
            let changed = text != Settings.aboutUser
            Settings.aboutUser = text
            pushConfig()
            if changed {
                send(["type": "notice", "text": text.isEmpty
                      ? "About you cleared."
                      : "Saved. Margin uses this from your next message."])
            }
        case "saveFooter":
            UserDefaults.standard.set(m["h"] as? Double ?? 0, forKey: "footerHeight")
        case "menu":
            makeMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        default: break
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, url.scheme != "file" || action.navigationType == .linkActivated {
            if url.scheme == "http" || url.scheme == "https" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: Context capture

    func capture(region: Bool) {
        let wasOpen = chat.isVisible
        capturing = true
        chat.orderOut(nil)
        bubble.orderOut(nil)
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("margin-\(UUID().uuidString).png").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i: interactive (drag a region, or press Space to pick a window); -x: no sound
        p.arguments = region ? ["-i", "-x", path] : ["-x", "-m", path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(atPath: path) }
                self.capturing = false
                if let data = FileManager.default.contents(atPath: path),
                   let att = makeImageAttachment(data: data, name: region ? "Region" : "Screen") {
                    self.pending.append(att)
                    self.pushAttachments()
                    self.expand()
                } else if wasOpen {
                    self.expand()
                } else {
                    self.bubble.orderFrontRegardless()
                }
            }
        }
        // Give the panel a moment to disappear before a full-screen grab.
        DispatchQueue.main.asyncAfter(deadline: .now() + (region ? 0.05 : 0.25)) {
            do { try p.run() } catch {
                self.capturing = false
                self.expand()
                self.send(["type": "error", "text": "screencapture failed: \(error.localizedDescription)"])
            }
        }
    }

    func runAppleScript(_ src: String) -> String? {
        var err: NSDictionary?
        let r = NSAppleScript(source: src)?.executeAndReturnError(&err)
        if err != nil { return nil }
        return r?.stringValue
    }

    /// The PDF/file or web page open in the app the user is reading in, if it can be found.
    func locateCurrentDocument() -> (path: String?, url: String?, title: String, appName: String)? {
        guard let app = lastExternalApp, let bid = app.bundleIdentifier else { return nil }
        let appName = app.localizedName ?? bid
        let chromium = ["com.google.Chrome", "company.thebrowser.Browser", "com.brave.Browser",
                        "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "company.thebrowser.dia"]
        var filePath: String?
        var pageURL: String?
        var pageTitle = ""

        switch bid {
        case "com.apple.Preview":
            filePath = runAppleScript("tell application id \"com.apple.Preview\" to get path of front document")
        case "net.sourceforge.skim-app.skim":
            filePath = runAppleScript("""
                tell application id "net.sourceforge.skim-app.skim"
                  set f to file of front document
                end tell
                return POSIX path of f
                """)
        case "com.apple.Safari":
            pageURL = runAppleScript("tell application id \"com.apple.Safari\" to get URL of current tab of front window")
            pageTitle = runAppleScript("tell application id \"com.apple.Safari\" to get name of current tab of front window") ?? ""
        case let b where chromium.contains(b):
            pageURL = runAppleScript("tell application id \"\(b)\" to get URL of active tab of front window")
            pageTitle = runAppleScript("tell application id \"\(b)\" to get title of active tab of front window") ?? ""
        case "com.microsoft.VSCode", "com.apple.finder", "com.apple.Terminal":
            return nil
        default:
            // Many document apps support the standard suite.
            filePath = runAppleScript("tell application id \"\(bid)\" to get path of front document")
        }
        if let u = pageURL, u.hasPrefix("file://"), let url = URL(string: u) {
            filePath = url.path
            pageURL = nil
        }
        if filePath?.isEmpty == true { filePath = nil }
        if pageURL?.isEmpty == true { pageURL = nil }
        guard filePath != nil || pageURL != nil else { return nil }
        let title = filePath.map { ($0 as NSString).lastPathComponent } ?? (pageTitle.isEmpty ? pageURL! : pageTitle)
        return (filePath, pageURL, title, appName)
    }

    func attachCurrentDocument() {
        guard let app = lastExternalApp else {
            send(["type": "error", "text": "No reading app found. Click on the window you're reading first."])
            return
        }
        let appName = app.localizedName ?? "the reading app"
        let doc = locateCurrentDocument()
        let filePath = doc?.path
        let pageURL = doc?.url
        let pageTitle = doc?.title ?? ""

        if let path = filePath {
            let url = URL(fileURLWithPath: path)
            do {
                let data = try Data(contentsOf: url)
                if url.pathExtension.lowercased() == "pdf" {
                    pending.append(try makePDFAttachment(data: data, name: url.lastPathComponent))
                } else if let text = String(data: data, encoding: .utf8) {
                    pending.append(makeTextAttachment(text: text, name: url.lastPathComponent))
                } else {
                    throw NSError(domain: "Margin", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "Can't attach \(url.lastPathComponent): not a PDF or text file."])
                }
                pushAttachments()
            } catch {
                send(["type": "error", "text": error.localizedDescription])
            }
            return
        }
        if let u = pageURL {
            let title = pageTitle
            pending.append(Attachment(kind: "link", name: title,
                                      block: ["type": "text",
                                              "text": "I'm reading this page: \(title)\n\(u)\n(Fetch it if you need its content.)"],
                                      thumb: nil))
            pushAttachments()
            if !(session?.webTools ?? Settings.webTools) {
                send(["type": "notice", "text": "Web is off, so Claude only sees the URL. Turn on Web above the text box to let it read the page."])
            }
            return
        }
        send(["type": "error",
              "text": "Couldn't read the open document from \(appName). Allow Margin to control it (System Settings → Privacy & Security → Automation), or use a screenshot."])
    }

    func addFile(url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            send(["type": "error", "text": "Couldn't read \(url.lastPathComponent)."])
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? ""
        addFile(name: url.lastPathComponent, mime: mime, data: data)
    }

    func addFile(name: String, mime: String, b64: String) {
        guard let data = Data(base64Encoded: b64) else { return }
        addFile(name: name, mime: mime, data: data)
    }

    func addFile(name: String, mime: String, data: Data) {
        let ext = (name as NSString).pathExtension.lowercased()
        do {
            if mime == "application/pdf" || ext == "pdf" {
                pending.append(try makePDFAttachment(data: data, name: name))
            } else if mime.hasPrefix("image/"), let a = makeImageAttachment(data: data, name: name) {
                pending.append(a)
            } else if let text = String(data: data, encoding: .utf8) {
                pending.append(makeTextAttachment(text: text, name: name))
            } else {
                send(["type": "error", "text": "Unsupported file: \(name)"])
                return
            }
            pushAttachments()
        } catch {
            send(["type": "error", "text": error.localizedDescription])
        }
    }

    // MARK: Conversation

    /// Ends the current chat: keeps it if starred, otherwise deletes Claude Code's copy.
    func closeCurrentChat() {
        let sid = currentSessionID
        session?.close()
        if let id = savedID { persistSaved(id) } else { ClaudeSession.deleteTranscript(sid) }
        session = nil
        lastSessionID = nil
        savedID = nil
        uiLog = []
        busy = false
        pending = []
        pushAttachments()
    }

    func newChat() {
        closeCurrentChat()
        send(["type": "cleared"])
        pushSavedState()
    }

    // MARK: Saved chats

    func pushSavedState() {
        send(["type": "savedState", "on": savedID != nil, "canSave": !uiLog.isEmpty])
    }

    func persistSaved(_ id: String) {
        var chat = SavedChats.load(id) ?? ["id": id, "created": Date().timeIntervalSince1970]
        if chat["title"] == nil {
            let first = uiLog.first { $0["role"] as? String == "user" }?["text"] as? String ?? ""
            let t = first.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            chat["title"] = t.isEmpty ? "Untitled chat" : (t.count > 70 ? String(t.prefix(70)) + "…" : t)
        }
        chat["updated"] = Date().timeIntervalSince1970
        chat["items"] = uiLog
        if let sid = currentSessionID { chat["sessionID"] = sid }
        SavedChats.write(chat)
    }

    func toggleSaved() {
        if let id = savedID {
            SavedChats.delete(id)
            savedID = nil
            send(["type": "notice", "text": "Removed from saved chats."])
        } else {
            guard !uiLog.isEmpty else { return }
            let id = UUID().uuidString
            savedID = id
            persistSaved(id)
            send(["type": "notice", "text": "Saved. Find it later under History."])
        }
        pushSavedState()
    }

    func openSaved(_ id: String) {
        guard !busy else {
            send(["type": "notice", "text": "Wait for the current reply to finish (or press Stop) before opening another chat."])
            return
        }
        guard let chat = SavedChats.load(id) else { return }
        if id == savedID { send(["type": "closeHistory"]); return }
        closeCurrentChat()
        SavedChats.restoreTranscript(chat)
        savedID = id
        lastSessionID = chat["sessionID"] as? String   // the next message resumes it
        uiLog = chat["items"] as? [[String: Any]] ?? []
        send(["type": "restore", "items": uiLog, "title": chat["title"] ?? ""])
        pushSavedState()
    }

    func startSession(resume: String? = nil) -> ClaudeSession? {
        guard let bin = findClaudeBinary() else {
            send(["type": "error", "text": "Couldn't find Claude Code. Install it (https://claude.com/claude-code), sign in once by running `claude` in Terminal, then try again. If it is installed somewhere unusual, set its path with: defaults write local.margin.reader claudePath /path/to/claude"])
            return nil
        }
        do {
            let s = try ClaudeSession(binary: bin, resume: resume)
            s.onEvent = { [weak self, weak s] ev in
                guard let self, let s, s === self.session else { return }
                self.handle(ev)
            }
            s.onExit = { [weak self, weak s] tail in
                guard let self, let s, s === self.session else { return }
                self.session = nil
                self.lastSessionID = s.sessionID   // the next message resumes this conversation
                let detail = tail.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = "Claude Code stopped" + (detail.isEmpty ? "." : ": \(detail.suffix(300))") +
                    " The next message will pick the conversation up again."
                if self.busy {
                    self.busy = false
                    self.send(["type": "assistantEnd", "stopped": true, "note": msg])
                } else {
                    self.send(["type": "notice", "text": msg])
                }
            }
            return s
        } catch {
            send(["type": "error", "text": "Couldn't start Claude Code: \(error.localizedDescription)"])
            return nil
        }
    }

    func sendMessage(text raw: String) {
        guard !busy else { return }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pending.isEmpty else { return }
        // Apply model / effort / tool changes by restarting on the same conversation.
        if let old = session, old.signature != ClaudeSession.currentSignature {
            lastSessionID = old.sessionID
            old.close()
            session = nil
            send(["type": "notice", "text": "Now using \(Settings.model.capitalized) · \(Settings.effort) effort" +
                  (Settings.webTools ? " · web on" : " · web off") + "."])
        }
        if session == nil { session = startSession(resume: lastSessionID) }
        guard let session else { return }

        var content: [[String: Any]] = pending.map { $0.block }
        content.append(["type": "text", "text": text.isEmpty ? "Explain this." : text])
        send(["type": "userMessage", "text": text, "attachments": pending.map { $0.forJS }])
        pending = []
        pushAttachments()

        busy = true
        sawText = false
        stopRequested = false
        send(["type": "assistantStart"])
        writeTurnContext(attachedImage: content.contains { $0["type"] as? String == "image" })
        session.sendUser(content: content)
    }

    /// Tells the screenshot tool which question this is (for the one-per-question limit)
    /// and which app the user is reading in (the window it should capture).
    func docInfo() -> [String: Any] {
        guard let d = locateCurrentDocument() else { return [:] }
        var info: [String: Any] = ["title": d.title, "app": d.appName]
        if let p = d.path { info["path"] = p }
        if let u = d.url { info["url"] = u }
        return info
    }

    func writeTurnContext(attachedImage: Bool) {
        turnCounter += 1
        let ctx: [String: Any] = [
            "turn": turnCounter,
            "pid": Int(lastExternalApp?.processIdentifier ?? 0),
            "app": lastExternalApp?.localizedName ?? "",
            "attachedImage": attachedImage,
            "doc": docInfo(),
        ]
        if let data = try? JSONSerialization.data(withJSONObject: ctx) {
            try? data.write(to: MCPServer.contextURL, options: .atomic)
        }
    }

    func stopReply() {
        guard busy, let session else { return }
        stopRequested = true
        session.interrupt()
    }

    /// Handles one stream-json line from Claude Code.
    func handle(_ ev: [String: Any]) {
        switch ev["type"] as? String ?? "" {
        case "stream_event":
            guard let e = ev["event"] as? [String: Any] else { return }
            switch e["type"] as? String ?? "" {
            case "content_block_start":
                let cb = e["content_block"] as? [String: Any] ?? [:]
                switch cb["type"] as? String ?? "" {
                case "text":
                    send(["type": "textBlock", "separate": sawText])
                    sawText = true
                    send(["type": "status", "text": ""])
                case "thinking", "redacted_thinking":
                    send(["type": "status", "text": "Thinking…"])
                case "tool_use", "server_tool_use":
                    let name = cb["name"] as? String ?? ""
                    let label = name.hasSuffix("screenshot") ? "Taking a screenshot…"
                        : name.hasSuffix("read_document") ? "Reading the document…"
                        : name.lowercased().contains("search") ? "Searching the web…" : "Fetching page…"
                    send(["type": "status", "text": label])
                default: break
                }
            case "content_block_delta":
                if let d = e["delta"] as? [String: Any], d["type"] as? String == "text_delta",
                   let t = d["text"] as? String {
                    send(["type": "delta", "text": t])
                }
            default: break
            }
        case "user":
            // Tool results come back as a user message; surface screenshots Claude took.
            let msg = ev["message"] as? [String: Any]
            for block in msg?["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_result" {
                let parts = block["content"] as? [[String: Any]] ?? []
                let caption = parts.first { $0["type"] as? String == "text" }?["text"] as? String ?? "Screenshot"
                for p in parts where p["type"] as? String == "image" {
                    let src = p["source"] as? [String: Any]
                    let data = (src?["data"] ?? p["data"]) as? String
                    let mime = (src?["media_type"] ?? p["mimeType"]) as? String ?? "image/jpeg"
                    if let data {
                        let thumb = Data(base64Encoded: data).flatMap { smallThumb($0) } ?? "data:\(mime);base64,\(data)"
                        send(["type": "autoShot", "thumb": thumb, "caption": caption])
                    }
                }
            }
        case "result":
            guard busy else { return }
            busy = false
            let subtype = ev["subtype"] as? String ?? ""
            var note = ""
            if subtype == "error_during_execution" && stopRequested {
                note = "Stopped."
            } else if ev["is_error"] as? Bool == true || subtype.hasPrefix("error") {
                let errs = (ev["errors"] as? [Any])?.map { "\($0)" }.joined(separator: "; ") ?? ""
                let r = (ev["result"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? (errs.isEmpty ? "Claude Code reported an error (\(subtype)). Details: \(ClaudeSession.logURL.path)" : errs)
                note = r.lowercased().contains("login") || r.lowercased().contains("api key")
                    ? "Claude Code isn't signed in. Open Claude Code in VS Code and sign in, then try again. (\(r))"
                    : r
            }
            send(["type": "assistantEnd", "stopped": !note.isEmpty, "note": note])
        default: break
        }
    }
}

// MARK: - Screenshot tool (MCP server mode: `Margin --mcp`)

/// Claude Code starts Margin's own binary with `--mcp` and talks JSON-RPC over stdio.
/// It offers one tool, `screenshot`, that captures the window the user is reading,
/// limited to one capture per question.
enum MCPServer {
    static let contextURL = Paths.support.appendingPathComponent("turn.json")
    static let maxPerQuestion = 1

    static let toolDescription = """
        Capture the window the user is currently reading (the app they were using before \
        asking; usually a PDF viewer or browser) and return it as an image. Use it only when \
        the question refers to something on their screen ("this equation", "the lemma here", \
        "what does this mean") and you do not already have it. Do NOT use it if the user \
        attached a screenshot, region, PDF or page for this question, if an earlier screenshot \
        in this conversation still shows what they are asking about, or for questions that do \
        not depend on the screen. For questions about the whole document (summaries, the \
        main results, anything beyond the visible page) use read_document instead. Limited to \
        one capture per question.
        """

    static func reply(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: data, encoding: .utf8) else { return }
        print(s)
        fflush(stdout)
    }

    static let readDescription = """
        Read the text of the document the user has open (the PDF in Preview/Skim, or the page \
        or PDF open in their browser). Use it when the question needs more than what is \
        visible: summaries, the overall argument, "where is X proved", definitions or results \
        from other sections. Each call returns up to about 10k tokens. Called with no arguments \
        it reads sequentially: the first call starts at page 1 and each later call continues \
        exactly where the previous one stopped, so to read the whole document just call it with \
        no arguments until it says "End of document". Pass `pages` only to jump to specific \
        pages for a targeted question. Do not re-read pages already in this conversation, and do not use \
        it when a screenshot or an attached document already answers the question. Math is \
        extracted as plain text and can be garbled; use a screenshot for exact formulas.
        """
    /// Claude Code replaces tool results over ~50k characters with a short preview,
    /// so every result stays below that.
    static let maxChars = 40_000

    static func run() -> Never {
        let screenshots = CommandLine.arguments.contains("--screenshots")
        var lastTurn = -1
        var usedThisTurn = 0
        var charsThisTurn = 0
        while let line = readLine() {
            guard let msg = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let method = msg["method"] as? String else { continue }
            guard let id = msg["id"] else { continue }   // notifications need no reply
            switch method {
            case "initialize":
                let params = msg["params"] as? [String: Any]
                reply(["jsonrpc": "2.0", "id": id, "result": [
                    "protocolVersion": params?["protocolVersion"] as? String ?? "2025-06-18",
                    "capabilities": ["tools": [String: Any]()],
                    "serverInfo": ["name": "margin", "version": "0.2"],
                ]])
            case "ping":
                reply(["jsonrpc": "2.0", "id": id, "result": [String: Any]()])
            case "tools/list":
                var tools: [[String: Any]] = [[
                    "name": "read_document",
                    "description": readDescription,
                    "inputSchema": ["type": "object", "additionalProperties": false, "properties": [
                        "pages": ["type": "string", "description": "Optional page range to jump to, e.g. \"12-20\". Omit to continue reading where the last call stopped."],
                    ]],
                ]]
                if screenshots {
                    tools.append([
                        "name": "screenshot",
                        "description": toolDescription,
                        "inputSchema": ["type": "object", "properties": [String: Any](), "additionalProperties": false],
                    ])
                }
                reply(["jsonrpc": "2.0", "id": id, "result": ["tools": tools]])
            case "tools/call":
                let ctx = (try? JSONSerialization.jsonObject(with: Data(contentsOf: contextURL))) as? [String: Any] ?? [:]
                let turn = ctx["turn"] as? Int ?? 0
                if turn != lastTurn { lastTurn = turn; usedThisTurn = 0; charsThisTurn = 0 }
                let params = msg["params"] as? [String: Any]
                let tool = params?["name"] as? String ?? ""
                let toolArgs = params?["arguments"] as? [String: Any] ?? [:]
                var result: [String: Any]
                if tool == "read_document" {
                    // Budget per question: the whole document once, plus some slack for re-reads.
                    let (r, sent, total) = readDocument(ctx["doc"] as? [String: Any] ?? [:], pages: toolArgs["pages"] as? String,
                                                        budgetLeft: { max(Int(Double($0) * 1.25), 120_000) - charsThisTurn })
                    charsThisTurn += sent
                    result = r
                    _ = total
                } else if !screenshots {
                    result = textResult("Screenshots are turned off.", error: true)
                } else if usedThisTurn >= maxPerQuestion {
                    result = ["isError": true, "content": [["type": "text", "text":
                        "Screenshot limit reached (\(maxPerQuestion) per question). Answer with what you have, or ask the user to attach a region."]]]
                } else if ctx["attachedImage"] as? Bool == true {
                    result = ["isError": true, "content": [["type": "text", "text":
                        "The user already attached a screenshot to this question. Use that instead."]]]
                } else {
                    usedThisTurn += 1
                    result = capture(pid: Int32(ctx["pid"] as? Int ?? 0), app: ctx["app"] as? String ?? "")
                }
                reply(["jsonrpc": "2.0", "id": id, "result": result])
            default:
                reply(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found"]])
            }
        }
        exit(0)
    }

    static func textResult(_ t: String, error: Bool = false) -> [String: Any] {
        var r: [String: Any] = ["content": [["type": "text", "text": t]]]
        if error { r["isError"] = true }
        return r
    }

    private static var downloadCache: [String: Data] = [:]

    static func download(_ url: URL) -> (Data, String)? {
        if let d = downloadCache[url.absoluteString] { return (d, "") }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.setValue("Mozilla/5.0 (Macintosh) Margin", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var out: (Data, String)?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let data, (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400 {
                out = (data, (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "")
            }
            sem.signal()
        }.resume()
        sem.wait()
        if let out { downloadCache[url.absoluteString] = out.0 }
        return out
    }

    static func pageRange(_ spec: String?, count: Int) -> ClosedRange<Int> {
        guard let spec, !spec.isEmpty else { return 1...max(count, 1) }
        let parts = spec.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let lo = min(max(parts.first ?? 1, 1), max(count, 1))
        let hi = min(max(parts.count > 1 ? parts[1] : lo, lo), max(count, 1))
        return lo...hi
    }

    static func htmlText(_ html: String) -> String {
        var s = html
        for pat in ["(?is)<script.*?</script>", "(?is)<style.*?</style>", "(?is)<nav.*?</nav>", "(?is)<!--.*?-->"] {
            s = s.replacingOccurrences(of: pat, with: " ", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "(?i)<(br|/p|/div|/h[1-6]|/li|/tr)[^>]*>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (e, c) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] {
            s = s.replacingOccurrences(of: e, with: c)
        }
        s = s.replacingOccurrences(of: "[ \t]+", with: " ", options: .regularExpression)
        return s.replacingOccurrences(of: "\n\\s*\n+", with: "\n\n", options: .regularExpression)
    }

    /// Splits plain text into ~6k-character "parts" so it can be paged like a PDF.
    static func textParts(_ text: String) -> [String] {
        var parts: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            var cut = rest.index(rest.startIndex, offsetBy: 6000, limitedBy: rest.endIndex) ?? rest.endIndex
            if cut != rest.endIndex, let nl = rest[rest.startIndex..<cut].lastIndex(of: "\n"),
               rest.distance(from: rest.startIndex, to: nl) > 3000 { cut = rest.index(after: nl) }
            parts.append(String(rest[rest.startIndex..<cut]))
            rest = rest[cut...]
        }
        return parts.isEmpty ? [""] : parts
    }

    private static var docCache: [String: [String]] = [:]
    /// Per document: the first page not yet sent in this conversation.
    private static var nextUnread: [String: Int] = [:]

    /// The document as a list of pages (PDF pages, or text parts for HTML/plain text).
    static func loadPages(_ doc: [String: Any]) -> (pages: [String], unit: String)? {
        let key = (doc["path"] as? String) ?? (doc["url"] as? String) ?? ""
        if let c = docCache[key] { return (c, docCache[key + "#unit"]?.first ?? "Page") }
        var pages: [String]
        var unit = "Page"
        func fromPDF(_ pdf: PDFDocument) -> [String] { (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" } }
        if let path = doc["path"] as? String {
            let url = URL(fileURLWithPath: path)
            if url.pathExtension.lowercased() == "pdf" {
                guard let pdf = PDFDocument(url: url) else { return nil }
                pages = fromPDF(pdf)
            } else {
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                pages = textParts(text); unit = "Part"
            }
        } else if var s = doc["url"] as? String {
            if s.contains("arxiv.org/abs/") { s = s.replacingOccurrences(of: "arxiv.org/abs/", with: "arxiv.org/pdf/") }
            guard let url = URL(string: s), let (data, type) = download(url) else { return nil }
            if type.contains("pdf") || data.starts(with: Array("%PDF".utf8)) {
                guard let pdf = PDFDocument(data: data) else { return nil }
                pages = fromPDF(pdf)
            } else {
                pages = textParts(htmlText(String(decoding: data, as: UTF8.self))); unit = "Part"
            }
        } else {
            return nil
        }
        docCache[key] = pages
        docCache[key + "#unit"] = [unit]
        return (pages, unit)
    }

    /// Returns (result, characters sent, total characters in the document).
    static func readDocument(_ doc: [String: Any], pages spec: String?,
                             budgetLeft: (Int) -> Int) -> ([String: Any], Int, Int) {
        guard doc["path"] != nil || doc["url"] != nil else {
            return (textResult("No open document found. The user may be reading in an app Margin can't query; ask them to use the Document button or a screenshot.", error: true), 0, 0)
        }
        let title = doc["title"] as? String ?? "Document"
        guard let (pages, unit) = loadPages(doc) else {
            return (textResult("Couldn't open or download the document (\(title)).", error: true), 0, 0)
        }
        let n = pages.count
        let total = pages.reduce(0) { $0 + $1.count }
        if unit == "Page" && total < 30 * n {
            return (textResult("This PDF has no text layer (probably scanned). Ask the user for screenshots instead.", error: true), 0, total)
        }
        let left = budgetLeft(total)
        guard left > 2000 else {
            return (textResult("Reading budget for this question used up (about the whole document once). Answer with what you have.", error: true), 0, total)
        }
        let cap = min(maxChars, left)
        let key = (doc["path"] as? String) ?? (doc["url"] as? String) ?? ""
        let cursor = nextUnread[key] ?? 1
        var range: ClosedRange<Int>
        if let spec, !spec.isEmpty {
            range = pageRange(spec, count: n)
            // A request starting just past where reading stopped would skip pages: fill the gap.
            if range.lowerBound > cursor && range.lowerBound - cursor <= 2 { range = cursor...range.upperBound }
        } else {
            if cursor > n {
                return (textResult("Already read to the end of the document in this conversation. Pass pages to re-read a specific part."), 0, total)
            }
            range = cursor...n
        }
        let u = unit.lowercased() + "s"
        var text = "\(title): \(n) \(u) in total.\n"
        var last = range.lowerBound - 1
        for i in range {
            var body = pages[i - 1]
            if text.count + body.count + 20 > cap {
                if i > range.lowerBound { break }
                body = String(body.prefix(max(cap - text.count - 200, 1000))) + "\n[\(unit) \(i) cut short]"
            }
            text += "\n[\(unit) \(i)]\n" + body
            last = i
        }
        if last >= range.lowerBound && last + 1 > cursor && range.lowerBound <= cursor { nextUnread[key] = last + 1 }
        if last < n {
            text += "\n\n[This was \(u) \(range.lowerBound)–\(last) of \(n); \(n - last) \(u) remain. " +
                "Call read_document again with no arguments to continue at \(unit.lowercased()) \(last + 1) if you need more.]"
        } else {
            text += "\n\n[End of document. You have now seen \(u) \(range.lowerBound)–\(n).]"
        }
        return (textResult(text), text.count, total)
    }

    /// Front-most ordinary window of the reading app (or of any other app as a fallback).
    static func targetWindow(pid: Int32) -> (id: Int, owner: String, title: String)? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        func pick(_ wantPid: Int32?) -> (Int, String, String)? {
            for w in list {   // ordered front to back
                guard w[kCGWindowLayer as String] as? Int == 0,
                      let owner = w[kCGWindowOwnerName as String] as? String, owner != "Margin",
                      let num = w[kCGWindowNumber as String] as? Int,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                      (b["Width"] ?? 0) > 200, (b["Height"] ?? 0) > 150 else { continue }
                if let wantPid, (w[kCGWindowOwnerPID as String] as? Int32) != wantPid { continue }
                return (num, owner, w[kCGWindowName as String] as? String ?? "")
            }
            return nil
        }
        return (pid > 0 ? pick(pid) : nil) ?? pick(nil)
    }

    static func capture(pid: Int32, app: String) -> [String: Any] {
        func fail(_ t: String) -> [String: Any] { ["isError": true, "content": [["type": "text", "text": t]]] }
        guard let win = targetWindow(pid: pid) else { return fail("No window found to capture.") }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("margin-auto-\(UUID().uuidString).png").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l", String(win.id), path]
        do { try p.run(); p.waitUntilExit() } catch { return fail("screencapture failed: \(error)") }
        guard let data = FileManager.default.contents(atPath: path),
              let src = CGImageSourceCreateWithData(data as CFData, nil) else {
            return fail("Screen capture failed. Margin may need Screen Recording permission.")
        }
        // ~1600 px on the long edge, JPEG: legible for text and math, about 2k tokens.
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 1600,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              let jpg = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        else { return fail("Couldn't encode the screenshot.") }
        let title = win.title.isEmpty ? win.owner : "\(win.owner) — \(win.title)"
        return ["content": [
            ["type": "text", "text": "Screenshot of \(title)"],
            ["type": "image", "data": jpg.base64EncodedString(), "mimeType": "image/jpeg"],
        ]]
    }
}

// MARK: - Entry point

if CommandLine.arguments.contains("--print-system-prompt") {   // debugging aid
    print(systemPrompt())
    exit(0)
}
if CommandLine.arguments.contains("--mcp") { MCPServer.run() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
