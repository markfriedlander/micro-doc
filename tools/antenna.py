#!/usr/bin/env python3
"""Talk to Micro Doc's antenna (DEBUG builds) over WiFi.

  python3 tools/antenna.py state
  python3 tools/antenna.py shot out.png            # screenshot
  python3 tools/antenna.py get /cards
  python3 tools/antenna.py post /next
  python3 tools/antenna.py post "/goto?id=MD0003"
  python3 tools/antenna.py post "/appearance?mode=light"
  python3 tools/antenna.py tour outdir [light|dark] # screenshot every card

Config: tools/.antenna_config.json {ip, port, token} (gitignored). First time, fetch the
token the app drops in its tmp/ (works over WiFi for a paired device):
  xcrun devicectl device copy from --device <UDID>  (UDID: $MICRODOC_DEVICE or tools/.device) --domain-type appDataContainer \
    --domain-identifier com.MarkFriedlander.MicroDoc --source tmp/microdoc-api-token.txt --destination t.txt
"""
import base64, json, os, sys, urllib.request

CFG = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".antenna_config.json")


def _udid():
    """The phone to talk to: $MICRODOC_DEVICE, else tools/.device (gitignored, one line: the UDID).
    Find yours with: xcrun devicectl list devices"""
    u = os.environ.get("MICRODOC_DEVICE")
    f = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".device")
    if not u and os.path.exists(f): u = open(f).read().strip()
    if not u: sys.exit("set MICRODOC_DEVICE or write your device UDID to tools/.device")
    return u


def refresh():
    """Re-read the antenna's current address/token from the app's tmp/ (works over WiFi)."""
    import subprocess, tempfile
    t = os.path.join(tempfile.gettempdir(), "microdoc-token.txt")
    subprocess.run(["xcrun", "devicectl", "device", "copy", "from", "--device", _udid(), "--domain-type",
                    "appDataContainer", "--domain-identifier", "com.MarkFriedlander.MicroDoc",
                    "--source", "tmp/microdoc-api-token.txt", "--destination", t], capture_output=True)
    ip, port, token = open(t).read().split()[:3]
    json.dump({"ip": ip, "port": int(port), "token": token}, open(CFG, "w"), indent=2)
    return ip


def call(method, path, _retry=True):
    c = json.load(open(CFG))
    req = urllib.request.Request(f"http://{c['ip']}:{c['port']}{path}", method=method,
                                 headers={"Authorization": f"Bearer {c['token']}"}, data=b"" if method == "POST" else None)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        return {"httpError": e.code, "body": e.read().decode()}
    except (urllib.error.URLError, TimeoutError, OSError):
        if not _retry: raise
        refresh()                     # the phone's address changed (network / cable); look it up
        return call(method, path, _retry=False)


def shot(path):
    d = call("GET", "/screenshot")
    open(path, "wb").write(base64.b64decode(d["pngBase64"]))
    return f"{path} {d['width']}x{d['height']}"


def main():
    a = sys.argv[1:]
    if not a: print(__doc__); return
    cmd = a[0]
    if cmd == "refresh": print("antenna at", refresh())
    elif cmd == "state": print(json.dumps(call("GET", "/state"), indent=2))
    elif cmd == "get": print(json.dumps(call("GET", a[1]), indent=2))
    elif cmd == "post": print(json.dumps(call("POST", a[1]), indent=2))
    elif cmd == "shot": print(shot(a[1]))
    elif cmd == "tour":
        out = a[1]; os.makedirs(out, exist_ok=True)
        if len(a) > 2: call("POST", f"/appearance?mode={a[2]}")
        import time
        for c in call("GET", "/cards"):
            call("POST", f"/goto?id={c['id']}"); time.sleep(0.8)
            st = call("GET", "/state")
            print(shot(os.path.join(out, f"{c['id']}.png")), "overflow" if st["card"]["overflowing"] else "")
    else: print(__doc__)


if __name__ == "__main__":
    main()
