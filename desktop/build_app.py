#!/usr/bin/env python3
"""Build a self-contained macOS Sparrow.app and Sparrow.dmg bundle.

Embeds:
- Native Swift AppKit + WKWebView shell (with Strata menu bar telemetry)
- Compiled Sparrow Metal 4 inference engine (build/splash + *.metallib)
- Splash 1.9.3 Python server + install modules + Sparrow Strata Web Panel
- Relocatable standalone Python 3.13 runtime (zero user setup required)
"""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DESKTOP = ROOT / "desktop"
DEFAULT_VERSION = "1.9.3-sparrow.1"
BUNDLE_ID = "io.github.yantianlong.sparrow"
UPSTREAM_VERSION = "1.9.3"


def run(cmd, env=None, cwd=None):
    print("+", " ".join(str(c) for c in cmd), flush=True)
    subprocess.run(cmd, env=env, cwd=cwd, check=True)


def locate_standalone_python(override: str | None) -> Path:
    candidates = []
    if override:
        candidates.append(Path(override))
    candidates += [
        Path("/opt/homebrew/opt/splash/libexec/python"),
        ROOT / "python",
    ]
    for c in candidates:
        py = c / "bin" / "python3"
        if py.exists():
            return c.resolve()
    raise FileNotFoundError(
        "Standalone Python runtime not found. Pass --python-dir or install splash via Homebrew."
    )


def generate_app_icon(out_icns: Path) -> None:
    """Generate a minimalist Strata-styled macOS AppIcon.icns using Pillow + iconutil."""
    py_exe = locate_standalone_python(None) / "bin" / "python3"
    with tempfile.TemporaryDirectory(prefix="sparrow-icon-") as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        render_script = r"""
import math, sys
from pathlib import Path
from PIL import Image, ImageDraw

out_dir = Path(sys.argv[1])
S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
draw = ImageDraw.Draw(img)

# Deep slate-to-emerald subtle Strata squircle background
pad = 86
box = [pad, pad, S - pad, S - pad]
radius = 205

bg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
bdraw = ImageDraw.Draw(bg)
for y in range(pad, S - pad):
    t = (y - pad) / (S - 2 * pad)
    r = int(18 + t * (16 - 18))
    g = int(26 + t * (62 - 26))
    b = int(30 + t * (48 - 30))
    bdraw.line([(pad, y), (S - pad, y)], fill=(r, g, b, 255))

mask = Image.new("L", (S, S), 0)
mdraw = ImageDraw.Draw(mask)
mdraw.rounded_rectangle(box, radius=radius, fill=255)
img.paste(bg, (0, 0), mask)

# Subtle emerald top glow ring
ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
rdraw = ImageDraw.Draw(ring)
rdraw.rounded_rectangle([pad + 4, pad + 4, S - pad - 4, S - pad - 4], radius=radius - 4, outline=(47, 194, 138, 120), width=6)
img = Image.alpha_composite(img, ring)

# Crisp geometric white sparrow emblem
fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
fdraw = ImageDraw.Draw(fg)
pts = [
    (250, 710),
    (360, 495),
    (515, 360),
    (660, 310),
    (775, 338),
    (685, 398),
    (680, 505),
    (590, 610),
    (445, 675),
    (250, 710),
]
fdraw.polygon(pts, fill=(244, 248, 246, 255))

# Emerald wing accent cut
wing = [
    (340, 645),
    (470, 520),
    (605, 455),
    (535, 575),
    (420, 635),
]
fdraw.polygon(wing, fill=(47, 194, 138, 255))

# Small eye dot
fdraw.ellipse([645, 345, 667, 367], fill=(16, 40, 34, 255))

img = Image.alpha_composite(img, fg)

sizes = [16, 32, 64, 128, 256, 512]
for sz in sizes:
    img.resize((sz, sz), Image.LANCZOS).save(out_dir / f"icon_{sz}x{sz}.png")
    img.resize((sz * 2, sz * 2), Image.LANCZOS).save(out_dir / f"icon_{sz}x{sz}@2x.png")
"""
        run([str(py_exe), "-c", render_script, str(iconset)])
        run(["iconutil", "-c", "icns", str(iconset), "-o", str(out_icns)])


