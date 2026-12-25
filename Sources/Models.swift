import Foundation
import AppKit

enum DeckTab: String, CaseIterable, Identifiable {
    case usage = "用量"
    case music = "音乐"
    case monitor = "监控"
    case clipboard = "剪贴板"
    case devices = "设备电量"
    case weather = "天气"
    case notices = "通知中心"
    case planner = "日程"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .usage: return "chart.line.uptrend.xyaxis"
        case .music: return "music.note"
        case .monitor: return "waveform.path.ecg"
        case .clipboard: return "doc.on.clipboard"
        case .devices: return "battery.100"
        case .weather: return "cloud.sun.fill"
        case .notices: return "bell"
        case .planner: return "calendar"
        }
    }

    var tooltip: String {
        switch self {
        case .usage: return "Antigravity 额度与费用"
        case .music: return "音乐控制"
        case .monitor: return "系统监控"
        case .clipboard: return "剪贴板与文件中转"
        case .devices: return "设备电量"
        case .weather: return "天气"
        case .notices: return "通知中心与 Agent"
        case .planner: return "日历、日程与待办"
        }
    }
}

enum CompactStyle: String, Codable, CaseIterable, Identifiable {
    case notch = "notch"
    case capsule = "capsule"
    case line = "line"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .notch: return "刘海"
        case .capsule: return "胶囊"
        case .line: return "指示条"
        }
    }
}

enum RingStyle: String, Codable, CaseIterable, Identifiable {
    case nested = "nested"
    case single = "single"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .nested: return "多环"
        case .single: return "单环"
        }
    }
}

enum UsageRange: String, CaseIterable, Identifiable {
    case today = "today"
    case week = "week"
    case month = "month"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "今日"
        case .week: return "7 天"
        case .month: return "30 天"
        }
    }

    var shortCaption: String {
        switch self {
        case .today: return "今日"
        case .week: return "七日"
        case .month: return "30日"
        }
    }
}

enum ProcessSortMode: String, CaseIterable, Identifiable {
    case cpu = "CPU"
    case memory = "内存"
    var id: String { rawValue }
}

// MARK: - Antigravity Report Models

struct QuotaEntry: Codable, Identifiable, Equatable {
    let id: String
    let label: String
    let shortLabel: String
    let windowMinutes: Int
    let usedPercent: Double
    let remainingPercent: Double
    let resetIso: String?
    let resetEpoch: Double?
    let shortReset: String
    let resetClock: String
    let pace: Double?
}

struct QuotaGroup: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let quotas: [QuotaEntry]
}

struct UsageSummaryBucket: Codable, Equatable {
    var input: Int64 = 0
    var cacheWrite: Int64 = 0
    var cacheRead: Int64 = 0
    var output: Int64 = 0
    var total: Int64 = 0
    var costUsd: Double = 0
    var unpriced: Int = 0
    var sessions: Int = 0
}

struct ModelUsageRow: Codable, Identifiable, Equatable {
    var id: String { model }
    let model: String
    let priceModel: String
    let input: Int64
    let cacheWrite: Int64
    let cacheRead: Int64
    let output: Int64
    let total: Int64
    let share: Double
    let costUsd: Double
    let unpriced: Int
    let priceInM: Double?
    let priceOutM: Double?
    let priceCacheReadM: Double?
    let priceCacheWriteM: Double?
}

struct TrendPoint: Codable, Identifiable, Equatable {
    var id: String { fullLabel }
    let label: String
    let fullLabel: String
    let tokens: Int64
    let costUsd: Double
    let unpriced: Int
}

struct AntigravitySummaries: Codable, Equatable {
    var today: UsageSummaryBucket = UsageSummaryBucket()
    var week: UsageSummaryBucket = UsageSummaryBucket()
    var month: UsageSummaryBucket = UsageSummaryBucket()

    func bucket(for range: UsageRange) -> UsageSummaryBucket {
        switch range {
        case .today: return today
        case .week: return week
        case .month: return month
        }
    }
}

struct AntigravityModelsByRange: Codable, Equatable {
    var today: [ModelUsageRow] = []
    var week: [ModelUsageRow] = []
    var month: [ModelUsageRow] = []

    func rows(for range: UsageRange) -> [ModelUsageRow] {
        switch range {
        case .today: return today
        case .week: return week
        case .month: return month
        }
    }
}

