#!/usr/bin/env bash
# Run from a virtual environment with PyInstaller installed.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
python3 - "$tmp/compressor.py" <<'PY'
from pathlib import Path
import sys
source = Path("fluxer-compressor.sh").read_text()
helper = source.split("code = r'''", 1)[1].split("\n'''\ndesktop =", 1)[0]
Path(sys.argv[1]).write_text(helper + "\n")
PY
license=$(python3 -c 'import sysconfig; print(sysconfig.get_path("stdlib") + "/LICENSE.txt")')
python3 -m PyInstaller --clean --onefile --add-data "$license:." --name "fluxer-compressor-linux-$(uname -m)" \
    --specpath "$tmp" --workpath "$tmp/build" --distpath "$PWD/dist" "$tmp/compressor.py"
