#Базовый слепок архитектуры (рекомендуется для старта нового чата):
#   ./scripts/snapshot.sh

#Архитектура + исходники конкретной фичи или файла (можно повторять флаг):
#     ./scripts/snapshot.sh --with-dir lib/core/terms --with-dir lib/features/search/presentation/widgets/locale_selector.dart

#Полный слепок кода lib/ (без *.g.dart / *.freezed.dart, с лимитами 80 KB на файл и 600 KB суммарно):
#     ./scripts/snapshot.sh --full

#Проверка состава и размера без перезаписи snapshot.md:
#     ./scripts/snapshot.sh --dry-run
#!/usr/bin/env bash
set -euo pipefail

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 is required but not found in PATH." >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

exec python3 - --root "$ROOT_DIR" "$@" <<'PY'
import argparse
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath

IGNORE_DIRS = {
    ".git",
    ".dart_tool",
    "build",
    "node_modules",
    "coverage",
    ".idea",
    ".vscode",
    "Pods",
    ".symlinks",
    "ephemeral",
    ".gradle",
    "__pycache__",
}

SENSITIVE_EXACT_NAMES = {
    ".env",
    "key.properties",
    "local.properties",
    "google-services.json",
    "googleservice-info.plist",
    "firebase_options.dart",
    "secrets.dart",
    "secrets.json",
    "secrets.yaml",
    "secrets.yml",
    "credentials.json",
    ".npmrc",
    ".netrc",
    "id_rsa",
    "id_ed25519",
    "id_ecdsa",
    "id_dsa",
}

SENSITIVE_EXTENSIONS = {
    ".env",
    ".pem",
    ".p8",
    ".p12",
    ".pfx",
    ".jks",
    ".keystore",
    ".key",
    ".crt",
    ".cer",
    ".der",
    ".mobileprovision",
    ".secret",
}

TEXT_CODE_EXTS = {
    ".dart",
    ".yaml",
    ".yml",
    ".json",
    ".toml",
    ".xml",
    ".plist",
    ".entitlements",
    ".gradle",
    ".kts",
    ".properties",
    ".swift",
    ".m",
    ".h",
    ".kt",
    ".java",
    ".sh",
    ".md",
}

GENERATED_SUFFIXES = (
    ".g.dart",
    ".freezed.dart",
    ".gr.dart",
    ".config.dart",
    ".mocks.dart",
)

SAFE_PLIST_KEYS = {
    "CFBundleDisplayName",
    "CFBundleName",
    "CFBundleIdentifier",
    "CFBundleShortVersionString",
    "CFBundleVersion",
    "CFBundleDevelopmentRegion",
    "CFBundleLocalizations",
    "MinimumOSVersion",
    "UIBackgroundModes",
    "ITSAppUsesNonExemptEncryption",
    "LSApplicationQueriesSchemes",
}

SENSITIVE_PLIST_KEY_RE = re.compile(
    r"(?i)(key|secret|token|client|facebook|google|firebase|app_?id|api)"
)

DART_DECL_RE = re.compile(
    r"^(?:(?:abstract|base|final|interface|sealed)\s+)*"
    r"(?:(?:mixin\s+)?class|mixin|enum|extension(?:\s+type)?|typedef)\s+([A-Za-z_]\w*)"
    r"|^(?:void|Future<[^>]+>)\s+(main)\s*\("
)