struct AntigravityTrends: Codable, Equatable {
    var todayHourly: [TrendPoint] = []
    var weekDaily: [TrendPoint] = []
    var monthDaily: [TrendPoint] = []

    func points(for range: UsageRange) -> [TrendPoint] {
        switch range {
        case .today: return todayHourly
        case .week: return weekDaily
        case .month: return monthDaily
        }
    }
}

struct AntigravityReport: Codable, Equatable {
    var updatedAt: Int = 0
    var liveQuota: Bool = false
    var plan: String = ""
    var tierName: String = ""
    var lsVersion: String = ""
    var source: String = "本地记录"
    var status: String = "正在连接..."
    var pricingUpdatedAt: Int = 0
    var pricingCached: Bool = false
    var sessionCount: Int = 0
    var groups: [QuotaGroup] = []
    var summaries: AntigravitySummaries = AntigravitySummaries()
    var models: AntigravityModelsByRange = AntigravityModelsByRange()
    var trends: AntigravityTrends = AntigravityTrends()

    /// Ignores `updatedAt` so identical polling results trigger zero SwiftUI / WindowServer redraws.
    static func == (lhs: AntigravityReport, rhs: AntigravityReport) -> Bool {
        lhs.liveQuota == rhs.liveQuota
            && lhs.plan == rhs.plan
            && lhs.status == rhs.status
            && lhs.sessionCount == rhs.sessionCount
            && lhs.groups == rhs.groups
            && lhs.summaries == rhs.summaries
            && lhs.models == rhs.models
            && lhs.trends == rhs.trends
    }
}

// MARK: - Other Subsystem Models

struct MusicState: Codable, Equatable {
    var app: String = ""
    var playing: Bool = false
    var title: String = "暂无正在播放的音乐"
    var artist: String = "支持网易云音乐与 Apple Music"
    var available: Bool = false
}

struct WeatherDay: Codable, Identifiable, Equatable {
    var id: String { label }
    let label: String
    let condition: String
    let icon: String
    let high: Int
    let low: Int
}

struct WeatherHour: Codable, Identifiable, Equatable {
    var id: String { label }
    let label: String
    let temp: Int
    let precipProb: Int
    let icon: String
    let isCurrent: Bool
}

struct WeatherData: Codable, Equatable {
    var city: String = "Beijing"
    var admin: String? = nil
    var query: String = "Beijing"
    var temp: Int = 0
    var feelsLike: Int = 0
    var todayLow: Int? = nil
    var todayHigh: Int? = nil
    var humidity: Int = 0
    var windKmh: Double = 0
    var windLabel: String? = nil
    var sunrise: String? = nil
    var sunset: String? = nil
    var uvIndex: Double? = nil
    var pressureHpa: Int? = nil
    var precipSummary: String? = nil
    var condition: String = "加载中..."
    var icon: String = "cloud.sun.fill"
    var hours: [WeatherHour]? = nil
    var days: [WeatherDay] = []
    var updatedAt: Int = 0
    var cached: Bool = false
    var error: String? = nil
}

// MARK: - Device Battery Models

struct DeviceBatteryItem: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let kind: String
    let percent: Int
    let charging: Bool
    let externalPower: Bool?
    let detail: String
    let subDetail: String?
    let source: String?

    var sfSymbol: String {
        switch kind {
        case "laptop": return "laptopcomputer"
        case "mouse": return "computermouse.fill"
        case "trackpad": return "rectangle.and.hand.point.up.left.fill"
        case "keyboard": return "keyboard.fill"
        case "headset": return "headphones"
        case "airpods": return "airpodspro"
        case "controller": return "gamecontroller.fill"
        case "pen": return "applepencil"
        default: return "battery.75"
        }
    }
}

struct DevicesReport: Codable, Equatable {
    var updatedAt: Int = 0
    var bluetoothOn: Bool = true
    var devices: [DeviceBatteryItem] = []

    static func == (lhs: DevicesReport, rhs: DevicesReport) -> Bool {
        lhs.bluetoothOn == rhs.bluetoothOn && lhs.devices == rhs.devices
    }
}

// MARK: - Notice Center Models

enum NoticeCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case app = "应用"
    case agent = "Agent"
    case mail = "邮箱"
    var id: String { rawValue }
}

