"""Tests for the job worker in force-app/examples/staticresources/SpritesWorkerScript.resource.

Run: python3 -m unittest discover -s tests/worker -v
"""

import importlib.machinery
import importlib.util
import json
import os
import pathlib
import sys
import tempfile
import time
import unittest

SCRIPT = (
    pathlib.Path(__file__).resolve().parents[2]
    / "force-app/examples/staticresources/SpritesWorkerScript.resource"
)


def load_worker():
    # Do not write __pycache__ next to the static resource. A deploy would fail on it.
    sys.dont_write_bytecode = True
    loader = importlib.machinery.SourceFileLoader("sprites_worker", str(SCRIPT))
    spec = importlib.util.spec_from_loader("sprites_worker", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


worker_module = load_worker()


class WorkerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        self.worker = worker_module.Worker(str(self.root), max_parallel=2, poll_seconds=0.02)
        self.worker.prepare()
        self.add_task(
            "copy.py",
            "import sys, shutil\nshutil.copy(sys.argv[1], sys.argv[2])\nprint('copied')\n",
        )
        self.add_task("fail.sh", "echo 'bad input' >&2\nexit 3\n")
        self.add_task("sleep.sh", "sleep 30\n")

    def tearDown(self):
        self.worker.stop_all("test end")
        self.tmp.cleanup()

    def add_task(self, name, body):
        (self.root / "tasks" / name).write_text(body)

    def submit(self, job_id, manifest, inputs=None):
        job_dir = self.root / "jobs" / job_id
        job_dir.mkdir(parents=True, exist_ok=True)
        for name, text in (inputs or {}).items():
            (job_dir / name).write_text(text)
        tmp = self.root / "inbox" / ("." + job_id + ".json.tmp")
        tmp.write_text(manifest if isinstance(manifest, str) else json.dumps(manifest))
        os.rename(tmp, self.root / "inbox" / (job_id + ".json"))

    def result(self, job_id):
        return json.loads((self.root / "done" / (job_id + ".json")).read_text())

    def test_success_writes_output_and_result(self):
        self.submit(
            "job-1",
            {"id": "job-1", "task": "copy.py", "args": ["in.txt", "out.txt"], "timeoutSeconds": 60},
            {"in.txt": "hello"},
        )
        self.worker.run(once=True)

        result = self.result("job-1")
        self.assertEqual("succeeded", result["status"])
        self.assertEqual(0, result["exitCode"])
        self.assertEqual("copy.py", result["task"])
        self.assertEqual("hello", (self.root / "jobs/job-1/out.txt").read_text())
        self.assertEqual("copied\n", (self.root / "jobs/job-1/.stdout.log").read_text())
        self.assertFalse((self.root / "running/job-1.json").exists())
        self.assertFalse((self.root / "inbox/job-1.json").exists())

    def test_failure_reports_exit_code_and_stderr_tail(self):
        self.submit("job-2", {"id": "job-2", "task": "fail.sh", "args": []})
        self.worker.run(once=True)

        result = self.result("job-2")
        self.assertEqual("failed", result["status"])
        self.assertEqual(3, result["exitCode"])
        self.assertIn("bad input", result["stderrTail"])

    def test_unknown_task_is_rejected(self):
        self.submit("job-3", {"id": "job-3", "task": "rm.sh", "args": []})
        self.worker.run(once=True)

        result = self.result("job-3")
        self.assertEqual("rejected", result["status"])
        self.assertIn("rm.sh", result["error"])

    def test_task_outside_the_task_folder_is_rejected(self):
        for job_id, task in (("job-4a", "../bin/x.sh"), ("job-4b", "/bin/sh"), ("job-4c", ".hidden.sh")):
            self.submit(job_id, {"id": job_id, "task": task, "args": []})
        self.worker.run(once=True)

        for job_id in ("job-4a", "job-4b", "job-4c"):
            self.assertEqual("rejected", self.result(job_id)["status"])

    def test_bad_manifest_is_rejected(self):
        self.submit("job-5", "{not json")
        self.submit("job-6", {"id": "other", "task": "copy.py", "args": []})
        self.submit("job-7", {"id": "job-7", "task": "copy.py", "args": "in.txt"})
        self.submit("job-8", {"id": "job-8", "task": "copy.py", "args": [], "timeoutSeconds": 0})
        self.worker.run(once=True)

        for job_id in ("job-5", "job-6", "job-7", "job-8"):
            self.assertEqual("rejected", self.result(job_id)["status"], job_id)

    def test_bad_job_file_name_is_ignored(self):
        (self.root / "inbox" / "Bad_Name.json").write_text("{}")
        self.worker.run(once=True)

        self.assertTrue((self.root / "inbox" / "Bad_Name.json").exists())
        self.assertEqual([], os.listdir(self.root / "done"))

    def test_temporary_file_is_not_claimed(self):
        (self.root / "inbox" / ".job-9.json.tmp").write_text("{}")
        self.worker.run(once=True)

        self.assertTrue((self.root / "inbox" / ".job-9.json.tmp").exists())
        self.assertEqual([], os.listdir(self.root / "done"))

    def test_timeout_stops_the_task(self):
        self.submit("job-10", {"id": "job-10", "task": "sleep.sh", "args": [], "timeoutSeconds": 1})
        started = time.monotonic()
        self.worker.run(once=True)

        self.assertLess(time.monotonic() - started, 20)
        result = self.result("job-10")
        self.assertEqual("timed_out", result["status"])
        self.assertIn("1 seconds", result["error"])

    def test_restart_fails_jobs_that_were_running(self):
        (self.root / "running" / "job-11.json").write_text(json.dumps({"id": "job-11", "task": "copy.py"}))
        restarted = worker_module.Worker(str(self.root), max_parallel=1, poll_seconds=0.02)
        restarted.prepare()

        result = self.result("job-11")
        self.assertEqual("failed", result["status"])
        self.assertIn("restarted", result["error"])
        self.assertFalse((self.root / "running" / "job-11.json").exists())

    def test_parallel_limit(self):
        for job_id in ("job-12", "job-13", "job-14"):
            self.submit(job_id, {"id": job_id, "task": "sleep.sh", "args": [], "timeoutSeconds": 60})
        self.worker.claim_jobs()

        self.assertEqual(2, len(self.worker.active))
        self.assertEqual(1, len(os.listdir(self.root / "inbox")))

    def test_prune_removes_old_results_and_job_folders(self):
        old = self.root / "done" / "job-15.json"
        old.write_text("{}")
        (self.root / "jobs" / "job-15").mkdir()
        (self.root / "jobs" / "job-15" / "out.txt").write_text("x")
        week_ago = time.time() - 8 * 24 * 3600
        os.utime(old, (week_ago, week_ago))
        fresh = self.root / "done" / "job-16.json"
        fresh.write_text("{}")

        self.worker.prune()

        self.assertFalse(old.exists())
        self.assertFalse((self.root / "jobs" / "job-15").exists())
        self.assertTrue(fresh.exists())

    def test_job_without_input_folder_still_runs(self):
        tmp = self.root / "inbox" / ".job-17.json.tmp"
        tmp.write_text(json.dumps({"id": "job-17", "task": "fail.sh", "args": []}))
        os.rename(tmp, self.root / "inbox" / "job-17.json")
        self.worker.run(once=True)

        self.assertEqual("failed", self.result("job-17")["status"])

    def test_main_rejects_missing_root(self):
        self.assertEqual(2, worker_module.main([]))


if __name__ == "__main__":
    unittest.main()
