import AppKit
import QuartzCore
import SwiftUI

final class IslandPanel: NSPanel {
    var allowsKeyFocus: Bool = false

    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }
}

/// Zero-idle-cost tracking wrapper: replaces 125 Hz global NSEvent mouse monitoring.
/// WindowServer only delivers discrete mouseEntered/mouseExited when pointer touches the island.
final class IslandTrackingView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea {
            removeTrackingArea(ta)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onMouseExited?()
    }
}

final class IslandWindowController: NSObject {
    let store: AppStore
    let panel: IslandPanel
    let trackingRoot: IslandTrackingView
    let hosting: NSHostingView<IslandRootView>
    private var statusItem: NSStatusItem?
    private var hoverOpenTask: DispatchWorkItem?
    private var hoverCloseTask: DispatchWorkItem?
    private var morphWorkItems: [DispatchWorkItem] = []
    private var cachedMenuMinX: (value: CGFloat?, timestamp: TimeInterval) = (nil, 0)
    private var isMorphing: Bool = false
    private var lastExpandAt: TimeInterval = 0

    static let expandedWidth: CGFloat = 684
    static let expandedCompactHeight: CGFloat = 266
    static let expandedTallHeight: CGFloat = 362

    init(store: AppStore) {
        self.store = store
        let initialSize = Self.computeCollapsedSize(for: store)
        let initialRect = NSRect(x: 0, y: 0, width: initialSize.width, height: initialSize.height)
        self.panel = IslandPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.trackingRoot = IslandTrackingView(frame: initialRect)
        // Placeholder; updated right after super.init
        self.hosting = NSHostingView(rootView: IslandRootView(store: store, onToggleExpand: {}, onCollapse: {}, onQuit: {}))
        super.init()

        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.title = "BrimDeck"

        let rootView = IslandRootView(
            store: store,
            onToggleExpand: { [weak self] in self?.toggleExpand() },
            onCollapse: { [weak self] in self?.setExpanded(false, force: true) },
            onQuit: { NSApp.terminate(nil) }
        )
        hosting.rootView = rootView
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layerContentsRedrawPolicy = .onSetNeedsDisplay
        hosting.frame = trackingRoot.bounds
        hosting.autoresizingMask = [.width, .height]

        trackingRoot.wantsLayer = true
        trackingRoot.layer?.isOpaque = false
        trackingRoot.layer?.backgroundColor = NSColor.clear.cgColor
        trackingRoot.layer?.masksToBounds = false
        trackingRoot.layerContentsRedrawPolicy = .onSetNeedsDisplay
        trackingRoot.addSubview(hosting)
        trackingRoot.onMouseEntered = { [weak self] in self?.handleMouseEntered() }
        trackingRoot.onMouseExited = { [weak self] in self?.handleMouseExited() }

        panel.contentView = trackingRoot

        store.onLayoutChange = { [weak self] in
            self?.handleLayoutChange()
            self?.rebuildMenu()
        }

        let startFrame = targetFrame(expanded: false)
        store.setSettledState(
            expanded: false,
            width: startFrame.width,
            height: startFrame.height,
            bottomRadius: collapsedBottomRadius(),
            shoulder: collapsedShoulder()
        )
        panel.setFrame(startFrame, display: true)
        setupStatusItem()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        cancelMorphTasks()
        NotificationCenter.default.removeObserver(self)
    }

    private func cancelMorphTasks() {
        for item in morphWorkItems { item.cancel() }
        morphWorkItems.removeAll()
    }