struct NoticeItem: Codable, Identifiable, Equatable {
    let id: String
    let bundleId: String
    let appName: String
    let title: String
    let subtitle: String?
    let body: String
    let timestamp: Int
    let category: String
    let verifyCode: String?
    let suggestedEventTime: String?
    let source: String?

    var relativeTimeText: String {
        let diff = max(0, Int(Date().timeIntervalSince1970) - timestamp)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60) 分钟前" }
        if diff < 86400 { return "\(diff / 3600) 小时前" }
        return "\(diff / 86400) 天前"
    }
}

struct NoticesPayload: Codable {
    var updatedAt: Int = 0
    var source: String = "macOS"
    var items: [NoticeItem] = []
}

struct NoticesState: Codable {
    var readIds: [String] = []
    var dismissedIds: [String] = []
}

struct TopProcess: Identifiable {
    let id: Int
    let name: String
    let cpu: Double
    let memMB: Double
    let icon: NSImage?
}

struct SystemStats {
    var cpuPercent: Double = 0
    var coreLoads: [Double] = []
    var corePeaks: [Double] = []
    var cpuHistory: [Double] = []
    var memUsedGB: Double = 0
    var memTotalGB: Double = 8
    var memPercent: Double = 0
    var diskUsedGB: Double = 0
    var diskTotalGB: Double = 119
    var diskPercent: Double = 0
    var netDownKBps: Double = 0
    var netUpKBps: Double = 0
    var netDownHistory: [Double] = []
    var netUpHistory: [Double] = []
    var batteryPercent: Int? = nil
    var batteryCharging: Bool = false
    var topProcessesByCPU: [TopProcess] = []
    var topProcessesByMem: [TopProcess] = []
}

enum ClipboardFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case text = "文本"
    case link = "链接"
    case code = "代码"
    case color = "颜色"
    case image = "图片"
    var id: String { rawValue }
}

struct ClipboardItem: Identifiable {
    let id = UUID()
    let text: String?
    let image: NSImage?
    let timestamp: Date
    let fingerprint: String

    var isImage: Bool { image != nil }

    var previewText: String {
        if let t = text {
            return t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "[图片]"
    }

    var detectedColorHex: String? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.count == 6 || raw.count == 7 else { return nil }
        let s = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard s.count == 6, s.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#\(s.uppercased())"
    }

    var isURL: Bool {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.contains("\n"), !raw.contains(" ") else { return false }
        let low = raw.lowercased()
        return low.hasPrefix("https://") || low.hasPrefix("http://") || low.hasPrefix("www.")
    }

    var isCode: Bool {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !isURL, detectedColorHex == nil else { return false }
        let markers = ["func ", "var ", "let ", "const ", "def ", "class ", "import ", "return ", "=>", "{", "}", "();", "SELECT ", "sudo "]
        var hits = 0
        for m in markers where raw.contains(m) { hits += 1 }
        return hits >= 2 || (raw.contains(";") && (raw.contains("=") || raw.contains("(")))
    }

    var kind: ClipboardFilter {
        if isImage { return .image }
        if detectedColorHex != nil { return .color }
        if isURL { return .link }
        if isCode { return .code }
        return .text
    }

    var extraLineCount: Int {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return 0 }
        return max(0, t.components(separatedBy: .newlines).count - 1)
    }

    var relativeTimeText: String {
        let diff = max(0, Int(Date().timeIntervalSince(timestamp)))
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60) 分钟前" }
        if diff < 86400 { return "\(diff / 3600) 小时前" }
        return "\(diff / 86400) 天前"
    }
}

struct ShelfFileItem: Codable, Identifiable {
    let id: UUID
    let path: String
    let addedAt: Date

    var name: String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }

    var fileSizeText: String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let sz = attrs[.size] as? Int64 else {
            return exists ? "文件夹" : "已移动"
        }
        if let type = attrs[.type] as? FileAttributeType, type == .typeDirectory {
            return "文件夹"
        }
        if sz >= 1_073_741_824 { return String(format: "%.1f GB", Double(sz) / 1_073_741_824.0) }
        if sz >= 1_048_576 { return String(format: "%.1f MB", Double(sz) / 1_048_576.0) }
        if sz >= 1024 { return String(format: "%.0f KB", Double(sz) / 1024.0) }
        return "\(sz) B"
    }

    private static let shortDateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var modifiedDateText: String {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let dt = attrs[.modificationDate] as? Date {
            return Self.shortDateFmt.string(from: dt)
        }
        return Self.shortDateFmt.string(from: addedAt)
    }

    var fileIcon: NSImage {
        NSWorkspace.shared.icon(forFile: path)
    }
}

