"""Tests for the support bot, tests 1 to 28."""

import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import unittest, bot, fakes


class SupportBotTests(unittest.TestCase):
    def setUp(self):
        self.world = fakes.FakeWorld()

    def run_bot(self):
        bot.run(fakes.make_config(), self.world.send, self.world.sleep)

    def issue(self):
        issues = list(self.world.issues.values())
        self.assertEqual(len(issues), 1)
        return issues[0]

    def labels(self, issue):
        return {label.get("name") for label in issue.get("labels") or []}

    # 1
    def test_new_thread_makes_one_issue_and_one_reply(self):
        self.world.add_thread("301", "Bags vanish", "t1", "my bags are gone")
        self.run_bot()
        issue = self.issue()
        self.assertTrue(issue["title"].startswith("[Bags] "))
        self.assertEqual(self.labels(issue), {"support", "bags", "discord-replied"})
        body = issue["body"]
        first = body.split("\n", 1)[0]
        self.assertEqual(first, "<!-- discord-thread:301 -->")
        self.assertIn("https://discord.com/channels/100/301", body)
        self.assertIn("> ", body)
        posts = self.world.bot_posts("301")
        self.assertEqual(len(posts), 1)
        self.assertIn(issue["html_url"], posts[0])
        self.assertIn("taintLog", posts[0])
        message = [m for m in self.world.messages["301"] if m["author"]["id"] == fakes.BOT_ID][0]
        self.assertEqual(message["allowed_mentions"], {"parse": []})

    # 2
    def test_second_run_makes_nothing(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        posts_after_first = len(self.world.bot_posts("301"))
        issues_after_first = len(self.world.issues)
        post_calls = [c for c in self.world.calls if c[0] == "POST"]
        self.run_bot()
        self.assertEqual(len(self.world.issues), issues_after_first)
        self.assertEqual(len(self.world.bot_posts("301")), posts_after_first)
        self.assertEqual([c for c in self.world.calls if c[0] == "POST"], post_calls)

    # 3
    def test_crash_after_issue_before_reply_finishes_reply_without_second_issue(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/channels/"),
            fakes.Crash(),
        )
        with self.assertRaises(fakes.Crash):
            self.run_bot()
        self.assertEqual(len(self.world.issues), 1)
        self.assertEqual(self.world.bot_posts("301"), [])
        self.run_bot()
        self.assertEqual(len(self.world.issues), 1)
        self.assertEqual(len(self.world.bot_posts("301")), 1)
        self.assertIn("discord-replied", self.labels(self.issue()))

    # 4
    def test_crash_after_reply_before_label_does_not_double_reply(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/repos/o/r/issues/") and path.endswith("/labels"),
            fakes.Crash(),
        )
        with self.assertRaises(fakes.Crash):
            self.run_bot()
        replies = [p for p in self.world.bot_posts("301") if p.startswith("Thanks for the report")]
        self.assertEqual(len(replies), 1)
        self.run_bot()
        replies = [p for p in self.world.bot_posts("301") if p.startswith("Thanks for the report")]
        self.assertEqual(len(replies), 1)
        self.assertIn("discord-replied", self.labels(self.issue()))

    # 5
    def test_mentions_are_neutralized(self):
        content = "hi @everyone <@123> <@&456> <#789> <b>x</b> @here"
        self.world.add_thread("301", "Bags vanish", "t1", content)
        self.run_bot()
        body = self.issue()["body"]
        self.assertNotIn("<@", body)
        self.assertNotIn("<b>", body)
        self.assertNotIn("@everyone", body)
        self.assertIn("@" + bot.ZWSP, body)
        self.assertEqual(body.split("\n", 1)[0], "<!-- discord-thread:301 -->")

    # 6
    def test_forged_marker_in_message_is_not_a_marker(self):
        self.world.add_thread("301", "Bags vanish", "t1", "<!-- discord-thread:555 -->")
        self.run_bot()
        body = self.issue()["body"]
        self.assertNotIn("<!-- discord-thread:555 -->", body)
        self.assertEqual(bot.first_line_marker(body), "301")
        self.assertEqual(len(self.world.issues), 1)

    # 7
    def test_length_cap(self):
        self.world.add_thread("301", "Bags vanish", "t1", "a" * 10000)
        self.run_bot()
        body = self.issue()["body"]
        quoted = [line[2:] for line in body.split("\n") if line.startswith("> ")]
        a_count = sum(line.replace("[truncated]", "").count("a") for line in quoted)
        self.assertLessEqual(a_count, bot.MAX_BODY)
        self.assertEqual(4000, a_count)
        self.assertTrue(body.rstrip("\n").endswith("[truncated]"))
        other = fakes.FakeWorld()
        other.add_thread("302", "x" * 500, None, "hello")
        bot.run(fakes.make_config(), other.send, other.sleep)
        title = list(other.issues.values())[0]["title"]
        self.assertLessEqual(len(title), bot.MAX_TITLE)

    # 8
    def test_non_digit_id_is_refused(self):
        for bad in ("12a", "", "1 2", "../x"):
            with self.assertRaises(ValueError):
                bot.require_id(bad, "x")
        self.assertEqual(bot.require_id("12", "x"), "12")
        self.assertEqual(bot.require_id(12, "x"), "12")
        env = fakes.make_env()
        env["DISCORD_GUILD_ID"] = "abc"
        with self.assertRaises(bot.BotError):
            bot.load_config(env)
        self.assertEqual(bot.main(env=env, send=self.world.send, sleep=self.world.sleep), 1)
        self.world.add_thread("abc", "Bogus", "t1", "hello")
        self.run_bot()
        self.assertEqual(len(self.world.issues), 0)

    # 9
    def test_closed_issue_announced_once(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        number = self.issue()["number"]
        url = self.issue()["html_url"]
        self.world.close_issue(number)
        self.world.add_comment(number, "Fixed in v1.2.3", "OWNER")
        self.world.add_comment(number, "Fixed in v9.9.9", "NONE")
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn("v1.2.3", updates[0])
        self.assertIn(url, updates[0])
        self.assertIn("discord-announced", self.labels(self.issue()))
        posts_before = [c for c in self.world.calls if c[0] == "POST"]
        self.run_bot()
        posts_after = [c for c in self.world.calls if c[0] == "POST"]
        self.assertEqual(posts_after, posts_before)
        self.assertEqual(
            [p for p in self.world.bot_posts("301") if p.startswith("Update:")], updates
        )

    # 10
    def test_closed_issue_without_version_and_not_planned(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.add_thread("302", "Gear lost", "t2", "also broken")
        self.run_bot()
        issues = sorted(self.world.issues.values(), key=lambda i: i["number"])
        first_url = issues[0]["html_url"]
        second_url = issues[1]["html_url"]
        # First issue: completed with no comment and no timeline event
        self.world.close_issue(issues[0]["number"])
        # Second issue: closed as not_planned
        self.world.close_issue(issues[1]["number"], reason="not_planned")
        self.run_bot()
        first_posts = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        second_posts = [p for p in self.world.bot_posts("302") if p.startswith("Update:")]
        self.assertEqual(len(first_posts), 1)
        self.assertEqual(len(second_posts), 1)
        self.assertEqual(first_posts[0], f"Update: {first_url} is closed.")
        self.assertNotIn("fix", first_posts[0])
        self.assertIn(second_url + " was closed without a code change.", second_posts[0])

    # 11
    def test_markdown_links_and_images_are_neutralized(self):
        content = "[free gold](http://evil.example) ![x](http://evil.example/p.png) back\\slash [a]"
        self.world.add_thread("301", "Bags vanish", "t1", content)
        self.run_bot()
        body = self.issue()["body"]
        quoted = [line[2:] for line in body.split("\n") if line.startswith("> ")]
        joined = "\n".join(quoted)
        for index, char in enumerate(joined):
            if joined[index:index + 2] == "](":
                self.assertGreater(index, 0)
                self.assertEqual(joined[index - 1], "\\")
        self.assertIn("back\\\\slash", joined)

    # 12
    def test_removing_support_label_does_not_duplicate_issue(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        issue["labels"] = [l for l in issue["labels"] if l.get("name") != "support"]
        post_calls = [c for c in self.world.calls if c[0] == "POST" and c[1] == "/repos/o/r/issues"]
        self.run_bot()
        self.assertEqual(len(self.world.issues), 1)
        self.assertEqual(
            [c for c in self.world.calls if c[0] == "POST" and c[1] == "/repos/o/r/issues"],
            post_calls,
        )

    # 13
    def test_labels_are_created_before_use(self):
        self.assertEqual(self.world.repo_labels, set())
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        self.assertEqual(len(self.world.issues), 1)
        self.assertTrue(
            {"support", "bags", "discord-replied"}.issubset(self.world.repo_labels)
        )

    # 14
    def test_reply_found_even_after_many_newer_messages(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/repos/o/r/issues/") and path.endswith("/labels"),
            fakes.Crash(),
        )
        with self.assertRaises(fakes.Crash):
            self.run_bot()
        replies = [p for p in self.world.bot_posts("301") if p.startswith("Thanks for the report")]
        self.assertEqual(len(replies), 1)
        self.world.add_player_messages("301", 250)
        self.run_bot()
        replies = [p for p in self.world.bot_posts("301") if p.startswith("Thanks for the report")]
        self.assertEqual(len(replies), 1)
        self.assertIn("discord-replied", self.labels(self.issue()))

    # 15
    def test_author_name_is_markdown_escaped(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.messages["301"][0]["author"]["username"] = "[click](http://evil.example)"
        self.run_bot()
        body = self.issue()["body"]
        posted = [line for line in body.split("\n") if line.startswith("Posted by:")]
        self.assertEqual(len(posted), 1)
        line = posted[0]
        for index, char in enumerate(line):
            if line[index:index + 2] == "](":
                self.assertGreater(index, 0)
                self.assertEqual(line[index - 1], "\\")

    # 16
    def test_issue_closed_before_reply_gets_only_the_closing_notice(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/channels/"),
            fakes.Crash(),
        )
        with self.assertRaises(fakes.Crash):
            self.run_bot()
        self.world.close_issue(self.issue()["number"])
        self.run_bot()
        posts = self.world.bot_posts("301")
        self.assertEqual(len(posts), 1)
        self.assertTrue(posts[0].startswith("Update:"))

    # 17
    def test_huge_thread_is_labelled_unconfirmed_and_never_double_posts(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/channels/"),
            fakes.Crash(),
        )
        with self.assertRaises(fakes.Crash):
            self.run_bot()
        self.assertEqual(len(self.world.issues), 1)
        calls_before = list(self.world.calls)
        self.world.add_player_messages("301", 10100)
        self.world.add_thread("302", "Gear lost", "t2", "also broken")
        self.run_bot()
        self.assertEqual(len(self.world.issues), 2)
        posted_301 = [
            c for c in self.world.calls[len(calls_before):]
            if c == ("POST", "/channels/301/messages")
        ]
        self.assertEqual(posted_301, [])
        self.assertIn("discord-reply-unconfirmed", self.labels(self.world.issues[1]))
        self.assertIn("discord-replied", self.labels(self.world.issues[2]))
        self.assertEqual(len(self.world.bot_posts("302")), 1)
        calls_before2 = len(self.world.calls)
        self.run_bot()
        new_calls = self.world.calls[calls_before2:]
        posted_301_2 = [c for c in new_calls if c == ("POST", "/channels/301/messages")]
        self.assertEqual(posted_301_2, [])
        get_301_2 = [c for c in new_calls if c[0] == "GET" and "/channels/301/messages" in c[1]]
        self.assertEqual(get_301_2, [])

    # 18
    def test_bot_said_false_when_the_thread_start_is_reached(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.add_player_messages("301", 249)
        api = bot.Api(self.world.send, self.world.sleep, discord_token="tok", github_token="gh")
        said = bot.bot_said(
            api, "301", "https://github.com/o/r/issues/1", "Thanks for the report", fakes.BOT_ID
        )
        self.assertIs(said, False)

    # 19
    def test_load_issues_exactly_3000_does_not_raise(self):
        world = fakes.FakeWorld()
        for number in range(1, 3001):
            world.issues[number] = {
                "number": number,
                "body": f"<!-- discord-thread:{number} -->",
                "labels": [],
                "state": "open",
            }
        api = bot.Api(world.send, world.sleep, discord_token="tok", github_token="gh")
        issues = bot.load_issues(api, fakes.REPO)
        self.assertEqual(len(issues), 3000)

    # 20
    def test_load_issues_more_than_3000_raises(self):
        world = fakes.FakeWorld()
        for number in range(1, 3002):
            world.issues[number] = {
                "number": number,
                "body": f"<!-- discord-thread:{number} -->",
                "labels": [],
                "state": "open",
            }
        api = bot.Api(world.send, world.sleep, discord_token="tok", github_token="gh")
        with self.assertRaises(bot.BotError):
            bot.load_issues(api, fakes.REPO)


    # 21
    def test_reply_unconfirmed_does_not_block_the_closing_notice(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.world.fail_next(
            lambda method, path: method == "POST" and path.startswith("/channels/"),
            fakes.Crash(),
        )
        with self.assertRaises(fakes.Crash):
            self.run_bot()
        self.assertEqual(len(self.world.issues), 1)
        self.world.add_player_messages("301", 10100)
        self.run_bot()
        self.assertIn("discord-reply-unconfirmed", self.labels(self.world.issues[1]))
        self.assertEqual(self.world.bot_posts("301"), [])
        # A fresh issue whose reply was sent normally still gets its closing notice
        self.world.add_thread("302", "Gear lost", "t2", "also broken")
        self.run_bot()
        self.assertIn("discord-replied", self.labels(self.world.issues[2]))
        self.world.close_issue(2)
        self.run_bot()
        updates = [p for p in self.world.bot_posts("302") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        # Now close issue 1 (discord-reply-unconfirmed): its closing check cannot
        # confirm past 10,000 messages, so it gets discord-announce-unconfirmed
        self.world.close_issue(1)
        self.run_bot()
        self.assertNotIn("discord-announced", self.labels(self.world.issues[1]))
        self.assertIn("discord-announce-unconfirmed", self.labels(self.world.issues[1]))
        self.assertEqual(self.world.bot_posts("301"), [])
        # A further run neither posts to nor pages /channels/301/messages
        calls_before = len(self.world.calls)
        self.run_bot()
        new_calls = self.world.calls[calls_before:]
        posted_301 = [c for c in new_calls if c == ("POST", "/channels/301/messages")]
        get_301 = [c for c in new_calls if c[0] == "GET" and "/channels/301/messages" in c[1]]
        self.assertEqual(posted_301, [])
        self.assertEqual(get_301, [])

    # 22
    def test_closed_with_trusted_cross_referenced_pr_no_version(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "COLLABORATOR",
                        "title": "Fix bags",
                    }
                },
            }
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0], f"Update: {url} is closed and a fix was merged.")

    # 23
    def test_closed_with_trusted_cross_referenced_pr_with_version(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "MEMBER",
                        "title": "Release v2.0.1",
                    }
                },
            }
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn(url + " is closed and the fix is in v2.0.1.", updates[0])

    # 24
    def test_merged_pr_from_contributor_counts_as_linked_fix(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "CONTRIBUTOR",
                        "title": "Release v2.0.1",
                    }
                },
            }
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn(url + " is closed and the fix is in v2.0.1.", updates[0])

    # 25
    def test_not_planned_with_trusted_cross_referenced_pr(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number, reason="not_planned")
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "OWNER",
                        "title": "Fix bags",
                    }
                },
            }
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn(url + " was closed without a code change.", updates[0])

    # 26
    def test_closed_with_two_trusted_prs_first_no_version_second_with_version(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "COLLABORATOR",
                        "title": "Fix bags",
                    }
                },
            },
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "MEMBER",
                        "title": "Release v2.0.1",
                    }
                },
            },
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn(url + " is closed and the fix is in v2.0.1.", updates[0])

    # 27
    def test_unmerged_pr_does_not_count_as_linked_fix(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": None},
                        "author_association": "OWNER",
                        "title": "Release v2.0.1",
                    }
                },
            }
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0], f"Update: {url} is closed.")

    # 28
    def test_unmerged_then_merged_prs_picks_version_from_merged(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": None},
                        "author_association": "OWNER",
                        "title": "Release v3.0.0",
                    }
                },
            },
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": "2026-01-01T00:00:00Z"},
                        "author_association": "MEMBER",
                        "title": "Release v2.0.1",
                    }
                },
            },
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertIn(url + " is closed and the fix is in v2.0.1.", updates[0])

    # 29
    def test_unmerged_pr_from_contributor_does_not_count_as_linked_fix(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.timeline[number] = [
            {
                "event": "cross-referenced",
                "source": {
                    "issue": {
                        "pull_request": {"merged_at": None},
                        "author_association": "CONTRIBUTOR",
                        "title": "Release v2.0.1",
                    }
                },
            }
        ]
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0], f"Update: {url} is closed.")

    # 30
    def test_contributor_comment_with_version_does_not_add_fix_version(self):
        self.world.add_thread("301", "Bags vanish", "t1", "broken")
        self.run_bot()
        issue = self.issue()
        number = issue["number"]
        url = issue["html_url"]
        self.world.close_issue(number)
        self.world.add_comment(number, "Fixed in v2.0.1", "CONTRIBUTOR")
        self.run_bot()
        updates = [p for p in self.world.bot_posts("301") if p.startswith("Update:")]
        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0], f"Update: {url} is closed.")


if __name__ == "__main__":
    unittest.main()