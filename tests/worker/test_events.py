"""Tests for the Platform Event publisher of the worker. A local HTTP server takes the place of Salesforce.

Run: python3 -m unittest discover -s tests/worker -v
"""

import http.server
import json
import os
import pathlib
import sys
import tempfile
import threading
import time
import unittest
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_worker import worker_module  # noqa: E402


class FakeSalesforce(http.server.BaseHTTPRequestHandler):
    """Answers the token request and the event request. The test sets the answers."""

    server_version = "FakeSalesforce/1"

    def log_message(self, *_args):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode("utf-8")
        state = self.server.state
        state["requests"].append({"path": self.path, "body": body, "auth": self.headers.get("Authorization")})
        if self.path == "/services/oauth2/token":
            state["tokens"] += 1
            self.answer(200, {"access_token": "token-%d" % state["tokens"], "instance_url": state["base"]})
            return
        status = state["event_status"].pop(0) if state["event_status"] else 201
        self.answer(status, {"id": "e1", "success": True} if status == 201 else [{"message": "error"}])

    def answer(self, status, payload):
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


class EventTest(unittest.TestCase):
    def setUp(self):
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeSalesforce)
        base = "http://127.0.0.1:%d" % self.server.server_address[1]
        self.server.state = {"requests": [], "tokens": 0, "event_status": [], "base": base}
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.base = base

        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        # No proxy: the fake server is on this machine.
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        self.worker = worker_module.Worker(str(self.root), max_parallel=2, poll_seconds=0.02, opener=opener)
        self.worker.prepare()
        (self.root / "tasks" / "ok.sh").write_text("echo done > out.txt\n")
        (self.root / "tasks" / "fail.sh").write_text("exit 4\n")

    def tearDown(self):
        self.worker.stop_all("test end")
        self.server.shutdown()
        self.server.server_close()
        self.tmp.cleanup()

    def configure(self, **overrides):
        settings = {
            "loginUrl": self.base,
            "clientId": "client-1",
            "clientSecret": "secret-1",
        }
        settings.update(overrides)
        (self.root / "config").mkdir(exist_ok=True)
        (self.root / "config" / "salesforce.json").write_text(json.dumps(settings))

    def submit(self, job_id, task="ok.sh", **extra):
        manifest = {"id": job_id, "task": task, "args": []}
        manifest.update(extra)
        tmp = self.root / "inbox" / ("." + job_id + ".json.tmp")
        tmp.write_text(json.dumps(manifest))
        os.rename(tmp, self.root / "inbox" / (job_id + ".json"))

    def requests(self):
        return self.server.state["requests"]

    def event_requests(self):
        return [r for r in self.requests() if r["path"] != "/services/oauth2/token"]

    def test_job_end_publishes_an_event(self):
        self.configure()
        self.submit("job-40", notify="event")
        self.worker.run(once=True)

        token = self.requests()[0]
        self.assertEqual("/services/oauth2/token", token["path"])
        form = urllib.parse.parse_qs(token["body"])
        self.assertEqual(["client_credentials"], form["grant_type"])
        self.assertEqual(["client-1"], form["client_id"])
        self.assertEqual(["secret-1"], form["client_secret"])

        events = self.event_requests()
        self.assertEqual(1, len(events))
        self.assertEqual("/services/data/v62.0/sobjects/Sprites_Job_Event__e/", events[0]["path"])
        self.assertEqual("Bearer token-1", events[0]["auth"])
        self.assertEqual({"Job_Id__c": "job-40", "Status__c": "succeeded"}, json.loads(events[0]["body"]))
        self.assertEqual([], os.listdir(self.root / "outbox"))
        # The result file stays. Salesforce reads it after the event.
        self.assertTrue((self.root / "done" / "job-40.json").exists())

    def test_settings_can_change_the_api_version_and_event(self):
        self.configure(apiVersion="63.0", eventName="My_Event__e")
        self.submit("job-41", notify="event")
        self.worker.run(once=True)

        self.assertEqual("/services/data/v63.0/sobjects/My_Event__e/", self.event_requests()[0]["path"])

    def test_job_without_notify_publishes_nothing(self):
        self.configure()
        self.submit("job-42")
        self.worker.run(once=True)

        self.assertEqual([], self.requests())
        self.assertEqual([], os.listdir(self.root / "outbox"))

    def test_failed_and_rejected_jobs_publish_their_status(self):
        self.configure()
        self.submit("job-43", task="fail.sh", notify="event")
        self.submit("job-44", task="missing.sh", notify="event")
        self.worker.run(once=True)

        bodies = sorted((json.loads(r["body"]) for r in self.event_requests()), key=lambda b: b["Job_Id__c"])
        self.assertEqual(
            [{"Job_Id__c": "job-43", "Status__c": "failed"}, {"Job_Id__c": "job-44", "Status__c": "rejected"}],
            bodies,
        )

    def test_bad_notify_value_is_rejected(self):
        self.configure()
        self.submit("job-45", notify="email")
        self.worker.run(once=True)

        result = json.loads((self.root / "done" / "job-45.json").read_text())
        self.assertEqual("rejected", result["status"])
        self.assertIn("notify", result["error"])

    def test_server_error_keeps_the_event_and_tries_again_later(self):
        self.configure()
        self.server.state["event_status"] = [500]
        self.submit("job-46", notify="event")
        self.worker.run(once=True)

        self.assertEqual(["job-46.json"], os.listdir(self.root / "outbox"))
        # The next try waits. The test does not wait: it clears the wait time.
        self.worker.publish_events()
        self.assertEqual(1, len(self.event_requests()))
        self.worker.next_try.clear()
        self.worker.publish_events()

        self.assertEqual(2, len(self.event_requests()))
        self.assertEqual([], os.listdir(self.root / "outbox"))

    def test_expired_token_gets_a_new_token(self):
        self.configure()
        self.server.state["event_status"] = [401]
        self.submit("job-47", notify="event")
        self.worker.run(once=True)

        events = self.event_requests()
        self.assertEqual(["Bearer token-1", "Bearer token-2"], [e["auth"] for e in events])
        self.assertEqual([], os.listdir(self.root / "outbox"))

    def test_token_is_used_again(self):
        self.configure()
        self.submit("job-48", notify="event")
        self.submit("job-49", notify="event")
        self.worker.run(once=True)

        self.assertEqual(1, self.server.state["tokens"])
        self.assertEqual(2, len(self.event_requests()))

    def test_no_settings_keeps_the_event(self):
        self.submit("job-50", notify="event")
        self.worker.run(once=True)

        self.assertEqual(["job-50.json"], os.listdir(self.root / "outbox"))
        self.assertEqual([], self.requests())
        self.configure()
        self.worker.next_try.clear()
        self.worker.publish_events()
        self.assertEqual([], os.listdir(self.root / "outbox"))

    def test_settings_must_use_https(self):
        self.configure(loginUrl="http://login.example.com")
        self.submit("job-51", notify="event")
        self.worker.run(once=True)

        self.assertEqual([], self.requests())
        self.assertEqual(["job-51.json"], os.listdir(self.root / "outbox"))

    def test_settings_need_all_keys(self):
        (self.root / "config").mkdir(exist_ok=True)
        (self.root / "config" / "salesforce.json").write_text(json.dumps({"loginUrl": self.base}))
        self.submit("job-52", notify="event")
        self.worker.run(once=True)

        self.assertEqual([], self.requests())
        self.assertEqual(["job-52.json"], os.listdir(self.root / "outbox"))

    def test_restart_publishes_the_failure_of_a_running_job(self):
        self.configure()
        (self.root / "running" / "job-53.json").write_text(
            json.dumps({"id": "job-53", "task": "ok.sh", "notify": "event"})
        )
        restarted = worker_module.Worker(
            str(self.root), poll_seconds=0.02, opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
        )
        restarted.prepare()
        restarted.publish_events()

        self.assertEqual({"Job_Id__c": "job-53", "Status__c": "failed"}, json.loads(self.event_requests()[0]["body"]))

    def test_restart_keeps_a_result_that_the_job_wrote(self):
        self.configure()
        (self.root / "running" / "job-55.json").write_text(json.dumps({"id": "job-55", "task": "ok.sh", "notify": "event"}))
        (self.root / "done" / "job-55.json").write_text(json.dumps({"id": "job-55", "status": "succeeded"}))
        restarted = worker_module.Worker(
            str(self.root), poll_seconds=0.02, opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
        )
        restarted.prepare()
        restarted.publish_events()

        self.assertEqual("succeeded", json.loads((self.root / "done" / "job-55.json").read_text())["status"])
        self.assertEqual({"Job_Id__c": "job-55", "Status__c": "succeeded"}, json.loads(self.event_requests()[0]["body"]))
        self.assertEqual([], os.listdir(self.root / "running"))

    def test_event_log_has_no_secret(self):
        self.configure()
        self.server.state["event_status"] = [500]
        lines = []
        worker_module.log = lines.append
        try:
            self.submit("job-56", notify="event")
            self.worker.run(once=True)
        finally:
            worker_module.log = lambda message: None
        self.assertTrue(any("job-56" in line for line in lines))
        self.assertFalse(any("secret-1" in line or "token-1" in line for line in lines))

    def test_prune_removes_old_events(self):
        old = self.root / "outbox" / "job-54.json"
        old.write_text("{}")
        week_ago = time.time() - 8 * 24 * 3600
        os.utime(old, (week_ago, week_ago))

        self.worker.prune()

        self.assertFalse(old.exists())

    def test_publisher_makes_a_new_settings_file_private(self):
        # The admin writes the file after the worker started: prepare() does not see it.
        self.configure()
        os.chmod(self.root / "config" / "salesforce.json", 0o644)
        self.worker.queue_event("job-57", "succeeded")
        self.worker.publish_events()

        self.assertEqual(0o600, os.stat(self.root / "config" / "salesforce.json").st_mode & 0o777)
        self.assertEqual(1, len(self.event_requests()))

    def test_settings_file_is_private(self):
        self.configure()
        os.chmod(self.root / "config" / "salesforce.json", 0o644)
        self.worker.prepare()

        self.assertEqual(0o600, os.stat(self.root / "config" / "salesforce.json").st_mode & 0o777)


if __name__ == "__main__":
    unittest.main()
