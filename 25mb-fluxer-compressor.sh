#!/usr/bin/env bash
# Linux file managers | bash 25mb-fluxer-compressor.sh [--all | --uninstall]
set -eu
export PATH=/usr/bin:/bin
exec /usr/bin/python3 -I - "$@" <<'INSTALLER'
import os, sys, stat, shutil, subprocess, tempfile, re, hashlib
from pathlib import Path
if os.getuid() == 0:
    sys.exit("Run as your desktop user without sudo.")
if sys.version_info < (3, 8):
    sys.exit("Python 3.8+ required.")
if sys.argv[1:] not in ([], ["--uninstall"], ["--all"]):
    sys.exit("Usage: bash 25mb-fluxer-compressor.sh [--all | --uninstall]")
remove = sys.argv[1:] == ["--uninstall"]
all_managers = sys.argv[1:] == ["--all"]
home = Path.home()
data = Path(os.environ.get("XDG_DATA_HOME") or home / ".local/share")
config = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")
if not config.is_absolute() or not home.is_absolute() or not data.is_absolute() or re.search(r'[^/\w .@+-]', str(home)):
    sys.exit("Unsupported home or data path for the file manager.")
helper = home / ".local/bin/fluxer-compress"
menu = data / "kio/servicemenus/fluxer-compress.desktop"
code = r'''#!/usr/bin/python3 -I
import os
import resource
import html
os.umask(0o077)
os.environ["PATH"] = "/usr/bin:/bin"
import argparse
import json
import math
from pathlib import Path
import shutil
import subprocess as sp
import tempfile

MAX_BYTES = 24_990_000

def limits(gpu=False):
    for kind, cap in [(resource.RLIMIT_DATA if gpu else resource.RLIMIT_AS, 4 << 30), (resource.RLIMIT_FSIZE, 64 << 20),
                      (resource.RLIMIT_CPU, 1800), (resource.RLIMIT_CORE, 0)]:
        hard = resource.getrlimit(kind)[1]
        cap = cap if hard == resource.RLIM_INFINITY else min(cap, hard)
        resource.setrlimit(kind, (cap, cap))

def media(tool, args, src=None, output=None, timeout=30, stats=None, device=None):
    # The analysis pass writes x264 statistics. Encoding needs read-only access.
    cmd = ["bwrap", "--unshare-all", "--die-with-parent", "--new-session",
           "--clearenv", "--setenv", "PATH", "/usr/bin:/bin",
           "--ro-bind", "/usr", "/usr", "--dev", "/dev", "--chdir", "/"]
    for item in ("/lib", "/lib64", "/etc/ld.so.cache"):
        if Path(item).exists():
            cmd += ["--ro-bind", item, item]
    if device:
        cmd += ["--proc", "/proc"]
        for mount in ("/sys/dev/char", "/sys/devices"):
            cmd += ["--ro-bind", mount, mount]
        if device.startswith("/dev/nvidia"):
            nodes = [device, "/dev/nvidiactl", "/dev/nvidia-uvm", "/dev/nvidia-uvm-tools"]
            if Path("/proc/driver/nvidia").exists():
                cmd += ["--ro-bind", "/proc/driver/nvidia", "/proc/driver/nvidia"]
        else:
            nodes = [device]
        for node in nodes:
            if Path(node).is_char_device():
                cmd += ["--dev-bind", node, node]
    if src:
        cmd += ["--ro-bind", str(src), "/input"]
    if stats:
        cmd += ["--ro-bind" if output else "--bind", str(stats), "/stats"]
    if output:
        cmd += ["--bind", str(output), "/clip.mp4"]
    cmd += ["--remount-ro", "/", "--", "/usr/bin/" + tool, *args]
    with tempfile.TemporaryFile(dir="/tmp") as log:
        sp.run(cmd, stdin=sp.DEVNULL, stdout=log if not output else sp.DEVNULL,
               stderr=sp.DEVNULL, check=True, timeout=timeout, preexec_fn=lambda: limits(bool(device)))
        if log.tell() > 1024 * 1024:
            raise ValueError("Too much media metadata")
        log.seek(0)
        return log.read(1024 * 1024)

INPUT = ["-protocol_whitelist", "file", "-format_whitelist",
         "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,asf,flv,ogg,mpeg,mpegts,m4v,h264,hevc",
         "-threads", "4", "-i", "/input"]

def devices():
    for mask, prefix in (("nvidia[0-9]*", "nvidia"), ("dri/renderD[0-9]*", "renderD")):
        for node in sorted(Path("/dev").glob(mask)):
            if node.name[len(prefix):].isdigit() and node.is_char_device() and os.access(node, os.R_OK | os.W_OK):
                yield str(node)

def video_options(device, codec, vf):
    if device is None:
        return [], ["-vf", vf, "-c:v", "libx264", "-threads", "4", "-preset", "slow",
                    "-pix_fmt", "yuv420p", "-passlogfile", "/stats/video"]
    if device.startswith("/dev/nvidia"):
        return [], ["-vf", vf, "-pix_fmt", "yuv420p", "-c:v", codec + "_nvenc",
                    "-preset", "p6", "-tune", "hq", "-rc", "vbr", "-multipass", "fullres"]
    return ["-vaapi_device", device], ["-vf", vf + ",format=nv12,hwupload",
                                      "-c:v", codec + "_vaapi"]

def compress(path, limit):
    limit = min(limit, MAX_BYTES)
    src = path.absolute()
    if src.is_symlink() or not src.is_file():
        raise ValueError("Select a regular local file, not a symlink")
    if src.stat().st_size <= limit:
        return "Already under the limit — original unchanged"
    info = json.loads(media("ffprobe", ["-v", "error", "-show_entries",
        "format=duration:stream=codec_type", "-of", "json", *INPUT], src))
    duration = float(info.get("format", {}).get("duration", 0))
    if not math.isfinite(duration) or duration <= 0:
        raise ValueError("Could not determine video duration")
    total = limit * 8 / duration / 1000
    audio = min(128, max(32, int(total * .09))) if any(
        s.get("codec_type") == "audio" for s in info["streams"]) else 0
    # Allow for MP4 tables initially, then correct using the actual muxed size.
    rate = int(total * .995 - audio - 6)
    if rate < 40:
        raise ValueError("Clip too long for this size. Trim it and try again.")
    edge = next(edge for minimum, edge in (
        (18000, 2160), (9000, 1440), (3200, 1080), (1300, 720),
        (550, 480), (250, 360), (0, 240)) if rate >= minimum)
    vf = (f"scale=w='if(gte(iw,ih),-2,trunc(min(iw,{edge})/2)*2)':"
          f"h='if(gte(iw,ih),trunc(min(ih,{edge})/2)*2,-2)':flags=lanczos")
    if args.encoder != "cpu":
        for device in devices():
            try:
                return encode(src, limit, duration, rate, audio, vf, device)
            except (sp.SubprocessError, ValueError):
                print(f"{device} could not encode {args.codec}. Trying another encoder.", flush=True)
        if args.encoder == "gpu" or args.codec == "av1":
            raise ValueError(f"No usable {args.codec} GPU encoder. Try H.264 auto mode.")
    return encode(src, limit, duration, rate, audio, vf, None)

def encode(src, limit, duration, rate, audio, vf, device):
    init, options = video_options(device, args.codec, vf)
    cmd = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y", *init, *INPUT,
           "-filter_threads", "4", "-map", "0:V:0", "-map_metadata", "-1",
           "-map_chapters", "-1", "-fps_mode", "passthrough", *options]
    sound = ["-map", "0:a:0", "-c:a", "aac", "-ac", "2", "-b:a", f"{audio}k"] if audio else []
    with tempfile.TemporaryDirectory(dir="/tmp", prefix=".fluxer-") as folder:
        tmp = Path(folder) / "clip.mp4"
        best = Path(folder) / "best.mp4"
        stats = None
        if not device:
            stats = Path(folder) / "stats"
            stats.mkdir()
            media("ffmpeg", cmd + ["-b:v", f"{rate}k", "-pass", "1", "-an", "-f", "null", "-"],
                  src, timeout=900, stats=stats)
        best_size = low = 0
        high = None
        for attempt in range(5):
            tmp.touch(mode=0o600)
            control = ["-maxrate", f"{rate * 2}k", "-bufsize", f"{rate * 2}k"] if device else ["-pass", "2"]
            command = cmd + ["-b:v", f"{rate}k", *control, *sound,
                            "-movflags", "+faststart", "/clip.mp4"]
            try:
                media("ffmpeg", command, src, tmp, 900, stats, device)
            except sp.SubprocessError:
                if best_size:
                    break
                raise
            size = tmp.stat().st_size
            if not size:
                raise ValueError("Empty output")
            if size <= limit:
                low = rate
                if size > best_size:
                    tmp.replace(best)
                    best_size = size
                if size >= limit * .995 or (attempt and size < limit * .75):
                    # Very simple clips can saturate the encoder even at minimum QP.
                    break
            else:
                high = rate
            # Audio and container overhead stay roughly constant between tries.
            target = .998 if attempt < 3 or best_size else .97
            proposed = round(rate + (limit * target - size) * 8 / duration / 1000)
            rate = max(low + 1, proposed)
            if high is not None:
                rate = min(rate, high - 1)
            if rate <= low or rate < 40:
                break
        if not best_size:
            raise ValueError("Could not fit clip within the size limit")
        i = 1
        while True:
            suffix = "" if i == 1 else f" ({i})"
            dest = src.with_name(f"{src.stem} - 25 MB{suffix}.mp4")
            try:
                with dest.open("xb") as out:
                    try:
                        with best.open("rb") as inp:
                            shutil.copyfileobj(inp, out)
                    except BaseException:
                        dest.unlink(missing_ok=True)
                        raise
                return f"Saved {dest.name} ({best_size / 1e6:.2f} MB, {device or 'CPU'}, {args.codec})"
            except FileExistsError:
                i += 1

if __name__ == "sandbox_test":
    media("ffprobe", ["-version"])
    if b" libx264 " not in media("ffmpeg", ["-hide_banner", "-encoders"]):
        raise ValueError("Missing libx264")
    raise SystemExit(0)

parser = argparse.ArgumentParser(description="25 MB Compressor makes size-limited MP4 copies beside the originals.")
parser.add_argument("--mb", type=float, default=24.99, help="Decimal MB (default and hard maximum 24.99)")
parser.add_argument("--encoder", choices=["auto", "cpu", "gpu"], default="auto")
parser.add_argument("--codec", choices=["h264", "av1"], default="h264")
parser.add_argument("--notify", action="store_true")
parser.add_argument("files", type=Path, nargs="+")
args = parser.parse_args()
if args.encoder == "cpu" and args.codec == "av1":
    parser.error("AV1 requires GPU encoding")
if not math.isfinite(args.mb) or not 0 < args.mb <= MAX_BYTES / 1_000_000:
    parser.error("--mb must be positive and at most 24.99")

def report(message):
    message = "".join(c if c.isprintable() else "?" for c in message)
    print(message, flush=True)
    if args.notify and (shutil.which("notify-send") or shutil.which("kdialog")):
        try:
            popup = (["notify-send", "-t", "6000", "--", "25 MB Compressor", html.escape(message)]
                     if shutil.which("notify-send") else
                     ["kdialog", "--title", "25 MB Compressor", "--passivepopup", html.escape(message), "6"])
            sp.Popen(popup, stdin=sp.DEVNULL,
                     stdout=sp.DEVNULL, stderr=sp.DEVNULL, start_new_session=True)
        except OSError:
            pass  # Notification failures must never block compression.

for required in ("ffprobe", "ffmpeg", "bwrap"):
    if not shutil.which(required):
        report(f"Missing {required}. Install FFmpeg and Bubblewrap.")
        raise SystemExit(1)

failed = False
for path in args.files:
    try:
        report(f"25 MB Compressor — Checking {path.name}…")
        report(f"{path.name} — {compress(path, int(args.mb * 1_000_000))}")
    except (OSError, ValueError, OverflowError, sp.SubprocessError) as exc:
        failed = True
        report(f"Failed for {path.name} — {exc if not isinstance(exc, sp.SubprocessError) else 'Could not read or encode video'}")
raise SystemExit(int(failed))
'''
desktop = f'''[Desktop Entry]
Type=Service
MimeType=video/*;
X-KDE-Protocol=file
X-KDE-Priority=TopLevel
Actions=CompressFluxer;

[Desktop Action CompressFluxer]
Name=25 MB Compressor
Icon=video-x-generic
Exec="{helper}" --notify -- %F
'''
files = {helper: code.encode()}
installed = []
def enable(path, *programs):
    if remove:
        return path.exists() or path.is_symlink()
    found = [name for name in programs if shutil.which(name)]
    if found or all_managers:
        installed.append(" / ".join(dict.fromkeys(name.lower() for name in (found or programs))))
        return True
    return False

