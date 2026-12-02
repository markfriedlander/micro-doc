#!/usr/bin/env python3
"""Polite downloader shared by every Micro Doc agent (Claude or Codex).

  python3 tools/fetch.py <url> <output-file>        # download a file (e.g. an image)
  python3 tools/fetch.py <url> -                    # print a page to stdout

Rules it enforces so we never hammer a site:
- One request at a time per host across ALL agents on this Mac (a per-host lock file),
  so parallel agents queue instead of piling onto Wikimedia/museum servers.
- A randomised 2–6 s gap since the previous request to that host.
- On 429/503: honour Retry-After if given, else exponential backoff with jitter
  (15 s, 30 s, 60 s, 120 s…), up to 6 tries, then give up and say so (exit 3) —
  never tight-loop retries (that resets rate-limit cooldowns).
- Identifies itself honestly with a descriptive User-Agent.
Stdlib only.
"""
import fcntl, os, random, sys, tempfile, time, urllib.error, urllib.parse, urllib.request

UA = "MicroDoc/1.0 (+https://markfriedlander.github.io/micro-doc/; non-commercial reading app; polite single-request fetcher)"
STATE = os.path.join(tempfile.gettempdir(), "microdoc-fetch")
os.makedirs(STATE, exist_ok=True)


def fetch(url, out):
    host = urllib.parse.urlparse(url).netloc.lower()
    lock_path = os.path.join(STATE, host + ".lock")
    stamp_path = os.path.join(STATE, host + ".last")
    with open(lock_path, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)              # wait our turn for this host
        delay = 15
        for attempt in range(1, 7):
            try:
                last = float(open(stamp_path).read()) if os.path.exists(stamp_path) else 0
            except ValueError:
                last = 0
            gap = random.uniform(2, 6)
            wait = last + gap - time.time()
            if wait > 0:
                time.sleep(wait)
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    data = r.read()
                open(stamp_path, "w").write(str(time.time()))
                if out == "-":
                    sys.stdout.buffer.write(data)
                else:
                    open(out, "wb").write(data)
                    print(f"saved {out} ({len(data)} bytes) from {host}", file=sys.stderr)
                return 0
            except urllib.error.HTTPError as e:
                open(stamp_path, "w").write(str(time.time()))
                if e.code in (429, 503):
                    ra = e.headers.get("Retry-After")
                    pause = int(ra) if ra and ra.isdigit() else delay + random.uniform(0, delay / 2)
                    print(f"{host} said {e.code}; waiting {pause:.0f}s (attempt {attempt}/6)", file=sys.stderr)
                    time.sleep(pause)
                    delay = min(delay * 2, 300)
                    continue
                print(f"HTTP {e.code} for {url}", file=sys.stderr)
                return 2
            except Exception as e:
                open(stamp_path, "w").write(str(time.time()))
                print(f"error fetching {url}: {e}", file=sys.stderr)
                return 2
        print(f"gave up on {host} after repeated rate limiting; try again later", file=sys.stderr)
        return 3


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__); sys.exit(1)
    sys.exit(fetch(sys.argv[1], sys.argv[2]))
