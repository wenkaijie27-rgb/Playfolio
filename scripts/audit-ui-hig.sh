#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FAILS=0
pass() { printf "PASS  %s\n" "$1"; }
fail() { printf "FAIL  %s\n" "$1"; if [[ -n "${2:-}" ]]; then printf "      %s\n" "$2"; fi; FAILS=$((FAILS + 1)); }
warn() { printf "WARN  %s\n" "$1"; }

echo "=== Playfolio UI & Apple HIG Automated Audit ==="

# 1. Zero @State in UI targets
OUT=$(grep -rnE '\b@State\s' Sources/HakuPlay Sources/HakuOCR Sources/HakuWebRuntime 2>/dev/null || true)
if [[ -z "$OUT" ]]; then pass "Zero @State in HakuPlay/HakuOCR/HakuWebRuntime"; else fail "Found @State usage" "$OUT"; fi

# 2. Zero runModal()
OUT=$(grep -rnE '\brunModal\s*\(' Sources 2>/dev/null || true)
if [[ -z "$OUT" ]]; then pass "Zero runModal() in Sources/"; else fail "Found runModal() usage" "$OUT"; fi

# 3. Zero Safari marketing copy (allow Chrome/Safari HTTP User-Agent)
OUT=$(grep -rn 'Safari' Sources 2>/dev/null | grep -v 'AppleWebKit/' | grep -v 'symbol: "safari"' || true)
if [[ -z "$OUT" ]]; then pass "Zero Safari marketing copy in Sources/"; else fail "Found Safari copy" "$OUT"; fi

# 4. Zero trailing checkmark inside sidebarRow / settingsSidebarRow
SIDEBAR_CHECK=$(python3 - <<'PY'
from pathlib import Path
issues = []
for path_str, fn_name in [
    ("Sources/HakuPlay/Views/ContentView.swift", "func sidebarRow"),
    ("Sources/HakuPlay/Views/SettingsView.swift", "func settingsSidebarRow"),
]:
    text = Path(path_str).read_text(encoding="utf-8")
    idx = text.find(fn_name)
    if idx == -1:
        issues.append(f"{path_str}: missing {fn_name}")
        continue
    snippet = text[idx:idx+1800]
    if 'systemName: "checkmark"' in snippet or "checkmark.circle" in snippet:
        issues.append(f"{path_str}: {fn_name} contains checkmark icon")
print("\n".join(issues))
PY
)
if [[ -z "$SIDEBAR_CHECK" ]]; then pass "No trailing checkmark icons in main/settings sidebars"; else fail "Sidebar checkmark violation" "$SIDEBAR_CHECK"; fi

# 5. Zero hardcoded English alert / panel titles in HakuPlay & HakuWebRuntime
HARDCODED_UI=$(grep -rnE '\.alert\("[A-Za-z]|panel\.(title|prompt|message)\s*=\s*"[A-Za-z]' Sources/HakuPlay Sources/HakuWebRuntime 2>/dev/null || true)
if [[ -z "$HARDCODED_UI" ]]; then pass "Zero hardcoded English alert/panel titles"; else fail "Hardcoded English alert/panel titles found" "$HARDCODED_UI"; fi

# 6. AppearanceManager must not override NSApp.applicationIconImage to non-nil when Assets.car exists
ICON_OVERRIDE=$(grep -nE 'NSApp\.applicationIconImage\s*=' Sources/HakuPlay/UI/AppearanceManager.swift 2>/dev/null | grep -v 'nil' | grep -v 'fallback' || true)
NON_FALLBACK_OVERRIDE=$(python3 - <<'PY'
from pathlib import Path
lines = Path("Sources/HakuPlay/UI/AppearanceManager.swift").read_text(encoding="utf-8").splitlines()
bad = []
for i, line in enumerate(lines, 1):
    if "NSApp.applicationIconImage" in line and "= nil" not in line:
        # Only permitted inside the Assets.car-absent fallback block
        context = "\n".join(lines[max(0, i-12):i])
        if "AppIconNight" not in context and "AppIcon" not in context:
            bad.append(f"L{i}: {line.strip()}")
print("\n".join(bad))
PY
)
if [[ -z "$NON_FALLBACK_OVERRIDE" ]]; then pass "AppearanceManager keeps native Assets.car Dock icon"; else fail "Unexpected NSApp.applicationIconImage override" "$NON_FALLBACK_OVERRIDE"; fi