if enable(menu, "dolphin"):
    files[menu] = desktop.encode()

nemo = data / "nemo/actions/25mb-compressor.nemo_action"
if enable(nemo, "nemo"):
    files[nemo] = f'''[Nemo Action]
Name=25 MB Compressor
Icon-Name=video-x-generic
Exec="{helper}" --notify -- %F
Selection=notnone
Extensions=mp4;mov;m4v;mkv;webm;avi;wmv;flv;ogv;mpeg;mpg;ts;mts;m2ts;3gp;
Quote=double
'''.encode()

pcman = data / "file-manager/actions/25mb-compressor.desktop"
if enable(pcman, "pcmanfm", "pcmanfm-qt"):
    files[pcman] = f'''[Desktop Entry]
Type=Action
Name=25 MB Compressor
Icon=video-x-generic
Profiles=compress;
TargetContext=true

[X-Action-Profile compress]
Name=25 MB Compressor
MimeTypes=video/*;
SelectionCount=>0
Exec="{helper}" --notify -- %F
'''.encode()

for program, root in (("nautilus", data), ("caja", config)):
    script = root / program / "scripts/25 MB Compressor"
    if enable(script, program):
        files[script] = f'''#!/bin/sh
[ "$#" -gt 0 ] || exit 0
exec "{helper}" --notify -- "$@"
'''.encode()

