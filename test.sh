#!/usr/bin/env bash
# Exercise the actual installer and sandbox without changing the desktop.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_DATA_HOME="$tmp/data"
bash fluxer-compressor.sh
helper="$tmp/.local/bin/fluxer-compress"
clip="$tmp/portrait & motion.avi"
ffmpeg -v error -f lavfi -i testsrc2=s=360x640:r=120 -t 1 -c:v rawvideo "$clip"
before=$(sha256sum "$clip")
"$helper" --mb 0.6 "$clip"
out="${clip%.avi} - Fluxer.mp4"
bytes=$(stat -c %s "$out")
(( bytes <= 600000 && bytes > 540000 ))
probe() {
    ffprobe -v error -select_streams v:0 -show_entries stream=width,height,avg_frame_rate,nb_frames -of csv=p=0 "$1"
}
[[ $(probe "$clip") == "$(probe "$out")" ]]
[[ $(sha256sum "$clip") == "$before" ]]
python3 test-encoders.py "$helper" "$clip"
[[ $(probe "$clip") == "$(probe "${clip%.avi} - Fluxer (2).mp4")" ]]
bash fluxer-compressor.sh --uninstall
[[ ! -e $helper ]]
