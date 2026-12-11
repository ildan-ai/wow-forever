import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import unittest, json, io, contextlib, tempfile, pathlib, announce


WEBHOOK = "https://discord.com/api/webhooks/1234567890123456789/AbCdEf_g-H"
PAGE_URL = "https://www.curseforge.com/wow/addons/mehlo-bags"
CHANGELOG = """# Changelog

## 0.5.0

- A new thing.
- Another thing.

## 0.4.2

- The old thing.
"""

# Long enough that the untruncated message would exceed Discord's 2000 characters.
LONG_LINE = "- " + ("word " * 100)
LONG_CHANGELOG = "# Changelog\n\n## 9.9.9\n\n" + "\n".join(LONG_LINE for _ in range(30)) + "\n"


class FakeSend:
    """Recording fake send: returns queued (status, headers, body) pairs."""

    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []

    def __call__(self, method, url, headers, data):
        self.calls.append({"method": method, "url": url, "headers": headers, "data": data})
        status, body = self.responses.pop(0)
        return status, {}, json.dumps(body).encode() if isinstance(body, dict) else body


class FakeSleep:
    def __init__(self):
        self.calls = []

    def __call__(self, seconds):
        self.calls.append(seconds)


class Root:
    """A temporary repo root holding one addon's changelog."""

    def __init__(self, changelog=CHANGELOG):
        self._temp = tempfile.TemporaryDirectory()
        self.path = pathlib.Path(self._temp.name)
        addon = self.path / "MehloBags"
        addon.mkdir()
        (addon / "CHANGELOG.md").write_text(changelog, encoding="utf-8")

    def __enter__(self):
        return self.path

    def __exit__(self, *args):
        self._temp.cleanup()


def run_main(argv, env, send, sleep, root):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = announce.main(argv=argv, env=env, send=send, sleep=sleep, root=root)
    return code, out.getvalue()