    private func scheduleMorph(_ delay: TimeInterval, _ block: @escaping () -> Void) {
        let item = DispatchWorkItem(block: block)
        morphWorkItems.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    @objc private func screenChanged() {
        cachedMenuMinX = (nil, 0)
        let f = targetFrame(expanded: store.isExpanded)
        store.setSettledState(
            expanded: store.isExpanded,
            width: f.width,
            height: f.height,
            bottomRadius: store.isExpanded ? 24 : collapsedBottomRadius(),
            shoulder: store.isExpanded ? 8 : collapsedShoulder()
        )
        panel.setFrame(f, display: true)
    }

    static func computeCollapsedSize(for store: AppStore) -> NSSize {
        let showCost = store.settings.showCompactCost && store.report.summaries.today.costUsd > 0
        switch store.settings.compactStyle {
        case .notch:
            let w: CGFloat = (store.settings.showClock ? 174 : 122) + (showCost ? 54 : 0)
            return NSSize(width: w, height: 26)
        case .capsule:
            let w: CGFloat = (store.settings.showClock ? 166 : 114) + (showCost ? 54 : 0)
            return NSSize(width: w, height: 26)
        case .line:
            return NSSize(width: 72, height: 10)
        }
    }

    private func collapsedBottomRadius() -> CGFloat {
        switch store.settings.compactStyle {
        case .notch: return 11
        case .capsule: return 13
        case .line: return 5
        }
    }

    private func collapsedShoulder() -> CGFloat {
        store.settings.compactStyle == .notch ? 6 : 0
    }

    func targetSize(expanded: Bool) -> NSSize {
        if expanded {
            let h = store.needsTallPanel ? Self.expandedTallHeight : Self.expandedCompactHeight
            return NSSize(width: Self.expandedWidth, height: h)
        }
        return Self.computeCollapsedSize(for: store)
    }

    func targetFrame(expanded: Bool) -> NSRect {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let sf = screen?.frame ?? NSRect(x: 0, y: 0, width: 1366, height: 768)
        let sz = targetSize(expanded: expanded)
        var x = round(sf.midX - sz.width / 2.0)
        if !expanded, let rightLimit = menuBarRightIconsMinX(screenFrame: sf) {
            let maxAllowedX = rightLimit - sz.width - 10
            if x > maxAllowedX && maxAllowedX > 360 {
                x = round(maxAllowedX)
            }
        }
        let topOffset: CGFloat = (!expanded && (store.settings.compactStyle == .capsule || store.settings.compactStyle == .line)) ? 3.0 : 0.0
        let y = sf.maxY - sz.height - topOffset
        return NSRect(x: x, y: y, width: sz.width, height: sz.height)
    }

    /// Cached for 30s so CGWindowListCopyWindowInfo is almost never called.
    private func menuBarRightIconsMinX(screenFrame sf: NSRect) -> CGFloat? {
        let now = Date().timeIntervalSince1970
        if now - cachedMenuMinX.timestamp < 30.0 && cachedMenuMinX.timestamp > 0 {
            return cachedMenuMinX.value
        }
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
            return cachedMenuMinX.value
        }
        var minX: CGFloat? = nil
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 25,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let wx = b["X"] as? Double,
                  let ww = b["Width"] as? Double,
                  let wh = b["Height"] as? Double else { continue }
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "BrimDeck" && ww > 60 { continue }
            if wh <= 32 && ww < 300 && wx > Double(sf.midX - 50) {
                let cx = CGFloat(wx)
                if minX == nil || cx < minX! { minX = cx }
            }
        }
        cachedMenuMinX = (minX, now)
        return minX
    }

    /// Smooth pixel-locked height morph while expanded, or quiet resize when collapsed.
    private func handleLayoutChange() {
        if isMorphing { return }
        if store.isExpanded {
            let target = targetFrame(expanded: true)
            let cur = panel.frame
            if abs(target.height - cur.height) < 0.5 && abs(target.width - cur.width) < 0.5 {
                return
            }
            cancelMorphTasks()
            if target.height > cur.height {
                // Growing: expand panel backing store first (keeping visualHeight top-pinned), then morph down
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                panel.setFrame(target, display: true)
                hosting.layoutSubtreeIfNeeded()
                CATransaction.commit()
                withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
                    store.visualHeight = target.height
                    store.visualWidth = target.width
                }
            } else {
                // Shrinking: morph visualHeight up first, then quietly trim panel backing store
                withAnimation(.easeInOut(duration: 0.20)) {
                    store.visualHeight = target.height
                    store.visualWidth = target.width
                }
                scheduleMorph(0.22) { [weak self] in
                    guard let self = self, self.store.isExpanded, !self.isMorphing else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.panel.setFrame(self.targetFrame(expanded: true), display: true)
                    self.hosting.layoutSubtreeIfNeeded()
                    CATransaction.commit()
                }
            }
        } else {
            let target = targetFrame(expanded: false)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            store.setSettledState(
                expanded: false,
                width: target.width,
                height: target.height,
                bottomRadius: collapsedBottomRadius(),
                shoulder: collapsedShoulder()
            )
            panel.setFrame(target, display: true)
            hosting.layoutSubtreeIfNeeded()
            CATransaction.commit()
        }
    }

    func setExpanded(_ expanded: Bool, force: Bool = false) {
        hoverOpenTask?.cancel()
        hoverCloseTask?.cancel()
        if !expanded && store.isPinned && !force { return }
        if store.isExpanded == expanded && !isMorphing { return }
        cancelMorphTasks()

        if expanded {
            let collapsedFrame = targetFrame(expanded: false)
            let expandedFrame = targetFrame(expanded: true)
            let dx = collapsedFrame.minX - expandedFrame.minX

            isMorphing = true
            lastExpandAt = Date().timeIntervalSince1970

            // Phase 1: Synchronously place expanded stage while keeping visual island pixel-locked at collapsed rect!
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            store.collapsedContentWidth = collapsedFrame.width
            store.collapsedContentHeight = collapsedFrame.height
            store.visualWidth = collapsedFrame.width
            store.visualHeight = collapsedFrame.height
            store.visualXOffset = dx
            store.visualBottomRadius = collapsedBottomRadius()
            store.visualShoulder = collapsedShoulder()
            store.collapsedContentOpacity = 1.0
            store.expandedContentOpacity = 0.0
            store.showCollapsedContent = true
            store.showExpandedContent = true
            store.isExpanded = true
            panel.allowsKeyFocus = true
            panel.setFrame(expandedFrame, display: true)
            hosting.layoutSubtreeIfNeeded()
            CATransaction.commit()

            panel.orderFrontRegardless()
            panel.makeKey()
            store.updateActiveTimers()
            rebuildMenu()

            // Phase 2: Wait 1 frame (16ms) so macOS 13 GPU commits expanded stage, then smoothly morph!
            scheduleMorph(0.016) { [weak self] in
                guard let self = self, self.store.isExpanded else { return }
                withAnimation(.easeOut(duration: 0.07)) {
                    self.store.collapsedContentOpacity = 0.0
                }
                withAnimation(.spring(response: 0.27, dampingFraction: 0.90)) {
                    self.store.visualWidth = expandedFrame.width
                    self.store.visualHeight = expandedFrame.height
                    self.store.visualXOffset = 0
                    self.store.visualBottomRadius = 24
                    self.store.visualShoulder = 8
                }
                withAnimation(.easeOut(duration: 0.16).delay(0.05)) {
                    self.store.expandedContentOpacity = 1.0
                }
            }

            // Phase 3: Unmount hidden collapsed layer and release morph guard
            scheduleMorph(0.32) { [weak self] in
                guard let self = self else { return }
                if self.store.isExpanded {
                    self.store.showCollapsedContent = false
                }
                self.isMorphing = false
            }
        } else {
            let collapsedFrame = targetFrame(expanded: false)
            let expandedFrame = panel.frame
            let dx = collapsedFrame.minX - expandedFrame.minX

            isMorphing = true
            panel.allowsKeyFocus = false
            panel.resignKey()

            // Phase 1: Keep panel at expandedFrame, mount collapsed content invisible at target size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            store.collapsedContentWidth = collapsedFrame.width
            store.collapsedContentHeight = collapsedFrame.height
            store.showCollapsedContent = true
            store.collapsedContentOpacity = 0.0
            store.isExpanded = false
            CATransaction.commit()

            store.updateActiveTimers()
            rebuildMenu()

            // Phase 2: Fade out expanded text fast (no squish!), morph container to exact collapsed screen rect!
            withAnimation(.easeOut(duration: 0.08)) {
                store.expandedContentOpacity = 0.0
            }
            withAnimation(.easeInOut(duration: 0.22)) {
                store.visualWidth = collapsedFrame.width
                store.visualHeight = collapsedFrame.height
                store.visualXOffset = dx
                store.visualBottomRadius = collapsedBottomRadius()
                store.visualShoulder = collapsedShoulder()
            }
            withAnimation(.easeIn(duration: 0.10).delay(0.11)) {
                store.collapsedContentOpacity = 1.0
            }

            // Phase 3: Once visual island is 100% settled over collapsedFrame, hand off backing store with ZERO shift!
            scheduleMorph(0.29) { [weak self] in
                guard let self = self, !self.store.isExpanded else {
                    self?.isMorphing = false
                    return
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.store.showExpandedContent = false
                self.store.visualXOffset = 0
                self.store.collapsedContentOpacity = 1.0
                self.panel.setFrame(collapsedFrame, display: false)
                self.hosting.layoutSubtreeIfNeeded()
                self.hosting.displayIfNeeded()
                CATransaction.commit()
                self.isMorphing = false
            }
        }
    }

    func toggleExpand() {
        setExpanded(!store.isExpanded, force: true)
    }

    private func handleMouseEntered() {
        hoverCloseTask?.cancel()
        guard store.settings.hoverToExpand, !store.isExpanded, !isMorphing else { return }
        hoverOpenTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self = self, !self.store.isExpanded, !self.isMorphing else { return }
            self.setExpanded(true)
        }
        hoverOpenTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: task)
    }

    private func handleMouseExited() {
        hoverOpenTask?.cancel()
        guard store.settings.hoverToExpand, store.isExpanded, !store.isPinned, !isMorphing else { return }
        if Date().timeIntervalSince1970 - lastExpandAt < 0.45 { return }
        hoverCloseTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self = self, self.store.isExpanded, !self.store.isPinned, !self.isMorphing else { return }
            let actualRect = NSRect(
                x: self.panel.frame.minX + self.store.visualXOffset,
                y: self.panel.frame.maxY - self.store.visualHeight,
                width: self.store.visualWidth,
                height: self.store.visualHeight
            ).insetBy(dx: -6, dy: -6)
            if actualRect.contains(NSEvent.mouseLocation) { return }
            if let fr = self.panel.firstResponder, fr is NSTextView { return }
            self.setExpanded(false)
        }
        hoverCloseTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: task)
    }

    // MARK: - Menu Bar Status Item
    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            if let img = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "BrimDeck") {
                img.isTemplate = true
                btn.image = img
            } else {
                btn.title = "B"
            }
        }
        statusItem = item
        rebuildMenu()
    }

    func rebuildMenu() {
        guard let item = statusItem else { return }
        let menu = NSMenu()

        let toggleItem = NSMenuItem(
            title: store.isExpanded ? "收起灵动岛" : "展开灵动岛",
            action: #selector(menuToggle),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let pinItem = NSMenuItem(
            title: store.isPinned ? "取消固定展开" : "固定展开",
            action: #selector(menuTogglePin),
            keyEquivalent: ""
        )
        pinItem.target = self
        menu.addItem(pinItem)

        let detailsItem = NSMenuItem(
            title: "查看模型费用明细",
            action: #selector(menuOpenDetails),
            keyEquivalent: "d"
        )
        detailsItem.target = self
        menu.addItem(detailsItem)

        let refreshItem = NSMenuItem(title: "刷新 Antigravity 额度", action: #selector(menuRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let updateTitle: String
        switch store.updater.stage {
        case .readyToRestart(let rel, _):
            updateTitle = "重启以更新 (v\(rel.version))"
        case .available(let rel):
            updateTitle = "发现新版本 v\(rel.version) · 下载更新"
        default:
            updateTitle = "检查更新..."
        }
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(menuUpdateAction), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(NSMenuItem.separator())

        let styleMenu = NSMenu()
        for style in CompactStyle.allCases {
            let si = NSMenuItem(title: style.label, action: #selector(menuSelectStyle(_:)), keyEquivalent: "")
            si.target = self
            si.representedObject = style.rawValue
            si.state = store.settings.compactStyle == style ? .on : .off
            styleMenu.addItem(si)
        }
        let styleRoot = NSMenuItem(title: "收起形态", action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let themeMenu = NSMenu()
        for t in store.themes {
            let ti = NSMenuItem(title: "\(t.name) (\(t.nameEn))", action: #selector(menuSelectTheme(_:)), keyEquivalent: "")
            ti.target = self
            ti.representedObject = t.id
            ti.state = store.settings.themeId == t.id ? .on : .off
            themeMenu.addItem(ti)
        }
        let themeRoot = NSMenuItem(title: "主题", action: nil, keyEquivalent: "")
        themeRoot.submenu = themeMenu
        menu.addItem(themeRoot)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "退出 BrimDeck", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
    }

    @objc private func menuToggle() { toggleExpand() }
    @objc private func menuTogglePin() {
        store.isPinned.toggle()
        if store.isPinned && !store.isExpanded { setExpanded(true) }
        rebuildMenu()
    }
    @objc private func menuOpenDetails() {
        if !store.isExpanded { setExpanded(true) }
        store.openModelDetails(range: .week)
    }
    @objc private func menuRefresh() {
        store.refreshAntigravity()
        store.refreshWeather()
        store.refreshMusicIfNeeded()
        store.refreshDevices()
        store.refreshNotices(force: true)
    }
    @objc private func menuUpdateAction() {
        switch store.updater.stage {
        case .readyToRestart:
            store.updater.restartToUpdate()
        case .available:
            if !store.isExpanded { setExpanded(true) }
            store.showingSettings = true
            store.updater.downloadUpdate()
        default:
            if !store.isExpanded { setExpanded(true) }
            store.showingSettings = true
            store.updater.checkForUpdates(userInitiated: true)
        }
    }
    @objc private func menuSelectStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let style = CompactStyle(rawValue: raw) {
            store.setCompactStyle(style)
        }
    }
    @objc private func menuSelectTheme(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            store.setTheme(id)
        }
    }
    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
