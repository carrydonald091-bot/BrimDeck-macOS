import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - BrimDeck Authentic Concave-Shoulder Notch Shape
struct IslandNotchShape: Shape {
    var bottomRadius: CGFloat = 24
    var shoulder: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let s = min(shoulder, rect.width * 0.12, rect.height * 0.45)
        let r = min(bottomRadius, rect.height * 0.52, (rect.width - 2 * s) / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + s, y: rect.minY + s),
            control: CGPoint(x: rect.minX + s, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.minX + s, y: rect.maxY - r))
        p.addArc(
            center: CGPoint(x: rect.minX + s + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(90),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: rect.maxX - s - r, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.maxX - s - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(0),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY + s))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - s, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}

/// Open rim stroke omitting the top screen edge (matches IslandBorder.OpenRim).
struct IslandNotchRim: Shape {
    var bottomRadius: CGFloat = 24
    var shoulder: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let s = min(shoulder, rect.width * 0.12, rect.height * 0.45)
        let r = min(bottomRadius, rect.height * 0.52, (rect.width - 2 * s) / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + 0.5))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + s, y: rect.minY + s),
            control: CGPoint(x: rect.minX + s, y: rect.minY + 0.5)
        )
        p.addLine(to: CGPoint(x: rect.minX + s, y: rect.maxY - r))
        p.addArc(
            center: CGPoint(x: rect.minX + s + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(90),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: rect.maxX - s - r, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.maxX - s - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(0),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY + s))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + 0.5),
            control: CGPoint(x: rect.maxX - s, y: rect.minY + 0.5)
        )
        return p
    }
}

struct IslandRootView: View {
    @ObservedObject var store: AppStore
    let onToggleExpand: () -> Void
    let onCollapse: () -> Void
    let onQuit: () -> Void

    var theme: BrimTheme { store.currentTheme }

    private var isLineCollapsed: Bool {
        !store.isExpanded && !store.showExpandedContent && store.settings.compactStyle == .line
    }

    private var shape: IslandNotchShape {
        IslandNotchShape(bottomRadius: store.visualBottomRadius, shoulder: store.visualShoulder)
    }

