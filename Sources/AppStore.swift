import Foundation
import AppKit
import SwiftUI
import Combine

final class AppStore: ObservableObject {
    @Published var isExpanded: Bool = false
    @Published var isPinned: Bool = false
    @Published var selectedTab: DeckTab = .usage
    @Published var showingSettings: Bool = false
    @Published var showingModelDetails: Bool = false
    @Published var detailsRange: UsageRange = .week
    @Published var detailsShowChart: Bool = false
    @Published var trendShowCost: Bool = true
    @Published var selectedQuotaGroupIndex: Int = 0
    @Published var processSort: ProcessSortMode = .cpu

    // Pixel-locked morph geometry state (decoupled from logical isExpanded so NSPanel resize never flashes!)
    @Published var visualWidth: CGFloat = 228
    @Published var visualHeight: CGFloat = 26
    @Published var visualXOffset: CGFloat = 0
    @Published var visualBottomRadius: CGFloat = 11
    @Published var visualShoulder: CGFloat = 6
    @Published var collapsedContentWidth: CGFloat = 228
    @Published var collapsedContentHeight: CGFloat = 26
    @Published var collapsedContentOpacity: Double = 1.0
    @Published var expandedContentOpacity: Double = 0.0
    @Published var showCollapsedContent: Bool = true
    @Published var showExpandedContent: Bool = false

    @Published var settings: AppSettings
    @Published var themes: [BrimTheme]
    @Published var report: AntigravityReport = AntigravityReport()
    @Published var isRefreshingAG: Bool = false
    @Published var stats: SystemStats = SystemStats()
    @Published var music: MusicState = MusicState()
    @Published var weather: WeatherData = WeatherData()
    @Published var isRefreshingWeather: Bool = false
    @Published var clipboardItems: [ClipboardItem] = []
    @Published var shelfFiles: [ShelfFileItem] = []
    @Published var devicesReport: DevicesReport = DevicesReport()
    @Published var isRefreshingDevices: Bool = false
    @Published var notices: [NoticeItem] = []
    @Published var noticesSource: String = "macOS"
    @Published var readNoticeIds: Set<String> = []
    @Published var dismissedNoticeIds: Set<String> = []
    @Published var selectedNoticeId: String? = nil
    @Published var planner: PlannerStore = PlannerStore()
    @Published var selectedPlannerDate: Date = Calendar.current.startOfDay(for: Date())
    @Published var plannerSubTab: PlannerSubTab = .events
    @Published var clockText: String = ""
    @Published var dateText: String = ""
    @Published var toastText: String? = nil

    var onLayoutChange: (() -> Void)?

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()

    private let supportURL: URL
    private let settingsURL: URL
    private let shelfURL: URL
    private let plannerURL: URL
    private let noticesStateURL: URL
    private let launchAgentURL: URL
    private let collectorURL: URL?

    let updater = UpdateManager()
    private var updaterSub: AnyCancellable?
    private let metricsSampler = SystemMetricsSampler()
    private let bgQueue = DispatchQueue(label: "com.mofeng.brimdeck.mac.bg", qos: .utility)
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var lastAGFetchAt: TimeInterval = 0
    private var lastDevicesFetchAt: TimeInterval = 0
    private var lastMetricsSampleAt: TimeInterval = 0
    private var lastNoticeDBStamp: String = ""
    private var ncDBPath: String?
    private var appIconCache: [String: NSImage] = [:]
    private var agIcon: NSImage?

    private var clockTimer: Timer?
    private var metricsTimer: Timer?
    private var clipTimer: Timer?
    private var musicTimer: Timer?
    private var agTimer: Timer?
    private var devicesTimer: Timer?
    private var noticesTimer: Timer?
    private var weatherTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?
    private var activeAGInterval: TimeInterval = 0
    private var activeMusicInterval: TimeInterval = 0
    private var activeNoticesInterval: TimeInterval = 0

    var currentTheme: BrimTheme {
        themes.first(where: { $0.id == settings.themeId }) ?? themes.first ?? ThemeLoader.fallbackDark()
    }

    var antigravityIcon: NSImage? { agIcon }

    var activeQuotaGroup: QuotaGroup? {
        guard !report.groups.isEmpty else { return nil }
        let idx = max(0, min(report.groups.count - 1, selectedQuotaGroupIndex))
        return report.groups[idx]
    }

    var primaryQuotaGroup: QuotaGroup? {
        report.groups.first(where: { $0.id == "gemini" }) ?? report.groups.first
    }