uca = config / "Thunar/uca.xml"
use_thunar = enable(uca, "thunar", "Thunar")
if not remove and not installed:
    sys.exit("No supported file manager detected. Use --all to install all menu entries.")

# Recognise only previous helper builds and their exact menu entries.
previous_menu = desktop.replace("Name=25 MB Compressor", "Name=Compress for Fluxer (24.99 MB)")
legacy = {helper: {"129c1e17d1f6690422a7234ba23adb9c2ede8f6354e367ccb3afcd445a815c1b",
                   "02b5f8553126d8408213a78214a2221a1157dce8cf72293a0c47f53d5c107685",
                   "2cdd212c817f01d5feab2dcb4886a26f965a44b4e6b14b3cb3c2d4a887ac37e9",
                   "f4ba362d21237217ceb48e761caabc5ed2035b7fedb371cdc272c7ffd5607f12",
                   "f8e22a0fbbffacc564b2e4d85734c6d21516bcdd1496b679f56e8914699f75e6",
                   "684fcafc6af594272a0b4a200447891943d44c2b3afa3db0837a0dd0f859fba7",
                   "d2fa72b5e5ca8405f1ce8cd860e6e462bb47eda5df414bdb24ddbfc3924123f2",
                   "7ef0e1f0d67ad49523bb65ddb50352017eae006c9854c1a912aeb6783264a0be"},
          menu: {hashlib.sha256(entry.encode()).hexdigest()
                 for entry in (previous_menu, previous_menu.replace('"', ''))}}

