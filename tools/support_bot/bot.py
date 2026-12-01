"""Scheduled support bot: mirror Discord forum threads to GitHub issues.

Standard library only. GitHub issues are the only persistent state.
"""

import dataclasses
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

MAX_BODY = 4000
MAX_TITLE = 120
ZWSP = "\u200b"
LABEL_SUPPORT = "support"
LABEL_REPLIED = "discord-replied"
LABEL_ANNOUNCED = "discord-announced"
LABEL_UNCONFIRMED = "discord-reply-unconfirmed"
LABEL_ANNOUNCE_UNCONFIRMED = "discord-announce-unconfirmed"
LOOKBACK_PAGES = 100  # 10,000 messages; bounded work per run so a huge thread never blocks
UNCONFIRMED = "unconfirmed"

DISCORD_API = "https://discord.com/api/v10"
GITHUB_API = "https://api.github.com"

ID_RE = re.compile(r"^[0-9]{1,25}$")
REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
MARKER_RE = re.compile(r"^<!-- discord-thread:([0-9]{1,25}) -->$")
PING_RE = re.compile(r"<(?:@[!&]?|#)[0-9]+>")
EMOJI_RE = re.compile(r"<a?:\w+:[0-9]+>")
VERSION_RE = re.compile(r"\bv([0-9]+\.[0-9]+\.[0-9]+)\b")
TAG_LABEL_RE = re.compile(r"^[a-z0-9-]+$")
CONTROL_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")

TRUSTED = ("OWNER", "MEMBER", "COLLABORATOR")

REPLY_TEXT = (
    "Thanks for the report. I opened {url} to track it.\n"
    "To help me fix it, please add:\n"
    "1. The addon and its version.\n"
    "2. What you did.\n"
    "3. What you saw.\n"
    "4. If the game said an addon was blocked, the output of `/console taintLog 1`."
)


class BotError(Exception):
    """A failed run. Messages never contain a token or a response body."""


class RateLimitStop(Exception):
    """A second rate limit was hit in one run."""


def require_id(value, what):
    """Return value as a validated numeric id string."""
    if isinstance(value, bool):
        raise ValueError(f"{what} is not a numeric id")
    if isinstance(value, int):
        value = str(value)
    if not isinstance(value, str) or not ID_RE.match(value):
        raise ValueError(f"{what} is not a numeric id")
    return value


def sanitize_text(text, limit=MAX_BODY):
    """Make user text safe: truncate, strip pings, escape, neutralize @, drop control chars."""
    text = text if isinstance(text, str) else "" if text is None else str(text)
    cut = False
    if len(text) > limit:
        text = text[:limit]
        cut = True
    text = EMOJI_RE.sub("", text)
    text = PING_RE.sub("", text)
    text = html.escape(text, quote=False)
    text = text.replace("\\", "\\\\").replace("[", "\\[").replace("]", "\\]")
    text = text.replace("@", "@" + ZWSP)
    text = CONTROL_RE.sub("", text)
    if cut:
        text += "\n[truncated]"
    return text


def quote(text):
    """Sanitize and render text as a block quote."""
    clean = sanitize_text(text)
    if clean == "":
        return "> (empty)"
    return "\n".join("> " + line for line in clean.split("\n"))


def sanitize_title(name):
    """One safe single line, escaped, @ neutralized, cut to MAX_TITLE."""
    name = name if isinstance(name, str) else "" if name is None else str(name)
    name = CONTROL_RE.sub("", name)
    name = " ".join(name.split())
    name = html.escape(name, quote=False)
    name = name.replace("@", "@" + ZWSP)
    return name[:MAX_TITLE]


@dataclasses.dataclass
class Config:
    discord_token: str
    guild_id: str
    forum_id: str
    github_token: str
    repo: str


def load_config(env):
    """Build a Config from env, or None when Discord is not configured."""
    discord_token = env.get("DISCORD_BOT_TOKEN", "").strip()
    guild_id = env.get("DISCORD_GUILD_ID", "").strip()
    forum_id = env.get("DISCORD_SUPPORT_FORUM_ID", "").strip()
    if not discord_token or not guild_id or not forum_id:
        return None
    github_token = env.get("GITHUB_TOKEN", "").strip()
    repo = env.get("GITHUB_REPOSITORY", "").strip()
    if not github_token or not repo:
        raise BotError("support bot is configured for Discord but GitHub is not set")
    try:
        guild_id = require_id(guild_id, "DISCORD_GUILD_ID")
        forum_id = require_id(forum_id, "DISCORD_SUPPORT_FORUM_ID")
    except ValueError as exc:
        raise BotError(f"bad configuration: {exc}") from None
    if not REPO_RE.match(repo):
        raise BotError("GITHUB_REPOSITORY is not owner/name")
    return Config(
        discord_token=discord_token,
        guild_id=guild_id,
        forum_id=forum_id,
        github_token=github_token,
        repo=repo,
    )


