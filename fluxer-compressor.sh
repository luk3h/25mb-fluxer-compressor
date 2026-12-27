#!/usr/bin/env bash
# KDE Dolphin | bash fluxer-compressor.sh [--uninstall]
set -eu
export PATH=/usr/bin:/bin
exec /usr/bin/python3 -I - "$@" <<'INSTALLER'
import os, sys, stat, shutil, subprocess, tempfile, re, hashlib
from pathlib import Path
if os.getuid() == 0:
    sys.exit("Run as your desktop user without sudo.")
if sys.version_info < (3, 8):
    sys.exit("Python 3.8+ required.")
if sys.argv[1:] not in ([], ["--uninstall"]):
    sys.exit("Usage: bash fluxer-compressor.sh [--uninstall]")
remove = bool(sys.argv[1:])
home = Path.home()
data = Path(os.environ.get("XDG_DATA_HOME") or home / ".local/share")
if not home.is_absolute() or not data.is_absolute() or re.search(r'[^/\w .@+-]', str(home)):
    sys.exit("Unsupported home or data path for Dolphin.")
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

def limits():
    for kind, cap in [(resource.RLIMIT_AS, 4 << 30), (resource.RLIMIT_FSIZE, 64 << 20),
                      (resource.RLIMIT_CPU, 1800), (resource.RLIMIT_CORE, 0)]:
        hard = resource.getrlimit(kind)[1]
        cap = cap if hard == resource.RLIM_INFINITY else min(cap, hard)
        resource.setrlimit(kind, (cap, cap))

def media(tool, args, src=None, output=None, timeout=30):
    # Only system libraries, the chosen input and one scratch file are mounted.
    cmd = ["bwrap", "--unshare-all", "--die-with-parent", "--new-session",
           "--clearenv", "--setenv", "PATH", "/usr/bin:/bin",
           "--ro-bind", "/usr", "/usr", "--dev", "/dev", "--chdir", "/"]
    for item in ("/lib", "/lib64", "/etc/ld.so.cache"):
        if Path(item).exists():
            cmd += ["--ro-bind", item, item]
    if src:
        cmd += ["--ro-bind", str(src), "/input"]
    if output:
        cmd += ["--bind", str(output), "/clip.mp4"]
    cmd += ["--remount-ro", "/", "--", "/usr/bin/" + tool, *args]
    with tempfile.TemporaryFile(dir="/tmp") as log:
        sp.run(cmd, stdin=sp.DEVNULL, stdout=log if not output else sp.DEVNULL,
               stderr=sp.DEVNULL, check=True, timeout=timeout, preexec_fn=limits)
        if log.tell() > 1024 * 1024:
            raise ValueError("Too much media metadata")
        log.seek(0)
        return log.read(1024 * 1024)

INPUT = ["-protocol_whitelist", "file", "-format_whitelist",
         "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,asf,flv,ogg,mpeg,mpegts,m4v,h264,hevc",
         "-threads", "4", "-i", "/input"]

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
    audio = min(128, max(32, int(total * .12))) if any(
        s.get("codec_type") == "audio" for s in info["streams"]) else 0
    rate = int(total * .975 - audio - 6)
    with tempfile.TemporaryDirectory(dir="/tmp", prefix=".fluxer-") as folder:
        tmp = Path(folder) / "clip.mp4"
        tmp.touch(mode=0o600)
        for attempt in range(4):
            if rate < 40:
                raise ValueError("Clip too long for this size. Trim it and try again.")
            edge = 1080 if rate >= 3500 else 720 if rate >= 1400 else 480 if rate >= 600 else 360 if rate >= 250 else 240
            # Bound the shorter side, preserving portrait and landscape orientation.
            vf = (f"scale=w='if(gte(iw,ih),-2,trunc(min(iw,{edge})/2)*2)':"
                  f"h='if(gte(iw,ih),trunc(min(ih,{edge})/2)*2,-2)'")
            cmd = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y",
                   *INPUT, "-filter_threads", "4", "-map", "0:V:0", "-map", "0:a:0?", "-map_metadata", "-1",
                   "-map_chapters", "-1", "-vf", vf, "-fpsmax", "30", "-c:v", "libx264",
                   "-threads", "4", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-b:v", f"{rate}k",
                   "-maxrate", f"{rate}k", "-bufsize", f"{rate}k"]
            if audio:
                cmd += ["-c:a", "aac", "-ac", "2", "-b:a", f"{audio}k"]
            media("ffmpeg", cmd + ["-movflags", "+faststart", "/clip.mp4"], src, tmp, 900)
            size = tmp.stat().st_size
            if not size:
                raise ValueError("Empty output")
            if size <= limit:
                i = 1
                while True:
                    suffix = "" if i == 1 else f" ({i})"
                    dest = src.with_name(f"{src.stem} - Fluxer{suffix}.mp4")
                    try:
                        with dest.open("xb") as out:
                            try:
                                with tmp.open("rb") as inp:
                                    shutil.copyfileobj(inp, out)
                            except BaseException:
                                dest.unlink(missing_ok=True)
                                raise
                        return f"Saved {dest.name} ({size / 1e6:.2f} MB)"
                    except FileExistsError:
                        i += 1
            rate = int((rate + audio) * limit / size * .95 - audio)
    raise ValueError("Could not fit clip within the size limit")