def inspect(path):
    try:
        st = path.lstat()
    except FileNotFoundError:
        return None
    if (not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or
            st.st_nlink != 1 or st.st_size > (2**20 if path == uca else 65536)):
        sys.exit(f"Refusing unsafe target: {path}")
    content = path.read_bytes()
    if path == uca:
        return content
    if content != files[path] and hashlib.sha256(content).hexdigest() not in legacy.get(path, ()):
        sys.exit(f"Refusing to change an unrelated or modified file: {path}")
    return content

for path in list(files) + ([uca] if use_thunar else []):
    for parent in path.parents:
        if parent.is_symlink():
            sys.exit(f"Refusing symlinked install directory: {parent}")
        if parent.exists():
            st = parent.stat()
            if st.st_uid not in (0, os.getuid()) or (st.st_mode & 0o022 and not st.st_mode & stat.S_ISVTX):
                sys.exit(f"Unsafe install directory: {parent}")
    inspect(path)

# Edit only our own action, keeping other XML, comments and formatting intact.
def thunar_change(original):
    import xml.etree.ElementTree as ET
    source = original
    if remove and (not original or b"25mb-compressor-1" not in original):
        return original
    if source is None:
        dirs = (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":")
        defaults = [Path(d) / "Thunar/uca.xml" for d in dirs if Path(d).is_absolute()]
        source = next((f.read_bytes() for f in defaults if f.is_file()), b"<actions>\n</actions>\n")
    action_id = "25mb-compressor-1"
    command = f'"{helper}" --notify -- %F'
    action = f'''<action>
    <icon>video-x-generic</icon>
    <name>25 MB Compressor</name>
    <unique-id>{action_id}</unique-id>
    <command>{command}</command>
    <description>Compress the selected videos to fit under 25 MB</description>
    <patterns>*</patterns>
    <video-files/>
</action>
'''.encode()
    try:
        root = ET.fromstring(source)
        if root.tag != "actions":
            raise ValueError()
        matches = [item for item in root.findall("action") if item.findtext("unique-id") == action_id]
        if matches:
            if len(matches) != 1 or matches[0].findtext("command") != command:
                sys.exit(f"Refusing to overwrite a modified Thunar action in {uca}")
            if not remove:
                return original
            blocks = [m for m in re.finditer(rb"<action\s*>.*?</action>[ \t]*\r?\n?", source, re.S)
                      if action_id.encode() in m.group()]
            if len(blocks) != 1:
                raise ValueError()
            block = blocks[0]
            updated = source[:block.start()] + source[block.end():]
            root.remove(matches[0])
        elif remove:
            return original
        else:
            if any(item.findtext("name") == "25 MB Compressor" for item in root.findall("action")):
                sys.exit(f"An unrelated 25 MB Compressor action exists in {uca}")
            pos = source.rfind(b"</actions>")
            if pos == -1:
                if re.fullmatch(rb"\s*<actions\s*/>\s*", source):
                    return b"<actions>\n" + action + b"</actions>\n"
                raise ValueError()
            updated = source[:pos] + action + source[pos:]
            root.append(ET.fromstring(action))
        # Verify the edit did not affect any other action.
        def entries(tree):
            return [[(child.tag, child.text, child.attrib) for child in item] for item in tree]
        if entries(root) != entries(ET.fromstring(updated)):
            raise ValueError()
        return updated
    except (ET.ParseError, ValueError):
        sys.exit(f"Cannot safely edit {uca}. No changes made.")

