"""Post one release message to a Discord webhook.

Standard library only. The webhook URL comes from the environment and is
never printed or included in an error message.
"""

import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

WEBHOOK_RE = re.compile(r"^https://discord\.com/api/webhooks/[0-9]{1,25}/[A-Za-z0-9_-]+$")
ADDON_RE = re.compile(r"^[A-Za-z0-9 ._-]{1,50}$")
VERSION_RE = re.compile(r"^v?[0-9]+\.[0-9]+\.[0-9]+([-.+][0-9A-Za-z.-]+)?$")
USER_AGENT = "DiscordBot (https://github.com/ildan-ai/wow-forever, 1)"
CURSEFORGE_PREFIX = "https://www.curseforge.com/"


def default_send(method, url, headers, data):
    """One HTTP request. Returns (status, headers, body) instead of raising on HTTP errors."""
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, dict(response.headers.items()), response.read()
    except urllib.error.HTTPError as error:
        return error.code, dict(error.headers.items()), error.read()


def validate(webhook, addon, version, url):
    """Return None when all fields are valid, else a short message naming the field."""
    if not WEBHOOK_RE.match(webhook):
        return "invalid webhook"
    if not ADDON_RE.match(addon):
        return "invalid addon"
    if not VERSION_RE.match(version):
        return "invalid version"
    if not url.startswith(CURSEFORGE_PREFIX) or any(ch.isspace() for ch in url):
        return "invalid url"
    return None


def retry_after_seconds(body):
    """Retry delay from a 429 JSON body, else None."""
    try:
        parsed = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        return None
    if not isinstance(parsed, dict):
        return None
    value = parsed.get("retry_after")
    if not isinstance(value, (int, float)) or isinstance(value, bool) or value < 0:
        return None
    return float(value)


def announce(addon, version, url, webhook, send, sleep):
    """Post the release message. Returns an exit code."""
    text = f"{addon} {version} is out: {url}"
    payload = {"content": text, "allowed_mentions": {"parse": []}, "flags": 4}
    headers = {
        "User-Agent": USER_AGENT,
        "Content-Type": "application/json",
    }
    data = json.dumps(payload).encode()
    try:
        status, _, body = send("POST", webhook, headers, data)
    except OSError:
        print("announce failed: network error")
        return 1
    if 200 <= status < 300:
        print(f"announced {addon} {version}")
        return 0
    if status == 429:
        delay = retry_after_seconds(body)
        if delay is not None and delay <= 60:
            sleep(delay)
            try:
                status, _, _ = send("POST", webhook, headers, data)
            except OSError:
                print("announce failed: network error")
                return 1
            if 200 <= status < 300:
                print(f"announced {addon} {version}")
                return 0
    print(f"announce failed: HTTP {status}")
    return 1


def main(argv=None, env=None, send=None, sleep=time.sleep):
    """One release announcement. Exit 0 ok or unconfigured, 1 send failure, 2 bad input."""
    argv = sys.argv[1:] if argv is None else argv
    env = os.environ if env is None else env
    send = default_send if send is None else send
    if len(argv) != 3:
        print("usage: announce.py <addon> <version> <curseforge_url>")
        return 2
    addon, version, url = argv
    webhook = env.get("DISCORD_ANNOUNCE_WEBHOOK", "").strip()
    if not webhook:
        print("announce not configured: nothing to do")
        return 0
    problem = validate(webhook, addon, version, url)
    if problem is not None:
        print(problem)
        return 2
    return announce(addon, version, url, webhook, send, sleep)


if __name__ == "__main__":
    sys.exit(main())