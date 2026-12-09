"""Job worker for a sprite. It runs as a sprite service and processes jobs from Salesforce.

SpritesWorker installs this script and starts it. SpritesWorkerJob sends the jobs.

Usage: python3 worker.py <root> [--max-parallel N] [--poll-seconds S]

Folders in <root>:
  tasks/    Task scripts. Only these can run. `.py` runs with python3, `.sh` with sh.
  inbox/    New jobs: <id>.json. Salesforce writes .<id>.json.tmp, then renames it.
  running/  Jobs that run now.
  done/     Results: <id>.json.
  jobs/<id> Input and output files of a job. The task runs in this folder.

Job file: {"id": "...", "task": "name.py", "args": ["..."], "timeoutSeconds": 3600}
Result:   {"id", "task", "status", "exitCode", "error", "stderrTail", "startedAt", "finishedAt", "seconds"}
Status:   succeeded, failed, timed_out, or rejected.
"""

import datetime
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time

JOB_ID = re.compile(r"^[a-z0-9][a-z0-9-]{0,39}$")
TASK_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$")
MAX_TIMEOUT_SECONDS = 7 * 24 * 3600
DEFAULT_TIMEOUT_SECONDS = 3600
STDERR_TAIL_BYTES = 2000
KILL_GRACE_SECONDS = 5
RETENTION_SECONDS = 7 * 24 * 3600
PRUNE_EVERY_SECONDS = 3600
INTERPRETERS = {".py": [sys.executable or "python3"], ".sh": ["sh"]}


def now_iso():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def log(message):
    print(now_iso() + " " + message, flush=True)


class Rejected(Exception):
    """The job file is not valid."""


