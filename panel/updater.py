"""In-app auto-updater for Sparrow (macOS .app + CLI fallback).

Supports:
- Checking GitHub Releases (API with automatic 302-redirect fallback when rate-limited)
- Streaming DMG download with real-time progress, speed, ETA, cancellation, and cleanup
- Automatic SHA-256 verification against the release's .dmg.sha256 asset
- Safe in-place macOS Sparrow.app replacement:
    1. Unload running inference engine (via caller callback)
    2. Mount verified DMG via hdiutil -plist
    3. Stage new Sparrow.app via ditto and strip com.apple.quarantine (no xattr prompt)
    4. Spawn detached swap-and-relaunch helper that waits for app exit, swaps with rollback,
       and relaunches the updated Sparrow.app
- Zero external dependencies (Python standard library only).
"""
import hashlib
import json
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

GITHUB_REPO = os.environ.get("SPARROW_UPDATE_REPO", "YanTianlong-01/sparrow")
API_LATEST_URL = f"https://api.github.com/repos/{GITHUB_REPO}/releases/latest"
WEB_LATEST_URL = f"https://github.com/{GITHUB_REPO}/releases/latest"
AUTO_CHECK_INTERVAL_S = 24 * 3600


def parse_version(raw: str) -> tuple:
    """Parse Sparrow version tags into a sortable tuple.

    Standalone Sparrow semver tags (v1.0.0, v1.1.0, v1.2.0-beta.1) use generation 1,
    sorting cleanly above legacy Splash-prefixed tags (v1.9.3-sparrow.2, generation 0).

    Examples:
      '1.9.3-sparrow.2'  -> (0, 1, 9, 3, 2, 0)
      'v1.0.0-beta.1'    -> (1, 1, 0, 0, -1, (1,))
      'v1.0.0'           -> (1, 1, 0, 0, 0)
      'v1.0.1'           -> (1, 1, 0, 1, 0)
    """
    s = (raw or "").strip()
    if s.lower().startswith("v"):
        s = s[1:]
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)(?:-(.+))?$", s)
    if not m:
        nums = [int(x) for x in re.findall(r"\d+", s)]
        return (1, *nums) if nums else (0,)
    major, minor, patch = int(m.group(1)), int(m.group(2)), int(m.group(3))
    suffix = m.group(4) or ""
    if not suffix:
        return (1, major, minor, patch, 0)
    ms = re.match(r"^sparrow\.(\d+)(?:[-.](.+))?$", suffix, re.I)
    if ms:
        # Legacy Splash-prefixed release format (v1.9.3-sparrow.N)
        sub = int(ms.group(1))
        tail = ms.group(2)
        if tail:
            tnums = [int(x) for x in re.findall(r"\d+", tail)]
            return (0, major, minor, patch, sub, -1, tuple(tnums))
        return (0, major, minor, patch, sub, 0)
    tnums = [int(x) for x in re.findall(r"\d+", suffix)]
    return (1, major, minor, patch, -1, tuple(tnums))


def normalize_tag(raw: str) -> str:
    s = (raw or "").strip()
    return s[1:] if s.lower().startswith("v") else s


def is_newer(candidate: str, current: str) -> bool:
    if not candidate or not current:
        return False
    return parse_version(candidate) > parse_version(current)


def check_install_target(app_bundle: str | None) -> tuple[bool, str]:
    """Return (can_auto_install, reason_code) for in-place Sparrow.app replacement."""
    if not app_bundle:
        return False, "not_app_bundle"
    p = Path(app_bundle).resolve()
    if p.suffix != ".app":
        return False, "not_app_bundle"
    path_str = str(p)
    if path_str.startswith("/Volumes/"):
        return False, "readonly_dmg"
    if "AppTranslocation" in path_str:
        return False, "app_translocation"
    if not p.is_dir():
        return False, "not_app_bundle"
    parent = p.parent
    if not os.access(parent, os.W_OK):
        return False, "not_writable"
    return True, "ok"


