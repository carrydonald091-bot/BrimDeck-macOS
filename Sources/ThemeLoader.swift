import Foundation
import AppKit
import SwiftUI

struct BrimTheme: Identifiable {
    let id: String
    let name: String
    let nameEn: String
    let description: String
    let colors: [String: String]
    let apps: [String: String]

    var isLight: Bool {
        let hex = colors["surface"] ?? "#000000"
        let ns = BrimTheme.nsColor(from: hex)
        guard let rgb = ns.usingColorSpace(.sRGB) else { return false }
        let lum = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return lum > 0.55
    }

    func color(_ key: String, fallback: String = "#FFFFFF") -> Color {
        Color(nsColor: nsColor(key, fallback: fallback))
    }

    func nsColor(_ key: String, fallback: String = "#FFFFFF") -> NSColor {
        let hex = colors[key] ?? fallback
        return BrimTheme.nsColor(from: hex)
    }

    func appColor(_ key: String, fallback: String = "#9CB9FF") -> Color {
        let hex = apps[key] ?? apps["other"] ?? fallback
        return Color(nsColor: BrimTheme.nsColor(from: hex))
    }

    var surface: Color { color("surface", fallback: "#000000") }
    var textPrimary: Color { color("textPrimary", fallback: "#F5F5F7") }
    var textSecondary: Color { color("textSecondary", fallback: "#9EEBEBF5") }
    var textTertiary: Color { color("textTertiary", fallback: "#8CEBEBF5") }
    var accent: Color { color("accent", fallback: "#0A84FF") }
    var onAccent: Color { color("onAccent", fallback: "#000000") }
    var danger: Color { color("danger", fallback: "#EC7B7B") }
    var success: Color { color("success", fallback: "#6CC892") }
    var caution: Color { color("caution", fallback: "#E2BD6E") }
    var hairline: Color { color("hairline", fallback: "#17FFFFFF") }
    var track: Color { color("track", fallback: "#32FFFFFF") }
    var ringTrack: Color { color("ringTrack", fallback: "#32FFFFFF") }
    var fill: Color { color("fill", fallback: "#12FFFFFF") }
    var fillSelected: Color { color("fillSelected", fallback: "#24FFFFFF") }
    var hover: Color { color("hover", fallback: "#18FFFFFF") }
    var outline: Color { color("outline", fallback: "#24FFFFFF") }
    var rim: Color { color("rim", fallback: "#12FFFFFF") }
    var popup: Color { color("popup", fallback: "#1A1A1D") }
    var input: Color { color("input", fallback: "#0F0F11") }
    var clock: Color { color("clock", fallback: "#F5F5F7") }
    var indicator: Color { color("indicator", fallback: "#8E8E93") }