def default_send(method, url, headers, data):
    """One HTTP request. Returns (status, headers, body) instead of raising on HTTP errors."""
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, lower_headers(response.headers), response.read()
    except urllib.error.HTTPError as error:
        return error.code, lower_headers(error.headers), error.read()


def lower_headers(headers):
    """Header mapping with lowercase keys."""
    return {key.lower(): value for key, value in headers.items()}


class Api:
    """HTTP wrapper with run-level rate-limit handling."""

    def __init__(self, send, sleep=time.sleep, discord_token="", github_token=""):
        self.send = send
        self.sleep = sleep
        self.discord_token = discord_token
        self.github_token = github_token
        self.waited = False
        self.labels_seen = set()

    def _request(self, service, base, token_headers, method, path, payload, allow):
        headers = {"User-Agent": "mehlo-support-bot"}
        headers.update(token_headers)
        data = None
        if payload is not None:
            data = json.dumps(payload).encode()
            headers["Content-Type"] = "application/json"
        url = base + path
        status, resp_headers, body = self.send(method, url, headers, data)
        if 200 <= status < 300:
            if not body:
                return None
            return json.loads(body)
        lowered = {key.lower(): value for key, value in resp_headers.items()}
        limited = status == 429 or (status == 403 and "retry-after" in lowered)
        if limited:
            retry_after = None
            if body:
                try:
                    parsed = json.loads(body)
                    if isinstance(parsed, dict):
                        retry_after = parsed.get("retry_after")
                except (ValueError, UnicodeDecodeError):
                    retry_after = None
            if not isinstance(retry_after, (int, float)) or retry_after < 0:
                header_value = lowered.get("retry-after")
                try:
                    retry_after = float(header_value)
                except (TypeError, ValueError):
                    retry_after = 0.0
            retry_after = float(retry_after)
            if not self.waited and retry_after <= 60:
                self.waited = True
                self.sleep(retry_after)
                return self._request(service, base, token_headers, method, path, payload, allow)
            raise RateLimitStop()
        if status in allow:
            return None
        raise BotError(f"{service} {method} {path} returned {status}")

    def discord(self, method, path, payload=None, allow=()):
        headers = {
            "Authorization": f"Bot {self.discord_token}",
            "User-Agent": "DiscordBot (https://github.com/ildan-ai/wow-forever, 1)",
        }
        return self._request(
            "discord", DISCORD_API, headers, method, path, payload, allow
        )

    def github(self, method, path, payload=None, allow=()):
        headers = {
            "Authorization": f"Bearer {self.github_token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
        }
        return self._request(
            "github", GITHUB_API, headers, method, path, payload, allow
        )


def load_issues(api, repo):
    """All labeled support issues as a dict of thread id -> raw issue."""
    issues = {}
    page = 1
    while page <= 30:
        batch = api.github(
            "GET",
            f"/repos/{repo}/issues?state=all&per_page=100&page={page}&sort=created&direction=asc",
        )
        batch = batch or []
        for item in batch:
            if "pull_request" in item:
                continue
            marker = first_line_marker(item.get("body") or "")
            if marker is None:
                continue
            issues[marker] = item
        if len(batch) < 100:
            return issues
        if page == 30:
            extra = api.github(
                "GET",
                f"/repos/{repo}/issues?state=all&per_page=100&page=31&sort=created&direction=asc",
            )
            if not extra:
                return issues
            raise BotError("the GitHub issue list is too large to process")
        page += 1
    raise BotError("the GitHub issue list is too large to process")


def first_line_marker(body):
    """Thread id from the anchored first line marker, else None."""
    first = (body or "").split("\n", 1)[0].rstrip("\r")
    match = MARKER_RE.match(first)
    return match.group(1) if match else None


def load_threads(api, guild_id, forum_id):
    """Active plus first archived page of forum threads, deduped, sorted by id."""
    raw = []
    active = api.discord("GET", f"/guilds/{guild_id}/threads/active")
    raw.extend((active or {}).get("threads", []))
    archived = api.discord(
        "GET",
        f"/channels/{forum_id}/threads/archived/public?limit=100",
    )
    raw.extend((archived or {}).get("threads", []))
    seen = {}
    for thread in raw:
        if thread.get("parent_id") != forum_id:
            continue
        seen[thread["id"]] = thread
    ordered = []
    for thread_id in sorted(seen, key=lambda value: int(value) if value.isdigit() else 0):
        try:
            require_id(thread_id, "thread id")
        except ValueError:
            print("warning: skipping thread with bad id")
            continue
        ordered.append(seen[thread_id])
    return ordered


def tag_map(channel):
    tags = {}
    for tag in (channel or {}).get("available_tags", []):
        tags[tag.get("id")] = tag.get("name") or ""
    return tags


