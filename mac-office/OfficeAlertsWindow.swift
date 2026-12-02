import AppKit

@MainActor
private final class OfficeAlertDocument: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class OfficeAlertButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class OfficeUnreadDot: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(ovalIn: bounds).fill()
        NSColor.systemBlue.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
    }
}

@MainActor
final class OfficeAlertsWindow: NSObject {
    private static let width: CGFloat = 320
    private static let ink = NSColor(srgbRed: 0.94, green: 0.96, blue: 0.99, alpha: 1)
    private static let muted = NSColor(srgbRed: 0.72, green: 0.77, blue: 0.86, alpha: 1)
    private static let green = NSColor(srgbRed: 0.61, green: 0.90, blue: 0.74, alpha: 1)
    private static let amber = NSColor(srgbRed: 0.97, green: 0.80, blue: 0.49, alpha: 1)

    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)
    private let scroll = NSScrollView(frame: .zero)
    private let openChat: (String) -> Void
    private var display = OfficeAlertInbox.Display(waiting: [], completions: [])
    private var language = OfficeLanguage.simplifiedChinese
    private var position: (anchor: NSRect?, screen: NSRect)?
    private var showAllCompletions = false
    private var transition = 0
    private(set) var isPresented = false
    var hostWindow: NSWindow { panel }

    init(openChat: @escaping (String) -> Void) {
        self.openChat = openChat
        super.init()
        let surface = NSView()
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1).cgColor
        surface.layer?.cornerRadius = 18
        surface.layer?.masksToBounds = true
        panel.contentView = surface
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.scrollerKnobStyle = .light
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        scroll.frame = surface.bounds
        surface.addSubview(scroll)
    }

    func update(_ display: OfficeAlertInbox.Display, language: OfficeLanguage) {
        guard self.display != display || self.language != language else { return }
        self.display = display
        self.language = language
        if display.completions.count <= 3 { showAllCompletions = false }
        if display.isEmpty {
            hide()
        } else if isPresented, let position {
            layout(anchor: position.anchor, screen: position.screen, opening: false)
        }
    }

    func show(anchor: NSRect?, screen: NSRect) {
        guard !display.isEmpty else { return }
        let opening = !isPresented
        guard opening || position?.anchor != anchor || position?.screen != screen else { return }
        position = (anchor, screen)
        isPresented = true
        transition += 1
        layout(anchor: anchor, screen: screen, opening: opening)
    }

    func hide(animated: Bool = true) {
        guard isPresented else { return }
        isPresented = false
        transition += 1
        let generation = transition
        if animated, panel.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let frame = Self.collapsed(panel.frame, anchor: position?.anchor)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                panel.animator().setFrame(frame, display: true)
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.transition == generation else { return }
                    self.panel.orderOut(nil)
                }
            }
        } else {
            panel.orderOut(nil)
        }
    }

    private static func collapsed(_ frame: NSRect, anchor: NSRect?) -> NSRect {
        let width = min(frame.width, anchor?.width ?? 80)
        let center = min(max(frame.minX + width / 2, anchor?.midX ?? frame.midX), frame.maxX - width / 2)
        return NSRect(x: center - width / 2, y: frame.maxY - 5, width: width, height: 5)
    }

    static func frame(anchor: NSRect?, screen: NSRect, preferredHeight: CGFloat) -> NSRect {
        let bounds = screen.insetBy(dx: 8, dy: 6)
        let top = min(screen.maxY, anchor?.minY ?? screen.maxY)
        let width = min(Self.width, bounds.width)
        let height = min(preferredHeight, max(1, top - bounds.minY))
        let center = anchor?.midX ?? bounds.maxX - width / 2
        let x = min(max(bounds.minX, center - width / 2), bounds.maxX - width)
        return NSRect(x: x, y: top - height, width: width, height: height)
    }

    private func layout(anchor: NSRect?, screen: NSRect, opening: Bool) {
        let width = Self.frame(anchor: anchor, screen: screen, preferredHeight: 1).width
        let document = OfficeAlertDocument()
        build(document, width: width)
        let frame = Self.frame(anchor: anchor, screen: screen, preferredHeight: document.frame.height)
        let previousScroll = scroll.contentView.bounds.origin
        scroll.documentView = document
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if opening {
            panel.setFrame(animate ? Self.collapsed(frame, anchor: anchor) : frame, display: false)
            panel.orderFrontRegardless()
        }
        if animate, panel.frame != frame {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
        let y = opening ? 0 : min(previousScroll.y, max(0, document.frame.height - frame.height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func build(_ document: NSView, width: CGFloat) {
        let left: CGFloat = 15
        let contentWidth = max(1, width - left * 2)
        var y: CGFloat = 11
        func title(_ text: String, color: NSColor) {
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: 11.5, weight: .semibold)
            label.textColor = color
            label.frame = NSRect(x: left + 3, y: y, width: contentWidth - 3, height: 17)
            document.addSubview(label)
            y += 20
        }
        func row(_ text: String, ending: String, id: String? = nil, action: Selector) {
            let button = OfficeAlertButton(title: text, target: self, action: action)
            button.identifier = id.map { NSUserInterfaceItemIdentifier($0) }
            button.alignment = .left
            button.isBordered = false
            button.setAccessibilityLabel(text)
            button.toolTip = text
            button.attributedTitle = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: Self.ink,
            ])
            button.lineBreakMode = .byTruncatingTail
            button.frame = NSRect(x: left, y: y, width: max(1, contentWidth - 19), height: 23)
            document.addSubview(button)
            let arrow = NSTextField(labelWithString: ending)
            arrow.textColor = Self.muted
            arrow.alignment = .right
            arrow.frame = NSRect(x: width - left - 16, y: y + 4, width: 12, height: 17)
            document.addSubview(arrow)
            y += 23
        }
        func wrapped(_ text: String, font: NSFont, color: NSColor, inset: CGFloat = 3) {
            let lineWidth = max(1, contentWidth - inset - 3)
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = font
            label.textColor = color
            let measured = (text as NSString).boundingRect(with: NSSize(width: lineWidth - 4, height: .greatestFiniteMagnitude),
                                                          options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                          attributes: [.font: font])
            let height = ceil(measured.height) + 5
            label.frame = NSRect(x: left + inset, y: y, width: lineWidth, height: height)
            document.addSubview(label)
            y += height + 2
        }
        for item in display.waiting {
            title(item.isQuestion ? language.text("等你选择", "Waiting for your choice")
                                  : language.text("等你确认", "Waiting for you"), color: Self.amber)
            if item.questions.isEmpty {
                row(item.title, ending: "↗", id: item.id, action: #selector(openRow(_:)))
            } else {
                wrapped(item.title, font: .systemFont(ofSize: 11), color: Self.muted)
                for question in item.questions {
                    wrapped(question.title, font: .systemFont(ofSize: 13, weight: .semibold), color: Self.ink)
                    for option in question.options {
                        wrapped("•  " + option, font: .systemFont(ofSize: 12), color: Self.ink, inset: 9)
                    }
                    y += 3
                }
                row(language.text("打开 Codex 对话", "Open Codex Chat"), ending: "↗", id: item.id, action: #selector(openRow(_:)))
            }
            y += 4
        }
        if !display.completions.isEmpty {
            let total = display.completions.count
            title(total == 1 ? language.text("本轮已完成 · 未读", "Turn complete · Unread")
                             : language.text("\(total) 个聊天已完成 · 未读", "\(total) completed chats · Unread"), color: Self.green)
            for item in display.completions.prefix(showAllCompletions ? total : 3) {
                row(item.title, ending: "↗", id: item.id, action: #selector(openRow(_:)))
            }
            if total > 3 {
                let label = showAllCompletions ? language.text("收起列表", "Show fewer")
                    : language.text("另有 \(total - 3) 条", "\(total - 3) more")
                row(label, ending: showAllCompletions ? "⌃" : "⌄", action: #selector(toggleCompletions))
            }
        }
        document.frame = NSRect(x: 0, y: 0, width: width, height: y + 12)
    }

    @objc private func openRow(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        openChat(id)
    }

    @objc private func toggleCompletions() {
        showAllCompletions.toggle()
        guard let position else { return }
        layout(anchor: position.anchor, screen: position.screen, opening: false)
    }

    #if OFFICE_UI_TEST
    func offscreenDocument(width: CGFloat) -> NSView {
        let document = OfficeAlertDocument()
        build(document, width: width)
        return document
    }
    #endif
}