if use_thunar:
    original = inspect(uca)
    updated = thunar_change(original)
    if updated != original:
        if len(updated) > 2**20:
            sys.exit("Thunar configuration is too large to update safely.")
        files[uca] = updated

def write_file(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        staged = Path(folder) / "new"
        staged.write_bytes(content)
        staged.chmod(0o600 if path == uca else 0o700)
        current = inspect(path)
        if path == uca and current != original:
            sys.exit(f"{uca} changed during installation. Please retry.")
        if current is None:
            os.link(staged, path)
        else:
            staged.replace(path)

if remove:
    for path in reversed(files):
        if path == uca:
            write_file(path, files[path])
        elif inspect(path) is not None:
            path.unlink()
    print("Removed 25 MB Compressor. Restart your file manager.")
    sys.exit(0)

for name in ("ffmpeg", "ffprobe", "bwrap"):
    if not shutil.which(name):
        sys.exit(f"Missing {name}. Install FFmpeg with libx264 and Bubblewrap.")
try:
    subprocess.run([sys.executable, "-I", "-c", "__name__='sandbox_test'\n" + code],
                   check=True, stderr=subprocess.DEVNULL, timeout=65)
except subprocess.SubprocessError:
    sys.exit("Sandbox check failed. Check Bubblewrap permissions and FFmpeg 5.1+ with libx264.")
for path, content in files.items():
    write_file(path, content)
print("Installed 25 MB Compressor for " + ", ".join(installed) + ". Restart your file manager.")
INSTALLER