SCRUB_PATTERNS = [
    (
        re.compile(
            r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
            re.DOTALL,
        ),
        "[REDACTED_PRIVATE_KEY_BLOCK]",
    ),
    (re.compile(r"\bAIza[0-9A-Za-z_\-]{30,}\b"), "[REDACTED_GOOGLE_API_KEY]"),
    (re.compile(r"\b\d{6,}-[0-9a-zA-Z_\-]+\.apps\.googleusercontent\.com\b"), "[REDACTED_GOOGLE_CLIENT_ID]"),
    (re.compile(r"\bsk-(?:proj-|live-|test-)?[A-Za-z0-9_\-]{20,}\b"), "[REDACTED_API_KEY]"),
    (re.compile(r"\bgh[pousr]_[A-Za-z0-9]{30,}\b"), "[REDACTED_GH_TOKEN]"),
    (re.compile(r"\bAKIA[0-9A-Z]{16}\b"), "[REDACTED_AWS_KEY]"),
    (re.compile(r"\bxox[baprs]-[A-Za-z0-9\-]{10,}\b"), "[REDACTED_SLACK_TOKEN]"),
    (
        re.compile(r"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\b"),
        "[REDACTED_JWT]",
    ),
    (re.compile(r"(?i)(Bearer\s+)[A-Za-z0-9\-._~+/]{16,}=*"), r"\1[REDACTED_BEARER]"),
    (
        re.compile(
            r"(?i)((?:api[_-]?key|client[_-]?secret|secret[_-]?key|private[_-]?key|"
            r"password|passwd|access[_-]?token|refresh[_-]?token|auth[_-]?token|"
            r"signing[_-]?key|store[_-]?password|key[_-]?password|app[_-]?secret)"
            r"\s*[:=]\s*)(['\"])[^'\"]{8,}\2"
        ),
        r"\1\2[REDACTED]\2",
    ),
]

GRADLE_SCRUB_RE = re.compile(
    r"(?im)^(\s*(?:storePassword|keyPassword|keyAlias)\s+)([^\s/'\"].*)$"
)

ANDROID_NS = "{http://schemas.android.com/apk/res/android}"


def is_within(path: Path, parent: Path) -> bool:
    try:
        path.relative_to(parent)
        return True
    except ValueError:
        return False


def is_sensitive_path(rel: str) -> bool:
    p = PurePosixPath(rel)
    parts_lower = [part.lower() for part in p.parts]
    name_lower = p.name.lower()
    if any(part in {".ssh", ".gnupg", "secrets"} for part in parts_lower):
        return True
    if name_lower in SENSITIVE_EXACT_NAMES:
        return True
    if name_lower.startswith(".env.") or name_lower.endswith(".env"):
        return True
    if p.suffix.lower() in SENSITIVE_EXTENSIONS:
        return True
    if name_lower.startswith(("service_account", "service-account")) and p.suffix.lower() == ".json":
        return True
    if name_lower.startswith(("id_rsa", "id_ed25519", "id_ecdsa", "id_dsa")):
        return True
    return False


def is_generated_dart(rel: str) -> bool:
    return rel.endswith(GENERATED_SUFFIXES)


def format_size(num_bytes: int) -> str:
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024 * 1024:
        return f"{num_bytes / 1024:.1f} KB"
    return f"{num_bytes / (1024 * 1024):.2f} MB"


def code_fence(text: str) -> str:
    runs = [len(m.group(0)) for m in re.finditer(r"`+", text)]
    return "`" * max(4, (max(runs) + 1) if runs else 4)


def run_cmd(cmd: list[str], cwd: Path, timeout: int = 15) -> tuple[int, str, str]:
    try:
        env = os.environ.copy()
        env["FLUTTER_SUPPRESS_ANALYTICS"] = "true"
        proc = subprocess.run(
            cmd,
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
            timeout=timeout,
            errors="replace",
        )
        return proc.returncode, proc.stdout.strip(), proc.stderr.strip()
    except FileNotFoundError:
        return 127, "", "command not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"timeout after {timeout}s"
    except OSError as exc:
        return 1, "", str(exc)


