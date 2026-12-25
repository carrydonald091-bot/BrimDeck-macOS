import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Dark-Safe Reusable Inputs (Zero White Box on macOS 13)

struct BrimTextField: View {
    let placeholder: String
    @Binding var text: String
    let theme: BrimTheme
    var fontSize: CGFloat = 11.5
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: fontSize))
                    .foregroundColor(theme.textTertiary.opacity(0.95))
                    .lineLimit(1)
                    .allowsHitTesting(false)
            }
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: fontSize))
                .foregroundColor(theme.textPrimary)
                .onSubmit { onSubmit?() }
        }
    }
}

struct BrimTextEditor: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let textColor: NSColor
    let placeholderColor: NSColor
    let accentColor: NSColor
    let fontSize: CGFloat

    init(
        text: Binding<String>,
        placeholder: String = "",
        textColor: NSColor,
        placeholderColor: NSColor,
        accentColor: NSColor,
        fontSize: CGFloat = 12
    ) {
        self._text = text
        self.placeholder = placeholder
        self.textColor = textColor
        self.placeholderColor = placeholderColor
        self.accentColor = accentColor
        self.fontSize = fontSize
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.backgroundColor = .clear
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        let tv = NSTextView()
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isEditable = true
        tv.isSelectable = true
        tv.font = NSFont.systemFont(ofSize: fontSize)
        tv.textColor = textColor
        tv.insertionPointColor = accentColor
        tv.textContainerInset = NSSize(width: 6, height: 8)
        tv.string = text
        tv.delegate = context.coordinator

        scroll.documentView = tv
        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NSTextView else { return }
        if tv.string != text {
            let selected = tv.selectedRange()
            tv.string = text
            let len = (text as NSString).length
            if selected.location <= len {
                tv.setSelectedRange(NSRange(location: min(selected.location, len), length: 0))
            }
        }
        tv.textColor = textColor
        tv.insertionPointColor = accentColor
        tv.font = NSFont.systemFont(ofSize: fontSize)
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: BrimTextEditor
        weak var textView: NSTextView?

        init(_ parent: BrimTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let val = tv.string
            if parent.text != val {
                parent.text = val
            }
        }
    }
}

struct BrimNoteEditorContainer: View {
    @Binding var text: String
    let placeholder: String
    let theme: BrimTheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 12))
                    .foregroundColor(theme.textTertiary.opacity(0.9))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
            BrimTextEditor(
                text: $text,
                placeholder: placeholder,
                textColor: NSColor(theme.textPrimary),
                placeholderColor: NSColor(theme.textTertiary),
                accentColor: NSColor(theme.accent),
                fontSize: 12
            )
        }
        .background(theme.input)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.outline, lineWidth: 0.9))
        .cornerRadius(10)
    }
}

// MARK: - 4. Clipboard & File Shelf Tab (clipboard.png replica)

struct ClipboardShelfTabView: View {
    @ObservedObject var store: AppStore
    @State private var isDropTargeted = false
    @State private var filter: ClipboardFilter = .all
    var theme: BrimTheme { store.currentTheme }

    private var filteredClipboard: [ClipboardItem] {
        if filter == .all { return store.clipboardItems }
        return store.clipboardItems.filter { $0.kind == filter }
    }

