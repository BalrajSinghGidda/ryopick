#!/usr/bin/env python3
"""Drive a picker test keyboard-only: launch test_request.py, wait for the
window, replay steps, print the portal response.

  drive_test.py --steps "sleep:2;key:Down;key:Return" -- backend --folder /tmp/x

Steps (semicolon separated):
  sleep:SECONDS
  key:Down|Return|Escape|space|ctrl+h|alt+Left|...
  text:literal text to type
  shot:/path/to.png      grim screenshot
"""
import argparse
import os
import subprocess
import sys
import time
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument("--steps", default="sleep:2;key:Escape")
ap.add_argument("--timeout", type=int, default=30)
ap.add_argument("request", nargs=argparse.REMAINDER)
args = ap.parse_args()
req = args.request[1:] if args.request[:1] == ["--"] else args.request
here = Path(__file__).resolve().parent

# over SSH the graphical session env is missing; wtype/grim need it
os.environ.setdefault("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
os.environ.setdefault("WAYLAND_DISPLAY", "wayland-0")

proc = subprocess.Popen(
    [sys.executable, str(here / "test_request.py"), *req],
    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def focus_picker():
    """Floating picker + focus-follows-mouse: keys must not leak into
    whatever Balraj clicked. Re-focus the picker before each input step."""
    try:
        out = subprocess.run(["umbriel", "focused-window"],
                             capture_output=True, text=True, timeout=5).stdout
        if "ryopick" not in out:
            subprocess.run(["umbriel", "msg", "window-focus-switch-floating"],
                           capture_output=True, timeout=5)
            time.sleep(0.25)
    except (OSError, subprocess.TimeoutExpired):
        pass


def send_key(token):
    if "+" in token:
        mod, key = token.split("+", 1)
        subprocess.run(["wtype", "-M", mod, "-k", key, "-m", mod], check=False)
    else:
        subprocess.run(["wtype", "-k", token], check=False)


for step in args.steps.split(";"):
    step = step.strip()
    if not step:
        continue
    kind, _, value = step.partition(":")
    if kind == "sleep":
        time.sleep(float(value))
    elif kind == "key":
        focus_picker()
        send_key(value)
        time.sleep(0.35)
    elif kind == "text":
        focus_picker()
        subprocess.run(["wtype", value], check=False)
        time.sleep(0.35)
    elif kind == "shot":
        subprocess.run(["grim", value], check=False)
        print(f"screenshot: {value}", flush=True)
    else:
        print(f"unknown step {step!r}", file=sys.stderr)

try:
    out, _ = proc.communicate(timeout=args.timeout)
except subprocess.TimeoutExpired:
    proc.kill()
    out, _ = proc.communicate()
    print(out, end="")
    print("DRIVE-TIMEOUT")
    sys.exit(1)
print(out, end="")