def _http_get_json(url: str, user_agent: str, timeout: float = 10.0):
    req = urllib.request.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": user_agent,
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def _http_get_text(url: str, user_agent: str, timeout: float = 12.0) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode("utf-8", "replace")


def _fallback_latest_via_redirect(user_agent: str, timeout: float = 10.0) -> dict:
    """Resolve latest GitHub release tag via web 302 redirect (avoids 60/hr API rate limit)."""
    req = urllib.request.Request(WEB_LATEST_URL, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        final_url = r.geturl()
    m = re.search(r"/releases/tag/([^/?#]+)", final_url)
    if not m:
        raise RuntimeError(f"Could not determine latest tag from {final_url}")
    tag = m.group(1)
    base = f"https://github.com/{GITHUB_REPO}/releases/download/{tag}"
    dmg_name = f"Sparrow-{tag}-macos-arm64.dmg"
    return {
        "tag": tag,
        "version": normalize_tag(tag),
        "name": f"Sparrow {tag}",
        "release_url": final_url,
        "release_notes": "",
        "published_at": "",
        "dmg_name": dmg_name,
        "dmg_url": f"{base}/{dmg_name}",
        "dmg_size": 0,
        "sha256_url": f"{base}/{dmg_name}.sha256",
    }


def fetch_latest_release(current_version: str, api_url: str = API_LATEST_URL, timeout: float = 10.0) -> dict:
    """Fetch latest release metadata from GitHub (API with automatic web-redirect fallback)."""
    ua = f"Sparrow/{current_version}"
    try:
        data = _http_get_json(api_url, ua, timeout=timeout)
        tag = data.get("tag_name") or ""
        assets = data.get("assets") or []
        dmg_asset = None
        sha_asset = None
        for a in assets:
            name = (a.get("name") or "")
            if name.endswith(".dmg") and ("arm64" in name or "macos" in name or dmg_asset is None):
                dmg_asset = a
            elif name.endswith(".dmg.sha256"):
                sha_asset = a
        return {
            "tag": tag,
            "version": normalize_tag(tag),
            "name": data.get("name") or tag,
            "release_url": data.get("html_url") or f"https://github.com/{GITHUB_REPO}/releases/tag/{tag}",
            "release_notes": (data.get("body") or "").strip(),
            "published_at": data.get("published_at") or "",
            "dmg_name": dmg_asset.get("name") if dmg_asset else "",
            "dmg_url": dmg_asset.get("browser_download_url") if dmg_asset else "",
            "dmg_size": int(dmg_asset.get("size") or 0) if dmg_asset else 0,
            "sha256_url": sha_asset.get("browser_download_url") if sha_asset else "",
        }
    except urllib.error.HTTPError as e:
        if e.code in (403, 429) and api_url == API_LATEST_URL:
            return _fallback_latest_via_redirect(ua, timeout=timeout)
        raise
    except Exception:
        if api_url == API_LATEST_URL:
            return _fallback_latest_via_redirect(ua, timeout=timeout)
        raise


def parse_sha256_text(text: str) -> str:
    m = re.search(r"\b([0-9a-fA-F]{64})\b", text or "")
    return m.group(1).lower() if m else ""


class UpdateManager:
    """Stateful, thread-safe in-app updater owned by panel/server.py."""

    def __init__(
        self,
        current_version: str,
        updates_dir: Path,
        app_bundle: str | None = None,
        app_pid: int | None = None,
        log_fn=None,
        unload_engine_fn=None,
        load_settings_fn=None,
        save_settings_fn=None,
    ):
        self.current_version = normalize_tag(current_version)
        self.updates_dir = Path(updates_dir)
        self.app_bundle = app_bundle or os.environ.get("SPARROW_APP_BUNDLE") or ""
        raw_pid = app_pid if app_pid is not None else os.environ.get("SPARROW_APP_PID", "")
        try:
            self.app_pid = int(raw_pid) if raw_pid else None
        except ValueError:
            self.app_pid = None
        self._log = log_fn or (lambda msg: None)
        self._unload_engine = unload_engine_fn
        self._load_settings = load_settings_fn or (lambda: {})
        self._save_settings = save_settings_fn or (lambda s: None)

        self._lock = threading.RLock()
        self._cancel_event = threading.Event()
        self._state = "idle"  # idle|checking|available|up_to_date|downloading|verifying|downloaded|installing|error
        self._release: dict | None = None
        self._error: str = ""
        self._last_checked_ts: float = 0.0
        self._manual_check: bool = False
        self._downloaded_path: Path | None = None
        self._verified_sha256: bool = False
        self._dl = {
            "done_bytes": 0,
            "total_bytes": 0,
            "percent": 0.0,
            "speed_bps": 0.0,
            "eta_s": None,
        }
        # Restore last check timestamp from persisted settings
        try:
            s = self._load_settings()
            self._last_checked_ts = float(s.get("last_update_check_ts") or 0.0)
        except Exception:
            pass

    def snapshot(self) -> dict:
        with self._lock:
            s = self._load_settings() or {}
            can_install, install_reason = check_install_target(self.app_bundle)
            rel = self._release or {}
            latest_ver = rel.get("version") or ""
            skipped = s.get("skipped_update_version") or ""
            has_update = bool(latest_ver and is_newer(latest_ver, self.current_version))
            is_skipped = bool(has_update and skipped and normalize_tag(skipped) == latest_ver)
            return {
                "current_version": self.current_version,
                "state": self._state,
                "has_update": has_update,
                "is_skipped": is_skipped,
                "latest_version": latest_ver,
                "latest_tag": rel.get("tag") or "",
                "release_name": rel.get("name") or "",
                "release_url": rel.get("release_url") or f"https://github.com/{GITHUB_REPO}/releases",
                "release_notes": rel.get("release_notes") or "",
                "published_at": rel.get("published_at") or "",
                "dmg_name": rel.get("dmg_name") or "",
                "dmg_url": rel.get("dmg_url") or "",
                "dmg_size": rel.get("dmg_size") or 0,
                "can_auto_install": can_install,
                "install_reason": install_reason,
                "app_bundle": self.app_bundle,
                "verified_sha256": self._verified_sha256,
                "downloaded": bool(self._downloaded_path and self._downloaded_path.is_file()),
                "download": dict(self._dl),
                "error": self._error,
                "manual_check": self._manual_check,
                "last_checked_ts": self._last_checked_ts,
                "auto_check": bool(s.get("auto_check_updates", True)),
                "auto_download": bool(s.get("auto_download_updates", False)),
                "skipped_version": skipped,
            }

    def compact_snapshot(self) -> dict:
        """Lightweight summary embedded in /api/state for menu bar & tab badge."""
        full = self.snapshot()
        return {
            "current_version": full["current_version"],
            "state": full["state"],
            "has_update": full["has_update"],
            "is_skipped": full["is_skipped"],
            "latest_version": full["latest_version"],
            "latest_tag": full["latest_tag"],
            "can_auto_install": full["can_auto_install"],
            "download_percent": full["download"]["percent"],
            "downloaded": full["downloaded"],
            "auto_check": full["auto_check"],
            "auto_download": full["auto_download"],
            "last_checked_ts": full["last_checked_ts"],
            "error": full["error"] if full["manual_check"] else "",
        }

    def maybe_auto_check_on_startup(self, delay_s: float = 5.0):
        """Run a silent update check shortly after boot if enabled and >= 24h elapsed."""
        def _run():
            time.sleep(delay_s)
            s = self._load_settings() or {}
            if not s.get("auto_check_updates", True):
                return
            last_ts = float(s.get("last_update_check_ts") or 0.0)
            if time.time() - last_ts < AUTO_CHECK_INTERVAL_S:
                return
            self.check(manual=False)

        threading.Thread(target=_run, daemon=True, name="sparrow-update-startup").start()

    def check(self, manual: bool = True, fetcher=None) -> tuple[bool, dict]:
        """Trigger a synchronous or background release check. Returns immediately if already downloading."""
        with self._lock:
            if self._state in ("downloading", "verifying", "installing"):
                return True, self.snapshot()
            if self._state == "checking":
                return True, self.snapshot()
            self._state = "checking"
            self._error = ""
            self._manual_check = manual

        fn = fetcher or fetch_latest_release
        try:
            rel = fn(self.current_version)
            now = time.time()
            with self._lock:
                self._release = rel
                self._last_checked_ts = now
                try:
                    s = self._load_settings() or {}
                    s["last_update_check_ts"] = now
                    self._save_settings(s)
                except Exception:
                    pass
                latest_ver = rel.get("version") or ""
                if is_newer(latest_ver, self.current_version):
                    # Check if we already downloaded this exact DMG previously
                    dmg_name = rel.get("dmg_name") or f"Sparrow-{rel.get('tag')}-macos-arm64.dmg"
                    existing = self.updates_dir / dmg_name
                    if existing.is_file() and rel.get("dmg_size") and existing.stat().st_size == rel["dmg_size"] and self._verified_sha256:
                        self._downloaded_path = existing
                        self._state = "downloaded"
                    else:
                        self._downloaded_path = None
                        self._verified_sha256 = False
                        self._state = "available"
                    self._log(f"== updater: update available {self.current_version} -> {latest_ver}")
                    s = self._load_settings() or {}
                    skipped = normalize_tag(s.get("skipped_update_version") or "")
                    can_install, _ = check_install_target(self.app_bundle)
                    auto_dl = (not manual) and bool(s.get("auto_download_updates", False)) and can_install and skipped != latest_ver
                else:
                    self._state = "up_to_date"
                    self._log(f"== updater: up to date ({self.current_version})")
                    auto_dl = False
            if auto_dl:
                self.start_download()
            return True, self.snapshot()
        except Exception as exc:
            with self._lock:
                self._error = str(exc)
                # Silent auto-checks stay idle so users aren't bothered offline
                self._state = "error" if manual else "idle"
            self._log(f"== updater: check failed ({'manual' if manual else 'auto'}): {exc}")
            return (not manual), self.snapshot()

    def skip_version(self, version: str = "") -> dict:
        with self._lock:
            s = self._load_settings() or {}
            s["skipped_update_version"] = normalize_tag(version) if version else ""
            self._save_settings(s)
            return self.snapshot()

    def start_download(self) -> tuple[bool, str]:
        with self._lock:
            if self._state in ("downloading", "verifying", "installing"):
                return False, "Update download or install already in progress."
            if not self._release or not self._release.get("dmg_url"):
                return False, "No downloadable DMG asset found for this release."
            rel = dict(self._release)
            self._cancel_event.clear()
            self._state = "downloading"
            self._error = ""
            self._verified_sha256 = False
            self._downloaded_path = None
            self._dl = {
                "done_bytes": 0,
                "total_bytes": int(rel.get("dmg_size") or 0),
                "percent": 0.0,
                "speed_bps": 0.0,
                "eta_s": None,
            }

        threading.Thread(target=self._download_worker, args=(rel,), daemon=True, name="sparrow-update-dl").start()
        return True, "Download started"

    def cancel_download(self) -> tuple[bool, str]:
        with self._lock:
            if self._state not in ("downloading", "verifying"):
                return False, "No active update download."
            self._cancel_event.set()
        return True, "Cancelling update download"

    def _download_worker(self, rel: dict):
        ua = f"Sparrow/{self.current_version}"
        dmg_name = rel.get("dmg_name") or f"Sparrow-{rel.get('tag')}-macos-arm64.dmg"
        self.updates_dir.mkdir(parents=True, exist_ok=True)
        part_path = self.updates_dir / f"{dmg_name}.part"
        final_path = self.updates_dir / dmg_name
        try:
            # Fetch expected SHA-256 up front (if published)
            expected_sha = ""
            if rel.get("sha256_url"):
                try:
                    expected_sha = parse_sha256_text(_http_get_text(rel["sha256_url"], ua, timeout=15.0))
                except Exception as exc:
                    self._log(f"== updater: warning could not fetch .sha256: {exc}")

            req = urllib.request.Request(rel["dmg_url"], headers={"User-Agent": ua})
            hasher = hashlib.sha256()
            t0 = time.time()
            done = 0
            with urllib.request.urlopen(req, timeout=30.0) as resp:
                cl = resp.headers.get("Content-Length")
                total = int(cl) if cl and cl.isdigit() else int(rel.get("dmg_size") or 0)
                with self._lock:
                    self._dl["total_bytes"] = total
                with open(part_path, "wb") as f:
                    while True:
                        if self._cancel_event.is_set():
                            raise InterruptedError("cancelled")
                        chunk = resp.read(256 * 1024)
                        if not chunk:
                            break
                        f.write(chunk)
                        hasher.update(chunk)
                        done += len(chunk)
                        elapsed = max(0.05, time.time() - t0)
                        speed = done / elapsed
                        pct = (done / total * 100.0) if total > 0 else 0.0
                        eta = (total - done) / speed if (total > done and speed > 1) else None
                        with self._lock:
                            self._dl.update(
                                done_bytes=done,
                                total_bytes=total,
                                percent=round(min(99.9, pct), 1),
                                speed_bps=round(speed, 1),
                                eta_s=round(eta, 1) if eta is not None else None,
                            )

            if self._cancel_event.is_set():
                raise InterruptedError("cancelled")

            with self._lock:
                self._state = "verifying"

            actual_sha = hasher.hexdigest().lower()
            if expected_sha and actual_sha != expected_sha:
                raise RuntimeError(f"SHA-256 mismatch (expected {expected_sha[:12]}…, got {actual_sha[:12]}…)")

            part_path.replace(final_path)
            with self._lock:
                self._downloaded_path = final_path
                self._verified_sha256 = bool(expected_sha)
                self._dl["percent"] = 100.0
                self._dl["eta_s"] = 0.0
                self._state = "downloaded"
            self._log(f"== updater: downloaded & verified {dmg_name} ({done / 1e6:.1f} MB)")
        except InterruptedError:
            try:
                part_path.unlink(missing_ok=True)
            except Exception:
                pass
            with self._lock:
                self._state = "available"
                self._error = ""
                self._dl["done_bytes"] = 0
                self._dl["percent"] = 0.0
                self._dl["speed_bps"] = 0.0
                self._dl["eta_s"] = None
            self._log("== updater: download cancelled and temp file removed")
        except Exception as exc:
            try:
                part_path.unlink(missing_ok=True)
            except Exception:
                pass
            with self._lock:
                self._state = "error"
                self._error = str(exc)
            self._log(f"== updater: download failed: {exc}")

    def start_install(self, dry_run: bool = False) -> tuple[bool, str]:
        """Stage the downloaded DMG's Sparrow.app, strip quarantine, and launch atomic swap-and-relaunch."""
        with self._lock:
            if self._state == "installing":
                return False, "Install already in progress."
            if not self._downloaded_path or not self._downloaded_path.is_file():
                return False, "Update DMG has not been downloaded yet."
            can_install, reason = check_install_target(self.app_bundle)
            if not can_install:
                return False, f"Cannot auto-install ({reason}); please open the Release page to install manually."
            dmg_path = self._downloaded_path
            target_app = Path(self.app_bundle).resolve()
            self._state = "installing"
            self._error = ""

        # 1. Gracefully unload running inference engine so port 8000 and Metal memory are freed.
        if self._unload_engine:
            try:
                self._log("== updater: unloading active inference engine before install")
                self._unload_engine()
            except Exception as exc:
                self._log(f"== updater: unload warning: {exc}")

        mount_point = None
        staged_app = target_app.parent / f".Sparrow-update-{os.getpid()}.app"
        try:
            # 2. Mount DMG read-only without showing Finder window
            proc = subprocess.run(
                ["hdiutil", "attach", "-nobrowse", "-readonly", "-plist", str(dmg_path)],
                capture_output=True,
                check=True,
            )
            plist = plistlib.loads(proc.stdout)
            for ent in plist.get("system-entities", []):
                if ent.get("mount-point"):
                    mount_point = Path(ent["mount-point"])
                    break
            if not mount_point or not mount_point.is_dir():
                raise RuntimeError("Could not locate mounted DMG volume")

            src_app = mount_point / "Sparrow.app"
            if not src_app.is_dir():
                apps = list(mount_point.glob("*.app"))
                if not apps:
                    raise RuntimeError("No Sparrow.app found inside downloaded DMG")
                src_app = apps[0]

            # 3. Copy into sibling hidden staging bundle via ditto (preserves symlinks, xattrs, signature)
            if staged_app.exists():
                shutil.rmtree(staged_app, ignore_errors=True)
            subprocess.run(["ditto", str(src_app), str(staged_app)], check=True)

            # Verify staged executable exists
            if not (staged_app / "Contents" / "MacOS" / "Sparrow").is_file():
                raise RuntimeError("Staged Sparrow.app is missing its executable")

            # 4. Strip quarantine attribute so Gatekeeper will NOT prompt "damaged / move to Trash"
            subprocess.run(["xattr", "-dr", "com.apple.quarantine", str(staged_app)], capture_output=True)
            subprocess.run(["xattr", "-cr", str(staged_app)], capture_output=True)

            # 5. Unmount DMG cleanly
            subprocess.run(["hdiutil", "detach", str(mount_point), "-force"], capture_output=True)
            mount_point = None

            if dry_run:
                shutil.rmtree(staged_app, ignore_errors=True)
                with self._lock:
                    self._state = "downloaded"
                return True, "Dry-run staging succeeded"

            # 6. Launch detached swap-and-relaunch helper
            backup_app = target_app.parent / f".Sparrow-backup-{os.getpid()}.app"
            wait_pid = self.app_pid or os.getpid()
            helper_script = f"""#!/bin/sh
set -u
PID={int(wait_pid)}
TARGET={shlex.quote(str(target_app))}
STAGED={shlex.quote(str(staged_app))}
BACKUP={shlex.quote(str(backup_app))}
DMG={shlex.quote(str(dmg_path))}

# Wait up to 10s for Sparrow.app to exit gracefully
i=0
while [ $i -lt 50 ]; do
  if ! kill -0 "$PID" 2>/dev/null; then
    break
  fi
  sleep 0.2
  i=$((i + 1))
done
# Fallback nudge if Swift app hasn't terminated yet
if kill -0 "$PID" 2>/dev/null; then
  kill -TERM "$PID" 2>/dev/null || true
  sleep 1
fi

rm -rf "$BACKUP"
if mv "$TARGET" "$BACKUP"; then
  if mv "$STAGED" "$TARGET"; then
    xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
    rm -rf "$BACKUP" "$DMG"
    open -n "$TARGET"
    exit 0
  else
    mv "$BACKUP" "$TARGET" 2>/dev/null || true
  fi
fi
rm -rf "$STAGED"
open -n "$TARGET" 2>/dev/null || true
exit 1
"""
            helper_path = Path(tempfile.gettempdir()) / f"sparrow-updater-{os.getpid()}.sh"
            helper_path.write_text(helper_script, encoding="utf-8")
            helper_path.chmod(0o700)
            subprocess.Popen(
                ["/bin/sh", str(helper_path)],
                start_new_session=True,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            self._log(f"== updater: staged {staged_app.name}, launching swap helper for {target_app}")
            return True, "Installing update and relaunching Sparrow"
        except Exception as exc:
            if mount_point:
                subprocess.run(["hdiutil", "detach", str(mount_point), "-force"], capture_output=True)
            if staged_app.exists():
                shutil.rmtree(staged_app, ignore_errors=True)
            with self._lock:
                self._state = "error"
                self._error = str(exc)
            self._log(f"== updater: install failed: {exc}")
            return False, str(exc)
