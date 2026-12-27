# Fluxer Compressor

Right-click a video in KDE Dolphin and choose **Compress for Fluxer (24.99 MB)**. This unofficial Linux tool saves an MP4 alongside the original. You choose whether to upload it.

[Download fluxer-compressor.sh](https://github.com/luk3h/fluxer-compressor/releases/latest/download/fluxer-compressor.sh) · [Inspect the installer](fluxer-compressor.sh)

## Install once

You'll need KDE Dolphin, Bash, Python 3.8 or newer at `/usr/bin/python3`, FFmpeg 5.1+ with FFprobe and the libx264 encoder, KDialog, Bubblewrap (`bwrap`) and GNU coreutils (`timeout`). Install missing dependencies through your distribution's package manager.

1. Download the script and open a terminal in the folder where you saved it.
2. Review the script, then run it as your normal desktop user without sudo.

   ```bash
   bash fluxer-compressor.sh
   ```

3. Reopen Dolphin. Right-click one or more local videos and choose **Compress for Fluxer (24.99 MB)**.

For example, `Gameplay.mp4` becomes `Gameplay - Fluxer.mp4`. Existing copies are numbered. Videos already at or below 24,990,000 bytes are skipped.

## What to expect

- The encoder keeps source frame timing, including 60 and 120 FPS. It can reduce resolution to keep motion smooth within the size limit. Output uses H.264 and AAC with the first video and first audio track.
- A first pass analyses motion and detail. A second pass uses the x264 slow preset to allocate bits across the clip. The helper measures the finished MP4, including audio and container overhead, and can retry from the original to get closer to 24.99 MB. This takes longer than a single pass.
- The maximum is 24,990,000 bytes. Short or simple clips may be much smaller. The helper never adds padding to reach the limit.
- Longer clips may lose detail. If a clip cannot fit, try trimming it first.
- Common containers include MP4, MKV, WebM and AVI. Playlists and symlinked inputs are blocked.
- FFmpeg and FFprobe run inside Bubblewrap with network isolation and resource limits. If the sandbox check fails, installation stops. Keep your media packages up to date.

## Remove

Run this from the folder containing the installer. You can download the script again if needed.

```bash
bash fluxer-compressor.sh --uninstall
```

Reopen Dolphin. This removes the helper at `~/.local/bin/fluxer-compress` and the Dolphin service menu at `~/.local/share/kio/servicemenus/fluxer-compress.desktop` (or under your configured `XDG_DATA_HOME`). It leaves your videos alone and refuses to remove unrecognised files.