class AnnounceTests(unittest.TestCase):
    def test_posts_only_that_versions_notes_with_page_url(self):
        with Root() as root:
            send = FakeSend([(204, "")])
            sleep = FakeSleep()
            code, out = run_main(["MehloBags", "0.4.2"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 0)
            self.assertEqual(len(send.calls), 1)
            call = send.calls[0]
            self.assertEqual(call["method"], "POST")
            self.assertEqual(call["url"], WEBHOOK)
            payload = json.loads(call["data"].decode())
            self.assertEqual(
                payload["content"],
                "**Mehlo Bags 0.4.2** is out.\n\n"
                "- The old thing.\n\n"
                "Update in the CurseForge app, or grab it here. "
                "A new version can take a little while to show up.\n" + PAGE_URL,
            )
            self.assertEqual(payload["allowed_mentions"], {"parse": []})
            self.assertEqual(payload["flags"], 4)
            self.assertNotIn(WEBHOOK, out)

    def test_only_the_asked_for_version_is_posted(self):
        with Root() as root:
            send = FakeSend([(204, "")])
            sleep = FakeSleep()
            code, _ = run_main(["MehloBags", "0.5.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 0)
            payload = json.loads(send.calls[0]["data"].decode())
            self.assertIn("A new thing.", payload["content"])
            self.assertIn("Another thing.", payload["content"])
            self.assertNotIn("The old thing.", payload["content"])
            self.assertNotIn("0.4.2", payload["content"])

    def test_missing_version_returns_two_and_sends_nothing(self):
        with Root() as root:
            send = FakeSend([])
            sleep = FakeSleep()
            code, out = run_main(["MehloBags", "1.0.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 2)
            self.assertIn("no changelog entry for MehloBags 1.0.0", out)
            self.assertEqual(send.calls, [])
            self.assertEqual(sleep.calls, [])

    def test_empty_section_returns_two(self):
        changelog = "# Changelog\n\n## 1.0.0\n\n## 0.9.0\n\n- Something.\n"
        with Root(changelog) as root:
            send = FakeSend([])
            sleep = FakeSleep()
            code, out = run_main(["MehloBags", "1.0.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 2)
            self.assertIn("no changelog entry for MehloBags 1.0.0", out)
            self.assertEqual(send.calls, [])

    def test_check_sends_nothing_and_returns_zero_when_ready(self):
        with Root() as root:
            send = FakeSend([])
            sleep = FakeSleep()
            code, out = run_main(["--check", "MehloBags", "0.5.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 0)
            self.assertIn("announcement ready", out)
            self.assertEqual(send.calls, [])
            self.assertEqual(sleep.calls, [])

    def test_check_without_webhook_returns_two(self):
        with Root() as root:
            send = FakeSend([])
            sleep = FakeSleep()
            code, out = run_main(["--check", "MehloBags", "0.5.0"], {}, send, sleep, root)
            self.assertEqual(code, 2)
            self.assertIn("DISCORD_ANNOUNCE_WEBHOOK is not set", out)
            self.assertEqual(send.calls, [])

    def test_check_without_notes_returns_two_even_with_webhook(self):
        with Root() as root:
            send = FakeSend([])
            sleep = FakeSleep()
            code, out = run_main(["--check", "MehloBags", "2.0.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 2)
            self.assertIn("no changelog entry for MehloBags 2.0.0", out)
            self.assertEqual(send.calls, [])

    def test_no_webhook_without_check_returns_two(self):
        with Root() as root:
            send = FakeSend([])
            sleep = FakeSleep()
            code, out = run_main(["MehloBags", "0.5.0"], {}, send, sleep, root)
            self.assertEqual(code, 2)
            self.assertIn("DISCORD_ANNOUNCE_WEBHOOK is not set", out)
            self.assertEqual(send.calls, [])
            self.assertNotIn(WEBHOOK, out)

    def test_429_retries_once(self):
        with Root() as root:
            send = FakeSend([(429, {"retry_after": 2}), (204, "")])
            sleep = FakeSleep()
            code, out = run_main(["MehloBags", "0.5.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 0)
            self.assertEqual(len(send.calls), 2)
            self.assertEqual(sleep.calls, [2])
            self.assertNotIn(WEBHOOK, out)

    def test_second_429_fails(self):
        with Root() as root:
            send = FakeSend([(429, {"retry_after": 2}), (429, {"retry_after": 2})])
            sleep = FakeSleep()
            code, out = run_main(["MehloBags", "0.5.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 1)
            self.assertIn("announce failed: HTTP 429", out)
            self.assertNotIn(WEBHOOK, out)

    def test_server_error_and_network_error(self):
        with Root() as root:
            sleep = FakeSleep()
            send = FakeSend([(500, "")])
            code, out = run_main(["MehloBags", "0.5.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 1)
            self.assertIn("announce failed: HTTP 500", out)
            self.assertNotIn(WEBHOOK, out)

            class FailingSend:
                def __call__(self, method, url, headers, data):
                    raise OSError("connection reset")

            code, out = run_main(["MehloBags", "0.5.0"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, FailingSend(), sleep, root)
            self.assertEqual(code, 1)
            self.assertIn("announce failed: network error", out)
            self.assertNotIn(WEBHOOK, out)

    def test_3000_character_entry_is_truncated_to_fit(self):
        with Root(LONG_CHANGELOG) as root:
            send = FakeSend([(204, "")])
            sleep = FakeSleep()
            code, _ = run_main(["MehloBags", "9.9.9"], {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}, send, sleep, root)
            self.assertEqual(code, 0)
            payload = json.loads(send.calls[0]["data"].decode())
            content = payload["content"]
            self.assertLessEqual(len(content), 2000)
            self.assertTrue(content.endswith(PAGE_URL))
            self.assertIn("...and more in the changelog.", content)

    def test_bad_inputs_return_two_and_never_send(self):
        with Root() as root:
            env = {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}
            cases = [
                ["MehloBags\n", "0.5.0"],
                ["../MehloBags", "0.5.0"],
                ["MehloBags", "1.2.3\n"],
            ]
            for argv in cases:
                send = FakeSend([])
                sleep = FakeSleep()
                code, out = run_main(argv, env, send, sleep, root)
                self.assertEqual(code, 2, argv)
                self.assertEqual(send.calls, [], argv)
                self.assertNotIn(WEBHOOK, out, argv)
                self.assertIn("invalid", out, argv)

    def test_real_repo_releases_all_have_notes(self):
        root = pathlib.Path(announce.__file__).resolve().parents[2]
        folders = sorted(root.glob("Mehlo*"))
        self.assertGreaterEqual(len(folders), 5)
        for folder in folders:
            toc = folder / f"{folder.name}.toc"
            changelog = folder / "CHANGELOG.md"
            version = None
            for line in toc.read_text(encoding="utf-8").splitlines():
                if line.startswith("## Version:"):
                    version = line[len("## Version:"):].strip()
                    break
            self.assertIsNotNone(version, folder.name)
            text = changelog.read_text(encoding="utf-8")
            self.assertIsNotNone(announce.release_notes(text, version), folder.name)

if __name__ == "__main__":
    unittest.main()