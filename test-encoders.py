"""Simulate unavailable devices and exercise the actual CPU fallback."""
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

helper, clip = map(Path, sys.argv[1:])
ns = {"__name__": "test"}
exec(helper.read_text().split('if __name__ == "sandbox_test":')[0], ns)
ns["args"] = SimpleNamespace(codec="h264", encoder="auto")
ns["devices"] = lambda: iter(("/dev/nvidia99999", "/dev/dri/renderD99999"))
commands = []
run = ns["sp"].run

def record(command, **kwargs):
    commands.append(command)
    return run(command, **kwargs)

with patch.object(ns["sp"], "run", record):
    result = ns["compress"](clip, 600000)
assert "CPU" in result, result
assert "h264_nvenc" in commands[1]
assert "h264_vaapi" in commands[2] and "-vaapi_device" in commands[2]
assert "libx264" in commands[3]
assert all("--unshare-all" in c for c in commands)
assert all("--dev-bind" not in c for c in commands[3:])
print("Unavailable NVENC and VA-API devices fell back to CPU.")