if __name__ == "sandbox_test":
    media("ffprobe", ["-version"])
    if b" libx264 " not in media("ffmpeg", ["-hide_banner", "-encoders"]):
        raise ValueError("Missing libx264")
    raise SystemExit(0)

parser = argparse.ArgumentParser(description="Make size-limited MP4 copies beside the originals.")
parser.add_argument("--mb", type=float, default=24.99, help="Decimal MB (default and hard maximum 24.99)")
parser.add_argument("--notify", action="store_true")
parser.add_argument("files", type=Path, nargs="+")
args = parser.parse_args()
if not math.isfinite(args.mb) or not 0 < args.mb <= MAX_BYTES / 1_000_000:
    parser.error("--mb must be positive and at most 24.99")

def report(message):
    message = "".join(c if c.isprintable() else "?" for c in message)
    print(message, flush=True)
    if args.notify:
        try:
            sp.Popen(["timeout", "-k", "2", "12", "kdialog", "--passivepopup",
                      html.escape(message), "6"], stdin=sp.DEVNULL,
                     stdout=sp.DEVNULL, stderr=sp.DEVNULL, start_new_session=True)
        except OSError:
            pass  # Notification failures must never block compression.

failed = False
for path in args.files:
    try:
        report(f"Checking {path.name} for Fluxer…")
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
Name=Compress for Fluxer (24.99 MB)
Icon=video-x-generic
Exec="{helper}" --notify -- %F
'''
files = {helper: code.encode(), menu: desktop.encode()}
# Recognise only the two previous helper builds and their exact menu entries.
legacy = {helper: {"684fcafc6af594272a0b4a200447891943d44c2b3afa3db0837a0dd0f859fba7",
                   "d2fa72b5e5ca8405f1ce8cd860e6e462bb47eda5df414bdb24ddbfc3924123f2",
                   "7ef0e1f0d67ad49523bb65ddb50352017eae006c9854c1a912aeb6783264a0be"},
          menu: {hashlib.sha256(desktop.replace('"', '').encode()).hexdigest()}}

def inspect(path):
    try:
        st = path.lstat()
    except FileNotFoundError:
        return None
    if (not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or
            st.st_nlink != 1 or st.st_size > 65536):
        sys.exit(f"Refusing unsafe target: {path}")
    content = path.read_bytes()
    if content != files[path] and hashlib.sha256(content).hexdigest() not in legacy[path]:
        sys.exit(f"Refusing to change an unrelated or modified file: {path}")
    return content

for path in files:
    for parent in path.parents:
        if parent.is_symlink():
            sys.exit(f"Refusing symlinked install directory: {parent}")
        if parent.exists():
            st = parent.stat()
            if st.st_uid not in (0, os.getuid()) or (st.st_mode & 0o022 and not st.st_mode & stat.S_ISVTX):
                sys.exit(f"Unsafe install directory: {parent}")
    inspect(path)

if remove:
    for path in reversed(files):
        if inspect(path) is not None:
            path.unlink()
    print("Removed Fluxer Compressor. Reopen Dolphin.")
    sys.exit(0)

for name in ("ffmpeg", "ffprobe", "kdialog", "bwrap", "timeout"):
    if not shutil.which(name):
        sys.exit(f"Missing {name}. Install FFmpeg with libx264, KDialog, Bubblewrap and coreutils.")
try:
    subprocess.run([sys.executable, "-I", "-c", "__name__='sandbox_test'\n" + code],
                   check=True, stderr=subprocess.DEVNULL, timeout=65)
except subprocess.SubprocessError:
    sys.exit("Sandbox check failed. Check Bubblewrap permissions and FFmpeg with libx264.")
for path, content in files.items():
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        staged = Path(folder) / "new"
        staged.write_bytes(content)
        staged.chmod(0o700)
        if inspect(path) is None:
            os.link(staged, path)
        else:
            staged.replace(path)
print("Installed. Reopen Dolphin and right-click a video to choose Compress for Fluxer (24.99 MB).")
INSTALLER