    /// Parses WPF hex format: #RGB, #RRGGBB, or #AARRGGBB (alpha first).
    static func nsColor(from raw: String) -> NSColor {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        var val: UInt64 = 0
        guard Scanner(string: hex).scanHexInt64(&val) else {
            return .white
        }
        switch hex.count {
        case 6:
            let r = CGFloat((val >> 16) & 0xFF) / 255.0
            let g = CGFloat((val >> 8) & 0xFF) / 255.0
            let b = CGFloat(val & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case 8:
            let a = CGFloat((val >> 24) & 0xFF) / 255.0
            let r = CGFloat((val >> 16) & 0xFF) / 255.0
            let g = CGFloat((val >> 8) & 0xFF) / 255.0
            let b = CGFloat(val & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        default:
            return .white
        }
    }
}

enum ThemeLoader {
    /// Strips // line comments and /* */ block comments while preserving string literals.
    static func stripJSONC(_ input: String) -> String {
        var out = ""
        out.reserveCapacity(input.count)
        let chars = Array(input)
        var i = 0
        var inString = false
        var escaped = false

        while i < chars.count {
            let c = chars[i]
            if inString {
                out.append(c)
                if escaped {
                    escaped = false
                } else if c == "\\" {
                    escaped = true
                } else if c == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if c == "\"" {
                inString = true
                out.append(c)
                i += 1
            } else if c == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                i += 2
                while i < chars.count && chars[i] != "\n" {
                    i += 1
                }
            } else if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    i += 1
                }
                i += 2
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }

    static func loadBundledThemes() -> [BrimTheme] {
        var rawDicts: [String: [String: Any]] = [:]
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Themes"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return [fallbackDark()]
        }

        for url in files where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) else { continue }
            let clean = stripJSONC(text)
            guard let cleanData = clean.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: cleanData) as? [String: Any] else { continue }
            let id = (obj["id"] as? String) ?? url.deletingPathExtension().lastPathComponent
            rawDicts[id] = obj
        }

        if rawDicts.isEmpty {
            return [fallbackDark()]
        }

        func resolve(_ id: String, depth: Int = 0) -> ([String: String], [String: String]) {
            guard depth < 5, let obj = rawDicts[id] else { return ([:], [:]) }
            var colors: [String: String] = [:]
            var apps: [String: String] = [:]
            if let baseId = obj["base"] as? String, baseId != id {
                let b = resolve(baseId, depth: depth + 1)
                colors = b.0
                apps = b.1
            } else if id != "dark", rawDicts["dark"] != nil {
                let b = resolve("dark", depth: depth + 1)
                colors = b.0
                apps = b.1
            }
            if let c = obj["colors"] as? [String: String] {
                for (k, v) in c { colors[k] = v }
            }
            if let a = obj["apps"] as? [String: String] {
                for (k, v) in a { apps[k] = v }
            }
            return (colors, apps)
        }

        var themes: [BrimTheme] = []
        for (id, obj) in rawDicts {
            let resolved = resolve(id)
            let name = (obj["name"] as? String) ?? id
            let nameEn = (obj["nameEn"] as? String) ?? id
            let desc = (obj["description"] as? String) ?? ""
            themes.append(BrimTheme(
                id: id,
                name: name,
                nameEn: nameEn,
                description: desc,
                colors: resolved.0,
                apps: resolved.1
            ))
        }

        let order = ["dark", "light", "github-dark", "github-light", "one-dark-pro", "night-owl", "dracula", "cyberpunk-edgerunners", "island-holiday", "island-holiday-2", "pixel-blocks"]
        themes.sort { a, b in
            let ia = order.firstIndex(of: a.id) ?? 99
            let ib = order.firstIndex(of: b.id) ?? 99
            return ia == ib ? a.name < b.name : ia < ib
        }
        return themes
    }

    static func fallbackDark() -> BrimTheme {
        BrimTheme(
            id: "dark",
            name: "深色",
            nameEn: "Dark",
            description: "纯黑表面",
            colors: [
                "surface": "#000000",
                "textPrimary": "#F5F5F7",
                "textSecondary": "#9EEBEBF5",
                "textTertiary": "#8CEBEBF5",
                "accent": "#0A84FF",
                "onAccent": "#000000",
                "danger": "#EC7B7B",
                "success": "#6CC892",
                "caution": "#E2BD6E",
                "hairline": "#17FFFFFF",
                "track": "#32FFFFFF",
                "ringTrack": "#32FFFFFF",
                "fill": "#12FFFFFF",
                "fillSelected": "#24FFFFFF",
                "hover": "#18FFFFFF",
                "outline": "#24FFFFFF",
                "rim": "#12FFFFFF",
                "popup": "#1A1A1D",
                "input": "#0F0F11",
                "clock": "#F5F5F7",
                "indicator": "#8E8E93"
            ],
            apps: [
                "claude": "#E5A385",
                "codex": "#98DBB0",
                "antigravity": "#9CB9FF",
                "cursor": "#D4D5DF",
                "dsh": "#6081DA",
                "grokBot": "#D4D5DF",
                "other": "#D4D5DF"
            ]
        )
    }
}