    var body: some View {
        HStack(spacing: 16) {
            // Left: Clipboard History
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("剪贴板")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(theme.textPrimary)
                    Rectangle().fill(theme.hairline).frame(width: 1, height: 12)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(ClipboardFilter.allCases) { f in
                                let active = filter == f
                                Button(action: { filter = f }) {
                                    Text(f.rawValue)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                                        .overlay(alignment: .bottom) {
                                            if active {
                                                Rectangle().fill(theme.accent).frame(height: 1.5).offset(y: 3)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Spacer(minLength: 2)
                    if !store.clipboardItems.isEmpty {
                        Button(action: { store.clearClipboardHistory() }) {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundColor(theme.textTertiary)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .help("清空剪贴板历史")
                    }
                }

                if filteredClipboard.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 20))
                            .foregroundColor(theme.textTertiary.opacity(0.65))
                        Text(store.clipboardItems.isEmpty ? "复制文字、链接、代码、色值或图片后自动记录" : "当前筛选下暂无记录")
                            .font(.system(size: 11))
                            .foregroundColor(theme.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(filteredClipboard) { item in
                                Button(action: { store.copyClipboardItem(item) }) {
                                    clipboardRow(item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(theme.hairline).frame(width: 1)

            // Right: File Transfer Shelf
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("文件中转")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(theme.textPrimary)
                    if !store.shelfFiles.isEmpty {
                        Text("\(store.shelfFiles.count)")
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundColor(theme.textTertiary)
                    }
                    Spacer()
                    Button(action: { store.pickShelfFiles() }) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 22, height: 22)
                            .background(theme.fill)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help("添加暂存文件")
                }

                if store.shelfFiles.isEmpty {
                    VStack(spacing: 7) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 22))
                            .foregroundColor(isDropTargeted ? theme.accent : theme.textTertiary.opacity(0.7))
                        Text("拖入文件到此处暂存，或点击 + 添加")
                            .font(.system(size: 11))
                            .foregroundColor(theme.textTertiary)
                        Text("仅保存文件路径，不占用额外磁盘空间")
                            .font(.system(size: 10))
                            .foregroundColor(theme.textTertiary.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(isDropTargeted ? theme.accent.opacity(0.10) : theme.fill.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isDropTargeted ? theme.accent : theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    )
                    .cornerRadius(10)
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(store.shelfFiles) { f in
                                HStack(spacing: 9) {
                                    Image(nsImage: f.fileIcon)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 24)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(f.name)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundColor(f.exists ? theme.textPrimary : theme.danger)
                                            .lineLimit(1)
                                        Text("\(f.fileSizeText) · \(f.modifiedDateText)")
                                            .font(.system(size: 10))
                                            .monospacedDigit()
                                            .foregroundColor(theme.textTertiary)
                                    }
                                    Spacer(minLength: 4)
                                    Button(action: { store.copyShelfPath(f) }) {
                                        Image(systemName: "doc.on.doc").font(.system(size: 10)).foregroundColor(theme.textSecondary)
                                    }.buttonStyle(.plain).help("复制路径")
                                    Button(action: { store.revealShelfFile(f) }) {
                                        Image(systemName: "folder").font(.system(size: 10)).foregroundColor(theme.textSecondary)
                                    }.buttonStyle(.plain).help("在 Finder 中显示")
                                    Button(action: { store.removeShelfFile(f) }) {
                                        Image(systemName: "xmark").font(.system(size: 10)).foregroundColor(theme.textTertiary)
                                    }.buttonStyle(.plain).help("移除")
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .background(theme.fill.opacity(0.45))
                                .cornerRadius(8)
                            }
                        }
                    }
                }
            }
            .frame(width: 252)
            .frame(maxHeight: .infinity)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                for provider in providers {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                        if let d = data as? Data, let url = URL(dataRepresentation: d, relativeTo: nil) {
                            DispatchQueue.main.async { store.addShelfURL(url) }
                        } else if let url = data as? URL {
                            DispatchQueue.main.async { store.addShelfURL(url) }
                        }
                    }
                }
                return true
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private func clipboardRow(_ item: ClipboardItem) -> some View {
        HStack(spacing: 8) {
            if let img = item.image {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 34, height: 22)
                    .clipped()
                    .cornerRadius(4)
                Text("图片 \(Int(img.size.width))×\(Int(img.size.height))")
                    .font(.system(size: 11.5))
                    .foregroundColor(theme.textSecondary)
                    .lineLimit(1)
            } else if let hex = item.detectedColorHex {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: BrimTheme.nsColor(from: hex)))
                    .frame(width: 14, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(theme.outline, lineWidth: 0.6))
                Text(hex)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.textPrimary)
            } else if item.isURL {
                Text(item.previewText.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))
                    .font(.system(size: 11.5))
                    .foregroundColor(theme.accent)
                    .lineLimit(1)
            } else if item.isCode {
                Text(item.previewText.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.textPrimary)
                    .lineLimit(1)
            } else {
                HStack(spacing: 4) {
                    Text(item.previewText.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11.5))
                        .foregroundColor(theme.textPrimary)
                        .lineLimit(1)
                    if item.extraLineCount > 0 {
                        Text("+\(item.extraLineCount) 行")
                            .font(.system(size: 9.5))
                            .foregroundColor(theme.textTertiary)
                            .fixedSize()
                    }
                }
            }
            Spacer(minLength: 4)
            Text(item.relativeTimeText)
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundColor(theme.textTertiary)
                .fixedSize()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6.5)
        .background(Color.clear)
        .contentShape(Rectangle())
    }
}

// MARK: - 5. Device Batteries Tab (devices.png exact replica)

struct DevicesTabView: View {
    @ObservedObject var store: AppStore
    var theme: BrimTheme { store.currentTheme }

