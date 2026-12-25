import AppKit
import SwiftUI

struct SnapshotBackdrop<Content: View>: View {
    let content: Content
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    let isFloating: Bool

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    Color(nsColor: NSColor(srgbRed: 0.72, green: 0.79, blue: 0.86, alpha: 1)),
                    Color(nsColor: NSColor(srgbRed: 0.88, green: 0.84, blue: 0.80, alpha: 1))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content
                .frame(width: contentWidth, height: contentHeight)
                .padding(.top, isFloating ? 10 : 0)
        }
        .frame(width: max(contentWidth + 44, 340), height: contentHeight + 36)
    }
}

func renderSnapshotView<V: View>(_ view: V, width: CGFloat, height: CGFloat, to path: String) {
    let hosting = NSHostingView(rootView: view)
    hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
    hosting.layoutSubtreeIfNeeded()
    let win = NSWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: width, height: height),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    win.contentView = hosting
    win.orderBack(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.08))
    hosting.layoutSubtreeIfNeeded()

    let scale: CGFloat = 2
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(width * scale),
        pixelsHigh: Int(height * scale),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return }
    rep.size = NSSize(width: width, height: height)
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    if let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: path))
    }
    win.close()
}

func runSnapshotMode(outputDir: String) {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

    let store = AppStore()
    store.loadSyncForSnapshot()

    func save(_ name: String, w: CGFloat, h: CGFloat, floating: Bool = false) {
        let backdrop = SnapshotBackdrop(
            content: IslandRootView(store: store, onToggleExpand: {}, onCollapse: {}, onQuit: {}),
            contentWidth: w,
            contentHeight: h,
            isFloating: floating
        )
        let canvasW = max(w + 44, 340)
        let canvasH = h + 36
        renderSnapshotView(backdrop, width: canvasW, height: canvasH, to: "\(outputDir)/\(name).png")
        print("SAVED: \(outputDir)/\(name).png")
    }

    // 1. Collapsed Notch
    store.settings.compactStyle = .notch
    store.setSettledState(expanded: false, width: 228, height: 26, bottomRadius: 11, shoulder: 6)
    save("01-collapsed-notch", w: 228, h: 26)

    // 2. Collapsed Capsule
    store.settings.compactStyle = .capsule
    store.setSettledState(expanded: false, width: 220, height: 26, bottomRadius: 13, shoulder: 0)
    save("02-collapsed-capsule", w: 220, h: 26, floating: true)

    // 3. Usage - Gemini (Dark)
    store.settings.compactStyle = .notch
    store.showingSettings = false
    store.selectedTab = .usage
    store.showingModelDetails = false
    store.selectedQuotaGroupIndex = 0
    store.settings.themeId = "dark"
    store.setSettledState(expanded: true, width: 684, height: 266)
    save("03-usage-gemini", w: 684, h: 266)

    // 4. Usage - Claude (Dark)
    store.selectedQuotaGroupIndex = min(1, max(0, store.report.groups.count - 1))
    save("04-usage-claude", w: 684, h: 266)

    // 5. Model Details Table (7 Days)
    store.selectedQuotaGroupIndex = 0
    store.showingModelDetails = true
    store.detailsShowChart = false
    store.detailsRange = .week
    store.setSettledState(expanded: true, width: 684, height: 362)
    save("05-details-table", w: 684, h: 362)

    // 6. Model Trend Chart (Cost USD)
    store.detailsShowChart = true
    store.trendShowCost = true
    store.detailsRange = .week
    save("06-details-chart-cost", w: 684, h: 362)

    // 7. Music
    store.showingModelDetails = false
    store.selectedTab = .music
    store.setSettledState(expanded: true, width: 684, height: 362)
    save("07-music", w: 684, h: 362)

    // 8. System Monitor
    store.selectedTab = .monitor
    save("08-monitor", w: 684, h: 362)

    // 9. Clipboard & File Shelf (in-memory preview items ONLY if empty so disk stays untouched)
    if store.clipboardItems.isEmpty {
        let now = Date()
        store.clipboardItems = [
            ClipboardItem(text: "周五下午三点评审 BrimDeck 9 大功能复刻", image: nil, timestamp: now.addingTimeInterval(-60), fingerprint: "s1"),
            ClipboardItem(text: "https://github.com/MoFeng2223/BrimDeck/releases", image: nil, timestamp: now.addingTimeInterval(-240), fingerprint: "s2"),
            ClipboardItem(text: "let total = entries.reduce(0) { $0 + $1.tokens }", image: nil, timestamp: now.addingTimeInterval(-420), fingerprint: "s3"),
            ClipboardItem(text: "#9CB9FF", image: nil, timestamp: now.addingTimeInterval(-900), fingerprint: "s4"),
            ClipboardItem(text: "会议室 3\n带上打印好的排期表与性能对比", image: nil, timestamp: now.addingTimeInterval(-1920), fingerprint: "s5")
        ]
    }
    store.selectedTab = .clipboard
    save("09-clipboard", w: 684, h: 362)

    // 10. Device Batteries (compact 266pt!)
    store.selectedTab = .devices
    store.setSettledState(expanded: true, width: 684, height: 266)
    save("10-devices", w: 684, h: 266)

    // 11. Weather (hourly curve + precip bars!)
    store.selectedTab = .weather
    store.setSettledState(expanded: true, width: 684, height: 362)
    save("11-weather", w: 684, h: 362)

    // 12. Notices Center
    store.selectedTab = .notices
    store.selectedNoticeId = store.visibleNotices.first?.id
    save("12-notices", w: 684, h: 362)

    // 13 & 14. Planner (Monthly Calendar + Events + Dark-Safe Note Editor!)
    let todayKey = PlannerStore.todayKey()
    let cal = Calendar.current
    if store.planner.events.isEmpty {
        let tomorrowKey = PlannerStore.dateKey(for: cal.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        let day3Key = PlannerStore.dateKey(for: cal.date(byAdding: .day, value: 2, to: Date()) ?? Date())
        let prevKey = PlannerStore.dateKey(for: cal.date(byAdding: .day, value: -3, to: Date()) ?? Date())
        store.planner.events = [
            CalendarEventItem(id: UUID(), dateKey: todayKey, title: "BrimDeck 9 功能验收", startTime: nil, endTime: nil, isAllDay: true, createdAt: Date()),
            CalendarEventItem(id: UUID(), dateKey: todayKey, title: "整理本周工作计划", startTime: "10:00", endTime: "11:00", isAllDay: false, createdAt: Date()),
            CalendarEventItem(id: UUID(), dateKey: todayKey, title: "和小林对设计稿", startTime: "14:00", endTime: "15:00", isAllDay: false, createdAt: Date()),
            CalendarEventItem(id: UUID(), dateKey: todayKey, title: "取快递", startTime: "16:30", endTime: "17:00", isAllDay: false, createdAt: Date()),
            CalendarEventItem(id: UUID(), dateKey: tomorrowKey, title: "周会同步", startTime: "15:00", endTime: "16:00", isAllDay: false, createdAt: Date()),
            CalendarEventItem(id: UUID(), dateKey: day3Key, title: "提交阶段报告", startTime: nil, endTime: nil, isAllDay: true, createdAt: Date()),
            CalendarEventItem(id: UUID(), dateKey: prevKey, title: "代码审查", startTime: "11:00", endTime: "12:00", isAllDay: false, createdAt: Date())
        ]
    }
    if store.planner.todos.isEmpty {
        let tomorrowKey = PlannerStore.dateKey(for: cal.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        store.planner.todos = [
            TodoItem(id: UUID(), title: "核对 macOS 蓝牙设备电量显示", done: false, createdAt: Date(), dateKey: todayKey),
            TodoItem(id: UUID(), title: "检查暗色便签输入框背景", done: false, createdAt: Date(), dateKey: todayKey),
            TodoItem(id: UUID(), title: "更新每周复盘记录", done: false, createdAt: Date(), dateKey: tomorrowKey)
        ]
    }
    if (store.planner.notesByDate[todayKey] ?? "").isEmpty {
        store.planner.notesByDate[todayKey] = "BrimDeck macOS 便签采用原生透明 NSTextView：\n- 暗色/浅色主题自适应\n- 不再出现刺眼白色方框\n- 输入内容自动本地保存"
    }
    store.selectedTab = .planner
    store.selectedPlannerDate = cal.startOfDay(for: Date())
    store.plannerSubTab = .events
    save("13-planner-events", w: 684, h: 362)

    store.plannerSubTab = .note
    save("14-planner-note", w: 684, h: 362)

    // 15. Settings
    store.showingSettings = true
    save("15-settings", w: 684, h: 362)

    // 16. Usage - Gemini (Light theme)
    store.showingSettings = false
    store.selectedTab = .usage
    store.showingModelDetails = false
    store.settings.themeId = "light"
    store.setSettledState(expanded: true, width: 684, height: 266)
    save("16-usage-light-theme", w: 684, h: 266)

    // 17 & 18. In-app "Restart to update" pill & Settings update card preview (Dark theme)
    let previewRel = UpdateRelease(
        version: "1.5.1",
        tagName: "v1.5.1",
        title: "BrimDeck macOS v1.5.1",
        notes: "支持一键重启以更新、更轻量的通用二进制。",
        publishedAt: "2026-12-25T16:00:00Z",
        zipURL: nil,
        zipAssetName: "BrimDeck-macOS-v1.5.1-Universal.zip",
        zipSize: 2_300_000,
        sha256AssetURL: nil,
        htmlURL: UpdateManager.releasesWebURL
    )
    store.settings.themeId = "dark"
    store.updater.stage = .readyToRestart(previewRel, stagedAppPath: "/tmp/preview.app")
    store.showingSettings = false
    store.selectedTab = .usage
    store.setSettledState(expanded: true, width: 684, height: 266)
    save("17-update-ready-pill", w: 684, h: 266)

    store.showingSettings = true
    store.setSettledState(expanded: true, width: 684, height: 362)
    save("18-settings-update-ready", w: 684, h: 362)
    store.updater.stage = .idle
}

/// Captures real mid-animation expand & collapse frames on a fixed screen-coordinate canvas.
func runVerifyMorphMode(outputDir: String) {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

    let store = AppStore()
    store.settings.compactStyle = .notch
    store.settings.themeId = "dark"
    store.loadSyncForSnapshot()

    let ctrl = IslandWindowController(store: store)
    let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1366, height: 768)
    let stageW: CGFloat = 760
    let stageH: CGFloat = 310
    let stageLeft = round(screenFrame.midX - stageW / 2.0)

    func snap(_ name: String) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        ctrl.hosting.layoutSubtreeIfNeeded()
        let pf = ctrl.panel.frame
        let relX = pf.minX - stageLeft
        let relY = screenFrame.maxY - pf.maxY

        let img = NSImage(size: NSSize(width: stageW, height: stageH))
        img.lockFocus()
        // Backdrop gradient
        let grad = NSGradient(
            starting: NSColor(srgbRed: 0.72, green: 0.79, blue: 0.86, alpha: 1),
            ending: NSColor(srgbRed: 0.88, green: 0.84, blue: 0.80, alpha: 1)
        )
        grad?.draw(in: NSRect(x: 0, y: 0, width: stageW, height: stageH), angle: -35)

        // Render live hosting view at its exact screen-relative coordinates inside stage
        if let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int(pf.width * 2)),
            pixelsHigh: max(1, Int(pf.height * 2)),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) {
            // Explicitly clear alpha to 0 so unrendered borderless regions stay transparent
            if let data = rep.bitmapData {
                memset(data, 0, rep.bytesPerRow * rep.pixelsHigh)
            }
            rep.size = pf.size
            // Use the live panel's presentation layer directly for crisp transparent alpha
            ctrl.hosting.cacheDisplay(in: ctrl.hosting.bounds, to: rep)
            let drawRect = NSRect(x: relX, y: stageH - relY - pf.height, width: pf.width, height: pf.height)
            rep.draw(in: drawRect)
        }
        img.unlockFocus()

        if let tiff = img.tiffRepresentation,
           let bmp = NSBitmapImageRep(data: tiff),
           let png = bmp.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDir)/\(name).png"))
        }
        print("FRAME \(name): panel=(x:\(Int(pf.minX)) w:\(Int(pf.width)) h:\(Int(pf.height))) vis=(xOff:\(Int(store.visualXOffset)) w:\(Int(store.visualWidth)) h:\(Int(store.visualHeight))) op=(c:\(String(format: "%.2f", store.collapsedContentOpacity)) e:\(String(format: "%.2f", store.expandedContentOpacity)))")
    }

    // Wait briefly so panel initializes cleanly
    RunLoop.main.run(until: Date().addingTimeInterval(0.08))
    snap("e0-before")

    // Trigger REAL expand!
    ctrl.setExpanded(true, force: true)
    snap("e1-t00-stage")
    RunLoop.main.run(until: Date().addingTimeInterval(0.06))
    snap("e2-t06")
    RunLoop.main.run(until: Date().addingTimeInterval(0.08))
    snap("e3-t14")
    RunLoop.main.run(until: Date().addingTimeInterval(0.24))
    snap("e4-settled")

    // Trigger REAL collapse!
    ctrl.setExpanded(false, force: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.04))
    snap("c1-t04")
    RunLoop.main.run(until: Date().addingTimeInterval(0.08))
    snap("c2-t12")
    RunLoop.main.run(until: Date().addingTimeInterval(0.09))
    snap("c3-t21")
    RunLoop.main.run(until: Date().addingTimeInterval(0.03))
    snap("c4-pre-handoff")
    RunLoop.main.run(until: Date().addingTimeInterval(0.10))
    snap("c5-post-handoff")
}

// MARK: - Normal Launch Entry
let args = CommandLine.arguments
if let idx = args.firstIndex(of: "--snapshot"), idx + 1 < args.count {
    runSnapshotMode(outputDir: args[idx + 1])
    exit(0)
}
if let idx = args.firstIndex(of: "--verify-morph"), idx + 1 < args.count {
    runVerifyMorphMode(outputDir: args[idx + 1])
    exit(0)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AppStore()
    var islandController: IslandWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        islandController = IslandWindowController(store: store)
        store.startServices()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.islandController?.setExpanded(true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stopServices()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
