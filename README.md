# 25 MB Compressor

Right-click a video in your Linux file manager and choose **25 MB Compressor**. In GNOME Files and Caja, look under **Scripts**. Save an MP4 alongside the original, ready for services with a 25 MB upload limit. Compression runs locally and targets **24.99 MB** to leave a little room under the cap.

[Download 25mb-fluxer-compressor.sh](https://github.com/luk3h/25mb-fluxer-compressor/releases/latest/download/25mb-fluxer-compressor.sh) · [Inspect the installer](25mb-fluxer-compressor.sh)

## Supported file managers

The installer detects installed file managers automatically. On CachyOS and other Linux distributions, use the row for your file manager.

| File manager | Where to click after selecting videos |
| --- | --- |
| Dolphin (KDE Plasma) | Right-click → 25 MB Compressor |
| Thunar (Xfce) | Right-click → 25 MB Compressor |
| Nemo (Cinnamon) | Right-click → 25 MB Compressor |
| PCManFM and PCManFM-Qt | Right-click → 25 MB Compressor |
| GNOME Files (Nautilus) | Right-click → Scripts → 25 MB Compressor |
| Caja (MATE) | Right-click → Scripts → 25 MB Compressor |

All seven menu actions were tested on Fedora using local files. CachyOS itself has not been tested.

## Install the right-click menu

You'll need one of the file managers above, Bash, Python 3.8+ at `/usr/bin/python3`, FFmpeg 5.1+ with FFprobe and libx264, and Bubblewrap (`bwrap`). Optional notifications use `notify-send` or KDialog.

Run these steps once to install or upgrade the menu. Compression starts directly from your selection in the file manager.

1. Download the script and open a terminal in the folder where you saved it.
2. Review the script, then run it as your normal desktop user without sudo.

   ```bash
   bash 25mb-fluxer-compressor.sh
   ```

3. Fully quit and reopen the file manager. If a background instance keeps the old menu, sign out and back in. Select one or more local videos and use the action above.

If you add a file manager later, rerun the installer. Use `bash 25mb-fluxer-compressor.sh --all` to register all supported menus even if auto-detection misses one. Thunar needs its Custom Actions plugin. Close its custom action editor before installing or removing the menu.

For example, `Gameplay.mp4` becomes `Gameplay - 25 MB.mp4`. Existing copies are numbered. Videos already at or below 24,990,000 bytes are skipped.

## GPU acceleration

The default is H.264 with automatic GPU selection. If hardware encoding fails, the helper tries other accessible devices and then two-pass CPU encoding. Hardware encoding can be much faster but may lose some detail at the same file size.

| GPU | Linux encoder | Test coverage |
| --- | --- | --- |
| AMD | VA-API with Mesa | H.264 and AV1 tested on RX 9070 XT |
| Intel | VA-API with a compatible Intel media driver | Shared VA-API path tested on AMD only |
| NVIDIA | NVENC with the NVIDIA driver | Command selection and failure handling tested, hardware unverified |

Your GPU, driver and FFmpeg build must all support the requested encoder. The sandbox gets access to the selected GPU device, driver interfaces and read-only hardware information for GPU encoding. CPU mode avoids GPU access.

## What to expect

- The encoder keeps source frame timing, including 60 and 120 FPS. It can reduce resolution to keep motion smooth within the size limit. Default output uses H.264 and AAC with the first video and first audio track.
- CPU mode uses two passes with the x264 slow preset. In either mode the helper measures the finished MP4, including audio and container overhead, and can retry from the original to get closer to 24.99 MB. This takes longer than a single pass.
- The maximum is 24,990,000 bytes. Short or simple clips may be much smaller. The helper never adds padding to reach the limit.
- Longer clips may lose detail. If a clip cannot fit, try trimming it first.
- Common containers include MP4, MKV, WebM and AVI. Playlists and symlinked inputs are blocked.
- FFmpeg and FFprobe run inside Bubblewrap with network isolation and resource limits. If the sandbox check fails, installation stops. Keep your media packages up to date.

## Remove the menus

Run this from the folder containing the installer. You can download the script again if needed.

```bash
bash 25mb-fluxer-compressor.sh --uninstall
```

Restart your file manager. The uninstaller removes the shared helper and its menu entries, including the compressor action in Thunar’s custom actions file. It leaves other actions and your videos in place.