def build_swift_binary(out_bin: Path) -> None:
    env = os.environ.copy()
    xcode = Path("/Applications/Xcode.app/Contents/Developer")
    if xcode.exists() and not env.get("DEVELOPER_DIR"):
        env["DEVELOPER_DIR"] = str(xcode)
    run(
        [
            "xcrun",
            "swiftc",
            "-O",
            "-parse-as-library",
            "-target",
            "arm64-apple-macosx14.0",
            "-framework",
            "AppKit",
            "-framework",
            "WebKit",
            str(DESKTOP / "SparrowApp.swift"),
            "-o",
            str(out_bin),
        ],
        env=env,
    )


def write_info_plist(plist_path: Path, version: str) -> None:
    short_version = version.split("-")[0]
    plist = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Sparrow</string>
  <key>CFBundleExecutable</key>
  <string>Sparrow</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>{BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Sparrow</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>{short_version}</string>
  <key>CFBundleVersion</key>
  <string>{version}</string>
  <key>LSArchitecturePriority</key>
  <array><string>arm64</string></array>
  <key>LSMinimumSystemVersion</key>
  <string>26.4</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
  </dict>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
"""
    plist_path.write_text(plist, encoding="utf-8")


def stage_runtime(runtime_dir: Path, python_src: Path, version: str) -> None:
    runtime_dir.mkdir(parents=True, exist_ok=True)
    (runtime_dir / "engine").mkdir(parents=True, exist_ok=True)
    (runtime_dir / "docs").mkdir(parents=True, exist_ok=True)

    # Core compiled engine
    for f in ("splash", "splash.metallib", "host-step.metallib"):
        src = ROOT / "build" / f
        if src.exists():
            shutil.copy2(src, runtime_dir / "engine" / f)
    assert (runtime_dir / "engine" / "splash").exists(), "Missing build/splash binary"

    # Python runtime modules & panel
    for d in ("install", "server", "panel"):
        shutil.copytree(
            ROOT / d,
            runtime_dir / d,
            ignore=shutil.ignore_patterns("__pycache__", "*.pyc", ".DS_Store", "settings.json"),
        )
    for f in ("sparrow", "LICENSE", "NOTICE", "THIRD_PARTY_NOTICES", "README.md", "README_CN.md"):
        if (ROOT / f).exists():
            shutil.copy2(ROOT / f, runtime_dir / f)
    if (ROOT / "docs" / "sparrow-optimizations.md").exists():
        shutil.copy2(ROOT / "docs" / "sparrow-optimizations.md", runtime_dir / "docs" / "sparrow-optimizations.md")

    (runtime_dir / "release.json").write_text(
        json.dumps({"version": version, "channel": "sparrow", "upstream": UPSTREAM_VERSION}, indent=2) + "\n",
        encoding="utf-8",
    )

    # Copy standalone relocatable Python runtime (preserving symlinks)
    shutil.copytree(python_src, runtime_dir / "python", symlinks=True)


DMG_README_FILENAME = "首次打开必看-README.txt"
DMG_README_TEXT = """================================================================
  Sparrow · 首次打开提示（必看） / First-Launch Guide
================================================================

【中文说明】
1. 请先将 Sparrow.app 拖入右侧的 Applications（应用程序）文件夹。
2. 首次打开如果遇到 macOS 报错：
   “已损坏，无法打开，你应该将它移到废纸篓。”

   这是因为开源免费构建未经过苹果付费公证，并非文件损坏！
   按下面步骤 5 秒即可解决：

   ① 打开 macOS 自带的「终端」（Terminal）；
   ② 输入以下命令：

        xattr -cr 

      ⚠️ 重要提醒：在 -cr 后面一定要加上一个空格！
   ③ 直接把「应用程序」里的 Sparrow.app 图标拖动到终端窗口里面；
   ④ 按下回车键（Enter），之后即可正常双击打开 Sparrow.app。

----------------------------------------------------------------

[English]
1. Drag Sparrow.app into the Applications folder first.
2. If macOS shows on first launch:
   "Sparrow is damaged and can't be opened. You should move it to the Trash."

   This happens because free community builds are ad-hoc signed
   (not Apple-notarized) — the app is NOT damaged. Fix it in 5 seconds:

   1) Open Terminal;
   2) Type:

        xattr -cr 

      IMPORTANT: Include a trailing space after -cr!
   3) Drag the Sparrow.app icon from Applications into the Terminal window;
   4) Press Return (Enter), then double-click Sparrow.app to launch normally.

