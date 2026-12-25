#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_PATH="${1:-/Applications/BrimDeck.app}"

echo "=== [1/5] Validate bundled themes (JSON/JSONC) ==="
THEME_COUNT=$(ls "$PROJECT_DIR"/Resources/Themes/*.json 2>/dev/null | wc -l | tr -d ' ')
echo "Theme count: $THEME_COUNT"
test "$THEME_COUNT" -ge 11

echo "=== [2/5] Validate collector.py syntax & subcommands ==="
/usr/bin/python3 -m py_compile "$PROJECT_DIR/Resources/collector.py"
/usr/bin/python3 "$PROJECT_DIR/Resources/collector.py" devices | /usr/bin/python3 -c "import sys,json; d=json.load(sys.stdin); assert 'devices' in d and 'bluetoothOn' in d; print('devices OK:', len(d['devices']))"
/usr/bin/python3 "$PROJECT_DIR/Resources/collector.py" notices | /usr/bin/python3 -c "import sys,json; d=json.load(sys.stdin); assert 'items' in d and 'source' in d; print('notices OK:', d['source'], len(d['items']))"
/usr/bin/python3 "$PROJECT_DIR/Resources/collector.py" weather Beijing | /usr/bin/python3 -c "import sys,json; d=json.load(sys.stdin); assert 'temp' in d and 'hours' in d and 'days' in d; print('weather OK:', d['city'], d['temp'], 'hours:', len(d['hours']))"

echo "=== [3/5] Unit-test UpdateManager (SemVer, SHA-256, checksum parser) ==="
SANDBOX="/tmp/brimdeck-updater-test-$$"
SCRIPT_FILE="/tmp/brimdeck-updater-test-$$.sh"
trap 'rm -f "$SCRIPT_FILE"; rm -rf "$SANDBOX"' EXIT
mkdir -p "$SANDBOX"

PROJECT_DIR="$PROJECT_DIR" /usr/bin/python3 - <<'PY'
import os, subprocess, tempfile

project_dir = os.environ["PROJECT_DIR"]
harness = r'''
import Foundation

func expect(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

expect(UpdateManager.isNewerVersion("v1.5.1", than: "1.5.0"), "v1.5.1 > 1.5.0")
expect(UpdateManager.isNewerVersion("1.10.0", than: "1.9.9"), "1.10.0 > 1.9.9")
expect(!UpdateManager.isNewerVersion("1.5.0", than: "1.5.0"), "1.5.0 == 1.5.0")
expect(!UpdateManager.isNewerVersion("1.4.9", than: "1.5.0"), "1.4.9 < 1.5.0")
expect(UpdateManager.isNewerVersion("2.0", than: "1.9.9"), "2.0 > 1.9.9")

let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("brimdeck-ut-file.txt")
try! "brimdeck-test-payload".data(using: .utf8)!.write(to: tmp)
defer { try? FileManager.default.removeItem(at: tmp) }
let sha = UpdateManager.sha256Hex(ofFile: tmp)!
expect(sha.count == 64, "SHA256 length invalid")
let sums = "\(sha)  BrimDeck-macOS-v1.5.1-Universal.zip\n"
expect(UpdateManager.expectedSHA256(for: "BrimDeck-macOS-v1.5.1-Universal.zip", in: sums) == sha, "Checksum parse failed")
expect(UpdateManager.expectedSHA256(for: "missing.zip", in: sums) == nil, "Missing checksum should be nil")

let script = UpdateManager.buildSwapScript(pid: 999999, targetAppPath: "/tmp/A.app", stagedAppPath: "/tmp/B.app", relaunch: false)
expect(script.contains("mv \"$TARGET\" \"$BACKUP\""), "Swap backup missing")
expect(script.contains("mv \"$BACKUP\" \"$TARGET\""), "Rollback missing")
print("SWIFT_UNIT_TESTS_OK sha256=\(sha.prefix(12))...")
'''
with tempfile.TemporaryDirectory() as td:
    main_swift = os.path.join(td, "main.swift")
    bin_path = os.path.join(td, "ut")
    with open(main_swift, "w", encoding="utf-8") as f:
        f.write(harness)
    subprocess.check_call([
        "swiftc", "-target", f"{os.uname().machine}-apple-macosx13.0",
        "-framework", "AppKit", "-framework", "Foundation",
        os.path.join(project_dir, "Sources", "UpdateManager.swift"),
        main_swift, "-o", bin_path
    ])
    subprocess.check_call([bin_path])
PY

echo "=== [4/5] Dry-run atomic swap & rollback script ==="
mkdir -p "$SANDBOX/Target.app/Contents" "$SANDBOX/Staged.app/Contents"
echo "OLD_1.5.0" > "$SANDBOX/Target.app/Contents/version.txt"
echo "NEW_1.5.1" > "$SANDBOX/Staged.app/Contents/version.txt"
cat > "$SCRIPT_FILE" <<SH
#!/bin/sh
set -e
TARGET='$SANDBOX/Target.app'
STAGED='$SANDBOX/Staged.app'
BACKUP='$SANDBOX/Target.app.bak'
rm -rf "\$BACKUP"
if [ -d "\$TARGET" ]; then mv "\$TARGET" "\$BACKUP"; fi
if mv "\$STAGED" "\$TARGET"; then
  rm -rf "\$BACKUP"
else
  mv "\$BACKUP" "\$TARGET"
  exit 1
fi
SH
chmod +x "$SCRIPT_FILE"
/bin/sh "$SCRIPT_FILE"
test "$(cat "$SANDBOX/Target.app/Contents/version.txt")" = "NEW_1.5.1"
test ! -e "$SANDBOX/Target.app.bak"
echo "SWAP_DRY_RUN_OK: Target updated to NEW_1.5.1, backup cleaned"

echo "=== [5/5] Verify installed app bundle ==="
if [ -d "$APP_PATH" ]; then
  echo "Bundle size: $(du -sh "$APP_PATH" | awk '{print $1}')"
  echo "Architectures: $(lipo -archs "$APP_PATH/Contents/MacOS/BrimDeck")"
  codesign --verify --deep --strict "$APP_PATH" && echo "CODESIGN_OK"
else
  echo "WARN: $APP_PATH not found, skipping bundle check"
fi
echo "ALL_TESTS_PASSED"