def collect_files(root: Path, output_rel: str | None) -> tuple[list[str], str]:
    candidates: list[str] = []
    source = "git ls-files"
    try:
        proc = subprocess.run(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            cwd=root,
            capture_output=True,
            timeout=15,
        )
        if proc.returncode == 0:
            raw_items = proc.stdout.split(b"\x00")
            candidates = [os.fsdecode(item) for item in raw_items if item]
        else:
            raise OSError("not a git repo")
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        source = "filesystem walk"
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = sorted(d for d in dirnames if d not in IGNORE_DIRS)
            base = Path(dirpath)
            for fn in sorted(filenames):
                full = base / fn
                candidates.append(full.relative_to(root).as_posix())

    result: list[str] = []
    seen: set[str] = set()
    for rel in candidates:
        p = PurePosixPath(rel)
        if any(part in IGNORE_DIRS for part in p.parts):
            continue
        if output_rel and rel == output_rel:
            continue
        if p.name.startswith(".snapshot.") and p.name.endswith(".tmp"):
            continue
        full = root / rel
        if not full.is_file() or full.is_symlink():
            continue
        if rel not in seen:
            seen.add(rel)
            result.append(rel)

    return sorted(result), source


class Scrubber:
    def __init__(self) -> None:
        self.count = 0

    def scrub(self, text: str, is_gradle: bool = False) -> str:
        out = text
        for pattern, repl in SCRUB_PATTERNS:
            out, n = pattern.subn(repl, out)
            self.count += n
        if is_gradle:
            out, n = GRADLE_SCRUB_RE.subn(r"\1[REDACTED]", out)
            self.count += n
        return out


def extract_dart_symbols(full_path: Path) -> tuple[int, list[str]]:
    text = full_path.read_text(encoding="utf-8", errors="replace")
    lines = text.splitlines()
    symbols: list[str] = []
    for line in lines:
        m = DART_DECL_RE.match(line)
        if not m:
            continue
        header = m.group(0).split("(")[0].strip()
        symbols.append(re.sub(r"\s+", " ", header))
    return len(lines), symbols


def parse_ios_plist(full_path: Path, scrubber: Scrubber) -> list[str]:
    out: list[str] = []
    try:
        with full_path.open("rb") as f:
            data = plistlib.load(f)
    except Exception as exc:
        return [f"_Failed to parse plist: {exc}_"]

    if not isinstance(data, dict):
        return ["_Unexpected plist root type._"]

    for key in sorted(data.keys()):
        val = data[key]
        if key in SAFE_PLIST_KEYS:
            clean_val = scrubber.scrub(repr(val))
            out.append(f"- `{key}`: `{clean_val}`")
        elif key.startswith("NS") and key.endswith("UsageDescription"):
            clean_val = scrubber.scrub(str(val))
            out.append(f"- `{key}`: `{clean_val}`")
        elif key == "CFBundleURLTypes" and isinstance(val, list):
            out.append(f"- `{key}`: configured ({len(val)} entry/entries; scheme values omitted)")
        elif SENSITIVE_PLIST_KEY_RE.search(key):
            out.append(f"- `{key}`: `[present, redacted]`")
    return out or ["_No allowlisted keys found._"]


def parse_entitlements(full_path: Path, scrubber: Scrubber) -> list[str]:
    out: list[str] = []
    try:
        with full_path.open("rb") as f:
            data = plistlib.load(f)
    except Exception as exc:
        return [f"_Failed to parse entitlements: {exc}_"]

    if not isinstance(data, dict):
        return ["_Unexpected entitlements root type._"]

    for key in sorted(data.keys()):
        if SENSITIVE_PLIST_KEY_RE.search(key) and "applesignin" not in key.lower():
            out.append(f"- `{key}`: `[present, redacted]`")
        else:
            out.append(f"- `{key}`: `{scrubber.scrub(repr(data[key]))}`")
    return out or ["_Empty entitlements._"]