    private var rimShape: IslandNotchRim {
        IslandNotchRim(bottomRadius: store.visualBottomRadius, shoulder: store.visualShoulder)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isLineCollapsed {
                Capsule()
                    .fill(theme.indicator.opacity(0.85))
                    .frame(width: 56, height: 4)
                    .frame(width: store.visualWidth, height: store.visualHeight)
                    .contentShape(Rectangle())
                    .offset(x: store.visualXOffset)
                    .onTapGesture { onToggleExpand() }
            } else {
                ZStack(alignment: .top) {
                    if store.showCollapsedContent {
                        CollapsedIslandContent(store: store)
                            .frame(width: store.collapsedContentWidth, height: store.collapsedContentHeight)
                            .opacity(store.collapsedContentOpacity)
                            .allowsHitTesting(!store.isExpanded)
                    }

                    if store.showExpandedContent {
                        ExpandedIslandContent(store: store, onCollapse: onCollapse, onQuit: onQuit)
                            .frame(
                                width: IslandWindowController.expandedWidth,
                                height: store.needsTallPanel ? IslandWindowController.expandedTallHeight : IslandWindowController.expandedCompactHeight,
                                alignment: .top
                            )
                            .opacity(store.expandedContentOpacity)
                            .allowsHitTesting(store.isExpanded)
                    }
                }
                .frame(width: store.visualWidth, height: store.visualHeight, alignment: .top)
                .background(theme.surface)
                .clipShape(shape)
                .overlay(
                    rimShape
                        .stroke(theme.rim, lineWidth: store.visualShoulder > 1 ? 1.0 : 0.0)
                        .opacity(store.visualShoulder > 1 ? 1.0 : 0.0)
                )
                .overlay(
                    Group {
                        if store.visualShoulder <= 1 {
                            Capsule().stroke(theme.outline, lineWidth: 0.8)
                        }
                    }
                )
                .contentShape(Rectangle())
                .offset(x: store.visualXOffset)
                .onTapGesture {
                    if !store.isExpanded {
                        onToggleExpand()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.clear)
    }
}

// MARK: - Collapsed Island Content (Fixed Size — NEVER Stretches!)
struct CollapsedIslandContent: View {
    @ObservedObject var store: AppStore

    var theme: BrimTheme { store.currentTheme }

    private var primaryShares: [Double] {
        guard let g = store.primaryQuotaGroup else { return [15] }
        let rem = store.settings.quotaShowRemaining
        if store.settings.ringStyle == .single {
            let maxUsed = g.quotas.map { $0.usedPercent }.max() ?? 0
            return [rem ? (100 - maxUsed) : maxUsed]
        }
        return Array(g.quotas.prefix(3).map { rem ? $0.remainingPercent : $0.usedPercent })
    }

    private var ringTint: Color {
        let maxUsed = store.primaryQuotaGroup?.quotas.map { $0.usedPercent }.max() ?? 0
        return AppStore.quotaColor(usedPercent: maxUsed, theme: theme)
    }

    private var compactPctText: String {
        guard let first = store.primaryQuotaGroup?.quotas.first else { return "—" }
        let v = store.settings.quotaShowRemaining ? first.remainingPercent : first.usedPercent
        return "\(Int(round(v)))%"
    }

    var body: some View {
        compactContent
            .padding(.horizontal, store.settings.compactStyle == .capsule ? 12 : 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var compactContent: some View {
        HStack(spacing: 8) {
            if store.settings.ringStyle == .nested {
                NestedQuotaRingsView(
                    shares: primaryShares,
                    color: ringTint,
                    track: theme.ringTrack,
                    size: 16,
                    thickness: 2.1,
                    gap: 1.5
                )
            } else {
                NestedQuotaRingsView(
                    shares: primaryShares,
                    color: ringTint,
                    track: theme.ringTrack,
                    size: 13,
                    thickness: 2.2,
                    gap: 0
                )
            }

            Text(compactPctText)
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(theme.textPrimary)

            Spacer(minLength: 4)

            if store.music.playing {
                EqualizerBars(color: theme.accent, count: 4, height: 9)
            } else if store.settings.showCompactCost && store.report.summaries.today.costUsd > 0 {
                Text(AppStore.formatUSD(store.report.summaries.today.costUsd))
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(theme.textPrimary.opacity(0.88))
            }

            if store.settings.showClock {
                Text(store.clockText)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(theme.clock)
            }
        }
    }
}

/// Exact SwiftUI replica of BrimDeck `UI.NestedRings`.
struct NestedQuotaRingsView: View {
    let shares: [Double]
    let color: Color
    let track: Color
    let size: CGFloat
    let thickness: CGFloat
    let gap: CGFloat

    var body: some View {
        ZStack {
            ForEach(Array(shares.enumerated()), id: \.offset) { idx, pct in
                let d = size - CGFloat(idx) * (thickness + gap) * 2
                if d > 2 {
                    let frac = max(0.0, min(1.0, pct / 100.0))
                    Circle()
                        .stroke(track, lineWidth: thickness)
                        .frame(width: d, height: d)
                    if frac > 0.005 {
                        Circle()
                            .trim(from: 0, to: CGFloat(max(0.03, frac)))
                            .stroke(color, style: StrokeStyle(lineWidth: thickness, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: d, height: d)
                    }
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct EqualizerBars: View {
    let color: Color
    let count: Int
    let height: CGFloat
    @State private var phase: Bool = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { idx in
                let a: CGFloat = idx % 2 == 0 ? 0.92 : 0.42
                let b: CGFloat = idx % 2 == 0 ? 0.38 : 0.88
                RoundedRectangle(cornerRadius: 1)
                    .fill(color)
                    .frame(width: 2.2, height: height * (phase ? a : b))
            }
        }
        .frame(height: height)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.48).repeatForever(autoreverses: true)) {
                phase.toggle()
            }
        }
    }
}

// MARK: - Expanded Island Content (Rendered inside unified morph mask)
struct ExpandedIslandContent: View {
    @ObservedObject var store: AppStore
    let onCollapse: () -> Void
    let onQuit: () -> Void
    @Namespace private var pillNS

    var theme: BrimTheme { store.currentTheme }

    var body: some View {
        VStack(spacing: 0) {
            // Top Toolbar
            if store.showingModelDetails && store.selectedTab == .usage && !store.showingSettings {
                detailsToolbar
            } else {
                standardToolbar
            }

            // Content Area
            ZStack(alignment: .bottom) {
                Group {
                    if store.showingSettings {
                        SettingsTabView(store: store, onQuit: onQuit)
                    } else {
                        switch store.selectedTab {
                        case .usage:
                            if store.showingModelDetails {
                                ModelDetailsView(store: store)
                            } else {
                                AntigravityUsageView(store: store)
                            }
                        case .music:
                            MusicTabView(store: store)
                        case .monitor:
                            MonitorTabView(store: store)
                        case .clipboard:
                            ClipboardShelfTabView(store: store)
                        case .devices:
                            DevicesTabView(store: store)
                        case .weather:
                            WeatherTabView(store: store)
                        case .notices:
                            NoticesTabView(store: store)
                        case .planner:
                            PlannerTabView(store: store)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                if let toast = store.toastText {
                    Text(toast)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(theme.popup)
                        .overlay(Capsule().stroke(theme.outline, lineWidth: 0.8))
                        .clipShape(Capsule())
                        .padding(.bottom, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var standardToolbar: some View {
        ZStack {
            // Perfectly centered clock (matches MainWindow.xaml ClockLabel)
            if !store.showingSettings {
                Text(store.clockText)
                    .font(.system(size: 12, weight: .regular))
                    .monospacedDigit()
                    .foregroundColor(theme.textTertiary)
            } else {
                Text("设置")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(theme.textPrimary)
            }

            HStack(spacing: 8) {
                // Left: Icon-only PageSwitch capsule (all 8 official BrimDeck pages)
                HStack(spacing: 1) {
                    ForEach(DeckTab.allCases) { tab in
                        let active = !store.showingSettings && store.selectedTab == tab
                        Button(action: { store.selectTab(tab) }) {
                            ZStack {
                                if active {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(theme.fillSelected)
                                        .matchedGeometryEffect(id: "pagePill", in: pillNS)
                                }
                                Image(systemName: tab.symbol)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                    .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                                if tab == .notices && store.unreadNoticeCount > 0 {
                                    Circle()
                                        .fill(theme.accent)
                                        .frame(width: 5, height: 5)
                                        .offset(x: 6.5, y: -6)
                                }
                            }
                            .frame(width: 27, height: 24)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(tab.tooltip)
                    }
                }
                .padding(2)
                .background(theme.fill)
                .cornerRadius(8)

                Spacer()

                // Right: Optional Update Pill + Minimalist Ghost Action Icons
                HStack(spacing: 4) {
                    updateHeaderPill

                    Button(action: {
                        store.refreshAntigravity()
                        store.refreshMusicIfNeeded()
                        store.refreshDevices()
                        store.refreshNotices(force: true)
                        store.refreshWeather()
                        store.showToast("已触发全部同步")
                    }) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundColor(store.isRefreshingAG ? theme.accent : theme.textTertiary)
                            .frame(width: 26, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("立即同步 Antigravity 额度与费用")

                    Button(action: { store.isPinned.toggle() }) {
                        Image(systemName: store.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundColor(store.isPinned ? theme.accent : theme.textTertiary)
                            .frame(width: 26, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(store.isPinned ? "取消固定" : "固定展开")

                    Button(action: { store.toggleSettings() }) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 12.5, weight: store.showingSettings ? .semibold : .regular))
                                .foregroundColor(store.showingSettings ? theme.textPrimary : theme.textTertiary)
                            if store.updater.stage.availableRelease != nil {
                                Circle()
                                    .fill(store.updater.stage.isReadyToRestart ? theme.success : theme.accent)
                                    .frame(width: 5.5, height: 5.5)
                                    .offset(x: 3.5, y: -2.5)
                            }
                        }
                        .frame(width: 26, height: 24)
                        .background(store.showingSettings ? theme.fillSelected : Color.clear)
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("设置")
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 9)
        .padding(.bottom, 2)
        .frame(height: 38)
    }

    @ViewBuilder
    private var updateHeaderPill: some View {
        switch store.updater.stage {
        case .readyToRestart(let rel, _):
            Button(action: { store.updater.restartToUpdate() }) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("重启以更新")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundColor(Color.black.opacity(0.88))
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(theme.success)
                .cornerRadius(11)
            }
            .buttonStyle(.plain)
            .help("已下载 v\(rel.version)，点击重启以更新")
        case .available(let rel):
            Button(action: {
                store.updater.downloadUpdate()
                store.showToast("正在下载 v\(rel.version)...")
            }) {
                HStack(spacing: 3.5) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 10))
                    Text("更新 v\(rel.version)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundColor(theme.onAccent)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(theme.accent)
                .cornerRadius(11)
            }
            .buttonStyle(.plain)
            .help("点击下载 v\(rel.version)，完成后可一键重启以更新")
        case .downloading(_, let progress):
            HStack(spacing: 4) {
                Text("\(Int(round(progress * 100)))%")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(theme.accent)
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(theme.accent.opacity(0.16))
            .cornerRadius(11)
        default:
            EmptyView()
        }
    }

    private var detailsToolbar: some View {
        HStack(spacing: 8) {
            Button(action: { store.closeModelDetails() }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.textSecondary)
                    .frame(width: 26, height: 24)
                    .background(theme.fill)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help("返回额度总览")

            // Active App Pill
            HStack(spacing: 5) {
                Circle()
                    .fill(theme.appColor("antigravity"))
                    .frame(width: 6, height: 6)
                Text("Antigravity")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(theme.textPrimary)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(theme.fillSelected)
            .cornerRadius(6)

            // Period Segmented Pill: 今日 | 7 天 | 30 天
            HStack(spacing: 1) {
                ForEach(UsageRange.allCases) { r in
                    let active = store.detailsRange == r
                    Button(action: {
                        withAnimation(.easeOut(duration: 0.16)) {
                            store.detailsRange = r
                        }
                    }) {
                        Text(r.label)
                            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? theme.textPrimary : theme.textSecondary)
                            .padding(.horizontal, 9)
                            .frame(height: 22)
                            .background(active ? theme.fillSelected : Color.clear)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(1)
            .background(theme.fill)
            .cornerRadius(6)

            Spacer()

            // Chart/Table Toggle (ModelChartButton)
            Button(action: {
                withAnimation(.easeOut(duration: 0.16)) {
                    store.detailsShowChart.toggle()
                }
            }) {
                Image(systemName: "chart.bar")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(store.detailsShowChart ? theme.textPrimary : theme.textTertiary)
                    .frame(width: 26, height: 24)
                    .background(store.detailsShowChart ? theme.fillSelected : Color.clear)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(store.detailsShowChart ? "显示明细" : "显示图表")

            Button(action: { store.refreshAntigravity(forcePrices: true); store.showToast("正在刷新用量与价格") }) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12.5))
                    .foregroundColor(store.isRefreshingAG ? theme.accent : theme.textTertiary)
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .help("刷新数据与模型价格")

            Button(action: { store.toggleSettings() }) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5))
                    .foregroundColor(theme.textTertiary)
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.top, 9)
        .padding(.bottom, 2)
        .frame(height: 38)
    }
}

// MARK: - 1. Antigravity Main Usage Page (usage.png 120/100 Replica)
struct AntigravityUsageView: View {
    @ObservedObject var store: AppStore
    @State private var hoverToday = false
    @State private var hoverWeek = false

    var theme: BrimTheme { store.currentTheme }
    var report: AntigravityReport { store.report }

    var body: some View {
        VStack(spacing: 0) {
            // Title Row: Antigravity [Pro]  ...  [Gemini | Claude]
            HStack(alignment: .center, spacing: 8) {
                if let img = store.antigravityIcon {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 19, height: 19)
                        .cornerRadius(4)
                }

                Text("Antigravity")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(theme.textPrimary)

                if !report.plan.isEmpty {
                    Text(report.plan)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(theme.textTertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(theme.outline, lineWidth: 1)
                        )
                }

                if report.liveQuota {
                    Circle()
                        .fill(theme.success.opacity(0.9))
                        .frame(width: 5, height: 5)
                        .help("\(report.source) · 已连接")
                }

                Spacer()

                // Segmented switcher between Gemini & Claude quota groups
                if report.groups.count > 1 {
                    HStack(spacing: 1) {
                        ForEach(Array(report.groups.enumerated()), id: \.element.id) { idx, g in
                            let active = idx == store.selectedQuotaGroupIndex
                            Button(action: {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    store.selectedQuotaGroupIndex = idx
                                }
                            }) {
                                Text(g.name)
                                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                                    .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                                    .padding(.horizontal, 10)
                                    .frame(height: 22)
                                    .background(active ? theme.fillSelected : Color.clear)
                                    .cornerRadius(5)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(1)
                    .background(theme.fill)
                    .cornerRadius(6)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 16)

            // Wide Side-by-Side Quota Blocks (Gemini 5 小时 / Gemini 每周)
            if let group = store.activeQuotaGroup, !group.quotas.isEmpty {
                HStack(spacing: 38) {
                    ForEach(group.quotas.prefix(2)) { q in
                        BrimQuotaBlockView(
                            quota: q,
                            showRemaining: store.settings.quotaShowRemaining,
                            theme: theme
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    store.cycleQuotaGroup()
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().scaleEffect(0.65)
                    Text(report.status)
                        .font(.system(size: 12.5))
                        .foregroundColor(theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }

            Spacer(minLength: 14)

            // Hairline Separator
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            // Side-by-side Inline Cost & Token Footer (TotalRow exact replica, flush edges)
            HStack(spacing: 0) {
                totalRow(
                    caption: "今日",
                    bucket: report.summaries.today,
                    hovered: $hoverToday,
                    range: .today
                )
                .padding(.leading, -8)
                Spacer()
                totalRow(
                    caption: "七日",
                    bucket: report.summaries.week,
                    hovered: $hoverWeek,
                    range: .week
                )
                .padding(.trailing, -8)
            }
            .padding(.top, 10)
            .padding(.bottom, 2)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func totalRow(caption: String, bucket: UsageSummaryBucket, hovered: Binding<Bool>, range: UsageRange) -> some View {
        Button(action: { store.openModelDetails(range: range) }) {
            HStack(spacing: 10) {
                Text(caption)
                    .font(.system(size: 13))
                    .foregroundColor(theme.textTertiary)
                Text(AppStore.formatTokens(bucket.total))
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundColor(theme.textSecondary)
                Text(AppStore.formatUSD(bucket.costUsd) + (bucket.unpriced > 0 ? " +" : ""))
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(theme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(theme.textTertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(hovered.wrappedValue ? theme.hover : Color.clear)
            .cornerRadius(7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in hovered.wrappedValue = h }
        .help("\(caption) \(AppStore.formatIntWithCommas(bucket.total)) tokens · \(AppStore.formatUSD(bucket.costUsd)) USD（点击查看模型明细）")
    }
}

/// Exact BrimDeck QuotaBlock + QuotaBar with even-pace marker line.
struct BrimQuotaBlockView: View {
    let quota: QuotaEntry
    let showRemaining: Bool
    let theme: BrimTheme

    private var shownValue: Double {
        showRemaining ? quota.remainingPercent : quota.usedPercent
    }

    private var fillRatio: Double {
        max(0, min(1, shownValue / 100.0))
    }

    private var paceRatio: Double? {
        guard let p = quota.pace else { return nil }
        return showRemaining ? (1.0 - p) : p
    }

    private var barColor: Color {
        AppStore.quotaColor(usedPercent: quota.usedPercent, theme: theme)
    }

    private var valueColor: Color {
        if quota.usedPercent >= 75 {
            return barColor
        }
        return theme.textPrimary
    }

    private var tooltipText: String {
        var lines: [String] = []
        lines.append("\(quota.label)")
        lines.append("已用 \(String(format: "%.1f", quota.usedPercent))% · 剩余 \(String(format: "%.1f", quota.remainingPercent))%")
        if !quota.resetClock.isEmpty {
            lines.append("重置时间：\(quota.resetClock)（\(quota.shortReset)）")
        }
        if let p = quota.pace {
            let evenVal = (showRemaining ? (1.0 - p) : p) * 100.0
            let word = showRemaining ? "此时应剩余" : "此时应已用"
            lines.append("匀速进度：\(word) \(String(format: "%.0f", evenVal))%")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Row 1: Period label & complementary percent
            HStack(alignment: .firstTextBaseline) {
                Text(quota.label)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(theme.textSecondary)
                Spacer()
                if quota.windowMinutes < 999999 {
                    let altVal = max(0, 100.0 - shownValue)
                    let alt = showRemaining
                        ? String(format: "已用 %.1f%%", altVal)
                        : String(format: "剩余 %.1f%%", altVal)
                    Text(alt)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(theme.textTertiary)
                }
            }

            // Row 2: Huge tabular percentage + suffix ... reset countdown
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(String(format: "%.1f%%", shownValue))
                        .font(.system(size: 31, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(valueColor)
                    Text(showRemaining ? "剩余" : "已用")
                        .font(.system(size: 12))
                        .foregroundColor(theme.textTertiary)
                }
                Spacer()
                if !quota.shortReset.isEmpty {
                    Text(quota.shortReset)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundColor(theme.textTertiary)
                        .help(quota.resetClock)
                }
            }

            // Row 3: Track + colored bar + vertical even-pace marker
            BrimQuotaBar(
                ratio: fillRatio,
                color: barColor,
                track: theme.track,
                pace: paceRatio,
                paceColor: theme.textPrimary
            )
            .frame(height: 6)
            .padding(.top, 2)
        }
        .help(tooltipText)
    }
}

struct BrimQuotaBar: View {
    let ratio: Double
    let color: Color
    let track: Color
    let pace: Double?
    let paceColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let r = max(0, min(1, ratio))
            let fillW = r > 0 ? max(h, w * CGFloat(r)) : 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                    .frame(width: w, height: h)

                if fillW > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: fillW, height: h)
                }

                if let p = pace {
                    let px = max(0, min(w - 2, w * CGFloat(max(0, min(1, p))) - 1))
                    Capsule()
                        .fill(paceColor.opacity(0.92))
                        .frame(width: 2, height: h + 6)
                        .offset(x: px)
                }
            }
            .frame(width: w, height: h)
        }
    }
}

// MARK: - 1B. Model Details Table & Trend Chart (details.png + UsageTrendGraph.cs)
struct ModelDetailsView: View {
    @ObservedObject var store: AppStore
    var theme: BrimTheme { store.currentTheme }

    var body: some View {
        if store.detailsShowChart {
            ModelTrendChartView(store: store)
                .padding(.horizontal, 22)
                .padding(.top, 6)
                .padding(.bottom, 14)
        } else {
            ModelTableView(store: store)
                .padding(.horizontal, 22)
                .padding(.top, 6)
                .padding(.bottom, 14)
        }
    }
}

struct ModelTableView: View {
    @ObservedObject var store: AppStore
    @State private var hoveredRow: String? = nil

    var theme: BrimTheme { store.currentTheme }
    var rows: [ModelUsageRow] { store.report.models.rows(for: store.detailsRange) }
    var summary: UsageSummaryBucket { store.report.summaries.bucket(for: store.detailsRange) }

    var body: some View {
        VStack(spacing: 0) {
            // Table Header
            HStack(spacing: 6) {
                Text("模型")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("输入")
                    .frame(width: 48, alignment: .trailing)
                Text("缓存写")
                    .frame(width: 44, alignment: .trailing)
                Text("缓存读")
                    .frame(width: 52, alignment: .trailing)
                Text("输出")
                    .frame(width: 46, alignment: .trailing)
                Text("合计")
                    .frame(width: 54, alignment: .trailing)
                Text("占比")
                    .frame(width: 42, alignment: .trailing)
                Text("费用 · USD")
                    .frame(width: 68, alignment: .trailing)
            }
            .font(.system(size: 10.5))
            .foregroundColor(theme.textTertiary)
            .padding(.horizontal, 6)
            .padding(.bottom, 7)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Rows
            if rows.isEmpty {
                VStack {
                    Text("所选时段暂无 Antigravity 用量记录")
                        .font(.system(size: 12))
                        .foregroundColor(theme.textTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                            if idx > 0 {
                                Rectangle().fill(theme.hairline.opacity(0.55)).frame(height: 1)
                            }
                            HStack(spacing: 6) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(theme.appColor("antigravity"))
                                        .frame(width: 6, height: 6)
                                    Text(row.model)
                                        .font(.system(size: 12))
                                        .foregroundColor(theme.textPrimary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text(AppStore.formatTokens(row.input))
                                    .frame(width: 48, alignment: .trailing)
                                    .foregroundColor(theme.textSecondary)
                                Text(AppStore.formatTokens(row.cacheWrite))
                                    .frame(width: 44, alignment: .trailing)
                                    .foregroundColor(theme.textSecondary)
                                Text(AppStore.formatTokens(row.cacheRead))
                                    .frame(width: 52, alignment: .trailing)
                                    .foregroundColor(theme.textSecondary)
                                Text(AppStore.formatTokens(row.output))
                                    .frame(width: 46, alignment: .trailing)
                                    .foregroundColor(theme.textSecondary)
                                Text(AppStore.formatTokens(row.total))
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 54, alignment: .trailing)
                                    .foregroundColor(theme.textPrimary)
                                Text(String(format: "%.1f%%", row.share))
                                    .frame(width: 42, alignment: .trailing)
                                    .foregroundColor(theme.textSecondary)
                                Text(AppStore.formatUSD(row.costUsd) + (row.unpriced > 0 ? " +" : ""))
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 68, alignment: .trailing)
                                    .foregroundColor(theme.textPrimary)
                            }
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .frame(height: 29)
                            .background(hoveredRow == row.id ? theme.hover : Color.clear)
                            .cornerRadius(5)
                            .onHover { h in hoveredRow = h ? row.id : nil }
                            .help(priceTooltip(for: row))
                        }
                    }
                }
            }

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Total Row
            HStack(spacing: 6) {
                Text("合计 · \(store.detailsRange.label) · \(rows.count) 项")
                    .font(.system(size: 11.5))
                    .foregroundColor(theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(AppStore.formatTokens(summary.input))
                    .frame(width: 48, alignment: .trailing)
                Text(AppStore.formatTokens(summary.cacheWrite))
                    .frame(width: 44, alignment: .trailing)
                Text(AppStore.formatTokens(summary.cacheRead))
                    .frame(width: 52, alignment: .trailing)
                Text(AppStore.formatTokens(summary.output))
                    .frame(width: 46, alignment: .trailing)
                Text(AppStore.formatTokens(summary.total))
                    .frame(width: 54, alignment: .trailing)
                Text("100%")
                    .frame(width: 42, alignment: .trailing)
                Text(AppStore.formatUSD(summary.costUsd) + (summary.unpriced > 0 ? " +" : ""))
                    .frame(width: 68, alignment: .trailing)
            }
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundColor(theme.textPrimary)
            .padding(.horizontal, 6)
            .padding(.top, 8)
        }
    }

    private func priceTooltip(for row: ModelUsageRow) -> String {
        var lines = ["\(row.model) (\(row.priceModel))"]
        if let pin = row.priceInM, let pout = row.priceOutM {
            var pr = String(format: "输入 $%.2f / 输出 $%.2f", pin, pout)
            if let cr = row.priceCacheReadM, cr > 0 {
                pr += String(format: " / 缓存读 $%.3f", cr)
            }
            lines.append(pr + " (USD / 百万 Token)")
        } else {
            lines.append("暂未匹配单价")
        }
        return lines.joined(separator: "\n")
    }
}

struct ModelTrendChartView: View {
    @ObservedObject var store: AppStore
    @State private var hoveredIdx: Int? = nil

    var theme: BrimTheme { store.currentTheme }
    var points: [TrendPoint] { store.report.trends.points(for: store.detailsRange) }
    var summary: UsageSummaryBucket { store.report.summaries.bucket(for: store.detailsRange) }

    private var maxVal: Double {
        let vals = points.map { store.trendShowCost ? $0.costUsd : Double($0.tokens) }
        return max(vals.max() ?? 0, 0.001)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top Summary & Cost/Token Toggle
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let idx = hoveredIdx, idx >= 0, idx < points.count {
                        let pt = points[idx]
                        HStack(spacing: 8) {
                            Text(pt.fullLabel)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(theme.textSecondary)
                            Text(AppStore.formatUSD(pt.costUsd))
                                .font(.system(size: 18, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(theme.textPrimary)
                            Text("\(AppStore.formatTokens(pt.tokens)) tokens")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundColor(theme.textTertiary)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(store.detailsRange.label)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(theme.textSecondary)
                            Text(AppStore.formatUSD(summary.costUsd))
                                .font(.system(size: 20, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(theme.textPrimary)
                            Text("\(AppStore.formatTokens(summary.total)) tokens")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundColor(theme.textTertiary)
                        }
                    }
                }

                Spacer()

                HStack(spacing: 1) {
                    chartToggleButton("费用 · USD", isCost: true)
                    chartToggleButton("Token", isCost: false)
                }
                .padding(1)
                .background(theme.fill)
                .cornerRadius(6)
            }

            // Rounded Bar Chart with sleek capped bar widths, hairlines & floating USD labels
            GeometryReader { geo in
                let count = max(1, points.count)
                let slotW = geo.size.width / CGFloat(count)
                let barW = min(count > 12 ? 12 : 34, max(4, slotW * (count > 12 ? 0.68 : 0.48)))
                let labelReserve: CGFloat = count <= 10 ? 18 : 6
                let chartH = max(20, geo.size.height - 22 - labelReserve)

                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        // Subtle horizontal guide lines
                        VStack {
                            Rectangle().fill(theme.hairline.opacity(0.6)).frame(height: 0.5)
                            Spacer()
                            Rectangle().fill(theme.hairline.opacity(0.6)).frame(height: 0.5)
                            Spacer()
                            Rectangle().fill(theme.hairline).frame(height: 1)
                        }
                        .frame(height: chartH)

                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(Array(points.enumerated()), id: \.element.id) { idx, pt in
                                let val = store.trendShowCost ? pt.costUsd : Double(pt.tokens)
                                let h: CGFloat = val > 0 ? max(4, chartH * CGFloat(val / maxVal)) : 2
                                let faded = hoveredIdx != nil && hoveredIdx != idx
                                let barColor = theme.appColor("antigravity")

                                VStack(spacing: 4) {
                                    Spacer(minLength: 0)
                                    if count <= 10 && val > 0 {
                                        Text(store.trendShowCost ? AppStore.formatUSD(pt.costUsd) : AppStore.formatTokens(pt.tokens))
                                            .font(.system(size: 10, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundColor(theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    RoundedRectangle(cornerRadius: min(5, barW / 2))
                                        .fill(val > 0 ? barColor : theme.track.opacity(0.45))
                                        .frame(width: barW, height: h)
                                        .opacity(faded ? 0.4 : 1.0)
                                }
                                .frame(width: slotW, height: chartH + labelReserve)
                                .contentShape(Rectangle())
                                .onHover { inside in
                                    hoveredIdx = inside ? idx : (hoveredIdx == idx ? nil : hoveredIdx)
                                }
                                .help("\(pt.fullLabel)\n\(AppStore.formatUSD(pt.costUsd)) · \(AppStore.formatIntWithCommas(pt.tokens)) tokens")
                            }
                        }
                    }

                    // Axis Labels
                    HStack(spacing: 0) {
                        ForEach(Array(points.enumerated()), id: \.element.id) { idx, pt in
                            let step = count > 18 ? 6 : (count > 8 ? 3 : 1)
                            let show = (idx == count - 1) || (idx % step == 0 && (count - 1 - idx) >= step / 2 + 1)
                            Text(show ? pt.label : "")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundColor(theme.textTertiary)
                                .lineLimit(1)
                                .frame(width: slotW)
                        }
                    }
                    .frame(height: 16)
                }
            }

            HStack {
                Text(store.detailsRange == .today ? "按小时统计（今日 00:00–23:00）" : "按日统计 · OpenRouter 实时 USD 单价")
                    .font(.system(size: 10))
                    .foregroundColor(theme.textTertiary)
                Spacer()
                Text("共 \(summary.sessions) 个会话")
                    .font(.system(size: 10))
                    .foregroundColor(theme.textTertiary)
            }
        }
    }

    private func chartToggleButton(_ title: String, isCost: Bool) -> some View {
        let active = store.trendShowCost == isCost
        return Button(action: {
            withAnimation(.easeOut(duration: 0.15)) {
                store.trendShowCost = isCost
            }
        }) {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(active ? theme.fillSelected : Color.clear)
                .cornerRadius(5)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2. Music Tab (music.png clean replica)
struct MusicTabView: View {
    @ObservedObject var store: AppStore
    var theme: BrimTheme { store.currentTheme }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            HStack(spacing: 24) {
                // Left: Album art + track info
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18)
                            .fill(
                                LinearGradient(
                                    colors: [theme.appColor("antigravity").opacity(0.35), theme.accent.opacity(0.20)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.outline, lineWidth: 1))
                        if store.music.playing {
                            EqualizerBars(color: theme.textPrimary, count: 5, height: 34)
                        } else {
                            Image(systemName: "music.note")
                                .font(.system(size: 32, weight: .light))
                                .foregroundColor(theme.textSecondary)
                        }
                    }
                    .frame(width: 92, height: 92)

                    VStack(spacing: 3) {
                        Text(store.music.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.textPrimary)
                            .lineLimit(1)
                        Text(store.music.artist)
                            .font(.system(size: 12))
                            .foregroundColor(theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(width: 240)

                Rectangle().fill(theme.hairline).frame(width: 1, height: 146)

                // Right: Live status + Quick Launch Players
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(store.music.app.isEmpty ? "音乐控制" : store.music.app)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.accent.opacity(0.14))
                            .cornerRadius(6)
                        Spacer()
                        if store.music.playing {
                            EqualizerBars(color: theme.accent, count: 5, height: 14)
                        } else {
                            Text("未播放")
                                .font(.system(size: 10.5))
                                .foregroundColor(theme.textTertiary)
                        }
                    }

                    Text(store.music.available ? "已连接本地播放器，可直接切歌与暂停。" : "打开 Apple Music 或网易云音乐后，灵动岛会自动同步曲目并在收起态显示动态律动。")
                        .font(.system(size: 12))
                        .foregroundColor(theme.textSecondary)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)

                    HStack(spacing: 10) {
                        Button(action: { store.openMusicApp("NeteaseMusic") }) {
                            Label("网易云音乐", systemImage: "music.note.list")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(theme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.fill)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)

                        Button(action: { store.openMusicApp("Music") }) {
                            Label("Apple Music", systemImage: "play.circle")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(theme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.fill)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 14)

            // Thin Progress Track
            Capsule()
                .fill(theme.track)
                .frame(height: 3.5)
                .overlay(alignment: .leading) {
                    if store.music.playing {
                        GeometryReader { geo in
                            Capsule()
                                .fill(theme.accent)
                                .frame(width: geo.size.width * 0.36, height: 3.5)
                        }
                    }
                }
                .padding(.horizontal, 32)

            // Centered Playback Transport Controls
            HStack(spacing: 42) {
                Button(action: { store.controlMusic("prev") }) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 18))
                        .foregroundColor(theme.textPrimary)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)

                Button(action: { store.controlMusic("playpause") }) {
                    Image(systemName: store.music.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 20))
                        .foregroundColor(theme.surface)
                        .frame(width: 52, height: 38)
                        .background(theme.textPrimary)
                        .cornerRadius(19)
                }
                .buttonStyle(.plain)

                Button(action: { store.controlMusic("next") }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18))
                        .foregroundColor(theme.textPrimary)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 18)
            .padding(.bottom, 22)
        }
    }
}

// MARK: - 3. System Monitor Tab (monitor.png replica: per-core bars + sparklines + app icons)
struct MonitorTabView: View {
    @ObservedObject var store: AppStore
    var theme: BrimTheme { store.currentTheme }

    private var processes: [TopProcess] {
        store.processSort == .cpu ? store.stats.topProcessesByCPU : store.stats.topProcessesByMem
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            // Left: Hardware Gauges, Per-Core CPU Bars & Sparklines
            VStack(alignment: .leading, spacing: 14) {
                // CPU Header + Sparkline
                HStack(spacing: 10) {
                    ZStack {
                        NestedQuotaRingsView(
                            shares: [store.stats.cpuPercent],
                            color: theme.accent,
                            track: theme.ringTrack,
                            size: 24,
                            thickness: 2.8,
                            gap: 0
                        )
                        Text("C")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(theme.textPrimary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(Int(round(store.stats.cpuPercent)))")
                            .font(.system(size: 22, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(theme.textPrimary)
                        Text("%")
                            .font(.system(size: 11))
                            .foregroundColor(theme.textTertiary)
                    }
                    SparklineView(values: store.stats.cpuHistory, color: theme.accent, floorMax: 100)
                        .frame(height: 22)
                }

                // Per-core Vertical Bars with Peak Hold Ticks
                if !store.stats.coreLoads.isEmpty {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(Array(store.stats.coreLoads.enumerated()), id: \.offset) { idx, load in
                            let peak = idx < store.stats.corePeaks.count ? store.stats.corePeaks[idx] : load
                            let barColor = idx < 4 ? theme.accent : Color(nsColor: BrimTheme.nsColor(from: "#5CE1E6"))
                            GeometryReader { geo in
                                let h = geo.size.height
                                let fh = max(4, h * CGFloat(max(0, min(100, load)) / 100.0))
                                let py = max(2, h - h * CGFloat(max(0, min(100, peak)) / 100.0))
                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(theme.fill)
                                        .frame(height: h)
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(barColor)
                                        .frame(height: fh)
                                    Capsule()
                                        .fill(theme.textPrimary.opacity(0.65))
                                        .frame(height: 1.5)
                                        .padding(.horizontal, 4)
                                        .offset(y: -(h - py))
                                }
                            }
                            .frame(height: 62)
                        }
                    }
                }

                // Memory Row
                HStack(spacing: 10) {
                    ZStack {
                        NestedQuotaRingsView(
                            shares: [store.stats.memPercent],
                            color: Color(nsColor: BrimTheme.nsColor(from: "#5CE1E6")),
                            track: theme.ringTrack,
                            size: 20,
                            thickness: 2.5,
                            gap: 0
                        )
                        Text("M")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(theme.textPrimary)
                    }
                    Text(String(format: "%.1f / %.0f GB", store.stats.memUsedGB, store.stats.memTotalGB))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundColor(theme.textPrimary)
                        .frame(width: 92, alignment: .leading)
                    BrimQuotaBar(
                        ratio: store.stats.memPercent / 100.0,
                        color: Color(nsColor: BrimTheme.nsColor(from: "#5CE1E6")),
                        track: theme.track,
                        pace: nil,
                        paceColor: theme.textPrimary
                    )
                    .frame(height: 5)
                }

                // Network Sparklines Row
                HStack(spacing: 14) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(theme.accent)
                        Text(fmtSpeed(store.stats.netDownKBps))
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundColor(theme.textPrimary)
                            .frame(width: 62, alignment: .leading)
                        SparklineView(values: store.stats.netDownHistory, color: theme.accent, floorMax: 20)
                            .frame(height: 18)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(theme.success)
                        Text(fmtSpeed(store.stats.netUpKBps))
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundColor(theme.textPrimary)
                            .frame(width: 62, alignment: .leading)
                        SparklineView(values: store.stats.netUpHistory, color: theme.success, floorMax: 20)
                            .frame(height: 18)
                    }
                }

                // Disk + Battery Row
                HStack(spacing: 12) {
                    Text("SSD")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(theme.outline, lineWidth: 1))
                    BrimQuotaBar(
                        ratio: store.stats.diskPercent / 100.0,
                        color: theme.appColor("dsh"),
                        track: theme.track,
                        pace: nil,
                        paceColor: theme.textPrimary
                    )
                    .frame(height: 5)
                    Text("\(Int(round(store.stats.diskPercent)))%")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(theme.textSecondary)

                    if let bat = store.stats.batteryPercent {
                        HStack(spacing: 4) {
                            Image(systemName: store.stats.batteryCharging ? "battery.100.bolt" : "battery.75")
                                .font(.system(size: 12))
                                .foregroundColor(store.stats.batteryCharging ? theme.success : theme.accent)
                            Text("\(bat)%")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundColor(theme.textPrimary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            Rectangle().fill(theme.hairline).frame(width: 1)

            // Right: Top Processes with real macOS app icons
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Spacer()
                    HStack(spacing: 1) {
                        ForEach(ProcessSortMode.allCases) { m in
                            let active = store.processSort == m
                            Button(action: { store.processSort = m }) {
                                Text(m.rawValue)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                                    .padding(.horizontal, 9)
                                    .frame(height: 20)
                                    .background(active ? theme.fillSelected : Color.clear)
                                    .cornerRadius(5)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(1)
                    .background(theme.fill)
                    .cornerRadius(6)
                }

                VStack(spacing: 7) {
                    ForEach(processes) { p in
                        HStack(spacing: 8) {
                            if let icon = p.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 16, height: 16)
                            } else {
                                Image(systemName: "app.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.textTertiary)
                                    .frame(width: 16, height: 16)
                            }
                            Text(p.name)
                                .font(.system(size: 11.5))
                                .foregroundColor(theme.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(String(format: "%.1f%%", p.cpu))
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundColor(store.processSort == .cpu ? theme.textPrimary : theme.textSecondary)
                                .frame(width: 44, alignment: .trailing)
                            Text(fmtMem(p.memMB))
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundColor(store.processSort == .memory ? theme.textPrimary : theme.textSecondary)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 274)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private func fmtSpeed(_ kbps: Double) -> String {
        if kbps >= 1024 { return String(format: "%.1f MB/s", kbps / 1024.0) }
        return String(format: "%.0f KB/s", max(0, kbps))
    }

    private func fmtMem(_ mb: Double) -> String {
        if mb >= 1024 { return String(format: "%.1fG", mb / 1024.0) }
        return String(format: "%.0fM", mb)
    }
}

struct SparklineView: View {
    let values: [Double]
    let color: Color
    let floorMax: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = values.isEmpty ? [0.0, 0.0] : (values.count == 1 ? [values[0], values[0]] : values)
            let mx = max(floorMax, pts.max() ?? 1)

            Path { p in
                for (i, v) in pts.enumerated() {
                    let x = w * CGFloat(i) / CGFloat(max(1, pts.count - 1))
                    let y = h - (h - 2) * CGFloat(max(0, min(1, v / mx))) - 1
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - 4-8 Tabs live in ExtraTabViews.swift (Clipboard, Devices, Weather, Notices, Planner)

struct BrimSwitch: View {
    let title: String
    @Binding var isOn: Bool
    let theme: BrimTheme

    var body: some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.16)) {
                isOn.toggle()
            }
        }) {
            HStack(spacing: 7) {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? theme.accent : theme.track)
                        .frame(width: 28, height: 16)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .padding(2)
                }
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundColor(theme.textPrimary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 7. Settings View (Opened via Gear Icon)
struct SettingsTabView: View {
    @ObservedObject var store: AppStore
    let onQuit: () -> Void
    var theme: BrimTheme { store.currentTheme }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Row 1: Compact Style & Ring Style
                HStack(spacing: 32) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("收起形态")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(theme.textSecondary)
                        HStack(spacing: 6) {
                            ForEach(CompactStyle.allCases) { s in
                                let active = store.settings.compactStyle == s
                                Button(action: { store.setCompactStyle(s) }) {
                                    Text(s.label)
                                        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                        .foregroundColor(active ? theme.onAccent : theme.textPrimary)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 5)
                                        .background(active ? theme.accent : theme.fill)
                                        .cornerRadius(7)
                                }.buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("配额环样式")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(theme.textSecondary)
                        HStack(spacing: 6) {
                            ForEach(RingStyle.allCases) { rs in
                                let active = store.settings.ringStyle == rs
                                Button(action: { store.settings.ringStyle = rs; store.saveSettings() }) {
                                    Text(rs.label)
                                        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                        .foregroundColor(active ? theme.onAccent : theme.textPrimary)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 5)
                                        .background(active ? theme.accent : theme.fill)
                                        .cornerRadius(7)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    Spacer()
                }

                // Row 2: Sleek Custom Pill Switches
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 24) {
                        BrimSwitch(title: "显示剩余百分比（默认已用）", isOn: Binding(
                            get: { store.settings.quotaShowRemaining },
                            set: { store.settings.quotaShowRemaining = $0; store.saveSettings() }
                        ), theme: theme)
                        BrimSwitch(title: "收起时显示今日 USD", isOn: Binding(
                            get: { store.settings.showCompactCost },
                            set: { store.settings.showCompactCost = $0; store.saveSettings() }
                        ), theme: theme)
                    }
                    HStack(spacing: 24) {
                        BrimSwitch(title: "悬停自动展开", isOn: Binding(
                            get: { store.settings.hoverToExpand },
                            set: { store.settings.hoverToExpand = $0; store.saveSettings() }
                        ), theme: theme)
                        BrimSwitch(title: "收起时显示时间", isOn: Binding(
                            get: { store.settings.showClock },
                            set: { store.settings.showClock = $0; store.saveSettings() }
                        ), theme: theme)
                        BrimSwitch(title: "开机自启", isOn: Binding(
                            get: { store.settings.launchAtLogin },
                            set: { store.setLaunchAtLogin($0) }
                        ), theme: theme)
                    }
                }

                Rectangle().fill(theme.hairline).frame(height: 1)

                // Row 3: Official Themes (11) — 4-column grid so full names never truncate
                VStack(alignment: .leading, spacing: 5) {
                    Text("官方主题（\(store.themes.count) 套原版配色）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(theme.textSecondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 6)], spacing: 5) {
                        ForEach(store.themes) { t in
                            let active = store.settings.themeId == t.id
                            Button(action: { store.setTheme(t.id) }) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(t.surface)
                                        .overlay(Circle().stroke(t.accent, lineWidth: 2))
                                        .frame(width: 11, height: 11)
                                    Text(t.name)
                                        .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                        .foregroundColor(theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(active ? theme.fillSelected : theme.fill)
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? theme.accent : theme.hairline, lineWidth: 1))
                                .cornerRadius(7)
                            }.buttonStyle(.plain)
                        }
                    }
                }

                Rectangle().fill(theme.hairline).frame(height: 1)

                // Row 4: Software Update Card ("Restart to update")
                updateCard

                HStack {
                    Text("BrimDeck macOS 轻量版 v\(store.updater.currentVersion) · 9 大功能原版复刻")
                        .font(.system(size: 10))
                        .foregroundColor(theme.textTertiary)
                    Spacer()
                    Button(action: { store.updater.openReleasesPage() }) {
                        Text("GitHub Releases")
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.accent)
                    }.buttonStyle(.plain)
                    Button(action: onQuit) {
                        Text("退出 BrimDeck")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.danger)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(theme.danger.opacity(0.14))
                            .cornerRadius(7)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(updateTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.textPrimary)
                    Text(updateSubtitle)
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textSecondary)
                        .lineLimit(2)
                }
                Spacer()
                updateActionButton
            }
            if case .downloading(_, let p) = store.updater.stage {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.track).frame(height: 4)
                        Capsule().fill(theme.accent).frame(width: max(4, geo.size.width * CGFloat(p)), height: 4)
                    }
                }
                .frame(height: 4)
            }
            HStack {
                BrimSwitch(title: "自动检查 GitHub 更新", isOn: Binding(
                    get: { store.settings.autoCheckUpdates },
                    set: { store.setAutoCheckUpdates($0) }
                ), theme: theme)
                Spacer()
                if case .available = store.updater.stage {
                    Button("跳过此版本") { store.updater.skipCurrentRelease() }
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textTertiary)
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(9)
        .background(theme.fill.opacity(0.7))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(store.updater.stage.isReadyToRestart ? theme.success.opacity(0.6) : theme.hairline, lineWidth: 1))
        .cornerRadius(10)
    }

    private var updateTitle: String {
        switch store.updater.stage {
        case .idle: return "软件更新"
        case .checking: return "正在检查更新..."
        case .upToDate: return "已是最新版本（v\(store.updater.effectiveVersion)）"
        case .available(let rel): return "发现新版本 BrimDeck v\(rel.version)"
        case .downloading(let rel, let p): return "正在下载 v\(rel.version)（\(Int(round(p * 100)))%）"
        case .readyToRestart(let rel, _): return "v\(rel.version) 已准备就绪 · 重启以更新"
        case .installing: return "正在重启并安装更新..."
        case .failed: return "更新检查提示"
        }
    }

    private var updateSubtitle: String {
        switch store.updater.stage {
        case .idle: return "当前版本 v\(store.updater.effectiveVersion) · 检测到新版本后可一键重启以更新"
        case .checking: return "正在连接 GitHub Releases 获取最新版本信息..."
        case .upToDate: return "当前已运行最新轻量版，所有设置与本地数据均保留。"
        case .available(let rel):
            let mb = rel.zipSize > 0 ? String(format: " · %.1f MB", Double(rel.zipSize) / 1_048_576.0) : ""
            return "v\(store.updater.effectiveVersion) → v\(rel.version)\(mb)"
        case .downloading: return "下载完成后将自动校验 SHA-256 摘要并解压就绪。"
        case .readyToRestart(let rel, _): return "v\(store.updater.effectiveVersion) → v\(rel.version) · 点击右侧按钮自动替换并重新打开，现有设置完整保留。"
        case .installing: return "正在退出旧版本并启动新版 BrimDeck..."
        case .failed(let msg): return msg
        }
    }

    @ViewBuilder
    private var updateActionButton: some View {
        switch store.updater.stage {
        case .readyToRestart:
            Button(action: { store.updater.restartToUpdate() }) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .bold))
                    Text("重启以更新").font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(Color.black.opacity(0.88))
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(theme.success)
                .cornerRadius(7)
            }
            .buttonStyle(.plain)
        case .available:
            Button("下载更新") { store.updater.downloadUpdate() }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(theme.onAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(theme.accent)
                .cornerRadius(7)
                .buttonStyle(.plain)
        case .downloading:
            Button("取消") { store.updater.cancelDownload() }
                .font(.system(size: 11))
                .foregroundColor(theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.fillSelected)
                .cornerRadius(7)
                .buttonStyle(.plain)
        case .checking, .installing:
            Text("处理中...")
                .font(.system(size: 10.5))
                .foregroundColor(theme.textTertiary)
        default:
            Button("检查更新") { store.updater.checkForUpdates(userInitiated: true) }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(theme.fillSelected)
                .cornerRadius(7)
                .buttonStyle(.plain)
        }
    }
}