================================================================
GitHub: https://github.com/YanTianlong-01/sparrow
"""


def create_dmg(app_path: Path, dmg_path: Path) -> None:
    if dmg_path.exists():
        dmg_path.unlink()
    with tempfile.TemporaryDirectory(prefix="sparrow-dmg-") as tmp:
        stage = Path(tmp) / "dmg-root"
        stage.mkdir()
        shutil.copytree(app_path, stage / "Sparrow.app", symlinks=True)
        os.symlink("/Applications", stage / "Applications")
        (stage / DMG_README_FILENAME).write_text(DMG_README_TEXT, encoding="utf-8")
        run(
            [
                "hdiutil",
                "create",
                "-volname",
                "Sparrow",
                "-srcfolder",
                str(stage),
                "-ov",
                "-format",
                "UDZO",
                str(dmg_path),
            ]
        )


def write_sha256(file_path: Path) -> None:
    h = hashlib.sha256()
    with file_path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    sha_path = file_path.with_suffix(file_path.suffix + ".sha256")
    sha_path.write_text(f"{h.hexdigest()}  {file_path.name}\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser(description="Build Sparrow.app and Sparrow.dmg")
    ap.add_argument("--version", default=DEFAULT_VERSION)
    ap.add_argument("--python-dir", default=None)
    ap.add_argument("--sign", default="-", help="codesign identity (default '-' ad-hoc)")
    ap.add_argument("--no-dmg", action="store_true")
    args = ap.parse_args()

    python_src = locate_standalone_python(args.python_dir)
    dist = ROOT / "dist"
    dist.mkdir(parents=True, exist_ok=True)
    app_dir = dist / "Sparrow.app"
    if app_dir.exists():
        shutil.rmtree(app_dir)

    contents = app_dir / "Contents"
    macos_dir = contents / "MacOS"
    res_dir = contents / "Resources"
    macos_dir.mkdir(parents=True)
    res_dir.mkdir(parents=True)

    print("1/5 Building native Swift binary...", flush=True)
    build_swift_binary(macos_dir / "Sparrow")

    print("2/5 Generating Strata AppIcon.icns...", flush=True)
    generate_app_icon(res_dir / "AppIcon.icns")
    write_info_plist(contents / "Info.plist", args.version)

    print(f"3/5 Staging self-contained runtime + Python from {python_src}...", flush=True)
    stage_runtime(res_dir / "runtime", python_src, args.version)

    print(f"4/5 Signing Sparrow.app (identity={args.sign})...", flush=True)
    run(["codesign", "--force", "--deep", "--sign", args.sign, str(app_dir)])

    if not args.no_dmg:
        dmg_path = dist / f"Sparrow-v{args.version}-macos-arm64.dmg"
        print(f"5/5 Packaging {dmg_path.name}...", flush=True)
        create_dmg(app_dir, dmg_path)
        write_sha256(dmg_path)
        print(f"DONE: {app_dir} ({dmg_path.stat().st_size / (1 << 20):.1f} MiB DMG)", flush=True)
    else:
        print(f"DONE: {app_dir}", flush=True)


if __name__ == "__main__":
    main()
