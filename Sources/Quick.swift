// Quick ask. A click on the menu-bar icon (or ⌥⌘J) puts a small bar over the page: type a
// question straight away, or drag over an equation or figure first to attach it.

import Cocoa

/// Where a quick question goes.
enum QuickTarget: Equatable { case current, new, saved(String) }

final class QuickWindow: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Covers one screen. Dims it, except for the selected region, which stays fully transparent, so
/// that a screenshot of it shows the page exactly as it is.
final class QuickOverlay: NSView {
    var onPress: (() -> Void)?
    var onDrag: (() -> Void)?
    var onSelect: ((NSRect) -> Void)?
    var onClick: (() -> Void)?
    var showsHint = true { didSet { if !showsHint { hint.isHidden = true } } }
    /// Kept free of the crosshair and the hint.
    weak var bar: NSView?
    var selection: NSRect? { didSet { redraw() } }

    private let dim = CAShapeLayer(), outline = CAShapeLayer()
    private let hint = QuickLabel("Drag to take a screenshot")
    private var start: NSPoint?
    private var dragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dim.fillRule = .evenOdd
        outline.fillColor = nil
        outline.strokeColor = Look.coral
        outline.lineWidth = 2
        for l in [dim, outline] {
            l.zPosition = -1                 // below the bar
            l.contentsScale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
            layer?.addSublayer(l)
        }
        hint.isHidden = true
        addSubview(hint)
        redraw()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addRect(bounds)
        if let s = selection { path.addRect(s) }
        dim.path = path
        dim.fillColor = CGColor(gray: 0, alpha: selection == nil ? 0.14 : 0.36)
        // Drawn just outside the region, so that it isn't in the screenshot.
        outline.path = selection.map { CGPath(rect: $0.insetBy(dx: -1, dy: -1), transform: nil) }
        CATransaction.commit()
    }

    // MARK: Pointer

    /// A crosshair everywhere but over the bar.
    override func resetCursorRects() {
        guard let b = bar, b.superview === self else { addCursorRect(bounds, cursor: .crosshair); return }
        let f = b.frame
        let around = [
            NSRect(x: 0, y: f.maxY, width: bounds.width, height: bounds.height - f.maxY),
            NSRect(x: 0, y: 0, width: bounds.width, height: f.minY),
            NSRect(x: 0, y: f.minY, width: f.minX, height: f.height),
            NSRect(x: f.maxX, y: f.minY, width: bounds.width - f.maxX, height: f.height),
        ]
        for r in around where r.width > 0 && r.height > 0 { addCursorRect(r, cursor: .crosshair) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self))
    }
    override func mouseMoved(with event: NSEvent) { moveHint(to: convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { moveHint(to: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hint.isHidden = true }

    func moveHint(to p: NSPoint) {
        let overBar = bar.map { $0.superview === self && $0.frame.insetBy(dx: -6, dy: -6).contains(p) } ?? false
        guard showsHint, !dragging, !overBar, bounds.contains(p) else { hint.isHidden = true; return }
        let size = hint.frame.size
        let x = p.x + 16 + size.width > bounds.maxX ? p.x - 16 - size.width : p.x + 16
        let y = p.y - 14 - size.height < bounds.minY ? p.y + 14 : p.y - 14 - size.height
        hint.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        hint.isHidden = false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        dragging = false
        onPress?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let a = start else { return }
        let p = convert(event.locationInWindow, from: nil)
        if !dragging {
            guard hypot(p.x - a.x, p.y - a.y) > 4 else { return }
            dragging = true
            hint.isHidden = true
            onDrag?()
        }
        selection = NSRect(x: min(a.x, p.x), y: min(a.y, p.y), width: abs(p.x - a.x), height: abs(p.y - a.y))
            .integral.intersection(bounds)
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        guard dragging else { onClick?(); return }
        dragging = false
        if let s = selection { onSelect?(s) }
    }
}

/// A small dark label: the hint beside the pointer, and messages above the bar.
final class QuickLabel: NSView {
    private let label = NSTextField(labelWithString: "")
    var text: String { didSet { fit() } }

    init(_ text: String) {
        self.text = text
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = Look.rgb(0x171A2B, 0.88)
        layer?.cornerRadius = 6
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = .white
        addSubview(label)
        fit()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func fit() {
        label.stringValue = text
        label.sizeToFit()
        setFrameSize(NSSize(width: label.frame.width + 16, height: label.frame.height + 8))
        label.setFrameOrigin(NSPoint(x: 8, y: 4))
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the page below
}

/// The bar itself: the attached region, the question, which chat it goes to, and Send.
final class QuickBar: NSView, NSTextFieldDelegate {
    static let height: CGFloat = 54
    let field = NSTextField(string: "")
    var onSend: (() -> Void)?
    var onCancel: (() -> Void)?
    var onRemoveImage: (() -> Void)?
    var onPickTarget: ((NSView) -> Void)?

    private let mark = NSImageView()
    private let chip = NSButton(title: "", target: nil, action: nil)
    private let target = NSButton(title: "", target: nil, action: nil)
    private let sendButton = NSButton(title: "", target: nil, action: nil)

    var image: NSImage? {
        didSet {
            chip.isHidden = image == nil
            chip.image = image.map { QuickBar.thumbnail($0) }
            layOut()
        }
    }
    var targetTitle = "" { didSet { target.title = targetTitle; layOut() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let shade = NSShadow()
        shade.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shade.shadowBlurRadius = 18
        shade.shadowOffset = NSSize(width: 0, height: -5)
        shadow = shade

        mark.image = NSApp.applicationIconImage
        mark.imageScaling = .scaleProportionallyUpOrDown

        chip.isBordered = false
        chip.imagePosition = .imageOnly
        chip.isHidden = true
        chip.toolTip = "Remove this screenshot"
        chip.setAccessibilityLabel("Remove the screenshot")
        chip.target = self
        chip.action = #selector(removeImage)

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont(name: "STIXTwoText", size: 18) ?? .systemFont(ofSize: 16)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = "Ask about what you're reading…"
        field.delegate = self

        target.isBordered = false
        target.font = .systemFont(ofSize: 13)
        target.contentTintColor = .secondaryLabelColor
        target.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        target.imagePosition = .imageTrailing
        target.toolTip = "Which chat this goes to"
        target.target = self
        target.action = #selector(pickTarget)

        sendButton.isBordered = false
        sendButton.wantsLayer = true
        sendButton.layer?.cornerRadius = 6
        sendButton.layer?.backgroundColor = Look.band
        sendButton.image = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: "Send")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
        sendButton.imagePosition = .imageOnly
        sendButton.contentTintColor = .white
        sendButton.toolTip = "Send (Enter)"
        sendButton.target = self
        sendButton.action = #selector(sendNow)

        for v in [mark, chip, field, target, sendButton] as [NSView] { addSubview(v) }
        layOut()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = Look.panelColor(dark: dark)
        layer?.cornerRadius = 12
        layer?.borderWidth = 1
        layer?.borderColor = dark ? Look.rgb(0x343A52) : Look.rgb(0xD5DAEA)
    }

    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); layOut() }

    private func layOut() {
        func centered(_ v: NSView, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            v.frame = NSRect(x: x, y: ((bounds.height - h) / 2).rounded(), width: w, height: h)
        }
        centered(mark, 11, 32, 32)
        var left: CGFloat = 52
        if let shown = chip.image, image != nil {
            centered(chip, left, shown.size.width, shown.size.height)
            left += shown.size.width + 9
        }
        centered(sendButton, bounds.width - 12 - 32, 32, 32)
        let w = min(ceil(target.intrinsicContentSize.width) + 6, 190)
        let right = bounds.width - 12 - 32 - 8 - w
        centered(target, right, w, 24)
        centered(field, left, max(60, right - 8 - left), ceil(field.intrinsicContentSize.height))
    }

    /// The region, at most 76 x 34 points, with a small cross to remove it.
    private static func thumbnail(_ image: NSImage) -> NSImage {
        let s = image.size
        let k = min(76 / max(s.width, 1), 34 / max(s.height, 1), 1)
        let inner = NSSize(width: max(24, (s.width * k).rounded()), height: max(24, (s.height * k).rounded()))
        return NSImage(size: NSSize(width: inner.width + 6, height: inner.height + 6), flipped: false) { _ in
            let box = NSRect(origin: .zero, size: inner)
            let shape = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            NSColor.white.setFill()
            box.fill()
            image.draw(in: NSRect(x: (inner.width - s.width * k) / 2, y: (inner.height - s.height * k) / 2,
                                  width: s.width * k, height: s.height * k))
            NSGraphicsContext.restoreGraphicsState()
            NSColor.gray.withAlphaComponent(0.6).setStroke()
            shape.stroke()

            let dot = NSRect(x: inner.width - 8, y: inner.height - 8, width: 14, height: 14)
            (NSColor(cgColor: Look.shadow) ?? .black).setFill()
            NSBezierPath(ovalIn: dot).fill()
            let cross = NSBezierPath(), c = dot.insetBy(dx: 4.5, dy: 4.5)
            cross.move(to: NSPoint(x: c.minX, y: c.minY)); cross.line(to: NSPoint(x: c.maxX, y: c.maxY))
            cross.move(to: NSPoint(x: c.minX, y: c.maxY)); cross.line(to: NSPoint(x: c.maxX, y: c.minY))
            cross.lineWidth = 1.4
            cross.lineCapStyle = .round
            NSColor.white.setStroke()
            cross.stroke()
            return true
        }
    }

    func focus() {
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }

    @objc private func removeImage() { onRemoveImage?() }
    @objc private func pickTarget() { onPickTarget?(target) }
    @objc private func sendNow() { onSend?() }

    // Enter that confirms Pinyin or other input-method text doesn't arrive here.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): onSend?(); return true
        case #selector(NSResponder.cancelOperation(_:)): onCancel?(); return true
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): return true
        default: return false
        }
    }

    // Clicks between the controls stay in the bar.
    override func mouseDown(with event: NSEvent) { focus() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows the overlay and the bar, takes the screenshot, and hands over what to ask.
final class QuickAsk: NSObject {
    private unowned let app: AppDelegate
    private var windows: [QuickWindow] = []
    private var bar = QuickBar(frame: .zero)
    private let note = QuickLabel("")
    private var region: Attachment?
    private var target = QuickTarget.new
    private var grabbing = 0            // counts screenshots, so that only the latest is used
    private var wasOpen = false         // the panel was showing, so Cancel brings it back

    var isOpen: Bool { !windows.isEmpty }

    init(_ app: AppDelegate) {
        self.app = app
        super.init()
    }

    // MARK: Opening and closing

    func open() {
        guard !isOpen, !app.capturing, !app.morph.running else { return }
        wasOpen = app.chat.isVisible
        app.capturing = true            // keeps the panel from fading or minimizing meanwhile
        app.chat.orderOut(nil)
        app.bubble.orderOut(nil)

        region = nil
        // A new chat replaces one that isn't starred, so an open chat goes on unless told otherwise.
        target = app.uiLog.isEmpty ? .new : .current
        bar = QuickBar(frame: .zero)
        bar.onSend = { [weak self] in self?.send() }
        bar.onCancel = { [weak self] in self?.cancel() }
        bar.onRemoveImage = { [weak self] in self?.clearRegion() }
        bar.onPickTarget = { [weak self] in self?.showTargets(from: $0) }
        showTarget()

        let mouse = NSEvent.mouseLocation
        var here: QuickWindow?
        for screen in NSScreen.screens {
            let w = makeWindow(on: screen)
            windows.append(w)
            if screen.frame.contains(mouse) { here = w }
            w.orderFrontRegardless()
        }
        guard let first = here ?? windows.first else { finish(); return }
        moveBar(to: first)
        if let v = first.contentView as? QuickOverlay {
            v.moveHint(to: v.convert(first.convertPoint(fromScreen: mouse), from: nil))
        }
    }

    private func makeWindow(on screen: NSScreen) -> QuickWindow {
        let w = QuickWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = .statusBar                 // above the Dock and the menu bar, below menus
        w.hidesOnDeactivate = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        w.ignoresMouseEvents = false         // set explicitly: also where the window is transparent
        w.setFrame(screen.frame, display: false)
        w.onCancel = { [weak self] in self?.cancel() }
        let v = QuickOverlay(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.onPress = { [weak self, weak w] in
            guard let self, let w else { return }
            self.note.isHidden = true
            if self.bar.window !== w { self.moveBar(to: w) }
        }
        v.onDrag = { [weak self, weak v] in
            guard let self else { return }
            for case let o as QuickOverlay in self.windows.map({ $0.contentView }) where o !== v { o.selection = nil }
            self.grabbing += 1
            self.bar.alphaValue = 0          // not isHidden, which would take the keyboard away
        }
        v.onSelect = { [weak self, weak w] rect in
            if let self, let w { self.grab(rect, in: w) }
        }
        v.onClick = { [weak self] in
            // A click beside an empty bar closes it; one beside a question might be a slip.
            guard let self, self.region == nil, self.bar.alphaValue > 0, self.bar.field.stringValue.isEmpty else { return }
            self.cancel()
        }
        w.contentView = v
        return w
    }

    func cancel() {
        guard isOpen else { return }
        finish()
        if wasOpen { app.expand() } else { app.bubble.orderFrontRegardless() }
    }

    private func finish() {
        grabbing += 1
        for w in windows { w.orderOut(nil) }
        windows = []
        app.capturing = false
    }

    // MARK: The bar

    private func moveBar(to w: QuickWindow) {
        guard let v = w.contentView as? QuickOverlay else { return }
        for case let o as QuickOverlay in windows.map({ $0.contentView }) { o.bar = nil; o.resetCursors() }
        bar.removeFromSuperview()
        note.removeFromSuperview()
        note.isHidden = true
        v.addSubview(bar)
        v.addSubview(note)
        v.bar = bar
        place()
        w.makeKeyAndOrderFront(nil)
        bar.focus()
    }

    /// Low on the screen at first, then right under (or over) the region.
    private func place() {
        guard let w = bar.window, let v = w.contentView as? QuickOverlay, let screen = w.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame.offsetBy(dx: -w.frame.minX, dy: -w.frame.minY)
        let size = NSSize(width: min(640, area.width - 40), height: QuickBar.height)
        bar.frame = NSRect(origin: QuickAsk.origin(size, in: area, by: v.selection), size: size)
        v.resetCursors()
    }

    static func origin(_ size: NSSize, in area: NSRect, by region: NSRect?) -> NSPoint {
        guard let r = region else {
            return NSPoint(x: (area.midX - size.width / 2).rounded(), y: (area.minY + area.height * 0.2).rounded())
        }
        let gap: CGFloat = 14, edge: CGFloat = 10
        let x = max(area.minX + edge, min(r.midX - size.width / 2, area.maxX - size.width - edge)).rounded()
        let under = r.minY - gap - size.height, over = r.maxY + gap
        let lowest = area.minY + edge, highest = area.maxY - edge - size.height
        // min and max: the region may be in the menu bar or the Dock.
        if under >= lowest { return NSPoint(x: x, y: min(under, highest)) }
        if over <= highest { return NSPoint(x: x, y: max(over, lowest)) }
        return NSPoint(x: x, y: area.minY + 2 * edge)   // a region as high as the screen
    }

    private func say(_ text: String) {
        note.text = text
        note.setFrameOrigin(NSPoint(x: (bar.frame.midX - note.frame.width / 2).rounded(), y: bar.frame.maxY + 8))
        note.isHidden = false
    }

    private func clearRegion() {
        region = nil
        bar.image = nil
        for case let o as QuickOverlay in windows.map({ $0.contentView }) { o.selection = nil; o.showsHint = true }
        bar.focus()
    }

    // MARK: Screenshot

    /// `rect` as macOS's screencapture wants it: from the top left corner of the main screen.
    static func captureArgument(_ rect: NSRect, mainHeight: CGFloat) -> String {
        "-R\(Int(rect.minX)),\(Int(mainHeight - rect.maxY)),\(Int(rect.width)),\(Int(rect.height))"
    }

    private func grab(_ rect: NSRect, in w: QuickWindow) {
        guard rect.width >= 6, rect.height >= 6 else { return failed(nil) }
        if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
            let text = bar.field.stringValue
            finish()
            app.expand()
            app.send(["type": "draft", "text": text])
            app.send(["type": "error", "text": "To take screenshots, allow Margin under System Settings → Privacy & Security → Screen Recording. Then quit Margin and open it again."])
            return
        }
        grabbing += 1
        let this = grabbing
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("margin-\(UUID().uuidString).png").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        let onScreen = rect.offsetBy(dx: w.frame.minX, dy: w.frame.minY)
        p.arguments = ["-x", QuickAsk.captureArgument(onScreen, mainHeight: NSScreen.screens.first?.frame.maxY ?? 0), path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async { [weak self] in
                defer { try? FileManager.default.removeItem(atPath: path) }
                guard let self, self.isOpen, self.grabbing == this else { return }
                guard let data = FileManager.default.contents(atPath: path), let image = NSImage(data: data),
                      let att = makeImageAttachment(data: data, name: "Region") else {
                    return self.failed("Couldn't take the screenshot. Try again, or type your question.")
                }
                self.region = att
                self.bar.image = image
                for case let o as QuickOverlay in self.windows.map({ $0.contentView }) { o.showsHint = false }
                self.place()
                self.bar.alphaValue = 1
                self.bar.focus()
            }
        }
        // Give the bar a moment to disappear from the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self, self.isOpen, self.grabbing == this else { return }
            do { try p.run() } catch { self.failed("Couldn't take the screenshot: \(error.localizedDescription)") }
        }
    }

    private func failed(_ message: String?) {
        clearRegion()
        place()
        bar.alphaValue = 1
        if let message { say(message) }
    }

    // MARK: Which chat

    private func showTarget() {
        switch target {
        case .current: bar.targetTitle = "This chat"
        case .new: bar.targetTitle = "New chat"
        case .saved(let id):
            let t = SavedChats.load(id)?["title"] as? String ?? "Saved chat"
            bar.targetTitle = t.count > 20 ? String(t.prefix(20)) + "…" : t
        }
    }

    private func showTargets(from view: NSView) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ value: QuickTarget) {
            let i = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = value
            i.state = value == target ? .on : .off
            menu.addItem(i)
        }
        if !app.uiLog.isEmpty { add("This chat", .current) }
        add(app.uiLog.isEmpty || app.savedID != nil ? "New chat" : "New chat (discards this one, which isn't starred)", .new)
        let saved = SavedChats.list().filter { $0["id"] as? String != app.savedID }.prefix(6)
        if !saved.isEmpty {
            menu.addItem(.separator())
            for c in saved {
                guard let id = c["id"] as? String else { continue }
                let t = c["title"] as? String ?? "Untitled"
                add(t.count > 48 ? String(t.prefix(48)) + "…" : t, .saved(id))
            }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: view)
        bar.focus()
    }

    @objc private func pick(_ item: NSMenuItem) {
        guard let t = item.representedObject as? QuickTarget else { return }
        target = t
        showTarget()
    }

    // MARK: Sending

    private func send() {
        let text = bar.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard bar.alphaValue > 0, !text.isEmpty || region != nil else { return }
        if app.busy && target != .new {
            say("\(Settings.engine.name) is still answering. Press Enter again when it's done.")
            return
        }
        let image = region
        finish()
        app.ask(text, image: image, in: target)
    }
}

extension QuickOverlay {
    func resetCursors() { window?.invalidateCursorRects(for: self) }
}

// MARK: - In the app

extension AppDelegate {
    @objc func quickAskAction() { if quick.isOpen { quick.cancel() } else { quick.open() } }

    /// Menu-bar icon: a click asks, a right-click (or Control-click) opens the menu.
    @objc func statusItemClicked() {
        let e = NSApp.currentEvent
        guard e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true else { return quickAskAction() }
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil               // so that the next click asks again
    }

    func ask(_ text: String, image: Attachment?, in target: QuickTarget) {
        switch target {
        case .current: break
        case .new: if !uiLog.isEmpty { newChat() }
        case .saved(let id): if id != savedID { openSaved(id) }
        }
        if let image {
            pending.append(image)
            pushAttachments()
        }
        expand()
        // After the panel has started to open: looking up the document can take a moment.
        DispatchQueue.main.async { [self] in
            sendMessage(text: text)
            // Not sent, for example because nobody is signed in: keep the question in the text box.
            if !busy { send(["type": "draft", "text": text]) }
        }
    }
}
