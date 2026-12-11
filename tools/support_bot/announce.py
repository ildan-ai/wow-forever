"""Post one release message to a Discord webhook.

Standard library only. The webhook URL comes from the environment and is
never printed or included in an error message.
"""

import json
import os
import pathlib
import re
import sys
import time
import urllib.error
import urllib.request

WEBHOOK_RE = re.compile(r"https://discord\.com/api/webhooks/[0-9]{1,25}/[A-Za-z0-9_-]+\Z")
# \Z so a trailing newline is refused, not trimmed away like $ would allow.
ADDON_RE = re.compile(r"Mehlo[A-Za-z]+\Z")
VERSION_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+\Z")
USER_AGENT = "DiscordBot (https://github.com/ildan-ai/wow-forever, 1)"
# Discord refuses any content over this length.
MAX_CONTENT = 2000
TRUNCATED_LINE = "...and more in the changelog."


def default_send(method, url, headers, data):
    """One HTTP request. Returns (status, headers, body) instead of raising on HTTP errors."""
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, dict(response.headers.items()), response.read()
    except urllib.error.HTTPError as error:
        return error.code, dict(error.headers.items()), error.read()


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


def release_notes(text, version):
    """Changelog body under the exact heading "## <version>", stripped, or None."""
    heading = f"## {version}"
    lines = text.splitlines()
    for index, line in enumerate(lines):
        if line != heading:
            continue
        body = []
        for line in lines[index + 1:]:
            if line.startswith("## "):
                break
            body.append(line)
        notes = "\n".join(body).strip()
        return notes or None
    return None


def release_message(addon, version, notes):
    """The full Discord message for one release, at most 2000 characters."""
    display = "Mehlo " + addon[5:]
    page = "https://www.curseforge.com/wow/addons/mehlo-" + addon[5:].lower()

    def build(body):
        return (
            f"**{display} {version}** is out.\n\n"
            f"{body}\n\n"
            "Update in the CurseForge app, or grab it here. "
            f"A new version can take a little while to show up.\n{page}"
        )

    lines = notes.splitlines()
    full = build("\n".join(lines))
    if len(full) <= MAX_CONTENT:
        return full
    # Drop whole lines from the end until the shortened notes fit.
    while lines:
        lines = lines[:-1]
        body = "\n".join(lines + [TRUNCATED_LINE])
        if len(build(body)) <= MAX_CONTENT:
            return build(body)
    return build(TRUNCATED_LINE)


def announce(addon, version, notes, webhook, send, sleep):
    """Post the release message. Returns an exit code."""
    payload = {
        "content": release_message(addon, version, notes),
        "allowed_mentions": {"parse": []},
        "flags": 4,
    }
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


def main(argv=None, env=None, send=None, sleep=time.sleep, root=None):
    """One release announcement. Exit 0 ok, 1 send failure, 2 bad input or missing notes."""
    argv = sys.argv[1:] if argv is None else argv
    env = os.environ if env is None else env
    send = default_send if send is None else send
    root = pathlib.Path(__file__).resolve().parents[2] if root is None else pathlib.Path(root)
    check = False
    if argv and argv[0] == "--check":
        check = True
        argv = argv[1:]
    if len(argv) != 2:
        print("usage: announce.py [--check] <addon> <version>")
        return 2
    addon, version = argv
    # Validate the arguments before touching the file system.
    if ADDON_RE.fullmatch(addon) is None:
        print("invalid addon")
        return 2
    if VERSION_RE.fullmatch(version) is None:
        print("invalid version")
        return 2
    try:
        text = (root / addon / "CHANGELOG.md").read_text(encoding="utf-8")
    except OSError:
        print(f"no changelog entry for {addon} {version}")
        return 2
    notes = release_notes(text, version)
    if notes is None:
        print(f"no changelog entry for {addon} {version}")
        return 2
    webhook = env.get("DISCORD_ANNOUNCE_WEBHOOK", "").strip()
    # A release must be announced; an unset webhook is a failure, not a silent skip.
    if not webhook:
        print("DISCORD_ANNOUNCE_WEBHOOK is not set")
        return 2
    if WEBHOOK_RE.fullmatch(webhook) is None:
        print("invalid webhook")
        return 2
    if check:
        print("announcement ready")
        return 0
    return announce(addon, version, notes, webhook, send, sleep)


if __name__ == "__main__":
    sys.exit(main())
