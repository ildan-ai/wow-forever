# Support bot

A small program that connects the Discord `#support` forum to GitHub issues. It runs on GitHub Actions, so there is no server to run.

## What it does

Every 15 minutes, a GitHub Actions run starts the bot. Until the `DISCORD_SUPPORT_FORUM_ID` variable is set, the scheduled job is skipped and starts no runner; set that variable only after the repository is public, so the 15-minute runs never use private Actions minutes. The bot reads the `#support` forum on Discord. For each post, it opens one GitHub issue. The issue title is `[Tag] name`, where `Tag` is the first forum tag and `name` is the post title. A post with no tag gets the title prefix `[Untagged]`. Each issue gets the label `support` plus the addon tag in lowercase.

The bot then replies once in the Discord thread. The reply holds the issue link and a four item checklist: the addon and its version, what you did, what you saw, and the output of `/console taintLog 1` if the game said an addon was blocked.

When the issue closes, the bot posts one notice in the thread. A trusted fix is a merged pull request that mentions the issue (any author, because only someone with write access can merge), or a comment from the owner, a member or a collaborator that names a version like `v1.2.3`. There are three closing messages:

- `Update: <url> is closed.` when no trusted fix is linked.
- `Update: <url> is closed and a fix was merged.` when a trusted fix is linked but without a known version.
- `Update: <url> is closed and the fix is in vX.` when a trusted fix is linked and the version is known.

If the issue was closed as "not planned", the bot says "Update: <url> was closed without a code change." instead.

## How it never double posts

The first line of every issue body is a marker like `<!-- discord-thread:123456 -->`. That marker ties the issue to one Discord thread.

Each run, the bot reads every issue in the repo, open and closed, up to 3000, then it fails loudly instead of guessing. It skips pull requests and finds its own issues by the first-line marker, not by label. So removing the `support` label from an issue does not cause a duplicate. The bot creates the labels it needs (`support`, the addon tag, `discord-replied`, `discord-announced`, `discord-reply-unconfirmed`, `discord-announce-unconfirmed`) the first time it uses them.

The list of GitHub issues is the only state. There is no database and no file on disk.

Two labels track progress: `discord-replied` after the first reply, and `discord-announced` after the closure notice. If the bot cannot find its own earlier message within the newest 10,000 messages of a thread, it labels the issue `discord-reply-unconfirmed` (first reply) or `discord-announce-unconfirmed` (closing notice), posts nothing in that thread, and keeps serving the others, so it never posts twice. Post the message in that thread by hand, then swap the label for `discord-replied` or `discord-announced`.

Before every post, the bot checks the recent messages in the thread. If the bot already posted that text with that issue link, it skips the post. So a crash between the post and the label is harmless. The next run sees the message in the thread and adds the label. If an issue is closed before the first reply could be sent, the thread gets only the closing notice, which carries the issue link.

One honest limit: the bot checks up to the 10,000 newest messages of a thread before it posts, and it scans only the first 100 archived public threads for new posts. Older content is invisible to it.

## What is untrusted and how it is handled

Anything a Discord user writes is untrusted text. The bot handles it like this:

- `@` gets a zero width space after it, so it cannot mention anyone.
- Pings like `<@123456>` are removed.
- HTML characters are escaped.
- Text is cut at 4000 characters.
- Quoted user text is rendered as a markdown block quote.
- All Discord and GitHub ids are validated as digits before use.
- Every post sends an empty `allowed_mentions` list, so no post can ping anyone.
- Square brackets and backslashes are escaped, so a post cannot make a hidden link or image. A bare URL still shows as plain text.

## Secrets and variables to set

Set these in the GitHub repository settings:

- Secret `DISCORD_BOT_TOKEN`.
- Variables `DISCORD_GUILD_ID` and `DISCORD_SUPPORT_FORUM_ID`.
- `GITHUB_TOKEN` is provided by Actions. The workflow already grants it `issues: write`.
- For announcements, secret `DISCORD_ANNOUNCE_WEBHOOK`.

Until the token and both ids are set, the workflow stays green and logs one line: `support bot not configured: nothing to do`.

## Discord permissions

Give the bot these permissions on the `#support` forum only:

- View Channel
- Send Messages in Threads
- Read Message History

No server wide permission. No Administrator.

## Run it by hand

Set the five environment variables in your shell. Never paste a token into a file.

```sh
export DISCORD_BOT_TOKEN="..."
export DISCORD_GUILD_ID="..."
export DISCORD_SUPPORT_FORUM_ID="..."
export GITHUB_TOKEN="..."
export GITHUB_REPOSITORY="owner/name"
python3 tools/support_bot/bot.py
```

Run the checks with:

```sh
bash scripts/check-bot.sh
```

You can also use the Actions page in GitHub and press the "Run workflow" button.

## Release announcements

The `release` workflow posts each release to the Discord announcements channel. It runs `tools/support_bot/announce.py`. Call it by hand like this:

```sh
python3 tools/support_bot/announce.py MehloBags 0.4.2
```

The script reads the addon's `CHANGELOG.md` and posts the entry for that version. The message names the addon, gives the version's notes, and links the CurseForge page. If the notes are too long for one Discord message, the script drops lines from the end and says "...and more in the changelog."

Secret `DISCORD_ANNOUNCE_WEBHOOK` is required. Without it the script fails with exit code 2 and nothing is sent; the message never contains the webhook.

The workflow refuses to run without the secret, without the version's changelog entry, or with a malformed addon or version. Releases stop before the upload, which cannot be undone.

`announce.py --check <addon> <version>` runs the same checks with the webhook set but sends nothing. The release job runs it before the upload.

The posting runs in a separate `announce` job after the upload. If the post fails, re-run only that job on the Actions page; the addon is not uploaded again.

## Rate limits and failures

If Discord answers with HTTP 429, the bot waits once for the requested time and tries again. A second rate limit in the same run stops the run cleanly.

Any other error fails the run with a short message. The message never contains a token or a response body.