    var visibleNotices: [NoticeItem] {
        var combined: [NoticeItem] = []
        let nowTs = Int(Date().timeIntervalSince1970)
        // Inject live BrimDeck alerts for quota warnings or low laptop battery
        for g in report.groups {
            for q in g.quotas where q.usedPercent >= 75 {
                let pct = Int(round(q.usedPercent))
                let bucket = pct >= 90 ? "crit" : "warn"
                let id = "alert-ag-\(g.id)-\(q.id)-\(bucket)"
                if !dismissedNoticeIds.contains(id) {
                    combined.append(NoticeItem(
                        id: id,
                        bundleId: "com.google.antigravity",
                        appName: "Antigravity",
                        title: "\(g.name) \(q.label) 已用 \(pct)%",
                        subtitle: pct >= 90 ? "额度告急" : "额度偏高",
                        body: "当前 \(g.name) \(q.label) 额度已使用 \(pct)%，预计 \(q.shortReset) 后重置。今日估算消费 \(AppStore.formatUSD(report.summaries.today.costUsd))。",
                        timestamp: report.updatedAt > 0 ? report.updatedAt : nowTs,
                        category: "agent",
                        verifyCode: nil,
                        suggestedEventTime: nil,
                        source: "BrimDeck"
                    ))
                }
            }
        }
        if let lap = devicesReport.devices.first(where: { $0.id == "internal-battery" }),
           !lap.charging && lap.percent <= 20 {
            let id = "alert-batt-\(lap.percent <= 10 ? "crit" : "warn")"
            if !dismissedNoticeIds.contains(id) {
                combined.append(NoticeItem(
                    id: id,
                    bundleId: "com.mofeng.brimdeck.mac",
                    appName: "BrimDeck",
                    title: "本机电池电量仅剩 \(lap.percent)%",
                    subtitle: lap.detail,
                    body: "建议尽快连接电源适配器，避免工作中断。\(lap.subDetail ?? "")",
                    timestamp: devicesReport.updatedAt > 0 ? devicesReport.updatedAt : nowTs,
                    category: "app",
                    verifyCode: nil,
                    suggestedEventTime: nil,
                    source: "BrimDeck"
                ))
            }
        }
        if let rel = updater.stage.availableRelease {
            let id = "alert-update-\(rel.version)"
            if !dismissedNoticeIds.contains(id) {
                let ready = updater.stage.isReadyToRestart
                combined.append(NoticeItem(
                    id: id,
                    bundleId: "com.mofeng.brimdeck.mac",
                    appName: "BrimDeck 更新",
                    title: ready ? "BrimDeck v\(rel.version) 已就绪，可重启以更新" : "发现新版本 BrimDeck v\(rel.version)",
                    subtitle: rel.title,
                    body: rel.notes.isEmpty ? "前往设置或点击顶部“重启以更新”按钮即可自动完成安装。" : rel.notes,
                    timestamp: nowTs,
                    category: "app",
                    verifyCode: nil,
                    suggestedEventTime: nil,
                    source: "GitHub"
                ))
            }
        }
        var seen = Set(combined.map { $0.id })
        for n in notices where !dismissedNoticeIds.contains(n.id) && !seen.contains(n.id) {
            seen.insert(n.id)
            combined.append(n)
        }
        return combined.sorted { $0.timestamp > $1.timestamp }
    }

    var unreadNoticeCount: Int {
        visibleNotices.filter { !readNoticeIds.contains($0.id) }.count
    }

    var plannerDateKey: String {
        PlannerStore.dateKey(for: selectedPlannerDate)
    }

    var needsTallPanel: Bool {
        if showingSettings { return true }
        switch selectedTab {
        case .usage:
            return showingModelDetails
        case .devices:
            return false
        case .music, .monitor, .clipboard, .weather, .notices, .planner:
            return true
        }
    }

    private var isMusicAppRunning: Bool {
        for app in NSWorkspace.shared.runningApplications {
            guard let bid = app.bundleIdentifier else { continue }
            if bid == "com.apple.Music" || bid == "com.netease.163music" {
                return true
            }
        }
        return false
    }

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.supportURL = home.appendingPathComponent("Library/Application Support/BrimDeck")
        self.settingsURL = supportURL.appendingPathComponent("settings.json")
        self.shelfURL = supportURL.appendingPathComponent("shelf.json")
        self.plannerURL = supportURL.appendingPathComponent("planner.json")
        self.noticesStateURL = supportURL.appendingPathComponent("notices-state.json")
        self.launchAgentURL = home.appendingPathComponent("Library/LaunchAgents/com.brimdeck.mac.plist")
        self.collectorURL = Bundle.main.resourceURL?.appendingPathComponent("collector.py")