def parse_android_manifest(full_path: Path) -> list[str]:
    out: list[str] = []
    try:
        tree = ET.parse(full_path)
    except Exception as exc:
        return [f"_Failed to parse AndroidManifest.xml: {exc}_"]

    manifest = tree.getroot()
    pkg = manifest.attrib.get("package")
    if pkg:
        out.append(f"- `package`: `{pkg}`")

    perms = sorted(
        {
            elem.attrib.get(f"{ANDROID_NS}name", "")
            for elem in manifest.findall("uses-permission")
            if elem.attrib.get(f"{ANDROID_NS}name")
        }
    )
    if perms:
        out.append("- `uses-permission`: " + ", ".join(f"`{p}`" for p in perms))

    features = [
        f"`{e.attrib.get(f'{ANDROID_NS}name')}` (required={e.attrib.get(f'{ANDROID_NS}required', 'true')})"
        for e in manifest.findall("uses-feature")
        if e.attrib.get(f"{ANDROID_NS}name")
    ]
    if features:
        out.append("- `uses-feature`: " + ", ".join(features))

    app = manifest.find("application")
    if app is not None:
        app_flags = []
        for attr in ("label", "allowBackup", "usesCleartextTraffic"):
            val = app.attrib.get(f"{ANDROID_NS}{attr}")
            if val is not None:
                app_flags.append(f"{attr}=`{val}`")
        if app_flags:
            out.append("- `application`: " + ", ".join(app_flags))

        activities = []
        for act in app.findall("activity"):
            name = act.attrib.get(f"{ANDROID_NS}name", "")
            exported = act.attrib.get(f"{ANDROID_NS}exported")
            launch = act.attrib.get(f"{ANDROID_NS}launchMode")
            parts = [f"`{name}`"]
            if exported is not None:
                parts.append(f"exported={exported}")
            if launch is not None:
                parts.append(f"launchMode={launch}")
            activities.append(" ".join(parts))
        if activities:
            out.append("- `activities`: " + "; ".join(activities))

        meta_names = sorted(
            {
                m.attrib.get(f"{ANDROID_NS}name", "")
                for m in app.findall("meta-data")
                if m.attrib.get(f"{ANDROID_NS}name")
            }
        )
        if meta_names:
            out.append(
                "- `meta-data` keys (values omitted): "
                + ", ".join(f"`{m}`" for m in meta_names)
            )
    return out or ["_No manifest entries extracted._"]