def applied_tag_names(thread, tags):
    names = []
    for tag_id in thread.get("applied_tags") or []:
        name = tags.get(tag_id)
        if name:
            names.append(name)
    return names


def build_issue_body(config, thread_id, author, first_message):
    link = f"https://discord.com/channels/{config.guild_id}/{thread_id}"
    content = "(original message unavailable)"
    if first_message is not None:
        content = first_message.get("content") or "(original message unavailable)"
    lines = [
        f"<!-- discord-thread:{thread_id} -->",
        "",
        f"Discord thread: {link}",
        f"Posted by: {sanitize_text(' '.join(str(author).split()), 100)}",
        "",
        quote(content),
    ]
    return "\n".join(lines)


def ensure_label(api, repo, name, seen):
    """Create the repo label once per run; 422 means it already exists."""
    if name in seen:
        return
    api.github("POST", f"/repos/{repo}/labels", {"name": name, "color": "ededed"}, allow=(422,))
    seen.add(name)


def create_issue(api, config, thread, tags):
    thread_id = require_id(thread["id"], "thread id")
    names = applied_tag_names(thread, tags)
    tag = sanitize_title(names[0]) if names else "Untagged"
    title = f"[{tag}] {sanitize_title(thread.get('name') or '')}"[:MAX_TITLE]
    labels = [LABEL_SUPPORT]
    if names:
        tag_label = names[0].lower().replace(" ", "-")
        if TAG_LABEL_RE.match(tag_label):
            labels.append(tag_label)
    first_message = api.discord(
        "GET", f"/channels/{thread_id}/messages/{thread_id}", allow=(404,)
    )
    author = ""
    if first_message is not None:
        author = (first_message.get("author") or {}).get("username") or ""
    body = build_issue_body(config, thread_id, author, first_message)
    for label in labels:
        ensure_label(api, config.repo, label, api.labels_seen)
    issue = api.github(
        "POST",
        f"/repos/{config.repo}/issues",
        {"title": title, "body": body, "labels": labels},
    )
    print(f"created issue #{issue['number']} for thread {thread_id}")
    return issue


def bot_said(api, thread_id, issue_url, prefix, bot_id):
    """True when a bot message with the prefix and the issue link already exists.

    Returns UNCONFIRMED when the lookback limit was exhausted without finding
    the post and without reaching a short page.  True when found, False when
    the thread start (a page shorter than 100) was reached, None when the
    thread is gone (404).
    """
    before = None
    for _ in range(LOOKBACK_PAGES):
        path = f"/channels/{thread_id}/messages?limit=100"
        if before is not None:
            path += f"&before={before}"
        messages = api.discord("GET", path, allow=(404,))
        if messages is None:
            return None
        for message in messages:
            if (message.get("author") or {}).get("id") != bot_id:
                continue
            content = message.get("content") or ""
            if content.startswith(prefix) and issue_url in content:
                return True
        if len(messages) < 100:
            break
        before = require_id(messages[-1]["id"], "message id")
    else:
        return UNCONFIRMED
    return False


def post_message(api, thread_id, text):
    """Post a message; True when posted, False when the thread is gone (404)."""
    return (
        api.discord(
            "POST",
            f"/channels/{thread_id}/messages",
            {"content": text, "allowed_mentions": {"parse": []}, "flags": 4},
            allow=(404,),
        )
        is not None
    )


def add_label(api, repo, number, label):
    ensure_label(api, repo, label, api.labels_seen)
    api.github(
        "POST",
        f"/repos/{repo}/issues/{number}/labels",
        {"labels": [label]},
    )


def find_version(api, repo, issue):
    """Return (linked, version) for a closed issue.

    linked is True when a trusted comment names a version or a merged pull
    request from a trusted author mentions the issue.  version is the version
    string (e.g. "v1.2.3") when one was found, otherwise None.
    """
    comments = api.github(
        "GET", f"/repos/{repo}/issues/{issue['number']}/comments?per_page=100"
    ) or []
    for comment in reversed(comments):
        if comment.get("author_association") not in TRUSTED:
            continue
        match = VERSION_RE.search(comment.get("body") or "")
        if match:
            return True, "v" + match.group(1)
    events = api.github(
        "GET", f"/repos/{repo}/issues/{issue['number']}/timeline?per_page=100"
    ) or []
    linked = False
    for event in events:
        if event.get("event") != "cross-referenced":
            continue
        source = event.get("source") or {}
        source_issue = source.get("issue") or {}
        if "pull_request" not in source_issue:
            continue
        if source_issue.get("author_association") not in TRUSTED:
            continue
        pr = source_issue["pull_request"]
        if not isinstance(pr, dict) or not pr.get("merged_at"):
            continue
        linked = True
        match = VERSION_RE.search(source_issue.get("title") or "")
        if match:
            return True, "v" + match.group(1)
    return linked, None


