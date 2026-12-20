"""A real ShutterShuttle desktop server, headless, for the app's end-to-end tests (locally and in CI).

    python tool/test_server.py --desktop ../ShutterShuttle --port 8931 --key e2ekey --folder out --events events.jsonl

It runs the desktop app's own server code (no window), shares one picture and one text with the phone, and writes
every event it gets (saved, duplicate, text, sent, ...) to --events as JSON lines. Nothing here touches the real
app's settings: the ledger and history go into --folder.
"""

import argparse
import json
import os
import sys
import time

ap = argparse.ArgumentParser()
ap.add_argument("--desktop", required=True, help="path to a checkout of JonathanEDressel/ShutterShuttle")
ap.add_argument("--port", type=int, default=8931)
ap.add_argument("--key", default="e2ekey")
ap.add_argument("--pc-id", default="e2etestpc0000001")
ap.add_argument("--folder", required=True)
ap.add_argument("--events", required=True)
ap.add_argument("--pc-name", help="the PC name the phone shows (default: this computer's name)")
args = ap.parse_args()

sys.path.insert(0, os.path.abspath(args.desktop))
from shuttershuttle import config, server  # noqa: E402

if args.pc_name:
    server.socket.gethostname = lambda: args.pc_name

os.makedirs(args.folder, exist_ok=True)
state = os.path.join(args.folder, ".state")
os.makedirs(state, exist_ok=True)
config.LEDGER_PATH = os.path.join(state, "received.jsonl")
config.HISTORY_PATH = os.path.join(state, "history.jsonl")
config.SHORTCUT_PATH = os.path.join(state, "shortcut.json")

events = open(args.events, "a", encoding="utf-8")


def on_event(ev):
    events.write(json.dumps(ev, default=str) + "\n")
    events.flush()


app = server.ShuttleServer(os.path.join(args.folder, "received"), on_event, token=args.key,
                           settings={"pc_id": args.pc_id}, ledger_path=config.LEDGER_PATH)
port = app.start(args.port)

# Something for the phone to fetch: a small PNG and a line of text.
png = os.path.join(state, "from_pc.png")
try:
    from PIL import Image
    Image.new("RGB", (64, 64), (245, 158, 11)).save(png)
except ImportError:
    import base64
    open(png, "wb").write(base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
app.share([png])
app.share_text("hello from the PC")
print(f"READY {port}", flush=True)
try:
    while True:
        time.sleep(1)
except KeyboardInterrupt:
    app.stop()