// MARK: - Planner Models (Monthly Calendar + Events + Todos + Daily Notes)

enum PlannerSubTab: String, CaseIterable, Identifiable {
    case events = "日程"
    case todos = "待办"
    case note = "便签"
    var id: String { rawValue }
}

struct CalendarEventItem: Codable, Identifiable, Equatable {
    let id: UUID
    var dateKey: String
    var title: String
    var startTime: String?
    var endTime: String?
    var isAllDay: Bool
    var createdAt: Date
}

struct TodoItem: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var done: Bool
    var createdAt: Date
    var dateKey: String? = nil
}

struct PlannerStore: Codable {
    var events: [CalendarEventItem] = []
    var todos: [TodoItem] = []
    var notesByDate: [String: String] = [:]
    var note: String = ""

    static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dateKey(for date: Date) -> String {
        keyFormatter.string(from: date)
    }

    static func todayKey() -> String {
        dateKey(for: Date())
    }

    init(events: [CalendarEventItem] = [], todos: [TodoItem] = [], notesByDate: [String: String] = [:], note: String = "") {
        self.events = events
        self.todos = todos
        self.notesByDate = notesByDate
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.events = (try? c.decode([CalendarEventItem].self, forKey: .events)) ?? []
        self.todos = (try? c.decode([TodoItem].self, forKey: .todos)) ?? []
        var notes = (try? c.decode([String: String].self, forKey: .notesByDate)) ?? [:]
        let legacyNote = (try? c.decode(String.self, forKey: .note)) ?? ""
        if !legacyNote.isEmpty && notes.isEmpty {
            notes[Self.todayKey()] = legacyNote
        }
        self.notesByDate = notes
        self.note = legacyNote
    }
}

struct AppSettings: Codable, Equatable {
    var compactStyle: CompactStyle = .notch
    var ringStyle: RingStyle = .nested
    var quotaShowRemaining: Bool = false
    var showCompactCost: Bool = true
    var themeId: String = "dark"
    var hoverToExpand: Bool = true
    var showClock: Bool = true
    var weatherCity: String = "Beijing"
    var launchAtLogin: Bool = false
    var autoCheckUpdates: Bool = true

    init(
        compactStyle: CompactStyle = .notch,
        ringStyle: RingStyle = .nested,
        quotaShowRemaining: Bool = false,
        showCompactCost: Bool = true,
        themeId: String = "dark",
        hoverToExpand: Bool = true,
        showClock: Bool = true,
        weatherCity: String = "Beijing",
        launchAtLogin: Bool = false,
        autoCheckUpdates: Bool = true
    ) {
        self.compactStyle = compactStyle
        self.ringStyle = ringStyle
        self.quotaShowRemaining = quotaShowRemaining
        self.showCompactCost = showCompactCost
        self.themeId = themeId
        self.hoverToExpand = hoverToExpand
        self.showClock = showClock
        self.weatherCity = weatherCity
        self.launchAtLogin = launchAtLogin
        self.autoCheckUpdates = autoCheckUpdates
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        compactStyle = (try? c.decode(CompactStyle.self, forKey: .compactStyle)) ?? .notch
        ringStyle = (try? c.decode(RingStyle.self, forKey: .ringStyle)) ?? .nested
        quotaShowRemaining = (try? c.decode(Bool.self, forKey: .quotaShowRemaining)) ?? false
        showCompactCost = (try? c.decode(Bool.self, forKey: .showCompactCost)) ?? true
        themeId = (try? c.decode(String.self, forKey: .themeId)) ?? "dark"
        hoverToExpand = (try? c.decode(Bool.self, forKey: .hoverToExpand)) ?? true
        showClock = (try? c.decode(Bool.self, forKey: .showClock)) ?? true
        weatherCity = (try? c.decode(String.self, forKey: .weatherCity)) ?? "Beijing"
        launchAtLogin = (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? false
        autoCheckUpdates = (try? c.decode(Bool.self, forKey: .autoCheckUpdates)) ?? true
    }
}
