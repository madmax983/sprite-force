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
import signal
import subprocess
import unittest
from unittest import mock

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
# Keep the test output short. The worker logs each step.
worker_module.log = lambda message: None


def is_alive(pid):
    """Tells if a process runs. A zombie does not count."""
    try:
        with open("/proc/%d/stat" % pid) as handle:
            return handle.read().split(")")[-1].split()[0] != "Z"
    except OSError:
        return False


def wait_until(check, seconds=5.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            return True
        time.sleep(0.05)
    return check()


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
        self.add_task("spawn.sh", "sleep 30 &\necho $! > child.pid\nsleep 30\n")
        self.add_task("background.sh", "sleep 30 &\necho $! > child.pid\n")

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

    def child_pid(self, job_id):
        path = self.root / "jobs" / job_id / "child.pid"
        self.assertTrue(wait_until(path.exists))
        return int(path.read_text().strip())

    def test_timeout_stops_background_children(self):
        self.submit("job-20", {"id": "job-20", "task": "spawn.sh", "args": [], "timeoutSeconds": 1})
        self.worker.run(once=True)

        self.assertEqual("timed_out", self.result("job-20")["status"])
        self.assertTrue(wait_until(lambda: not is_alive(self.child_pid("job-20"))))

    def test_normal_exit_stops_background_children(self):
        self.submit("job-21", {"id": "job-21", "task": "background.sh", "args": []})
        self.worker.run(once=True)

        self.assertEqual("succeeded", self.result("job-21")["status"])
        self.assertTrue(wait_until(lambda: not is_alive(self.child_pid("job-21"))))

    def test_restart_stops_tasks_of_the_old_worker(self):
        orphan = subprocess.Popen(["sleep", "30"], start_new_session=True)
        (self.root / "running" / "job-22.json").write_text("{}")
        (self.root / "running" / ".job-22.pid").write_text(str(orphan.pid))
        restarted = worker_module.Worker(str(self.root), max_parallel=1, poll_seconds=0.02)
        restarted.prepare()

        self.assertIsNotNone(orphan.wait(5))
        self.assertEqual("failed", self.result("job-22")["status"])
        self.assertEqual([], os.listdir(self.root / "running"))

    def test_duplicate_job_id_waits_for_the_first_job(self):
        self.submit("job-23", {"id": "job-23", "task": "sleep.sh", "args": [], "timeoutSeconds": 60})
        self.worker.claim_jobs()
        self.submit("job-23", {"id": "job-23", "task": "sleep.sh", "args": [], "timeoutSeconds": 60})
        self.worker.claim_jobs()

        self.assertEqual(1, len(self.worker.active))
        self.assertTrue((self.root / "inbox" / "job-23.json").exists())

    def test_expired_job_is_rejected(self):
        self.submit("job-24", {"id": "job-24", "task": "copy.py", "args": [], "deadline": time.time() - 1})
        self.worker.run(once=True)

        result = self.result("job-24")
        self.assertEqual("rejected", result["status"])
        self.assertIn("expired", result["error"])

    def test_deadline_shortens_the_timeout(self):
        self.submit(
            "job-25",
            {"id": "job-25", "task": "sleep.sh", "args": [], "timeoutSeconds": 600, "deadline": time.time() + 1.5},
        )
        started = time.monotonic()
        self.worker.run(once=True)

        self.assertLess(time.monotonic() - started, 20)
        self.assertEqual("timed_out", self.result("job-25")["status"])

    def test_bad_deadline_is_rejected(self):
        self.submit("job-26", {"id": "job-26", "task": "copy.py", "args": [], "deadline": "soon"})
        self.worker.run(once=True)

        self.assertEqual("rejected", self.result("job-26")["status"])

    def test_error_in_one_step_does_not_stop_the_worker(self):
        self.submit("job-27", {"id": "job-27", "task": "copy.py", "args": ["in.txt", "out.txt"]}, {"in.txt": "x"})
        with mock.patch.object(self.worker, "prune", side_effect=OSError("disk error")):
            self.worker.run(once=True)

        self.assertEqual("succeeded", self.result("job-27")["status"])

    def test_start_error_gives_a_failed_result(self):
        self.submit("job-28", {"id": "job-28", "task": "copy.py", "args": []})
        with mock.patch.object(worker_module.subprocess, "Popen", side_effect=RuntimeError("no memory")):
            self.worker.run(once=True)

        result = self.result("job-28")
        self.assertEqual("failed", result["status"])
        self.assertIn("no memory", result["error"])

    def test_prune_ignores_files_that_go_away(self):
        (self.root / "done" / "job-29.json").write_text("{}")
        with mock.patch.object(worker_module.os.path, "getmtime", side_effect=FileNotFoundError("gone")):
            self.worker.prune()

    def test_prune_removes_old_job_folders_without_a_result(self):
        old = self.root / "jobs" / "job-30"
        old.mkdir()
        week_ago = time.time() - 8 * 24 * 3600
        os.utime(old, (week_ago, week_ago))
        fresh = self.root / "jobs" / "job-31"
        fresh.mkdir()

        self.worker.prune()

        self.assertFalse(old.exists())
        self.assertTrue(fresh.exists())

    def test_queue_folders_are_writable_for_all_users(self):
        for name in ("inbox", "running", "done", "jobs"):
            self.assertEqual(0o777, os.stat(self.root / name).st_mode & 0o777, name)

    def test_name_with_a_new_line_is_rejected(self):
        self.submit("job-32", {"id": "job-32", "task": "copy.py\n", "args": []})
        self.worker.run(once=True)

        self.assertEqual("rejected", self.result("job-32")["status"])

    def test_main_rejects_missing_root(self):
        self.assertEqual(2, worker_module.main([]))


if __name__ == "__main__":
    unittest.main()
