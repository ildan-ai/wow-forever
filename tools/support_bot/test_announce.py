import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import unittest, json, io, contextlib, announce


WEBHOOK = "https://discord.com/api/webhooks/1234567890123456789/AbCdEf_g-H"
GOOD_URL = "https://www.curseforge.com/wow/addons/mehlo-bags"
GOOD_ARGS = ["MehloBags", "v1.2.3", GOOD_URL]
GOOD_ENV = {"DISCORD_ANNOUNCE_WEBHOOK": WEBHOOK}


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


def run_main(argv, env, send, sleep):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = announce.main(argv=argv, env=env, send=send, sleep=sleep)
    return code, out.getvalue()


class AnnounceTests(unittest.TestCase):
    def test_posts_message_with_empty_allowed_mentions(self):
        send = FakeSend([(204, "")])
        sleep = FakeSleep()
        code, out = run_main(GOOD_ARGS, GOOD_ENV, send, sleep)
        self.assertEqual(code, 0)
        self.assertEqual(len(send.calls), 1)
        call = send.calls[0]
        self.assertEqual(call["method"], "POST")
        self.assertEqual(call["url"], WEBHOOK)
        payload = json.loads(call["data"].decode())
        self.assertEqual(
            payload["content"],
            "MehloBags v1.2.3 is out: https://www.curseforge.com/wow/addons/mehlo-bags",
        )
        self.assertEqual(payload["allowed_mentions"], {"parse": []})
        self.assertNotIn(WEBHOOK, out)

    def test_unset_webhook_is_a_clean_noop(self):
        send = FakeSend([])
        sleep = FakeSleep()
        code, out = run_main(GOOD_ARGS, {}, send, sleep)
        self.assertEqual(code, 0)
        self.assertIn("announce not configured: nothing to do", out)
        self.assertEqual(send.calls, [])
        self.assertEqual(sleep.calls, [])

    def test_bad_inputs_return_two_and_never_print_the_webhook(self):
        sleep = FakeSleep()
        cases = [
            ["Bags@everyone", "v1.2.3", GOOD_URL],
            ["MehloBags", "1.2", GOOD_URL],
            ["MehloBags", "v1.2.3", "https://example.com/wow/addons/mehlo-bags"],
            ["MehloBags", "v1.2.3", "https://www.curseforge.com/wow/addons/me hlo"],
        ]
        for argv in cases:
            send = FakeSend([])
            code, out = run_main(argv, GOOD_ENV, send, sleep)
            self.assertEqual(code, 2, argv)
            self.assertEqual(send.calls, [], argv)
            self.assertNotIn(WEBHOOK, out, argv)
        # Webhook itself on another host
        send = FakeSend([])
        code, out = run_main(GOOD_ARGS, {"DISCORD_ANNOUNCE_WEBHOOK": "https://example.com/api/webhooks/1/abc"}, send, sleep)
        self.assertEqual(code, 2)
        self.assertEqual(send.calls, [])
        self.assertNotIn("https://example.com", out)

    def test_429_retries_once(self):
        send = FakeSend([(429, {"retry_after": 2}), (204, "")])
        sleep = FakeSleep()
        code, out = run_main(GOOD_ARGS, GOOD_ENV, send, sleep)
        self.assertEqual(code, 0)
        self.assertEqual(len(send.calls), 2)
        self.assertEqual(sleep.calls, [2])
        self.assertNotIn(WEBHOOK, out)

    def test_second_429_fails(self):
        send = FakeSend([(429, {"retry_after": 2}), (429, {"retry_after": 2})])
        sleep = FakeSleep()
        code, out = run_main(GOOD_ARGS, GOOD_ENV, send, sleep)
        self.assertEqual(code, 1)
        self.assertIn("announce failed: HTTP 429", out)
        self.assertNotIn(WEBHOOK, out)

    def test_server_error_and_network_error(self):
        sleep = FakeSleep()
        send = FakeSend([(500, "")])
        code, out = run_main(GOOD_ARGS, GOOD_ENV, send, sleep)
        self.assertEqual(code, 1)
        self.assertIn("announce failed: HTTP 500", out)
        self.assertNotIn(WEBHOOK, out)

        class FailingSend:
            def __call__(self, method, url, headers, data):
                raise OSError("connection reset")

        code, out = run_main(GOOD_ARGS, GOOD_ENV, FailingSend(), sleep)
        self.assertEqual(code, 1)
        self.assertIn("announce failed: network error", out)
        self.assertNotIn(WEBHOOK, out)


if __name__ == "__main__":
    unittest.main()