        try? FileManager.default.createDirectory(at: supportURL, withIntermediateDirectories: true)

        self.themes = ThemeLoader.loadBundledThemes()
        if let data = try? Data(contentsOf: settingsURL),
           let loaded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = loaded
        } else {
            self.settings = AppSettings()
        }

        if let data = try? Data(contentsOf: shelfURL),
           let loaded = try? JSONDecoder().decode([ShelfFileItem].self, from: data) {
            self.shelfFiles = loaded
        }

        if let data = try? Data(contentsOf: plannerURL),
           let loaded = try? JSONDecoder().decode(PlannerStore.self, from: data) {
            self.planner = loaded
        }

        if let data = try? Data(contentsOf: noticesStateURL),
           let st = try? JSONDecoder().decode(NoticesState.self, from: data) {
            self.readNoticeIds = Set(st.readIds)
            self.dismissedNoticeIds = Set(st.dismissedIds)
        }

        if let url = Bundle.main.resourceURL?.appendingPathComponent("Agents/antigravity.png"),
           let img = NSImage(contentsOf: url) {
            self.agIcon = img
        }

        self.ncDBPath = Self.discoverNotificationDBPath()
        self.updaterSub = self.updater.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.objectWillChange.send()
                self?.onLayoutChange?()
            }
        }
        self.updater.onReleaseAvailable = { [weak self] rel in
            self?.showToast("发现新版本 v\(rel.version)")
        }
        updateClock()
        // Baseline CPU delta seed only (zero redraws, no /bin/ps spawn until Monitor tab opens)
    }

    private static func discoverNotificationDBPath() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/getconf")
        p.arguments = ["DARWIN_USER_DIR"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do {
            try p.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            if p.terminationStatus == 0,
               let dir = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !dir.isEmpty {
                let candidate = URL(fileURLWithPath: dir).appendingPathComponent("com.apple.notificationcenter/db2/db").path
                return candidate
            }
        } catch {}
        return nil
    }

    func iconForBundleId(_ bundleId: String) -> NSImage? {
        let bid = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        if bid.isEmpty { return nil }
        if bid.lowercased() == "com.google.antigravity", let ag = agIcon {
            return ag
        }
        if let cached = appIconCache[bid] {
            return cached
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            appIconCache[bid] = icon
            return icon
        }
        return nil
    }

    func startServices() {
        refreshAntigravity()
        refreshMusicIfNeeded()

        // Stagger secondary fetches so launch is instant
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.refreshWeather()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.6) { [weak self] in
            self?.refreshDevices()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.2) { [weak self] in
            self?.refreshNotices(force: true)
        }

        // Minute-efficient coalesced clock check (zero allocations, zero redraw unless HH:mm changes)
        let ct = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.updateClock()
        }
        ct.tolerance = 2.0
        clockTimer = ct

        // Coalesced clipboard changeCount check (single IPC integer read)
        let pt = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.pollClipboard()
        }
        pt.tolerance = 0.5
        clipTimer = pt

        // Weather every 15m with generous timer coalescing
        let wt = Timer.scheduledTimer(withTimeInterval: 900.0, repeats: true) { [weak self] _ in
            self?.refreshWeather()
        }
        wt.tolerance = 60.0
        weatherTimer = wt

        updater.startAutoCheck(enabled: settings.autoCheckUpdates)
        updateActiveTimers()
    }

    /// Strictly demand-driven timer scheduler: zero /bin/ps, zero python3 music polls when idle!
    func updateActiveTimers() {
        // 1. System monitor timer ONLY when Monitor tab is actively visible
        let needMonitor = isExpanded && !showingSettings && selectedTab == .monitor
        if needMonitor {
            if metricsTimer == nil {
                let now = Date().timeIntervalSince1970
                if now - lastMetricsSampleAt > 1.5 {
                    sampleMetricsNow()
                }
                let mt = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                    self?.sampleMetricsNow()
                }
                mt.tolerance = 0.4
                metricsTimer = mt
            }
        } else {
            metricsTimer?.invalidate()
            metricsTimer = nil
        }

        // 2. Adaptive Antigravity polling: 25s when expanded on Usage, 60s when collapsed
        let desiredAG: TimeInterval = (isExpanded && !showingSettings && selectedTab == .usage) ? 25.0 : 60.0
        if desiredAG != activeAGInterval || agTimer == nil {
            agTimer?.invalidate()
            activeAGInterval = desiredAG
            let at = Timer.scheduledTimer(withTimeInterval: desiredAG, repeats: true) { [weak self] _ in
                self?.refreshAntigravity()
            }
            at.tolerance = desiredAG >= 60 ? 8.0 : 3.0
            agTimer = at
        }
        if isExpanded && !showingSettings && selectedTab == .usage {
            let now = Date().timeIntervalSince1970
            if now - lastAGFetchAt > 15.0 && !isRefreshingAG {
                refreshAntigravity()
            }
        }

        // 3. Music polling: NEVER spawn python if no music app is running!
        let musicRunning = isMusicAppRunning
        let onMusicTab = isExpanded && !showingSettings && selectedTab == .music
        let desiredMusic: TimeInterval = onMusicTab ? 4.0 : (musicRunning ? 15.0 : 0)
        if desiredMusic != activeMusicInterval {
            musicTimer?.invalidate()
            musicTimer = nil
            activeMusicInterval = desiredMusic
            if desiredMusic > 0 {
                let mt = Timer.scheduledTimer(withTimeInterval: desiredMusic, repeats: true) { [weak self] _ in
                    self?.refreshMusicIfNeeded()
                }
                mt.tolerance = onMusicTab ? 0.8 : 3.0
                musicTimer = mt
            }
        }
        if !musicRunning {
            let empty = MusicState()
            if music != empty {
                music = empty
            }
        }

        // 4. Device batteries timer ONLY while Devices tab is visible
        let needDevices = isExpanded && !showingSettings && selectedTab == .devices
        if needDevices {
            let now = Date().timeIntervalSince1970
            if now - lastDevicesFetchAt > 15.0 && !isRefreshingDevices {
                refreshDevices()
            }
            if devicesTimer == nil {
                let dt = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
                    self?.refreshDevices()
                }
                dt.tolerance = 5.0
                devicesTimer = dt
            }
        } else {
            devicesTimer?.invalidate()
            devicesTimer = nil
        }

        // 5. Notices DB mtime-gated watcher (zero subprocess spawn unless macOS DB actually changed!)
        let onNoticesTab = isExpanded && !showingSettings && selectedTab == .notices
        let desiredNotices: TimeInterval = onNoticesTab ? 20.0 : 60.0
        if onNoticesTab {
            refreshNotices(force: false)
        }
        if desiredNotices != activeNoticesInterval || noticesTimer == nil {
            noticesTimer?.invalidate()
            activeNoticesInterval = desiredNotices
            let nt = Timer.scheduledTimer(withTimeInterval: desiredNotices, repeats: true) { [weak self] _ in
                self?.refreshNotices(force: false)
            }
            nt.tolerance = onNoticesTab ? 4.0 : 12.0
            noticesTimer = nt
        }
    }

    private func sampleMetricsNow() {
        bgQueue.async { [weak self] in
            guard let self = self else { return }
            let s = self.metricsSampler.sample()
            DispatchQueue.main.async {
                self.lastMetricsSampleAt = Date().timeIntervalSince1970
                self.stats = s
            }
        }
    }

    func stopServices() {
        clockTimer?.invalidate()
        metricsTimer?.invalidate()
        clipTimer?.invalidate()
        musicTimer?.invalidate()
        agTimer?.invalidate()
        devicesTimer?.invalidate()
        noticesTimer?.invalidate()
        weatherTimer?.invalidate()
        updater.stopAutoCheck()
    }

    /// Synchronous live loader used strictly by `--snapshot <dir>` visual verification mode.
    func loadSyncForSnapshot() {
        if let data = runCollectorSync(["antigravity"]),
           let rep = try? JSONDecoder().decode(AntigravityReport.self, from: data) {
            self.report = rep
        }
        if let data = runCollectorSync(["weather", settings.weatherCity]),
           let w = try? JSONDecoder().decode(WeatherData.self, from: data) {
            self.weather = w
        }
        if let data = runCollectorSync(["devices"]),
           let d = try? JSONDecoder().decode(DevicesReport.self, from: data) {
            self.devicesReport = d
        }
        if let data = runCollectorSync(["notices"]),
           let n = try? JSONDecoder().decode(NoticesPayload.self, from: data) {
            self.notices = n.items
            self.noticesSource = n.source
            self.selectedNoticeId = self.visibleNotices.first?.id
        }
        if isMusicAppRunning,
           let data = runCollectorSync(["music"]),
           let m = try? JSONDecoder().decode(MusicState.self, from: data) {
            self.music = m
        }
        for _ in 0..<8 {
            self.stats = metricsSampler.sample()
            Thread.sleep(forTimeInterval: 0.12)
        }
    }

    /// Instant settled state helper used by startup and `--snapshot` mode.
    func setSettledState(expanded: Bool, width: CGFloat, height: CGFloat, bottomRadius: CGFloat? = nil, shoulder: CGFloat? = nil) {
        self.isExpanded = expanded
        self.visualWidth = width
        self.visualHeight = height
        self.visualXOffset = 0
        self.visualBottomRadius = bottomRadius ?? (expanded ? 24 : 11)
        self.visualShoulder = shoulder ?? (expanded ? 8 : 6)
        if expanded {
            self.showExpandedContent = true
            self.expandedContentOpacity = 1.0
            self.showCollapsedContent = false
            self.collapsedContentOpacity = 0.0
        } else {
            self.collapsedContentWidth = width
            self.collapsedContentHeight = height
            self.showCollapsedContent = true
            self.collapsedContentOpacity = 1.0
            self.showExpandedContent = false
            self.expandedContentOpacity = 0.0
        }
    }

    // MARK: - Navigation Helpers
    func selectTab(_ tab: DeckTab) {
        withAnimation(.easeOut(duration: 0.16)) {
            showingSettings = false
            selectedTab = tab
            if tab != .usage { showingModelDetails = false }
            if tab == .notices && selectedNoticeId == nil {
                selectedNoticeId = visibleNotices.first?.id
            }
        }
        updateActiveTimers()
        onLayoutChange?()
    }

    func toggleSettings() {
        withAnimation(.easeOut(duration: 0.16)) {
            showingSettings.toggle()
        }
        updateActiveTimers()
        onLayoutChange?()
    }

    func openModelDetails(range: UsageRange, showChart: Bool = false) {
        withAnimation(.easeOut(duration: 0.18)) {
            showingSettings = false
            selectedTab = .usage
            detailsRange = range
            detailsShowChart = showChart
            showingModelDetails = true
        }
        updateActiveTimers()
        onLayoutChange?()
    }

    func closeModelDetails() {
        withAnimation(.easeOut(duration: 0.18)) {
            showingModelDetails = false
        }
        updateActiveTimers()
        onLayoutChange?()
    }

    func cycleQuotaGroup() {
        guard report.groups.count > 1 else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            selectedQuotaGroupIndex = (selectedQuotaGroupIndex + 1) % report.groups.count
        }
    }

    func showToast(_ text: String) {
        toastWorkItem?.cancel()
        toastText = text
        let item = DispatchWorkItem { [weak self] in
            self?.toastText = nil
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    private func updateClock() {
        let now = Date()
        let newClock = Self.clockFmt.string(from: now)
        if newClock != clockText {
            clockText = newClock
            let newDate = Self.dateFmt.string(from: now)
            if newDate != dateText {
                dateText = newDate
            }
        } else if dateText.isEmpty {
            dateText = Self.dateFmt.string(from: now)
        }
    }

    // MARK: - BrimDeck Formatting Helpers (UI.cs parity)
    static func formatTokens(_ n: Int64) -> String {
        if n >= 1_000_000_000 {
            return String(format: "%.2fB", Double(n) / 1_000_000_000.0)
        }
        if n >= 1_000_000 {
            let v = Double(n) / 1_000_000.0
            return v >= 100 ? String(format: "%.1fM", v) : String(format: "%.2fM", v)
        }
        if n >= 1_000 {
            return String(format: "%.1fK", Double(n) / 1_000.0)
        }
        return "\(n)"
    }

    static func formatUSD(_ usd: Double) -> String {
        return String(format: "$%.2f", max(0, usd))
    }

    static func quotaColor(usedPercent: Double, theme: BrimTheme) -> Color {
        if usedPercent >= 90 {
            return theme.appColor("critical", fallback: "#E78284")
        }
        if usedPercent >= 75 {
            return theme.appColor("warning", fallback: "#E5C890")
        }
        return theme.appColor("antigravity", fallback: "#9CB9FF")
    }

    static func formatIntWithCommas(_ n: Int64) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    // MARK: - Persistence
    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsURL, options: .atomic)
        }
        onLayoutChange?()
    }

    func setCompactStyle(_ style: CompactStyle) {
        settings.compactStyle = style
        saveSettings()
    }

    func setTheme(_ themeId: String) {
        settings.themeId = themeId
        saveSettings()
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        settings.autoCheckUpdates = enabled
        saveSettings()
        updater.startAutoCheck(enabled: enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        saveSettings()
        if enabled {
            let plist: [String: Any] = [
                "Label": "com.brimdeck.mac",
                "ProgramArguments": ["/usr/bin/open", "-a", "/Applications/BrimDeck.app"],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            let parent = launchAgentURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL, options: .atomic)
            }
            showToast("已开启开机自启")
        } else {
            try? FileManager.default.removeItem(at: launchAgentURL)
            showToast("已关闭开机自启")
        }
    }

    private func saveShelf() {
        if let data = try? JSONEncoder().encode(shelfFiles) {
            try? data.write(to: shelfURL, options: .atomic)
        }
    }

    func savePlanner() {
        if let data = try? JSONEncoder().encode(planner) {
            try? data.write(to: plannerURL, options: .atomic)
        }
    }

    private func saveNoticesState() {
        let st = NoticesState(readIds: Array(readNoticeIds.suffix(300)), dismissedIds: Array(dismissedNoticeIds.suffix(300)))
        if let data = try? JSONEncoder().encode(st) {
            try? data.write(to: noticesStateURL, options: .atomic)
        }
    }

    // MARK: - Collector Runner
    private func runCollectorSync(_ args: [String]) -> Data? {
        guard let script = collectorURL, FileManager.default.fileExists(atPath: script.path) else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [script.path] + args
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus == 0 && !data.isEmpty) ? data : nil
        } catch {
            return nil
        }
    }

    private func runCollector(_ args: [String], completion: @escaping (Data?) -> Void) {
        bgQueue.async { [weak self] in
            completion(self?.runCollectorSync(args))
        }
    }

    func refreshAntigravity(forcePrices: Bool = false) {
        guard !isRefreshingAG else { return }
        isRefreshingAG = true
        lastAGFetchAt = Date().timeIntervalSince1970
        let args = forcePrices ? ["antigravity", "--refresh-prices"] : ["antigravity"]
        runCollector(args) { [weak self] data in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshingAG = false
                guard let data = data,
                      let rep = try? JSONDecoder().decode(AntigravityReport.self, from: data) else {
                    return
                }
                // Change-gated publish: zero SwiftUI/WindowServer redraw when data hasn't changed!
                if self.report != rep {
                    self.report = rep
                    if self.selectedQuotaGroupIndex >= rep.groups.count {
                        self.selectedQuotaGroupIndex = 0
                    }
                    // Collapsed width only needs refresh if today USD switched 0 <-> >0
                    if !self.isExpanded {
                        self.onLayoutChange?()
                    }
                }
            }
        }
    }

    func refreshMusicIfNeeded() {
        guard isMusicAppRunning else {
            let empty = MusicState()
            if music != empty { music = empty }
            return
        }
        runCollector(["music"]) { [weak self] data in
            guard let data = data,
                  let state = try? JSONDecoder().decode(MusicState.self, from: data) else { return }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.music != state {
                    self.music = state
                }
            }
        }
    }

    func controlMusic(_ action: String) {
        runCollector(["music-cmd", action]) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self?.refreshMusicIfNeeded() }
        }
    }

    func openMusicApp(_ appName: String) {
        let path = appName == "Music" ? "/System/Applications/Music.app" : "/Applications/NeteaseMusic.app"
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            showToast("正在打开 \(appName == "Music" ? "Apple Music" : "网易云音乐")")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.updateActiveTimers()
                self?.refreshMusicIfNeeded()
            }
        } else {
            showToast("未找到该应用")
        }
    }

    func refreshWeather(city: String? = nil) {
        let q = (city ?? settings.weatherCity).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if q != settings.weatherCity {
            settings.weatherCity = q
            saveSettings()
        }
        isRefreshingWeather = true
        runCollector(["weather", q]) { [weak self] data in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshingWeather = false
                guard let data = data,
                      let w = try? JSONDecoder().decode(WeatherData.self, from: data) else { return }
                if self.weather != w {
                    self.weather = w
                }
            }
        }
    }

    // MARK: - Devices
    func refreshDevices() {
        guard !isRefreshingDevices else { return }
        isRefreshingDevices = true
        lastDevicesFetchAt = Date().timeIntervalSince1970
        runCollector(["devices"]) { [weak self] data in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshingDevices = false
                guard let data = data,
                      let rep = try? JSONDecoder().decode(DevicesReport.self, from: data) else { return }
                if self.devicesReport != rep {
                    self.devicesReport = rep
                }
            }
        }
    }

    // MARK: - Notices (mtime-gated zero-idle-cost)
    private func currentNoticeDBStamp() -> String {
        guard let db = ncDBPath else { return "" }
        let fm = FileManager.default
        var parts: [String] = []
        for p in [db, db + "-wal"] {
            if let a = try? fm.attributesOfItem(atPath: p) {
                let m = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let s = (a[.size] as? NSNumber)?.int64Value ?? 0
                parts.append("\(Int64(m * 1000)):\(s)")
            }
        }
        return parts.joined(separator: "|")
    }

    func refreshNotices(force: Bool = false) {
        let stamp = currentNoticeDBStamp()
        if !force && !stamp.isEmpty && stamp == lastNoticeDBStamp {
            return
        }
        lastNoticeDBStamp = stamp
        runCollector(["notices"]) { [weak self] data in
            DispatchQueue.main.async {
                guard let self = self,
                      let data = data,
                      let payload = try? JSONDecoder().decode(NoticesPayload.self, from: data) else { return }
                self.noticesSource = payload.source
                if self.notices != payload.items {
                    self.notices = payload.items
                    if self.selectedNoticeId == nil {
                        self.selectedNoticeId = self.visibleNotices.first?.id
                    }
                }
            }
        }
    }

    func markNoticeRead(_ id: String) {
        if !readNoticeIds.contains(id) {
            readNoticeIds.insert(id)
            saveNoticesState()
        }
    }

    func markAllNoticesRead() {
        for n in visibleNotices {
            readNoticeIds.insert(n.id)
        }
        saveNoticesState()
        showToast("已全部标为已读")
    }

    func dismissNotice(_ id: String) {
        dismissedNoticeIds.insert(id)
        saveNoticesState()
        if selectedNoticeId == id {
            selectedNoticeId = visibleNotices.first?.id
        }
    }

    func copyNoticeText(_ text: String, label: String = "已复制内容") {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastChangeCount = pb.changeCount
        showToast(label)
    }

    func openNoticeApp(_ item: NoticeItem) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleId) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            showToast("正在打开 \(item.appName)")
        } else {
            showToast("未找到 \(item.appName)")
        }
    }

    func addNoticeToPlanner(_ item: NoticeItem) {
        let today = PlannerStore.todayKey()
        var startTime: String? = nil
        if let s = item.suggestedEventTime,
           let m = s.range(of: #"\d{1,2}[:：]\d{2}"#, options: .regularExpression) {
            startTime = String(s[m]).replacingOccurrences(of: "：", with: ":")
        }
        let title = item.title.isEmpty ? item.appName : item.title
        planner.events.insert(CalendarEventItem(
            id: UUID(),
            dateKey: today,
            title: title,
            startTime: startTime,
            endTime: nil,
            isAllDay: startTime == nil,
            createdAt: Date()
        ), at: 0)
        selectedPlannerDate = Calendar.current.startOfDay(for: Date())
        plannerSubTab = .events
        savePlanner()
        selectTab(.planner)
        showToast("已加入今日日程")
    }

    // MARK: - Clipboard
    private func pollClipboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        if let str = pb.string(forType: .string), !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = String(str.prefix(4000))
            let fp = "t:\(trimmed)"
            if clipboardItems.first?.fingerprint == fp { return }
            clipboardItems.removeAll { $0.fingerprint == fp }
            clipboardItems.insert(ClipboardItem(text: trimmed, image: nil, timestamp: Date(), fingerprint: fp), at: 0)
        } else if let img = NSImage(pasteboard: pb) {
            let size = img.size
            let fp = "i:\(Int(size.width))x\(Int(size.height)):\(pb.changeCount)"
            clipboardItems.insert(ClipboardItem(text: nil, image: img, timestamp: Date(), fingerprint: fp), at: 0)
        }

        if clipboardItems.count > 25 {
            clipboardItems = Array(clipboardItems.prefix(25))
        }
    }

    func copyClipboardItem(_ item: ClipboardItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let text = item.text {
            pb.setString(text, forType: .string)
            showToast("已复制到剪贴板")
        } else if let img = item.image {
            pb.writeObjects([img])
            showToast("已复制图片")
        }
        lastChangeCount = pb.changeCount
    }

    func clearClipboardHistory() {
        clipboardItems.removeAll()
        showToast("已清空剪贴板记录")
    }

    // MARK: - File Shelf
    func addShelfURL(_ url: URL) {
        let path = url.path
        guard !shelfFiles.contains(where: { $0.path == path }) else { return }
        shelfFiles.insert(ShelfFileItem(id: UUID(), path: path, addedAt: Date()), at: 0)
        if shelfFiles.count > 30 {
            shelfFiles = Array(shelfFiles.prefix(30))
        }
        saveShelf()
        showToast("已暂存：\(url.lastPathComponent)")
    }

    func pickShelfFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.level = .floating
        if panel.runModal() == .OK {
            for url in panel.urls { addShelfURL(url) }
        }
    }

    func revealShelfFile(_ item: ShelfFileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    func copyShelfPath(_ item: ShelfFileItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.path, forType: .string)
        lastChangeCount = pb.changeCount
        showToast("已复制文件路径")
    }

    func removeShelfFile(_ item: ShelfFileItem) {
        shelfFiles.removeAll { $0.id == item.id }
        saveShelf()
    }

    // MARK: - Planner (Monthly Calendar + Events + Todos + Notes)
    func events(for dateKey: String) -> [CalendarEventItem] {
        planner.events
            .filter { $0.dateKey == dateKey }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return (a.startTime ?? "") < (b.startTime ?? "")
            }
    }

    func todos(for dateKey: String) -> [TodoItem] {
        planner.todos.filter { ($0.dateKey ?? PlannerStore.todayKey()) == dateKey }
    }

    func note(for dateKey: String) -> String {
        planner.notesByDate[dateKey] ?? ""
    }

    func setNote(_ text: String, for dateKey: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            planner.notesByDate.removeValue(forKey: dateKey)
        } else {
            planner.notesByDate[dateKey] = text
        }
        if dateKey == PlannerStore.todayKey() {
            planner.note = text
        }
        savePlanner()
    }

    func dayIndicators(for dateKey: String) -> (hasEvent: Bool, hasUndoneTodo: Bool, hasNote: Bool) {
        let hasEvent = planner.events.contains { $0.dateKey == dateKey }
        let hasUndoneTodo = planner.todos.contains { ($0.dateKey ?? PlannerStore.todayKey()) == dateKey && !$0.done }
        let hasNote = !(planner.notesByDate[dateKey]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return (hasEvent, hasUndoneTodo, hasNote)
    }

    func addEvent(title: String, timeText: String, dateKey: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let cleanedTime = timeText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "：", with: ":")
        var start: String? = nil
        var end: String? = nil
        var isAllDay = true
        if !cleanedTime.isEmpty {
            let parts = cleanedTime.split(whereSeparator: { $0 == "-" || $0 == "~" || $0 == "至" }).map { String($0).trimmingCharacters(in: .whitespaces) }
            if let s = parts.first, !s.isEmpty {
                start = s
                isAllDay = false
            }
            if parts.count >= 2, !parts[1].isEmpty {
                end = parts[1]
            }
        }
        planner.events.append(CalendarEventItem(
            id: UUID(),
            dateKey: dateKey,
            title: t,
            startTime: start,
            endTime: end,
            isAllDay: isAllDay,
            createdAt: Date()
        ))
        savePlanner()
        showToast("已添加日程")
    }

    func deleteEvent(_ item: CalendarEventItem) {
        planner.events.removeAll { $0.id == item.id }
        savePlanner()
    }

    func addTodo(_ title: String, dateKey: String? = nil) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        planner.todos.insert(TodoItem(id: UUID(), title: t, done: false, createdAt: Date(), dateKey: dateKey ?? plannerDateKey), at: 0)
        savePlanner()
    }

    func toggleTodo(_ item: TodoItem) {
        if let idx = planner.todos.firstIndex(where: { $0.id == item.id }) {
            planner.todos[idx].done.toggle()
            savePlanner()
        }
    }

    func deleteTodo(_ item: TodoItem) {
        planner.todos.removeAll { $0.id == item.id }
        savePlanner()
    }
}
