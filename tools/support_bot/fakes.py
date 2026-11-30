"""In-memory Discord plus GitHub for testing the support bot.

Imported by test files as `import fakes`. Standard library only.
"""

import json
import urllib.parse

import bot

GUILD = "100"
FORUM = "200"
REPO = "o/r"
BOT_ID = "900"

DISCORD_BASE = "https://discord.com/api/v10"
GITHUB_BASE = "https://api.github.com"

TAGS = [
    {"id": "t1", "name": "Bags"},
    {"id": "t2", "name": "Gear"},
]


class Crash(Exception):
    """Injected failure, distinct from bot.BotError so it escapes run."""


def make_config():
    return bot.Config("tok-secret", GUILD, FORUM, "gh-secret", REPO)


def make_env():
    return {
        "DISCORD_BOT_TOKEN": "tok-secret",
        "DISCORD_GUILD_ID": GUILD,
        "DISCORD_SUPPORT_FORUM_ID": FORUM,
        "GITHUB_TOKEN": "gh-secret",
        "GITHUB_REPOSITORY": REPO,
    }


def _message(message_id, author_id, content):
    author = {"id": author_id}
    if author_id == "700":
        author["username"] = "player"
    return {"id": message_id, "author": author, "content": content}


class FakeWorld:
    """Discord forum plus GitHub issues, served like bot.default_send."""

    def __init__(self):
        self.threads = {}          # tid -> thread dict
        self.archived = set()
        self.messages = {}         # tid -> list of message dicts, oldest first
        self.issues = {}           # number -> issue dict
        self.repo_labels = set()
        self.comments = {}         # number -> list of comment dicts
        self.timeline = {}         # number -> list of event dicts
        self.next_issue = 1
        self.next_message = 1
        self.next_thread = 300
        self.calls = []            # (method, path)
        self.requests = []         # (method, path, headers, payload or None)
        self.sleeps = []
        self.sleep = lambda seconds: self.sleeps.append(seconds)
        self.faults = []           # one-shot (method, path_substring, value)

    # ------------------------------------------------------------------ setup

    def _new_message(self, author_id, content):
        message_id = str(self.next_message)
        self.next_message += 1
        return _message(message_id, author_id, content)

    def add_thread(self, tid, name, tag_id, content, archived=False):
        self.threads[tid] = {
            "id": tid,
            "parent_id": FORUM,
            "name": name,
            "applied_tags": [tag_id] if tag_id else [],
        }
        if archived:
            self.archived.add(tid)
        self.messages[tid] = [self._new_message("700", content)]

    def close_issue(self, number, reason="completed"):
        self.issues[number]["state"] = "closed"
        self.issues[number]["state_reason"] = reason

    def add_comment(self, number, body, assoc):
        self.comments.setdefault(number, []).append(
            {"body": body, "author_association": assoc}
        )

    def fail_next(self, predicate, exc_or_status):
        self.faults.append((predicate, exc_or_status))

    def add_player_messages(self, tid, count):
        for _ in range(count):
            self.messages.setdefault(tid, []).append(
                self._new_message("700", "chatter")
            )

    def bot_posts(self, tid):
        return [
            m["content"]
            for m in self.messages.get(tid, [])
            if (m.get("author") or {}).get("id") == BOT_ID
        ]

    # ------------------------------------------------------------------ send

    def send(self, method, url, headers, data):
        parts = urllib.parse.urlsplit(url)
        path = parts.path
        is_discord = url.startswith(DISCORD_BASE + "/")
        is_github = url.startswith(GITHUB_BASE + "/")
        if is_discord:
            base = urllib.parse.urlsplit(DISCORD_BASE).path
        elif is_github:
            base = urllib.parse.urlsplit(GITHUB_BASE).path
        else:
            base = ""
        if base and path.startswith(base):
            path = path[len(base):] or "/"
        query = urllib.parse.parse_qs(parts.query)
        self.calls.append((method, path))
        payload = json.loads(data.decode()) if data else None
        self.requests.append((method, path, dict(headers), payload))
        for index, (pred, value) in enumerate(list(self.faults)):
            if pred(method, path):
                del self.faults[index]
                if isinstance(value, Exception):
                    raise value
                body = json.dumps({"retry_after": 1, "message": "fault"}).encode()
                return value, {}, body
        if is_discord:
            status, body = self._discord(method, path, query, payload)
        elif is_github:
            status, body = self._github(method, path, query, payload)
        else:
            return 404, {}, b"{}"
        return status, {}, body

    def _discord(self, method, path, query, payload):
        if method == "GET" and path == "/users/@me":
            return 200, json.dumps({"id": BOT_ID, "username": "SupportBot"}).encode()
        if method == "GET" and path == f"/channels/{FORUM}":
            return 200, json.dumps({"id": FORUM, "available_tags": TAGS}).encode()
        if method == "GET" and path == f"/guilds/{GUILD}/threads/active":
            threads = [t for t in self.threads.values() if t["id"] not in self.archived]
            return 200, json.dumps({"threads": threads}).encode()
        if method == "GET" and path == f"/channels/{FORUM}/threads/archived/public":
            threads = [t for t in self.threads.values() if t["id"] in self.archived]
            return 200, json.dumps({"threads": threads}).encode()
        rest = self._channel_rest(method, path, query, payload)
        if rest is not None:
            return rest
        return 404, b"{}"

    def _channel_rest(self, method, path, query, payload):
        prefix = "/channels/"
        if not path.startswith(prefix):
            return None
        after = path[len(prefix):]
        # Listing route first so "{tid}/messages/{mid}" does not shadow it.
        if method == "GET" and after.endswith("/messages") and after.count("/") == 1:
            tid = after[: -len("/messages")]
            newest_first = list(reversed(self.messages.get(tid, [])))
            limit = int(query.get("limit", ["50"])[0])
            limit = max(1, min(100, limit))
            if "before" in query:
                before_id = int(query["before"][0])
                newest_first = [
                    m for m in newest_first if int(m["id"]) < before_id
                ]
            return 200, json.dumps(newest_first[:limit]).encode()
        if method == "POST" and after.endswith("/messages"):
            tid = after[: -len("/messages")]
            message = self._new_message(BOT_ID, payload.get("content") or "")
            message["allowed_mentions"] = payload.get("allowed_mentions")
            message["flags"] = payload.get("flags")
            self.messages.setdefault(tid, []).append(message)
            return 200, json.dumps(message).encode()
        if method == "GET" and after.count("/") == 2:
            tid, sep, mid = after.split("/", 2)
            if sep == "messages" and mid == tid:
                first = self.messages.get(tid, [])
                if first:
                    return 200, json.dumps(first[0]).encode()
            return 404, b"{}"
        return None

    def _github(self, method, path, query, payload):
        if path == f"/repos/{REPO}/labels" and method == "POST":
            name = payload.get("name")
            color = payload.get("color")
            if name in self.repo_labels:
                body = json.dumps({"message": "Validation Failed"}).encode()
                return 422, body
            self.repo_labels.add(name)
            label = {"name": name, "color": color}
            return 201, json.dumps(label).encode()
        prefix = f"/repos/{REPO}/issues"
        if not path.startswith(prefix):
            return 404, b"{}"
        rest = path[len(prefix):]
        if method == "GET" and rest == "":
            page = int(query.get("page", ["1"])[0])
            if "labels" in query:
                matched = [
                    issue
                    for issue in self.issues.values()
                    if any(l.get("name") == "support" for l in issue["labels"])
                ]
            else:
                matched = sorted(self.issues.values(), key=lambda i: i["number"])
            start = (page - 1) * 100
            batch = matched[start : start + 100]
            return 200, json.dumps(batch).encode()
        if method == "POST" and rest == "":
            requested = payload.get("labels") or []
            if any(name not in self.repo_labels for name in requested):
                body = json.dumps({"message": "Validation Failed"}).encode()
                return 422, body
            number = self.next_issue
            self.next_issue += 1
            labels = [{"name": name} for name in requested]
            issue = {
                "number": number,
                "html_url": f"https://github.com/{REPO}/issues/{number}",
                "title": payload.get("title"),
                "body": payload.get("body"),
                "labels": labels,
                "state": "open",
                "state_reason": None,
            }
            self.issues[number] = issue
            return 201, json.dumps(issue).encode()
        tail = rest.lstrip("/")
        if method == "POST" and "/" in tail and tail.endswith("/labels"):
            number = int(tail[: -len("/labels")])
            requested = payload.get("labels") or []
            if any(name not in self.repo_labels for name in requested):
                body = json.dumps({"message": "Validation Failed"}).encode()
                return 422, body
            for name in requested:
                self.issues[number]["labels"].append({"name": name})
            return 200, json.dumps(self.issues[number]).encode()
        if method == "GET" and "/" in tail and tail.endswith("/comments"):
            number = int(tail[: -len("/comments")])
            return 200, json.dumps(self.comments.get(number, [])).encode()
        if method == "GET" and "/" in tail and tail.endswith("/timeline"):
            number = int(tail[: -len("/timeline")])
            return 200, json.dumps(self.timeline.get(number, [])).encode()
        return 404, b"{}"