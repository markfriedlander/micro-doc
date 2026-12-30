#!/usr/bin/env python3
"""Polite downloader shared by every MicroDoc agent (Claude or Codex).

  python3 tools/fetch.py <url> <output-file>        # download a file (e.g. an image)
  python3 tools/fetch.py <url> -                    # print a page to stdout

Rules it enforces so we never hammer a site:
- One request at a time per host across ALL agents on this Mac (a per-host lock file),
  so parallel agents queue instead of piling onto Wikimedia/museum servers.
- A randomised 2–6 s gap since the previous request to that host.
- On 429/503: honour Retry-After if given, else exponential backoff with jitter
  (15 s, 30 s, 60 s, 120 s…), up to 6 tries, then give up and say so (exit 3) —
  never tight-loop retries (that resets rate-limit cooldowns).
- Identifies itself honestly: MicroDoc, with its public page as contact.
Stdlib only.
"""
import fcntl, os, random, re, sys, tempfile, time, urllib.error, urllib.parse, urllib.request, signal

# Says who is asking, with the public page as contact, as Wikimedia's policy wants (owner, 2026-12-27:
# "being a good citizen means putting your name on it"). The page only: never an email address.
UA = "MicroDoc/1.0 (+https://markfriedlander.github.io/micro-doc/; non-commercial; one request at a time per site)"
STATE = os.path.join(tempfile.gettempdir(), "microdoc-fetch")
os.makedirs(STATE, exist_ok=True)
# Every page printed with "-" is also kept here, so tools/check_quotes.py can verify
# quotes against exactly what the writer saw, without fetching again.
CACHE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".page-cache")


def _too_long(*_):
    raise TimeoutError("no complete answer within 90 seconds")


def cache_path(url):
    import hashlib
    return os.path.join(CACHE, hashlib.sha1(url.encode()).hexdigest() + ".bin")


def is_wall(data):
    """A "prove you're human" page instead of the article (2026-12-27: PMC sent one, and it
    replaced a good copy in the cache)."""
    text = re.sub(rb"(?is)<(script|style)\b.*?</\1>|<[^>]+>", b" ", data)
    return len(text.split()) < 120 and re.search(
        rb"(?i)checking your browser|captcha|are you a robot|verify you are (a )?human|just a moment", text) is not None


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
                # The socket timeout restarts with every byte, so a site that trickles could hang us for
                # good (2026-12-21: four fetches from one museum did). The alarm caps the whole request.
                signal.signal(signal.SIGALRM, _too_long); signal.alarm(90)
                try:
                    with urllib.request.urlopen(req, timeout=30) as r:
                        data = r.read()
                finally:
                    signal.alarm(0)
                open(stamp_path, "w").write(str(time.time()))
                if out == "-":
                    sys.stdout.buffer.write(data)
                    if not is_wall(data):         # never keep a "prove you're human" page over the real one
                        os.makedirs(CACHE, exist_ok=True)
                        open(cache_path(url), "wb").write(data)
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