    var body: some View {
        let devices = store.devicesReport.devices
        Group {
            if devices.isEmpty {
                VStack(spacing: 10) {
                    HStack(spacing: 18) {
                        ForEach(["computermouse.fill", "keyboard.fill", "headphones", "airpodspro", "gamecontroller.fill"], id: \.self) { sym in
                            Image(systemName: sym)
                                .font(.system(size: 20))
                                .foregroundColor(theme.textTertiary.opacity(0.6))
                        }
                    }
                    Text("暂未检测到可读取电量的设备")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.textPrimary)
                    Text("连接蓝牙耳机、AirPods、鼠标、键盘或手柄后将自动显示")
                        .font(.system(size: 11))
                        .foregroundColor(theme.textTertiary)
                    Button(action: { store.refreshDevices() }) {
                        Label(store.isRefreshingDevices ? "扫描中..." : "重新扫描", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.onAccent)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(theme.accent)
                            .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if devices.count == 1, let only = devices.first {
                // Single device (e.g. MacBook built-in battery): balanced 2-column telemetry layout
                HStack(spacing: 24) {
                    DeviceRingCard(device: only, theme: theme, ringSize: 78)
                        .frame(width: 210)

                    Rectangle().fill(theme.hairline).frame(width: 1).padding(.vertical, 10)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("设备状态")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(theme.textPrimary)
                            Spacer()
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(store.devicesReport.bluetoothOn ? theme.success : theme.textTertiary)
                                    .frame(width: 6, height: 6)
                                Text(store.devicesReport.bluetoothOn ? "蓝牙已开启" : "蓝牙未开启")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(theme.textSecondary)
                            }
                            Button(action: { store.refreshDevices() }) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 11))
                                    .foregroundColor(store.isRefreshingDevices ? theme.accent : theme.textTertiary)
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                        }

                        if let sub = only.subDetail, !sub.isEmpty {
                            let parts = sub.components(separatedBy: " · ")
                            HStack(spacing: 10) {
                                ForEach(parts, id: \.self) { p in
                                    Text(p)
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundColor(theme.textPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(theme.fill)
                                        .cornerRadius(8)
                                }
                            }
                        }

                        Rectangle().fill(theme.hairline).frame(height: 1)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 14) {
                                ForEach([
                                    ("computermouse.fill", "鼠标"),
                                    ("keyboard.fill", "键盘"),
                                    ("headphones", "耳机"),
                                    ("airpodspro", "AirPods"),
                                    ("gamecontroller.fill", "手柄")
                                ], id: \.0) { sym, lbl in
                                    VStack(spacing: 3) {
                                        Image(systemName: sym)
                                            .font(.system(size: 14))
                                            .foregroundColor(theme.textSecondary)
                                        Text(lbl)
                                            .font(.system(size: 9.5))
                                            .foregroundColor(theme.textTertiary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            Text("连接上述无线或蓝牙外设后，自动在此显示实时电量环与低电提醒")
                                .font(.system(size: 10.5))
                                .foregroundColor(theme.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
            } else {
                // Multi-device horizontal ring row (exact devices.png parity!)
                HStack(spacing: 0) {
                    Spacer(minLength: 8)
                    ForEach(devices.prefix(5)) { dev in
                        DeviceRingCard(device: dev, theme: theme, ringSize: 66)
                            .frame(maxWidth: .infinity)
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DeviceRingCard: View {
    let device: DeviceBatteryItem
    let theme: BrimTheme
    var ringSize: CGFloat = 66

    private var ringColor: Color {
        if device.charging { return theme.success }
        if device.percent <= 15 { return theme.danger }
        if device.percent <= 25 { return theme.caution }
        return theme.textPrimary
    }

    private var detailColor: Color {
        if device.charging { return theme.success }
        if device.percent <= 15 { return theme.danger }
        if device.percent <= 25 { return theme.caution }
        return theme.textTertiary
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(theme.ringTrack, lineWidth: 5.5)
                    .frame(width: ringSize, height: ringSize)
                if device.percent > 0 {
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0.03, Double(device.percent) / 100.0)))
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: ringSize, height: ringSize)
                }
                Image(systemName: device.sfSymbol)
                    .font(.system(size: ringSize * 0.34, weight: .regular))
                    .foregroundColor(theme.textPrimary)

                if device.charging {
                    ZStack {
                        Circle()
                            .fill(theme.success)
                            .frame(width: 21, height: 21)
                            .overlay(Circle().stroke(theme.surface, lineWidth: 2))
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color.black.opacity(0.85))
                    }
                    .offset(x: ringSize * 0.34, y: ringSize * 0.34)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                Text("\(device.percent)")
                    .font(.system(size: 24, weight: .light))
                    .monospacedDigit()
                    .foregroundColor(device.percent <= 25 && !device.charging ? ringColor : theme.textPrimary)
                Text("%")
                    .font(.system(size: 12))
                    .foregroundColor(theme.textTertiary)
            }

            VStack(spacing: 2) {
                Text(device.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.textPrimary)
                    .lineLimit(1)
                Text(device.detail)
                    .font(.system(size: 10.5))
                    .foregroundColor(detailColor)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 6. Weather Tab (weather.png exact replica with hourly curve & precip bars)

enum WeatherRightTab: String, CaseIterable, Identifiable {
    case hourly = "小时"
    case daily = "多日"
    case details = "详情"
    var id: String { rawValue }
}

struct WeatherTabView: View {
    @ObservedObject var store: AppStore
    @State private var rightTab: WeatherRightTab = .hourly
    @State private var editingCity = false
    @State private var cityInput = ""
    var theme: BrimTheme { store.currentTheme }

    private var updatedClock: String {
        guard store.weather.updatedAt > 0 else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(store.weather.updatedAt)))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            // Left: Current Weather Column
            VStack(alignment: .leading, spacing: 12) {
                // City Selector
                if editingCity {
                    HStack(spacing: 6) {
                        BrimTextField(placeholder: "城市名如 Beijing", text: $cityInput, theme: theme, fontSize: 11.5) {
                            store.refreshWeather(city: cityInput)
                            editingCity = false
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(theme.input)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.outline, lineWidth: 0.8))
                        .cornerRadius(6)
                        Button("确定") {
                            store.refreshWeather(city: cityInput)
                            editingCity = false
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(theme.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(theme.accent)
                        .cornerRadius(6)
                        .buttonStyle(.plain)
                    }
                } else {
                    Button(action: {
                        cityInput = store.settings.weatherCity
                        editingCity = true
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(theme.textSecondary)
                            Text(store.weather.city)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(theme.textPrimary)
                            if let admin = store.weather.admin, !admin.isEmpty, admin != store.weather.city {
                                Text(admin)
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.textTertiary)
                                    .lineLimit(1)
                            }
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9))
                                .foregroundColor(theme.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("点击切换城市")
                }

                // Giant Temperature + Condition
                HStack(alignment: .center, spacing: 14) {
                    HStack(alignment: .top, spacing: 1) {
                        Text("\(store.weather.temp)")
                            .font(.system(size: 46, weight: .light))
                            .monospacedDigit()
                            .foregroundColor(theme.textPrimary)
                        Text("°C")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundColor(theme.textSecondary)
                            .padding(.top, 8)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: store.weather.icon)
                                .font(.system(size: 18))
                                .foregroundColor(theme.accent)
                            Text(store.weather.condition)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(theme.textPrimary)
                        }
                        if let lo = store.weather.todayLow, let hi = store.weather.todayHigh {
                            Text("\(lo) ~ \(hi)°C")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundColor(theme.textTertiary)
                        }
                    }
                }

                Text(store.weather.precipSummary ?? "未来 2 小时无明显降水")
                    .font(.system(size: 11.5))
                    .foregroundColor(theme.textPrimary.opacity(0.9))
                    .lineLimit(2)

                // Thin 2-hour visual bar strip
                VStack(spacing: 4) {
                    let probs = (store.weather.hours ?? []).prefix(4).map { $0.precipProb }
                    HStack(spacing: 3) {
                        ForEach(0..<16, id: \.self) { i in
                            let val = probs.isEmpty ? 0 : probs[min(probs.count - 1, i / 4)]
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(val >= 10 ? theme.accent : theme.fill)
                                .frame(height: max(2.5, CGFloat(val) / 100.0 * 14.0))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 15, alignment: .bottom)
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    HStack {
                        Text("现在")
                        Spacer()
                        Text("1 小时")
                        Spacer()
                        Text("2 小时")
                    }
                    .font(.system(size: 9.5))
                    .foregroundColor(theme.textTertiary)
                }

                Spacer(minLength: 2)

                // 4-Column Current Metrics (non-equal widths so e.g. "东南 1 级" never truncates)
                HStack(spacing: 6) {
                    weatherStat("体感", "\(store.weather.feelsLike)°C", width: 42)
                    weatherStat("湿度", "\(store.weather.humidity)%", width: 38)
                    weatherStat("风", store.weather.windLabel ?? String(format: "%.0f km/h", store.weather.windKmh), width: nil)
                    weatherStat("气压", (store.weather.pressureHpa ?? 0) > 0 ? "\(store.weather.pressureHpa!)" : "—", width: 38)
                }

                HStack {
                    Text("\(updatedClock) 更新 · Open-Meteo")
                        .font(.system(size: 10))
                        .foregroundColor(theme.textTertiary)
                    Spacer()
                    Button(action: { store.refreshWeather() }) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11))
                            .foregroundColor(store.isRefreshingWeather ? theme.accent : theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 224)

            Rectangle().fill(theme.hairline).frame(width: 1)

            // Right: Forecast Column (Hours Curve / Multi-Day / Details)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("今天")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(theme.textPrimary)
                    Text(store.dateText)
                        .font(.system(size: 11))
                        .foregroundColor(theme.textTertiary)
                    Spacer()
                    HStack(spacing: 1) {
                        ForEach(WeatherRightTab.allCases) { tab in
                            let active = rightTab == tab
                            Button(action: { rightTab = tab }) {
                                Text(tab.rawValue)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                                    .padding(.horizontal, 9)
                                    .frame(height: 22)
                                    .background(active ? theme.fillSelected : Color.clear)
                                    .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(theme.fill)
                    .cornerRadius(7)
                }

                switch rightTab {
                case .hourly:
                    hourlyCurveView
                case .daily:
                    dailyForecastView
                case .details:
                    detailsGridView
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private func weatherStat(_ label: String, _ value: String, width: CGFloat? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundColor(theme.textTertiary)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
        }
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }

    private var hourlyCurveView: some View {
        let hrs = Array((store.weather.hours ?? []).prefix(8))
        return VStack(spacing: 8) {
            if hrs.isEmpty {
                Text("暂无逐小时预报数据，点击左下角刷新")
                    .font(.system(size: 11.5))
                    .foregroundColor(theme.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Weather icons strip
                HStack(spacing: 0) {
                    ForEach(hrs) { h in
                        Image(systemName: h.icon)
                            .font(.system(size: 13.5))
                            .foregroundColor(h.isCurrent ? theme.accent : theme.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 4)

                // Temperature Curve + Precipitation Probability Bars
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let colW = w / CGFloat(max(1, hrs.count))
                    let temps = hrs.map { Double($0.temp) }
                    let minT = (temps.min() ?? 0) - 2
                    let maxT = max(minT + 4, (temps.max() ?? 10) + 2)
                    let maxProb = hrs.map { $0.precipProb }.max() ?? 0
                    let curveTop: CGFloat = maxProb > 0 ? 22 : 34
                    let curveBottom: CGFloat = maxProb > 0 ? h * 0.60 : h * 0.72

                    ZStack(alignment: .topLeading) {
                        // Subtle current-hour vertical guide line
                        Rectangle()
                            .fill(theme.hairline.opacity(1.8))
                            .frame(width: 1, height: h - 2)
                            .offset(x: colW * 0.5)

                        // Baseline
                        Rectangle()
                            .fill(theme.hairline)
                            .frame(height: 1)
                            .offset(y: h - 2)

                        // Area wash under temperature curve
                        Path { path in
                            for (i, item) in hrs.enumerated() {
                                let x = colW * (CGFloat(i) + 0.5)
                                let norm = (Double(item.temp) - minT) / (maxT - minT)
                                let y = curveBottom - CGFloat(norm) * (curveBottom - curveTop)
                                if i == 0 {
                                    path.move(to: CGPoint(x: x, y: h - 2))
                                    path.addLine(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                            if let lastIdx = hrs.indices.last {
                                path.addLine(to: CGPoint(x: colW * (CGFloat(lastIdx) + 0.5), y: h - 2))
                            }
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [theme.textPrimary.opacity(0.09), theme.textPrimary.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Precipitation bars
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(hrs) { item in
                                VStack(spacing: 2) {
                                    if item.precipProb > 0 {
                                        Text("\(item.precipProb)%")
                                            .font(.system(size: 9))
                                            .monospacedDigit()
                                            .foregroundColor(theme.accent)
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(theme.accent)
                                            .frame(height: max(3, CGFloat(item.precipProb) / 100.0 * 32.0))
                                    } else {
                                        Spacer().frame(height: 3)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(width: w, height: h - 2, alignment: .bottom)

                        // Smooth Temperature Line
                        Path { path in
                            for (i, item) in hrs.enumerated() {
                                let x = colW * (CGFloat(i) + 0.5)
                                let norm = (Double(item.temp) - minT) / (maxT - minT)
                                let y = curveBottom - CGFloat(norm) * (curveBottom - curveTop)
                                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                else { path.addLine(to: CGPoint(x: x, y: y)) }
                            }
                        }
                        .stroke(theme.textPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                        // Nodes + Degree Labels
                        ForEach(Array(hrs.enumerated()), id: \.offset) { i, item in
                            let x = colW * (CGFloat(i) + 0.5)
                            let norm = (Double(item.temp) - minT) / (maxT - minT)
                            let y = curveBottom - CGFloat(norm) * (curveBottom - curveTop)
                            Circle()
                                .fill(item.isCurrent ? theme.accent : theme.surface)
                                .overlay(Circle().stroke(theme.textPrimary, lineWidth: 1.5))
                                .frame(width: 6, height: 6)
                                .position(x: x, y: y)
                            Text("\(item.temp)°")
                                .font(.system(size: 10.5, weight: item.isCurrent ? .bold : .medium))
                                .monospacedDigit()
                                .foregroundColor(theme.textPrimary)
                                .position(x: x, y: max(8, y - 14))
                        }
                    }
                }
                .frame(height: 158)

                // Hour Labels
                HStack(spacing: 0) {
                    ForEach(hrs) { h in
                        Text(h.isCurrent ? "现在" : h.label)
                            .font(.system(size: 10, weight: h.isCurrent ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundColor(h.isCurrent ? theme.textPrimary : theme.textTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 16) {
                    if let sr = store.weather.sunrise, !sr.isEmpty {
                        Label("日出 \(sr)", systemImage: "sunrise.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textTertiary)
                    }
                    if let ss = store.weather.sunset, !ss.isEmpty {
                        Label("日落 \(ss)", systemImage: "sunset.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textTertiary)
                    }
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
    }

    private var dailyForecastView: some View {
        let allLow = store.weather.days.map { $0.low }.min() ?? 0
        let allHigh = max(allLow + 1, store.weather.days.map { $0.high }.max() ?? 10)
        return VStack(spacing: 8) {
            ForEach(store.weather.days) { d in
                HStack(spacing: 10) {
                    Text(d.label)
                        .font(.system(size: 12, weight: d.label == "今天" ? .semibold : .regular))
                        .foregroundColor(d.label == "今天" ? theme.textPrimary : theme.textSecondary)
                        .frame(width: 42, alignment: .leading)
                    Image(systemName: d.icon)
                        .font(.system(size: 15))
                        .foregroundColor(theme.accent)
                        .frame(width: 24)
                    Text(d.condition)
                        .font(.system(size: 11))
                        .foregroundColor(theme.textTertiary)
                        .frame(width: 56, alignment: .leading)
                    Text("\(d.low)°")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundColor(theme.textTertiary)
                        .frame(width: 28, alignment: .trailing)
                    GeometryReader { geo in
                        let w = geo.size.width
                        let span = Double(allHigh - allLow)
                        let leftFrac = CGFloat(Double(d.low - allLow) / span)
                        let widthFrac = max(0.08, CGFloat(Double(d.high - d.low) / span))
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.track).frame(height: 5)
                            Capsule()
                                .fill(LinearGradient(colors: [theme.accent, theme.caution], startPoint: .leading, endPoint: .trailing))
                                .frame(width: w * widthFrac, height: 5)
                                .offset(x: w * leftFrac)
                        }
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 16)
                    Text("\(d.high)°")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(theme.textPrimary)
                        .frame(width: 28, alignment: .trailing)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(theme.fill.opacity(0.45))
                .cornerRadius(9)
            }
        }
        .padding(.top, 4)
    }

    private var detailsGridView: some View {
        let items: [(String, String, String)] = [
            ("sunrise.fill", "日出时间", store.weather.sunrise?.isEmpty == false ? store.weather.sunrise! : "—"),
            ("sunset.fill", "日落时间", store.weather.sunset?.isEmpty == false ? store.weather.sunset! : "—"),
            ("sun.max.trianglebadge.exclamationmark", "紫外线指数", String(format: "%.1f", store.weather.uvIndex ?? 0)),
            ("barometer", "大气压强", (store.weather.pressureHpa ?? 0) > 0 ? "\(store.weather.pressureHpa!) hPa" : "—"),
            ("thermometer.medium", "体感温度", "\(store.weather.feelsLike)°C"),
            ("wind", "风速风向", "\(store.weather.windLabel ?? "") · \(String(format: "%.1f", store.weather.windKmh)) km/h")
        ]
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(items, id: \.1) { sym, title, val in
                HStack(spacing: 10) {
                    Image(systemName: sym)
                        .font(.system(size: 16))
                        .foregroundColor(theme.accent)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 10)).foregroundColor(theme.textTertiary)
                        Text(val).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundColor(theme.textPrimary)
                    }
                    Spacer()
                }
                .padding(12)
                .background(theme.fill.opacity(0.55))
                .cornerRadius(10)
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - 7. Notices & Agents Center Tab (notices.png exact replica)

struct NoticesTabView: View {
    @ObservedObject var store: AppStore
    @State private var category: NoticeCategory = .all
    @State private var onlyUnread = false
    var theme: BrimTheme { store.currentTheme }

    private var filteredNotices: [NoticeItem] {
        store.visibleNotices.filter { item in
            if onlyUnread && store.readNoticeIds.contains(item.id) { return false }
            switch category {
            case .all: return true
            case .app: return item.category == "app"
            case .agent: return item.category == "agent"
            case .mail: return item.category == "mail"
            }
        }
    }

    private var selectedNotice: NoticeItem? {
        if let id = store.selectedNoticeId, let found = filteredNotices.first(where: { $0.id == id }) {
            return found
        }
        return filteredNotices.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            // Left: Selected Notice Detail
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(selectedNotice != nil ? "最新" : "通知详情")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(theme.textSecondary)
                    Spacer()
                    Text(selectedNotice?.source ?? (store.noticesSource == "macOS" ? "macOS" : "BrimDeck"))
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textTertiary)
                }

                if let n = selectedNotice {
                    HStack(spacing: 12) {
                        noticeAppIcon(n.bundleId, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(n.appName) · \(n.relativeTimeText)")
                                .font(.system(size: 11))
                                .foregroundColor(theme.textTertiary)
                            Text(n.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(theme.textPrimary)
                                .lineLimit(2)
                        }
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if let sub = n.subtitle, !sub.isEmpty {
                                Text(sub)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(theme.textSecondary)
                            }
                            Text(n.body.isEmpty ? "（无正文内容）" : n.body)
                                .font(.system(size: 12))
                                .foregroundColor(theme.textPrimary.opacity(0.92))
                                .lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Smart Card: Verification Code or Suggested Event
                    if let code = n.verifyCode {
                        HStack(spacing: 10) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 13))
                                .foregroundColor(theme.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("识别到验证码：\(code)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundColor(theme.textPrimary)
                                Text("点击右侧一键复制到剪贴板")
                                    .font(.system(size: 10))
                                    .foregroundColor(theme.textTertiary)
                            }
                            Spacer()
                            Button("复制验证码") {
                                store.copyNoticeText(code, label: "已复制验证码 \(code)")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(theme.fillSelected)
                            .cornerRadius(12)
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(theme.fill)
                        .cornerRadius(10)
                    } else if let evTime = n.suggestedEventTime {
                        HStack(spacing: 10) {
                            Image(systemName: "calendar.badge.plus")
                                .font(.system(size: 14))
                                .foregroundColor(theme.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(evTime)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(theme.textPrimary)
                                Text("从正文识别 · 点击加入日程")
                                    .font(.system(size: 10))
                                    .foregroundColor(theme.textTertiary)
                            }
                            Spacer()
                            Button("加入日程") {
                                store.addNoticeToPlanner(n)
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(theme.fillSelected)
                            .cornerRadius(12)
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(theme.fill)
                        .cornerRadius(10)
                    }

                    // Bottom Action Bar
                    HStack(spacing: 8) {
                        Button(action: { store.dismissNotice(n.id) }) {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundColor(theme.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(theme.fill)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("移除此通知")

                        Button(action: { store.copyNoticeText("\(n.title)\n\(n.body)") }) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 12))
                                .foregroundColor(theme.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(theme.fill)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("复制全文")

                        Spacer()

                        if n.suggestedEventTime == nil {
                            Button("加入日程") { store.addNoticeToPlanner(n) }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.textSecondary)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(theme.fill)
                                .cornerRadius(15)
                                .buttonStyle(.plain)
                        }

                        Button("打开应用") { store.openNoticeApp(n) }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(theme.surface)
                            .padding(.horizontal, 16)
                            .frame(height: 30)
                            .background(theme.textPrimary)
                            .cornerRadius(15)
                            .buttonStyle(.plain)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "bell.slash")
                            .font(.system(size: 24))
                            .foregroundColor(theme.textTertiary.opacity(0.6))
                        Text("暂无通知")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(theme.textSecondary)
                        Text("来自 macOS 通知中心及 Antigravity 的提醒会汇总在此")
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textTertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Rectangle().fill(theme.hairline).frame(width: 1)

            // Right: Notification List
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("通知")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(theme.textPrimary)
                    Text("共 \(store.visibleNotices.count) 条")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundColor(theme.textTertiary)
                    Spacer()
                    Button(action: { onlyUnread.toggle() }) {
                        Text("未读")
                            .font(.system(size: 10.5, weight: onlyUnread ? .semibold : .regular))
                            .foregroundColor(onlyUnread ? theme.accent : theme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(onlyUnread ? theme.accent.opacity(0.16) : Color.clear)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    Button(action: { store.markAllNoticesRead() }) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 12))
                            .foregroundColor(theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help("全部标为已读")
                }

                // Category Pill Bar
                HStack(spacing: 2) {
                    ForEach(NoticeCategory.allCases) { c in
                        let active = category == c
                        Button(action: { category = c }) {
                            Text(c.rawValue)
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 22)
                                .background(active ? theme.fillSelected : Color.clear)
                                .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(theme.fill)
                .cornerRadius(7)

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(filteredNotices) { item in
                            let isSelected = selectedNotice?.id == item.id
                            let isUnread = !store.readNoticeIds.contains(item.id)
                            Button(action: {
                                store.selectedNoticeId = item.id
                                store.markNoticeRead(item.id)
                            }) {
                                HStack(alignment: .top, spacing: 9) {
                                    ZStack(alignment: .topTrailing) {
                                        noticeAppIcon(item.bundleId, size: 26)
                                        if isUnread {
                                            Circle()
                                                .fill(theme.accent)
                                                .frame(width: 7, height: 7)
                                                .overlay(Circle().stroke(theme.surface, lineWidth: 1.2))
                                                .offset(x: 2, y: -2)
                                        }
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(item.title)
                                                .font(.system(size: 11.5, weight: isUnread ? .semibold : .medium))
                                                .foregroundColor(theme.textPrimary)
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(item.relativeTimeText)
                                                .font(.system(size: 9.5))
                                                .foregroundColor(theme.textTertiary)
                                                .fixedSize()
                                        }
                                        Text(item.body.isEmpty ? item.appName : item.body)
                                            .font(.system(size: 10.5))
                                            .foregroundColor(theme.textTertiary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .background(isSelected ? theme.fillSelected : Color.clear)
                                .cornerRadius(10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(width: 268)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private func noticeAppIcon(_ bundleId: String, size: CGFloat) -> some View {
        if let icon = store.iconForBundleId(bundleId) {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .cornerRadius(size * 0.22)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22)
                    .fill(theme.accent.opacity(0.22))
                Image(systemName: "bell.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundColor(theme.accent)
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - 8. Planner Tab (planner.png exact replica: Monthly Calendar + Events / Todos / Dark Note)

struct PlannerTabView: View {
    @ObservedObject var store: AppStore
    @State private var displayedMonth: Date = {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: Date())
        return cal.date(from: comps) ?? Date()
    }()
    @State private var newEventTitle = ""
    @State private var newEventTime = ""
    @State private var newTodo = ""
    var theme: BrimTheme { store.currentTheme }

    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    private static let monthTitleFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    private static let dayHeaderFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 E"
        return f
    }()

    private var monthCells: [(date: Date, inMonth: Bool)] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        let comps = cal.dateComponents([.year, .month], from: displayedMonth)
        guard let firstOfMonth = cal.date(from: comps) else { return [] }
        let weekday = cal.component(.weekday, from: firstOfMonth) // Sun=1, Mon=2 ... Sat=7
        let offset = (weekday + 5) % 7 // Mon=0 ... Sun=6
        guard let gridStart = cal.date(byAdding: .day, value: -offset, to: firstOfMonth) else { return [] }
        var out: [(Date, Bool)] = []
        for i in 0..<42 {
            if let d = cal.date(byAdding: .day, value: i, to: gridStart) {
                let inM = cal.isDate(d, equalTo: firstOfMonth, toGranularity: .month)
                out.append((d, inM))
            }
        }
        return out
    }

    private func shiftMonth(_ delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    private func jumpToToday() {
        let now = Date()
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: now)
        displayedMonth = cal.date(from: comps) ?? now
        store.selectedPlannerDate = cal.startOfDay(for: now)
    }

    private var isTodaySelected: Bool {
        Calendar.current.isDateInToday(store.selectedPlannerDate)
    }

    private var isShowingCurrentMonth: Bool {
        Calendar.current.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        let dateKey = store.plannerDateKey
        let dayEvents = store.events(for: dateKey)
        let dayTodos = store.todos(for: dateKey)
        let dayNote = store.note(for: dateKey)

        HStack(alignment: .top, spacing: 18) {
            // Left: 6x7 Monthly Calendar
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Text(Self.monthTitleFmt.string(from: displayedMonth))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundColor(theme.textPrimary)
                    Spacer()
                    if !isShowingCurrentMonth || !isTodaySelected {
                        Button("今") { jumpToToday() }
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(theme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(theme.accent.opacity(0.15))
                            .cornerRadius(4)
                            .buttonStyle(.plain)
                    }
                    Button(action: { shiftMonth(-1) }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button(action: { shiftMonth(1) }) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // Weekday Header
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                    ForEach(weekdays, id: \.self) { wd in
                        Text(wd)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(theme.textTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 2)
                    }
                }

                // 6x7 Date Cells
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                    ForEach(Array(monthCells.enumerated()), id: \.offset) { _, cell in
                        let k = PlannerStore.dateKey(for: cell.date)
                        let dayNum = Calendar.current.component(.day, from: cell.date)
                        let isToday = Calendar.current.isDateInToday(cell.date)
                        let isSelected = Calendar.current.isDate(cell.date, inSameDayAs: store.selectedPlannerDate)
                        let ind = store.dayIndicators(for: k)

                        Button(action: {
                            store.selectedPlannerDate = Calendar.current.startOfDay(for: cell.date)
                            if !cell.inMonth {
                                let comps = Calendar.current.dateComponents([.year, .month], from: cell.date)
                                displayedMonth = Calendar.current.date(from: comps) ?? cell.date
                            }
                        }) {
                            VStack(spacing: 3) {
                                Text("\(dayNum)")
                                    .font(.system(size: 12, weight: (isToday || isSelected) ? .bold : .regular))
                                    .monospacedDigit()
                                    .foregroundColor(
                                        isToday ? theme.accent : (cell.inMonth ? theme.textPrimary : theme.textTertiary.opacity(0.5))
                                    )
                                HStack(spacing: 2.5) {
                                    if ind.hasEvent {
                                        Circle().fill(theme.accent).frame(width: 4, height: 4)
                                    }
                                    if ind.hasUndoneTodo {
                                        Circle().stroke(theme.textSecondary, lineWidth: 1).frame(width: 4, height: 4)
                                    }
                                    if ind.hasNote {
                                        Capsule().fill(theme.textTertiary).frame(width: 6, height: 1.6)
                                    }
                                }
                                .frame(height: 5)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(isSelected ? theme.fillSelected : Color.clear)
                            .cornerRadius(8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 230)

            Rectangle().fill(theme.hairline).frame(width: 1)

            // Right: Day Detail (Events / Todos / Dark Note)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(Self.dayHeaderFmt.string(from: store.selectedPlannerDate))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundColor(theme.textPrimary)
                    if isTodaySelected {
                        Text("今天")
                            .font(.system(size: 11))
                            .foregroundColor(theme.textTertiary)
                    }
                    Spacer()
                    // Segmented Pill: 日程 | 待办 | 便签
                    HStack(spacing: 1) {
                        subTabButton(.events, count: dayEvents.count, hasDot: false)
                        subTabButton(.todos, count: dayTodos.filter { !$0.done }.count, hasDot: false)
                        subTabButton(.note, count: nil, hasDot: !dayNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(2)
                    .background(theme.fill)
                    .cornerRadius(8)
                }

                switch store.plannerSubTab {
                case .events:
                    eventsPane(dayEvents, dateKey: dateKey)
                case .todos:
                    todosPane(dayTodos, dateKey: dateKey)
                case .note:
                    notePane(dateKey: dateKey)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private func subTabButton(_ tab: PlannerSubTab, count: Int?, hasDot: Bool) -> some View {
        let active = store.plannerSubTab == tab
        return Button(action: { store.plannerSubTab = tab }) {
            HStack(spacing: 4) {
                Text(tab.rawValue)
                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                if let c = count, c > 0 {
                    Text("\(c)")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundColor(active ? theme.textSecondary : theme.textTertiary)
                } else if hasDot {
                    Circle().fill(theme.accent).frame(width: 4.5, height: 4.5)
                }
            }
            .foregroundColor(active ? theme.textPrimary : theme.textTertiary)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(active ? theme.fillSelected : Color.clear)
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }

    private func eventsPane(_ items: [CalendarEventItem], dateKey: String) -> some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if items.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "calendar")
                                .font(.system(size: 20))
                                .foregroundColor(theme.textTertiary.opacity(0.6))
                            Text("当日暂无日程，在下方快速添加")
                                .font(.system(size: 11.5))
                                .foregroundColor(theme.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                    } else {
                        ForEach(items) { ev in
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(ev.isAllDay ? "全天" : (ev.startTime ?? ""))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundColor(theme.textSecondary)
                                    if let end = ev.endTime, !end.isEmpty {
                                        Text(end)
                                            .font(.system(size: 10))
                                            .monospacedDigit()
                                            .foregroundColor(theme.textTertiary)
                                    }
                                }
                                .frame(width: 40, alignment: .trailing)

                                Capsule()
                                    .fill(theme.accent)
                                    .frame(width: 2.8, height: 32)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ev.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(theme.textPrimary)
                                        .lineLimit(1)
                                    Text(eventStatusText(ev))
                                        .font(.system(size: 10.5))
                                        .foregroundColor(eventStatusText(ev) == "进行中" ? theme.accent : theme.textTertiary)
                                }

                                Spacer()

                                Button(action: { store.deleteEvent(ev) }) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10))
                                        .foregroundColor(theme.textTertiary)
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }

            // Bottom Inline Event Creator
            HStack(spacing: 6) {
                BrimTextField(placeholder: "14:00", text: $newEventTime, theme: theme, fontSize: 11) {
                    submitEvent(dateKey: dateKey)
                }
                .frame(width: 58)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(theme.input)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.outline, lineWidth: 0.8))
                .cornerRadius(8)

                BrimTextField(placeholder: "+ 添加日程（时间可留空为全天）", text: $newEventTitle, theme: theme, fontSize: 11.5) {
                    submitEvent(dateKey: dateKey)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(theme.input)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.outline, lineWidth: 0.8))
                .cornerRadius(8)

                Button(action: { submitEvent(dateKey: dateKey) }) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(theme.onAccent)
                        .frame(width: 28, height: 28)
                        .background(theme.accent)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func submitEvent(dateKey: String) {
        let t = newEventTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.addEvent(title: t, timeText: newEventTime, dateKey: dateKey)
        newEventTitle = ""
        newEventTime = ""
    }

    private func eventStatusText(_ ev: CalendarEventItem) -> String {
        if ev.isAllDay { return "全天日程" }
        guard let st = ev.startTime else { return "已安排" }
        let now = Date()
        let parts = st.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return st }
        let startMins = parts[0] * 60 + parts[1]
        let curComps = Calendar.current.dateComponents([.hour, .minute], from: now)
        let curMins = (curComps.hour ?? 0) * 60 + (curComps.minute ?? 0)
        if ev.dateKey == PlannerStore.todayKey() {
            if let et = ev.endTime {
                let ep = et.split(separator: ":").compactMap { Int($0) }
                if ep.count == 2 {
                    let endMins = ep[0] * 60 + ep[1]
                    if curMins >= startMins && curMins < endMins { return "进行中" }
                    if curMins >= endMins { return "已结束" }
                }
            }
            if curMins < startMins {
                let diff = startMins - curMins
                return diff >= 60 ? "\(diff / 60) 小时后" : "\(diff) 分钟后"
            }
        }
        return "待进行"
    }

    private func todosPane(_ items: [TodoItem], dateKey: String) -> some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(spacing: 6) {
                    if items.isEmpty {
                        Text("当日暂无待办，在下方添加")
                            .font(.system(size: 11.5))
                            .foregroundColor(theme.textTertiary)
                            .padding(.top, 60)
                    } else {
                        ForEach(items) { item in
                            HStack(spacing: 8) {
                                Button(action: { store.toggleTodo(item) }) {
                                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundColor(item.done ? theme.success : theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                                Text(item.title)
                                    .font(.system(size: 12))
                                    .strikethrough(item.done)
                                    .foregroundColor(item.done ? theme.textTertiary : theme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Button(action: { store.deleteTodo(item) }) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(theme.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(theme.fill)
                            .cornerRadius(8)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                BrimTextField(placeholder: "添加新待办...", text: $newTodo, theme: theme, fontSize: 11.5) {
                    store.addTodo(newTodo, dateKey: dateKey)
                    newTodo = ""
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(theme.input)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.outline, lineWidth: 0.8))
                .cornerRadius(8)

                Button(action: {
                    store.addTodo(newTodo, dateKey: dateKey)
                    newTodo = ""
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(theme.onAccent)
                        .frame(width: 28, height: 28)
                        .background(theme.accent)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func notePane(dateKey: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            BrimNoteEditorContainer(
                text: Binding(
                    get: { store.note(for: dateKey) },
                    set: { store.setNote($0, for: dateKey) }
                ),
                placeholder: "写下今天的想法、会议记录或备忘...",
                theme: theme
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Text("\(dateKey) 每日便签")
                    .font(.system(size: 10))
                    .foregroundColor(theme.textTertiary)
                Spacer()
                Text("自动保存")
                    .font(.system(size: 10))
                    .foregroundColor(theme.textTertiary)
            }
        }
    }
}