# 7. Zero fake space-padded menu checkmarks in HakuPlayApp.swift and OCROverlayWindowController.swift
FAKE_CHECK=$(grep -nE '"\s*✓\s+"' Sources/HakuPlay/HakuPlayApp.swift Sources/HakuOCR/OCROverlayWindowController.swift 2>/dev/null || true)
if [[ -z "$FAKE_CHECK" ]]; then pass "Zero space-padded fake checkmarks in App/Translator menus"; else fail "Fake menu checkmark found" "$FAKE_CHECK"; fi

# 8. Icon inset ratio check (standard macOS 76%-85%, matching Apple Books 80.5%)
INSET_CHECK=$(swift -e '
import AppKit
var bad: [String] = []
var summary: [String] = []
for p in ["Resources/AppIcon.icns", "Resources/AppIconNight.icns"] {
    guard let img = NSImage(contentsOfFile: p),
          let rep = img.representations.compactMap({ $0 as? NSBitmapImageRep }).max(by: { $0.pixelsWide < $1.pixelsWide }) else {
        bad.append("\(p): unreadable"); continue
    }
    let w = rep.pixelsWide, h = rep.pixelsHigh
    var minX = w, maxX = -1
    let step = max(1, w / 128)
    for y in stride(from: 0, to: h, by: step) {
        for x in stride(from: 0, to: w, by: step) {
            if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.15 {
                minX = min(minX, x); maxX = max(maxX, x)
            }
        }
    }
    let fill = Double(maxX - minX) / Double(w) * 100.0
    summary.append("\(p)=\(String(format: "%.1f%%", fill))")
    if fill < 74.0 || fill > 87.0 {
        bad.append("\(p): fillRatio=\(String(format: "%.1f%%", fill)) outside 74%-87% (Apple Books is ~80.5%)")
    }
}
if bad.isEmpty {
    print("OK:" + summary.joined(separator: ", "))
} else {
    print("FAIL:" + bad.joined(separator: " | "))
}
' 2>&1)
if [[ "$INSET_CHECK" == OK:* ]]; then pass "Icon inset ratio (${INSET_CHECK#OK:})"; else fail "Icon inset ratio out of macOS spec" "$INSET_CHECK"; fi

# 9. Dark-mode icon contrast check via ictool (when installed)
ICTOOL="/Applications/Icon Composer.app/Contents/Executables/ictool"
if [[ -x "$ICTOOL" && -d "Resources/Playfolio.icon" ]]; then
    DARK_CHECK=$(TMP_DIR=$(mktemp -d)
        "$ICTOOL" "Resources/Playfolio.icon" --export-image --output-file "$TMP_DIR/def.png" --platform macOS --rendition Default --width 256 --height 256 --scale 1 --design-generation 27 >/dev/null 2>&1 || true
        "$ICTOOL" "Resources/Playfolio.icon" --export-image --output-file "$TMP_DIR/dark.png" --platform macOS --rendition Dark --width 256 --height 256 --scale 1 --design-generation 27 >/dev/null 2>&1 || true
        swift -e "
import AppKit
func avgRGB(_ path: String, _ x: Int, _ y: Int) -> Double? {
    guard let img = NSImage(contentsOfFile: path), let rep = NSBitmapImageRep(data: img.tiffRepresentation!),
          let c = rep.colorAt(x: x, y: y) else { return nil }
    return (c.redComponent + c.greenComponent + c.blueComponent) / 3.0 * 255.0
}
// Sample front Vanilla card body top area (approx x=165, y=65 in 256x256 top-down)
guard let defLuma = avgRGB(\"$TMP_DIR/def.png\", 165, 65),
      let darkLuma = avgRGB(\"$TMP_DIR/dark.png\", 165, 65) else {
    print(\"FAIL:Could not sample ictool output\"); exit(0)
}
if defLuma > 180 && darkLuma < 110 {
    print(\"OK:Default=\(Int(defLuma)),Dark=\(Int(darkLuma))\")
} else {
    print(\"FAIL:Default=\(Int(defLuma)) (want >180), Dark=\(Int(darkLuma)) (want <110)\")
}
"
        rm -rf "$TMP_DIR"
    )
    if [[ "$DARK_CHECK" == OK:* ]]; then pass "Icon dark-mode front card contrast (${DARK_CHECK#OK:})"; else fail "Icon dark-mode card is too bright" "$DARK_CHECK"; fi
else
    warn "ictool not installed; skipped dark-mode icon render contrast check"
fi

# 10. Zero double-chevron borderless menus (manual chevron without .menuIndicator(.hidden))
DOUBLE_CHEVRON=$(python3 - <<'PY'
from pathlib import Path
import re

bad = []
for p in Path("Sources").rglob("*.swift"):
    lines = p.read_text(encoding="utf-8").splitlines()
    for i, line in enumerate(lines):
        if ".menuStyle(.borderlessButton)" in line:
            window_before = "\n".join(lines[max(0, i-16):i])
            window_after = "\n".join(lines[i:min(len(lines), i+4)])
            has_manual_chevron = bool(re.search(r'chevron\.(down|up\.chevron\.down)', window_before))
            has_hidden = ".menuIndicator(.hidden)" in window_after
            if has_manual_chevron and not has_hidden:
                bad.append(f"{p}:{i+1}: manual chevron inside borderless menu missing .menuIndicator(.hidden)")
print("\n".join(bad))
PY
)
if [[ -z "$DOUBLE_CHEVRON" ]]; then pass "Zero unhidden double-chevron borderless menus"; else fail "Double-chevron borderless menu found" "$DOUBLE_CHEVRON"; fi

# 11. Strict Apple TV 3D tilt scoping
PARALLAX_BAD=$(python3 - <<'PY'
from pathlib import Path

bad = []
allowed_btn = {
    Path("Sources/HakuPlay/UI/ParallaxSurface.swift"),
    Path("Sources/HakuPlay/Views/StatusPopoverView.swift"),
}
for p in Path("Sources").rglob("*.swift"):
    text = p.read_text(encoding="utf-8")
    if "AppleTVParallaxSurface" in text:
        bad.append(f"{p}: AppleTVParallaxSurface must remain removed")
    if "AppleTVParallaxButton" in text and p not in allowed_btn:
        bad.append(f"{p}: AppleTVParallaxButton is only allowed inside StatusPopoverView action tiles")
print("\n".join(bad))
PY
)
if [[ -z "$PARALLAX_BAD" ]]; then pass "Strict Apple TV 3D tilt scoping"; else fail "Apple TV 3D tilt misuse found" "$PARALLAX_BAD"; fi

# 12. Zero bare user-facing legacy AI branding strings (OpenAI protocol names allowed)
AI_COPY_BAD=$(python3 - <<'PY'
from pathlib import Path
import re

patterns = [
    r'"[^"]*AI 与翻译[^"]*"',
    r'"[^"]*AI 排障[^"]*"',
    r'"[^"]*AI & Translation[^"]*"',
    r'"[^"]*AI Troubleshooter[^"]*"',
    r'"[^"]*复制给 AI[^"]*"',
    r'"[^"]*Copy for AI[^"]*"',
    r'"[^"]*导入 AI 修复[^"]*"',
    r'"[^"]*AI 修复方案[^"]*"',
    r'"[^"]*AI 翻译配置[^"]*"',
]
rx = re.compile("|".join(patterns))
bad = []
for p in Path("Sources").rglob("*.swift"):
    for i, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
        stripped = line.lstrip()
        if stripped.startswith("//"):
            continue
        if "OpenAI" in line:
            continue
        if rx.search(line):
            bad.append(f"{p}:{i}: {stripped}")
print("\n".join(bad))
PY
)
if [[ -z "$AI_COPY_BAD" ]]; then pass "Zero bare user-facing legacy AI branding copy"; else fail "Legacy AI branding copy found" "$AI_COPY_BAD"; fi

# 13. git diff --check
DIFF_CHECK=$(git diff --check 2>&1 || true)
if [[ -z "$DIFF_CHECK" ]]; then pass "git diff --check clean"; else fail "git diff --check reported whitespace/conflict issues" "$DIFF_CHECK"; fi

echo "------------------------------------------------"
if [[ "$FAILS" -gt 0 ]]; then
    echo "AUDIT FAILED: $FAILS check(s) failed."
    exit 1
fi
echo "AUDIT PASSED: all checks green."