def closed_text(issue_url, linked, version, state_reason):
    if state_reason == "not_planned":
        return f"Update: {issue_url} was closed without a code change."
    if linked and version:
        return f"Update: {issue_url} is closed and the fix is in {version}."
    if linked:
        return f"Update: {issue_url} is closed and a fix was merged."
    return f"Update: {issue_url} is closed."


def run(config, send, sleep):
    """One full pass over Discord forum threads and GitHub issues."""
    api = Api(send, sleep, discord_token=config.discord_token, github_token=config.github_token)
    issues = load_issues(api, config.repo)

    me = api.discord("GET", "/users/@me")
    bot_id = require_id((me or {}).get("id"), "bot user id")

    channel = api.discord("GET", f"/channels/{config.forum_id}", allow=(404,))
    tags = tag_map(channel)

    threads = load_threads(api, config.guild_id, config.forum_id)

    for thread in threads:
        thread_id = thread["id"]
        if thread_id in issues:
            continue
        issues[thread_id] = create_issue(api, config, thread, tags)

    known_ids = sorted(issues, key=lambda value: int(value))

    for thread_id in known_ids:
        issue = issues[thread_id]
        labels = {label.get("name") for label in issue.get("labels") or []}
        if issue.get("state") != "open" or LABEL_REPLIED in labels:
            continue
        if LABEL_UNCONFIRMED in labels:
            continue
        try:
            checked_id = require_id(thread_id, "thread id")
        except ValueError:
            print("warning: skipping thread with bad id")
            continue
        issue_url = issue.get("html_url") or ""
        said = bot_said(api, checked_id, issue_url, "Thanks for the report", bot_id)
        if said is UNCONFIRMED:
            print(f"warning: could not confirm reply in thread {checked_id} for issue #{issue['number']} within lookback")
            add_label(api, config.repo, issue["number"], LABEL_UNCONFIRMED)
            continue
        if said is None:
            print(f"warning: thread {checked_id} is gone, treating as replied")
            add_label(api, config.repo, issue["number"], LABEL_REPLIED)
            continue
        if not said:
            posted = post_message(api, checked_id, REPLY_TEXT.format(url=issue_url))
            if not posted:
                print(f"warning: thread {checked_id} is gone, treating as done")
                add_label(api, config.repo, issue["number"], LABEL_REPLIED)
                continue
            print(f"replied in thread {checked_id} for issue #{issue['number']}")
        add_label(api, config.repo, issue["number"], LABEL_REPLIED)

    for thread_id in known_ids:
        issue = issues[thread_id]
        labels = {label.get("name") for label in issue.get("labels") or []}
        if issue.get("state") != "closed" or LABEL_ANNOUNCED in labels:
            continue
        if LABEL_ANNOUNCE_UNCONFIRMED in labels:
            continue
        try:
            checked_id = require_id(thread_id, "thread id")
        except ValueError:
            print("warning: skipping thread with bad id")
            continue
        issue_url = issue.get("html_url") or ""
        linked, version = find_version(api, config.repo, issue)
        said = bot_said(api, checked_id, issue_url, "Update:", bot_id)
        if said is UNCONFIRMED:
            print(f"warning: could not confirm announcement in thread {checked_id} for issue #{issue['number']} within lookback")
            add_label(api, config.repo, issue["number"], LABEL_ANNOUNCE_UNCONFIRMED)
            continue
        if said is None:
            print(f"warning: thread {checked_id} is gone, treating as announced")
            add_label(api, config.repo, issue["number"], LABEL_ANNOUNCED)
            continue
        if not said:
            posted = post_message(
                api, checked_id, closed_text(issue_url, linked, version, issue.get("state_reason"))
            )
            if not posted:
                print(f"warning: thread {checked_id} is gone, treating as done")
                add_label(api, config.repo, issue["number"], LABEL_ANNOUNCED)
                continue
            print(f"announced closure of issue #{issue['number']} in thread {checked_id}")
        add_label(api, config.repo, issue["number"], LABEL_ANNOUNCED)


def main(env=None, send=None, sleep=None):
    env = os.environ if env is None else env
    send = default_send if send is None else send
    sleep = time.sleep if sleep is None else sleep
    try:
        config = load_config(env)
    except BotError as exc:
        print(f"support bot failed: {exc}")
        return 1
    if config is None:
        print("support bot not configured: nothing to do")
        return 0
    try:
        run(config, send, sleep)
    except RateLimitStop:
        print("rate limited twice, stopping this run cleanly")
        return 0
    except BotError as exc:
        print(f"support bot failed: {exc}")
        return 1
    except OSError:
        print("support bot failed: network error")
        return 1
    except ValueError:
        print("support bot failed: unexpected response")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())