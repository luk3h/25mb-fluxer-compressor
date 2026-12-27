# 25 MB Compressor

Right-click a video in KDE Dolphin and choose **25 MB Compressor**. Save an MP4 alongside the original, ready for services with a 25 MB upload limit. Compression runs locally and targets **24.99 MB** to leave a little room under the cap.

[Download 25mb-compressor.sh](https://github.com/luk3h/fluxer-compressor/releases/latest/download/25mb-compressor.sh) · [Inspect the installer](fluxer-compressor.sh)

## Choose a download

Both downloads need **FFmpeg 5.1+** (including FFprobe and libx264) and **Bubblewrap** (`bwrap`) on Linux. KDialog is optional for notifications and the file picker. The compressor does not install packages or drivers.

### Standalone app for x86-64 Linux

[Download the executable](https://github.com/luk3h/fluxer-compressor/releases/latest/download/25mb-compressor-linux-x86_64). It includes Python and runs without Dolphin. It was built on Fedora 44 and may require a newer glibc than older distributions provide. Use the script below if the binary won't launch.

```bash
chmod +x 25mb-compressor-linux-x86_64
./25mb-compressor-linux-x86_64 "Gameplay.mp4"
```

Launch without arguments to pick files with KDialog. Delete the executable to remove it.

### Dolphin right-click menu

For the menu, also install KDE Dolphin, Bash and Python 3.8+ at `/usr/bin/python3`. Run the same steps to upgrade an existing installation.

1. Download the script and open a terminal in the folder where you saved it.
2. Review the script, then run it as your normal desktop user without sudo.

   ```bash
   bash 25mb-compressor.sh
   ```

3. Reopen Dolphin. Right-click one or more local videos and choose **25 MB Compressor**.

For example, `Gameplay.mp4` becomes `Gameplay - 25 MB.mp4`. Existing copies are numbered. Videos already at or below 24,990,000 bytes are skipped.

## GPU acceleration

The default is H.264 with automatic GPU selection. If hardware encoding fails, the helper tries other accessible devices and then two-pass CPU encoding. Hardware encoding can be much faster but may lose some detail at the same file size.

| GPU | Linux encoder | Test coverage |
| --- | --- | --- |
| AMD | VA-API with Mesa | H.264 and AV1 tested on RX 9070 XT |
| Intel | VA-API with a compatible Intel media driver | Shared VA-API path tested on AMD only |
| NVIDIA | NVENC with the NVIDIA driver | Command selection and failure handling tested, hardware unverified |

Your GPU, driver and FFmpeg build must all support the requested encoder. The sandbox gets access to the selected GPU device, driver interfaces and read-only hardware information for GPU encoding. CPU mode avoids GPU access.

Use these options with either the standalone app or the installed helper:

```bash
~/.local/bin/fluxer-compress --encoder cpu "Gameplay.mp4"
~/.local/bin/fluxer-compress --encoder gpu "Gameplay.mp4"
~/.local/bin/fluxer-compress --codec av1 "Gameplay.mp4"
```

Forced GPU mode fails if hardware encoding is unavailable. AV1 is GPU-only and may not play in every client. H.264 is the default for compatibility.

## What to expect

- The encoder keeps source frame timing, including 60 and 120 FPS. It can reduce resolution to keep motion smooth within the size limit. Default output uses H.264 and AAC with the first video and first audio track.
- CPU mode uses two passes with the x264 slow preset. In either mode the helper measures the finished MP4, including audio and container overhead, and can retry from the original to get closer to 24.99 MB. This takes longer than a single pass.
- The maximum is 24,990,000 bytes. Short or simple clips may be much smaller. The helper never adds padding to reach the limit.
- Longer clips may lose detail. If a clip cannot fit, try trimming it first.
- Common containers include MP4, MKV, WebM and AVI. Playlists and symlinked inputs are blocked.
- FFmpeg and FFprobe run inside Bubblewrap with network isolation and resource limits. If the sandbox check fails, installation stops. Keep your media packages up to date.

## Remove the Dolphin menu

Run this from the folder containing the installer. You can download the script again if needed.

```bash
bash 25mb-compressor.sh --uninstall
```

Reopen Dolphin. This removes the helper at `~/.local/bin/fluxer-compress` and the Dolphin service menu at `~/.local/share/kio/servicemenus/fluxer-compress.desktop` (or under your configured `XDG_DATA_HOME`). It leaves your videos alone and refuses to remove unrecognised files.


## Testing and building

Run `bash test.sh` for a temporary installation, a 120 FPS sample, simulated device failures and CPU fallback. To build the executable, install PyInstaller (tested with 6.22.3) in a Python virtual environment and run `bash build-standalone.sh`. The build uses the Python licence file from the standard library and writes to `dist/`.