class Worker:
    def __init__(self, root, max_parallel=2, poll_seconds=1.0):
        self.root = os.path.abspath(root)
        self.max_parallel = max_parallel
        self.poll_seconds = poll_seconds
        self.active = {}
        self.stopping = False
        self.last_prune = 0.0

    def path(self, *parts):
        return os.path.join(self.root, *parts)

    def prepare(self):
        for name in ("tasks", "inbox", "running", "done", "jobs"):
            os.makedirs(self.path(name), exist_ok=True)
        # A job in running/ did not end before the worker stopped. Do not run it again: it can have side effects.
        for name in sorted(os.listdir(self.path("running"))):
            job_id = name[: -len(".json")] if name.endswith(".json") else name
            self.write_result(job_id, "", "failed", None, "The worker restarted during the job.", "", None)
            os.remove(self.path("running", name))

    def run(self, once=False):
        self.prepare()
        log("Worker started. Root: " + self.root)
        while not self.stopping:
            self.reap()
            self.claim_jobs()
            if time.monotonic() - self.last_prune > PRUNE_EVERY_SECONDS:
                self.prune()
            if once and not self.active and not self.inbox_jobs():
                return
            time.sleep(self.poll_seconds)
        self.stop_all("The worker stopped during the job.")

    def inbox_jobs(self):
        names = [n for n in os.listdir(self.path("inbox")) if n.endswith(".json") and JOB_ID.match(n[:-5])]
        return sorted(names, key=lambda n: os.path.getmtime(self.path("inbox", n)))

    def claim_jobs(self):
        for name in self.inbox_jobs():
            if len(self.active) >= self.max_parallel:
                return
            job_id = name[:-5]
            try:
                # rename is atomic. Only one worker can claim the job.
                os.rename(self.path("inbox", name), self.path("running", name))
            except FileNotFoundError:
                continue
            self.start(job_id)

    def start(self, job_id):
        started = now_iso()
        try:
            job = self.read_job(job_id)
        except Rejected as error:
            log("Rejected " + job_id + ": " + str(error))
            self.finish(job_id, "", "rejected", None, str(error), "", started)
            return
        job_dir = self.path("jobs", job_id)
        os.makedirs(job_dir, exist_ok=True)
        task_path = self.path("tasks", job["task"])
        command = INTERPRETERS.get(os.path.splitext(task_path)[1], []) + [task_path] + job["args"]
        stdout = open(os.path.join(job_dir, ".stdout.log"), "wb")
        stderr = open(os.path.join(job_dir, ".stderr.log"), "wb")
        try:
            process = subprocess.Popen(
                command, cwd=job_dir, stdout=stdout, stderr=stderr, stdin=subprocess.DEVNULL, start_new_session=True
            )
        except OSError as error:
            stdout.close()
            stderr.close()
            self.finish(job_id, job["task"], "failed", None, "The task did not start: " + str(error), "", started)
            return
        log("Started " + job_id + ": " + job["task"])
        self.active[job_id] = {
            "process": process,
            "task": job["task"],
            "deadline": time.monotonic() + job["timeoutSeconds"],
            "timeout": job["timeoutSeconds"],
            "started": started,
            "startedClock": time.monotonic(),
            "files": (stdout, stderr),
        }

    def read_job(self, job_id):
        try:
            with open(self.path("running", job_id + ".json"), encoding="utf-8") as handle:
                job = json.load(handle)
        except (OSError, ValueError) as error:
            raise Rejected("The job file is not valid JSON: " + str(error))
        if not isinstance(job, dict) or job.get("id") != job_id:
            raise Rejected("The job file id must be " + job_id + ".")
        task = job.get("task")
        if not isinstance(task, str) or not TASK_NAME.match(task):
            raise Rejected("The task name is not valid: " + repr(task))
        if not os.path.isfile(self.path("tasks", task)):
            raise Rejected("The task " + task + " is not installed on this worker.")
        args = job.get("args", [])
        if not isinstance(args, list) or not all(isinstance(a, str) for a in args):
            raise Rejected("args must be a list of strings.")
        timeout = job.get("timeoutSeconds", DEFAULT_TIMEOUT_SECONDS)
        if not isinstance(timeout, int) or isinstance(timeout, bool) or not 1 <= timeout <= MAX_TIMEOUT_SECONDS:
            raise Rejected("timeoutSeconds must be 1 to " + str(MAX_TIMEOUT_SECONDS) + ".")
        return {"task": task, "args": args, "timeoutSeconds": timeout}

    def reap(self):
        for job_id, item in list(self.active.items()):
            code = item["process"].poll()
            if code is None and time.monotonic() > item["deadline"]:
                self.kill(item["process"])
                self.close(job_id, "timed_out", None, "The task did not end in " + str(item["timeout"]) + " seconds.")
            elif code is not None:
                self.close(job_id, "succeeded" if code == 0 else "failed", code, None)

    def close(self, job_id, status, code, error):
        item = self.active.pop(job_id)
        for handle in item["files"]:
            handle.close()
        tail = self.stderr_tail(job_id)
        seconds = round(time.monotonic() - item["startedClock"], 3)
        log("Ended " + job_id + ": " + status)
        self.finish(job_id, item["task"], status, code, error, tail, item["started"], seconds)

    def finish(self, job_id, task, status, code, error, tail, started, seconds=0.0):
        self.write_result(job_id, task, status, code, error, tail, started, seconds)
        try:
            os.remove(self.path("running", job_id + ".json"))
        except FileNotFoundError:
            pass

    def write_result(self, job_id, task, status, code, error, tail, started, seconds=0.0):
        result = {
            "id": job_id,
            "task": task,
            "status": status,
            "exitCode": code,
            "error": error,
            "stderrTail": tail,
            "startedAt": started,
            "finishedAt": now_iso(),
            "seconds": seconds,
        }
        tmp = self.path("done", "." + job_id + ".json.tmp")
        with open(tmp, "w", encoding="utf-8") as handle:
            json.dump(result, handle)
        # Salesforce reads done/<id>.json. The rename makes sure that it never reads a partial file.
        os.replace(tmp, self.path("done", job_id + ".json"))

    def stderr_tail(self, job_id):
        try:
            with open(self.path("jobs", job_id, ".stderr.log"), "rb") as handle:
                handle.seek(0, os.SEEK_END)
                handle.seek(max(0, handle.tell() - STDERR_TAIL_BYTES))
                return handle.read().decode("utf-8", "replace")
        except OSError:
            return ""

    def kill(self, process):
        try:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(KILL_GRACE_SECONDS)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
        except ProcessLookupError:
            pass

    def stop_all(self, reason):
        for job_id, item in list(self.active.items()):
            self.kill(item["process"])
            self.close(job_id, "failed", None, reason)

    def prune(self):
        self.last_prune = time.monotonic()
        limit = time.time() - RETENTION_SECONDS
        for name in os.listdir(self.path("done")):
            path = self.path("done", name)
            if name.endswith(".json") and os.path.getmtime(path) < limit:
                os.remove(path)
                shutil.rmtree(self.path("jobs", name[:-5]), ignore_errors=True)

    def request_stop(self, _signum, _frame):
        self.stopping = True


def main(argv):
    if not argv or argv[0].startswith("-"):
        print(__doc__, file=sys.stderr)
        return 2
    options = {"--max-parallel": 2, "--poll-seconds": 1.0}
    rest = argv[1:]
    while rest:
        if len(rest) < 2 or rest[0] not in options:
            print(__doc__, file=sys.stderr)
            return 2
        options[rest[0]] = type(options[rest[0]])(rest[1])
        rest = rest[2:]
    worker = Worker(argv[0], options["--max-parallel"], options["--poll-seconds"])
    signal.signal(signal.SIGTERM, worker.request_stop)
    signal.signal(signal.SIGINT, worker.request_stop)
    worker.run()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
