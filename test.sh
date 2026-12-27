#!/usr/bin/env bash
# Exercise the actual installer and sandbox without changing the desktop.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_CONFIG_HOME="$tmp/config"
uca="$XDG_CONFIG_HOME/Thunar/uca.xml"
mkdir -p "${uca%/*}"
echo '<actions><!-- keep --><action><name>My action</name><command>echo %f</command></action></actions>' > "$uca"
cp "$uca" "$tmp/before.xml"
bash 25mb-fluxer-compressor.sh --all
bash 25mb-fluxer-compressor.sh --all
[[ $(grep -c '<unique-id>25mb-compressor-1' "$uca") == 1 ]]
entries=("$XDG_DATA_HOME/nemo/actions/25mb-compressor.nemo_action"
         "$XDG_DATA_HOME/nautilus/scripts/25 MB Compressor"
         "$XDG_CONFIG_HOME/caja/scripts/25 MB Compressor"
         "$XDG_DATA_HOME/file-manager/actions/25mb-compressor.desktop"
         "$XDG_DATA_HOME/kio/servicemenus/fluxer-compress.desktop")
for file in "${entries[@]}"; do [[ -x "$file" ]]; done
if grep -q '^Schemes=' "${entries[3]}"; then exit 1; fi
grep -Fxq 'Name=25 MB Compressor' "$XDG_DATA_HOME/kio/servicemenus/fluxer-compress.desktop"
helper="$tmp/.local/bin/fluxer-compress"
grep -Fxq "Exec=\"$helper\" --notify -- %F" "$XDG_DATA_HOME/kio/servicemenus/fluxer-compress.desktop"
if grep -q -- '--getopenfilename' "$helper"; then exit 1; fi
clip="$tmp/portrait & motion.avi"
ffmpeg -v error -f lavfi -i testsrc2=s=360x640:r=120 -t 1 -c:v rawvideo "$clip"
before=$(sha256sum "$clip")
"$helper" --mb 0.6 "$clip"
out="${clip%.avi} - 25 MB.mp4"
bytes=$(stat -c %s "$out")
(( bytes <= 600000 && bytes > 540000 ))
probe() {
    ffprobe -v error -select_streams v:0 -show_entries stream=width,height,avg_frame_rate,nb_frames -of csv=p=0 "$1"
}
[[ $(probe "$clip") == "$(probe "$out")" ]]
[[ $(sha256sum "$clip") == "$before" ]]
python3 test-encoders.py "$helper" "$clip"
[[ $(probe "$clip") == "$(probe "${clip%.avi} - 25 MB (2).mp4")" ]]
bash 25mb-fluxer-compressor.sh --uninstall
[[ ! -e $helper ]]
cmp "$uca" "$tmp/before.xml"
for file in "${entries[@]}"; do [[ ! -e "$file" ]]; done
echo '<actions><broken>' > "$uca"
if bash 25mb-fluxer-compressor.sh --all; then exit 1; fi
[[ ! -e $helper ]]
grep -Fxq '<actions><broken>' "$uca"