def lang_for_ext(path: str) -> str:
    ext = PurePosixPath(path).suffix.lower()
    return {
        ".dart": "dart",
        ".yaml": "yaml",
        ".yml": "yaml",
        ".json": "json",
        ".xml": "xml",
        ".gradle": "groovy",
        ".kts": "kotlin",
        ".swift": "swift",
        ".kt": "kotlin",
        ".java": "java",
        ".sh": "bash",
        ".md": "markdown",
    }.get(ext, "")


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="scripts/snapshot.sh",
        description="Generate a redacted architectural snapshot.md for this Flutter project.",
    )
    parser.add_argument("--root", required=True, help="Repository root directory")
    parser.add_argument("--output", default="snapshot.md", help="Output markdown path (default: snapshot.md)")
    parser.add_argument("--dry-run", action="store_true", help="Print stats without writing output")
    parser.add_argument("--full", action="store_true", help="Embed non-generated Dart files under lib/")
    parser.add_argument(
        "--with-dir",
        action="append",
        default=[],
        metavar="REL_PATH",
        help="Embed text files from a relative directory or file path (repeatable)",
    )
    parser.add_argument("--max-file-kb", type=int, default=80, help="Per-file embed cap in KB (default: 80)")
    parser.add_argument("--max-total-kb", type=int, default=600, help="Total embed cap in KB (default: 600)")
    parser.add_argument("--commits", type=int, default=12, help="Number of recent git commits (default: 12)")
    args = parser.parse_args()

    root = Path(args.root).resolve()
    raw_out = Path(args.output).expanduser()
    output = raw_out.resolve() if raw_out.is_absolute() else (root / raw_out).resolve()
    output_rel = output.relative_to(root).as_posix() if is_within(output, root) else None

    if args.max_file_kb <= 0 or args.max_total_kb <= 0:
        print("ERROR: --max-file-kb and --max-total-kb must be positive.", file=sys.stderr)
        return 1

    all_files, listing_source = collect_files(root, output_rel)
    sensitive_files = [rel for rel in all_files if is_sensitive_path(rel)]
    safe_files = [rel for rel in all_files if not is_sensitive_path(rel)]

    scrubber = Scrubber()
    sections: list[str] = []

    now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    now_local = datetime.now().astimezone().strftime("%Y-%m-%d %H:%M:%S %Z")

    sections.append(f"# Project Snapshot: `{root.name}`")
    sections.append(
        "\n".join(
            [
                f"- Generated: `{now_utc}` (`{now_local}`)",
                f"- File discovery: `{listing_source}` ({len(safe_files)} files listed, {len(sensitive_files)} sensitive excluded)",
                f"- Mode: `{'full' if args.full else ('custom' if args.with_dir else 'architecture-only')}`",
                "- Note: auto-generated artifact (overwritten on each run); verify before sharing externally.",
            ]
        )
    )

    # 1. Toolchain
    toolchain_lines = []
    rc, f_out, f_err = run_cmd(["flutter", "--version"], root, timeout=20)
    if rc == 0 and f_out:
        first_line = f_out.splitlines()[0]
        toolchain_lines.append(f"- Flutter: `{first_line}`")
    else:
        toolchain_lines.append(f"- Flutter: unavailable ({f_err or f'exit {rc}'})")

    rc, d_out, d_err = run_cmd(["dart", "--version"], root, timeout=15)
    d_ver = (d_out or d_err).splitlines()[0] if (d_out or d_err) else ""
    if rc == 0 and d_ver:
        toolchain_lines.append(f"- Dart: `{d_ver}`")
    else:
        toolchain_lines.append(f"- Dart: unavailable ({d_err or f'exit {rc}'})")
    sections.append("## 1. Toolchain\n\n" + "\n".join(toolchain_lines))

    # 2. Git state
    git_lines = []
    rc, branch, _ = run_cmd(["git", "branch", "--show-current"], root)
    if rc == 0:
        _, head, _ = run_cmd(["git", "rev-parse", "--short", "HEAD"], root)
        git_lines.append(f"- Branch: `{branch or 'DETACHED'}` (`{head or 'no commits'}`)")
        _, status_out, _ = run_cmd(["git", "status", "--short"], root)
        if status_out:
            git_lines.append("\nWorking tree (`git status --short`):\n```text\n" + status_out + "\n```")
        else:
            git_lines.append("- Working tree: clean")

        _, diff_stat, _ = run_cmd(["git", "diff", "--stat"], root)
        if diff_stat:
            git_lines.append("\nUnstaged summary (`git diff --stat`):\n```text\n" + diff_stat + "\n```")

        if args.commits > 0:
            _, log_out, _ = run_cmd(["git", "log", f"-n{args.commits}", "--oneline", "--decorate"], root)
            if log_out:
                git_lines.append(f"\nRecent commits ({args.commits}):\n```text\n" + log_out + "\n```")
    else:
        git_lines.append("- Git repository not detected.")
    sections.append("## 2. Git State\n\n" + "\n".join(git_lines))

    # 3. Directory map
    root_files = [r for r in safe_files if "/" not in r]
    lib_files = [r for r in safe_files if r.startswith("lib/")]
    test_files = [r for r in safe_files if r.startswith("test/")]
    asset_files = [r for r in safe_files if r.startswith("assets/")]
    other_top_dirs = sorted(
        {
            PurePosixPath(r).parts[0]
            for r in safe_files
            if "/" in r and PurePosixPath(r).parts[0] not in {"lib", "test", "assets"}
        }
    )

    map_parts = []
    if root_files:
        map_parts.append("### Root Files\n```text\n" + "\n".join(root_files) + "\n```")
    if other_top_dirs:
        map_parts.append("### Other Top-Level Directories\n" + ", ".join(f"`{d}/`" for d in other_top_dirs))
    if lib_files:
        map_parts.append(f"### `lib/` ({len(lib_files)} files)\n```text\n" + "\n".join(lib_files) + "\n```")
    if test_files:
        map_parts.append(f"### `test/` ({len(test_files)} files)\n```text\n" + "\n".join(test_files) + "\n```")
    if asset_files:
        asset_lines = [f"{r} ({format_size((root / r).stat().st_size)})" for r in asset_files]
        map_parts.append(f"### `assets/` ({len(asset_files)} files, sizes only)\n```text\n" + "\n".join(asset_lines) + "\n```")
    if sensitive_files:
        map_parts.append(
            "### Excluded Sensitive Paths (contents never read)\n```text\n"
            + "\n".join(sensitive_files)
            + "\n```"
        )
    sections.append("## 3. Project Structure\n\n" + "\n\n".join(map_parts))

    # 4. Core manifests/configs
    embedded_set: set[str] = set()
    config_parts = []
    max_file_bytes = args.max_file_kb * 1024
    max_total_bytes = args.max_total_kb * 1024

    for rel in ("pubspec.yaml", "analysis_options.yaml", "l10n.yaml", "android/app/build.gradle", "android/app/build.gradle.kts"):
        full = root / rel
        if rel in safe_files and full.is_file():
            sz = full.stat().st_size
            if sz <= max_file_bytes:
                raw = full.read_text(encoding="utf-8", errors="replace")
                clean = scrubber.scrub(raw, is_gradle=rel.endswith((".gradle", ".kts")))
                fence = code_fence(clean)
                config_parts.append(f"### `{rel}`\n{fence}{lang_for_ext(rel)}\n{clean.rstrip()}\n{fence}")
                embedded_set.add(rel)
            else:
                config_parts.append(f"### `{rel}`\n_Skipped ({format_size(sz)} > {args.max_file_kb} KB cap)._")
    if config_parts:
        sections.append("## 4. Configuration Manifests\n\n" + "\n\n".join(config_parts))

    # 5. Platform summary (safe fields only)
    platform_parts = []
    ios_plist = root / "ios/Runner/Info.plist"
    if "ios/Runner/Info.plist" in safe_files and ios_plist.is_file():
        platform_parts.append("### `ios/Runner/Info.plist` (allowlisted keys)\n" + "\n".join(parse_ios_plist(ios_plist, scrubber)))

    entitlements = [r for r in safe_files if r.startswith("ios/") and r.endswith(".entitlements")]
    for rel in entitlements:
        platform_parts.append(f"### `{rel}`\n" + "\n".join(parse_entitlements(root / rel, scrubber)))

    manifest_path = root / "android/app/src/main/AndroidManifest.xml"
    if "android/app/src/main/AndroidManifest.xml" in safe_files and manifest_path.is_file():
        platform_parts.append(
            "### `android/app/src/main/AndroidManifest.xml` (values of meta-data omitted)\n"
            + "\n".join(parse_android_manifest(manifest_path))
        )
    if platform_parts:
        sections.append("## 5. Platform & Compliance Summary\n\n" + "\n\n".join(platform_parts))

    # 6. Dart Architecture Index
    dart_lib_files = [r for r in lib_files if r.endswith(".dart") and not is_generated_dart(r)]
    generated_dart = [r for r in lib_files if is_generated_dart(r)]
    index_lines = []
    for rel in dart_lib_files:
        loc, syms = extract_dart_symbols(root / rel)
        sym_str = ", ".join(syms) if syms else "(no top-level declarations)"
        index_lines.append(f"- `{rel}` ({loc} LOC): {sym_str}")
    if generated_dart:
        index_lines.append(f"\n_Skipped generated Dart files in index: {len(generated_dart)}_")
    sections.append("## 6. Dart Architecture Index (`lib/`)\n\n" + ("\n".join(index_lines) or "_No Dart files found._"))

    # 7. Optional embedded code sections (--full / --with-dir)
    embed_targets: list[str] = []
    invalid_targets: list[str] = []

    if args.full:
        for rel in dart_lib_files:
            if rel not in embedded_set:
                embed_targets.append(rel)

    for raw_target in args.with_dir:
        candidate = (root / raw_target).resolve()
        if not is_within(candidate, root):
            invalid_targets.append(f"{raw_target} (escapes repo root)")
            continue
        if not candidate.exists():
            invalid_targets.append(f"{raw_target} (not found)")
            continue
        if candidate.is_file():
            rel = candidate.relative_to(root).as_posix()
            if rel in safe_files and rel not in embedded_set and rel not in embed_targets:
                embed_targets.append(rel)
            elif is_sensitive_path(rel):
                invalid_targets.append(f"{rel} (excluded: sensitive)")
        else:
            rel_prefix = candidate.relative_to(root).as_posix().rstrip("/") + "/"
            matched = [
                r
                for r in safe_files
                if r.startswith(rel_prefix)
                and PurePosixPath(r).suffix.lower() in TEXT_CODE_EXTS
                and not is_generated_dart(r)
            ]
            for rel in matched:
                if rel not in embedded_set and rel not in embed_targets:
                    embed_targets.append(rel)

    if invalid_targets:
        print("WARN: skipped --with-dir target(s): " + "; ".join(invalid_targets), file=sys.stderr)

    if embed_targets:
        code_parts = []
        skipped_parts = []
        total_embedded_bytes = 0
        for rel in embed_targets:
            full = root / rel
            sz = full.stat().st_size
            if sz > max_file_bytes:
                skipped_parts.append(f"- `{rel}` ({format_size(sz)} > per-file cap {args.max_file_kb} KB)")
                continue
            if total_embedded_bytes + sz > max_total_bytes:
                skipped_parts.append(f"- `{rel}` ({format_size(sz)}; total cap {args.max_total_kb} KB reached)")
                continue
            raw = full.read_text(encoding="utf-8", errors="replace")
            clean = scrubber.scrub(raw, is_gradle=rel.endswith((".gradle", ".kts")))
            fence = code_fence(clean)
            code_parts.append(f"### `{rel}` ({format_size(sz)})\n{fence}{lang_for_ext(rel)}\n{clean.rstrip()}\n{fence}")
            total_embedded_bytes += sz
            embedded_set.add(rel)

        body = []
        if skipped_parts:
            body.append("Skipped files:\n" + "\n".join(skipped_parts))
        body.extend(code_parts)
        sections.append("## 7. Embedded Source Files\n\n" + "\n\n".join(body))

    content = "\n\n".join(sections).rstrip() + "\n"
    content_bytes = len(content.encode("utf-8"))
    content_lines = content.count("\n")

    if args.dry_run:
        print(
            f"DRY RUN: would write {output} | {content_lines} lines | "
            f"{format_size(content_bytes)} | {len(safe_files)} files listed | "
            f"{len(sensitive_files)} sensitive excluded | {scrubber.count} redaction(s)"
        )
        return 0

    output.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=output.parent,
            prefix=".snapshot.",
            suffix=".tmp",
            delete=False,
        ) as tmp:
            tmp_path = Path(tmp.name)
            tmp.write(content)
        os.replace(tmp_path, output)
    except Exception:
        if tmp_path and tmp_path.exists():
            tmp_path.unlink()
        raise

    print(
        f"WROTE: {output} | {content_lines} lines | {format_size(content_bytes)} | "
        f"{len(safe_files)} files listed | {len(sensitive_files)} sensitive excluded | "
        f"{scrubber.count} redaction(s)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
PY
