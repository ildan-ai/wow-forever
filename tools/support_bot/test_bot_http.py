"""Tests 11 to 16 for the support bot: config gate, rate limits, errors, archives, tokens."""

import contextlib
import io
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bot  # noqa: E402
import fakes  # noqa: E402


def fail_send(method, url, headers, data):
    raise AssertionError("no HTTP request should be made")


class BotHttpTests(unittest.TestCase):
    def setUp(self):
        self.world = fakes.FakeWorld()

    # ------------------------------------------------------------------ tests

    def test_unset_config_exits_zero_and_does_nothing(self):
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = bot.main(env={}, send=fail_send)
        self.assertEqual(code, 0)
        self.assertEqual(buffer.getvalue(), "support bot not configured: nothing to do\n")

        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = bot.main(env={"DISCORD_BOT_TOKEN": "tok-secret"}, send=fail_send)
        self.assertEqual(code, 0)
        self.assertEqual(buffer.getvalue(), "support bot not configured: nothing to do\n")

        buffer = io.StringIO()
        env = {"DISCORD_BOT_TOKEN": "tok-secret", "DISCORD_GUILD_ID": fakes.GUILD}
        with contextlib.redirect_stdout(buffer):
            code = bot.main(env=env, send=fail_send)
        self.assertEqual(code, 0)
        self.assertEqual(buffer.getvalue(), "support bot not configured: nothing to do\n")

        buffer = io.StringIO()
        env = {"DISCORD_BOT_TOKEN": "tok-secret", "DISCORD_SUPPORT_FORUM_ID": fakes.FORUM}
        with contextlib.redirect_stdout(buffer):
            code = bot.main(env=env, send=fail_send)
        self.assertEqual(code, 0)
        self.assertEqual(buffer.getvalue(), "support bot not configured: nothing to do\n")

    def test_rate_limit_waits_once_then_continues(self):
        self.world.add_thread("301", "Crash on equip", "t1", "hello")
        self.world.fail_next(
            lambda method, path: method == "GET" and path == "/users/@me", 429
        )
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        self.assertEqual(len(self.world.issues), 1)
        self.assertEqual(self.world.sleeps, [1.0])

    def test_second_rate_limit_stops_cleanly(self):
        self.world.add_thread("301", "Crash on equip", "t1", "hello")
        self.world.fail_next(
            lambda method, path: method == "GET" and path == "/users/@me", 429
        )
        self.world.fail_next(
            lambda method, path: method == "GET" and path == "/users/@me", 429
        )
        with self.assertRaises(bot.RateLimitStop):
            bot.run(fakes.make_config(), self.world.send, self.world.sleep)

        self.world = fakes.FakeWorld()
        self.world.add_thread("301", "Crash on equip", "t1", "hello")
        self.world.fail_next(
            lambda method, path: method == "GET" and path == "/users/@me", 429
        )
        self.world.fail_next(
            lambda method, path: method == "GET" and path == "/users/@me", 429
        )
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = bot.main(
                env=fakes.make_env(),
                send=self.world.send,
                sleep=self.world.sleep,
            )
        self.assertEqual(code, 0)
        self.assertIn("rate limited twice", buffer.getvalue())

        # A large retry_after goes straight to RateLimitStop without sleeping.
        seen_sleeps = []

        def send_120(method, url, headers, data):
            body = json.dumps({"retry_after": 120}).encode()
            return 429, {}, body

        with self.assertRaises(bot.RateLimitStop):
            bot.run(fakes.make_config(), send_120, lambda seconds: seen_sleeps.append(seconds))
        self.assertEqual(seen_sleeps, [])

    def test_server_error_fails_with_short_message_and_no_token(self):
        self.world.add_thread("301", "Crash on equip", "t1", "hello")
        self.world.fail_next(
            lambda method, path: method == "GET" and path.startswith("/repos/"), 500
        )
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = bot.main(
                env=fakes.make_env(),
                send=self.world.send,
                sleep=self.world.sleep,
            )
        self.assertEqual(code, 1)
        out = buffer.getvalue()
        self.assertIn("support bot failed", out)
        self.assertNotIn("tok-secret", out)
        self.assertNotIn("gh-secret", out)
        self.assertNotIn("fault", out)
        self.assertNotIn("retry_after", out)

    def test_archived_thread_is_picked_up(self):
        self.world.add_thread("301", "Old thread", "t1", "old problem", archived=True)
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        self.assertEqual(len(self.world.issues), 1)
        issue = self.world.issues[1]
        self.assertTrue(issue["title"].startswith("[Bags] "))
        self.assertTrue(issue["body"].startswith("<!-- discord-thread:301 -->"))
        self.assertEqual(len(self.world.bot_posts("301")), 1)

    def test_newest_trusted_comment_version_wins(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        number = list(self.world.issues.values())[0]["number"]
        self.world.close_issue(number)
        self.world.add_comment(number, "Fixed in v1.0.0", "OWNER")
        self.world.add_comment(number, "Actually shipped in v1.0.1", "OWNER")
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn("v1.0.1", updates[0])
        self.assertNotIn("v1.0.0", updates[0])

    def test_pull_request_title_version_and_untrusted_source(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        number = list(self.world.issues.values())[0]["number"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {},
                        "title": "fix: bags v2.0.0",
                        "author_association": "NONE",
                    }
                },
            },
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "title": "fix: bags v2.1.0",
                        "author_association": "MEMBER",
                    }
                },
            },
        ]
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn("v2.1.0", updates[0])
        self.assertNotIn("v2.0.0", updates[0])

    def test_network_error_and_deleted_thread(self):
        def failing_send(method, url, headers, data):
            raise OSError("boom tok-secret")

        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = bot.main(env=fakes.make_env(), send=failing_send)
        self.assertEqual(code, 1)
        out = buffer.getvalue()
        self.assertIn("support bot failed", out)
        self.assertNotIn("tok-secret", out)
        self.assertNotIn("boom", out)

        self.world = fakes.FakeWorld()
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/channels/"),
            404,
        )
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        labels = [label["name"] for label in self.world.issues[1]["labels"]]
        self.assertIn("discord-replied", labels)

    def test_token_never_in_urls_or_payloads(self):
        self.world.add_thread("301", "Broken bag", "t1", "it broke")
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)
        for method, path in self.world.calls:
            self.assertNotIn("tok-secret", path)
            self.assertNotIn("gh-secret", path)
        for method, path, headers, payload in self.world.requests:
            self.assertNotIn("tok-secret", path)
            self.assertNotIn("gh-secret", path)
            if payload is not None:
                dumped = json.dumps(payload)
                self.assertNotIn("tok-secret", dumped)
                self.assertNotIn("gh-secret", dumped)
        auth_values = [
            value
            for _, _, headers, _ in self.world.requests
            for key, value in headers.items()
            if key.lower() == "authorization"
        ]
        self.assertIn("Bot tok-secret", auth_values)
        self.assertIn("Bearer gh-secret", auth_values)
        for value in auth_values:
            self.assertTrue(value.startswith("Bot ") or value.startswith("Bearer "))


if __name__ == "__main__":
    unittest.main()