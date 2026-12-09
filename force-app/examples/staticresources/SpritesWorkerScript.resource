"""Job worker for a sprite. It runs as a sprite service and processes jobs from Salesforce.

SpritesWorker installs this script and starts it. SpritesWorkerJob sends the jobs.

Usage: python3 worker.py <root> [--max-parallel N] [--poll-seconds S]

Folders in <root>:
  tasks/    Task scripts. Only these can run. `.py` runs with python3, `.sh` with sh. Other files run directly.
  inbox/    New jobs: <id>.json. Salesforce writes .<id>.json.tmp, then renames it.
  running/  Jobs that run now.
  done/     Results: <id>.json.
  jobs/<id> Input and output files of a job. The task runs in this folder.

Job file: {"id": "...", "task": "name.py", "args": ["..."], "timeoutSeconds": 3600, "deadline": 1767225600}
          `deadline` (optional) is a Unix time in seconds. The worker rejects the job after it, and stops the
          task at it.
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

JOB_ID = re.compile(r"[a-z0-9][a-z0-9-]{0,39}")
TASK_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,63}")
QUEUE_FOLDERS = ("inbox", "running", "done", "jobs")
# Salesforce writes and deletes files in the queue folders with the file system API. That API can use another
# Linux user than this service. So all users can write in these folders.
QUEUE_FOLDER_MODE = 0o777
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
        self.last_prune = None

    def path(self, *parts):
        return os.path.join(self.root, *parts)

    def prepare(self):
        os.makedirs(self.path("tasks"), exist_ok=True)
        for name in QUEUE_FOLDERS:
            os.makedirs(self.path(name), exist_ok=True)
            try:
                os.chmod(self.path(name), QUEUE_FOLDER_MODE)
            except OSError as error:
                log("Cannot set the mode of " + name + ": " + str(error))
        # A job in running/ did not end before the worker stopped. Stop its task if it still runs. Do not run the
        # job again: it can have side effects.
        for name in sorted(os.listdir(self.path("running"))):
            if name.startswith(".") and name.endswith(".pid"):
                self.stop_orphan(self.path("running", name))
        for name in sorted(os.listdir(self.path("running"))):
            if name.endswith(".json") and JOB_ID.fullmatch(name[:-5]):
                self.write_result(name[:-5], "", "failed", None, "The worker restarted during the job.", "", None)
            os.remove(self.path("running", name))

    def stop_orphan(self, pid_path):
        try:
            with open(pid_path, encoding="utf-8") as handle:
                pid = int(handle.read().strip())
            os.killpg(pid, signal.SIGKILL)
            log("Stopped the task of the old worker, process group " + str(pid))
        except (OSError, ValueError):
            pass

    def run(self, once=False):
        self.prepare()
        log("Worker started. Root: " + self.root)
        while not self.stopping:
            for step in (self.reap, self.claim_jobs, self.prune_if_due):
                try:
                    step()
                except Exception as error:  # noqa: BLE001 - one bad file must not stop the worker.
                    log("Error in " + step.__name__ + ": " + repr(error))
            if once and not self.active and not self.inbox_jobs():
                return
            time.sleep(self.poll_seconds)
        self.stop_all("The worker stopped during the job.")

    def prune_if_due(self):
        if self.last_prune is None or time.monotonic() - self.last_prune > PRUNE_EVERY_SECONDS:
            self.prune()

    def inbox_jobs(self):
        names = [n for n in os.listdir(self.path("inbox")) if n.endswith(".json") and JOB_ID.fullmatch(n[:-5])]
        return sorted(names, key=self.inbox_time)

    def inbox_time(self, name):
        try:
            return os.path.getmtime(self.path("inbox", name))
        except OSError:
            return 0.0

    def claim_jobs(self):
        for name in self.inbox_jobs():
            if len(self.active) >= self.max_parallel:
                return
            job_id = name[:-5]
            if job_id in self.active or os.path.exists(self.path("running", name)):
                # A job with this ID runs now. The new job waits until it ends.
                continue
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
        files = []
        try:
            job_dir = self.path("jobs", job_id)
            os.makedirs(job_dir, exist_ok=True)
            task_path = self.path("tasks", job["task"])
            command = INTERPRETERS.get(os.path.splitext(task_path)[1], []) + [task_path] + job["args"]
            files.append(open(os.path.join(job_dir, ".stdout.log"), "wb"))
            files.append(open(os.path.join(job_dir, ".stderr.log"), "wb"))
            process = subprocess.Popen(
                command,
                cwd=job_dir,
                stdout=files[0],
                stderr=files[1],
                stdin=subprocess.DEVNULL,
                start_new_session=True,
            )
            # The next worker reads this file after a crash, and stops the task.
            with open(self.path("running", "." + job_id + ".pid"), "w", encoding="utf-8") as handle:
                handle.write(str(process.pid))
        except Exception as error:  # noqa: BLE001 - report any start error as a job result.
            for handle in files:
                handle.close()
            self.finish(job_id, job["task"], "failed", None, "The task did not start: " + repr(error), "", started)
            return
        log("Started " + job_id + ": " + job["task"])
        self.active[job_id] = {
            "process": process,
            "task": job["task"],
            # Wall-clock time: it also counts the time while the sprite is suspended.
            "deadline": time.time() + job["timeoutSeconds"],
            "timeout": job["timeoutSeconds"],
            "started": started,
            "startedClock": time.time(),
            "files": tuple(files),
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
        if not isinstance(task, str) or not TASK_NAME.fullmatch(task):
            raise Rejected("The task name is not valid: " + repr(task))
        if not os.path.isfile(self.path("tasks", task)):
            raise Rejected("The task " + task + " is not installed on this worker.")
        args = job.get("args", [])
        if not isinstance(args, list) or not all(isinstance(a, str) for a in args):
            raise Rejected("args must be a list of strings.")
        timeout = job.get("timeoutSeconds", DEFAULT_TIMEOUT_SECONDS)
        if not isinstance(timeout, int) or isinstance(timeout, bool) or not 1 <= timeout <= MAX_TIMEOUT_SECONDS:
            raise Rejected("timeoutSeconds must be 1 to " + str(MAX_TIMEOUT_SECONDS) + ".")
        deadline = job.get("deadline")
        if deadline is not None:
            if not isinstance(deadline, (int, float)) or isinstance(deadline, bool):
                raise Rejected("deadline must be a Unix time in seconds.")
            remaining = deadline - time.time()
            if remaining < 1:
                raise Rejected("The job expired before it started. It waited too long in the inbox.")
            timeout = min(timeout, int(remaining))
        return {"task": task, "args": args, "timeoutSeconds": timeout}

    def reap(self):
        for job_id, item in list(self.active.items()):
            code = item["process"].poll()
            if code is None and time.time() > item["deadline"]:
                self.kill(item["process"])
                self.close(job_id, "timed_out", None, "The task did not end in " + str(item["timeout"]) + " seconds.")
            elif code is not None:
                self.close(job_id, "succeeded" if code == 0 else "failed", code, None)

    def close(self, job_id, status, code, error):
        item = self.active.pop(job_id)
        # Stop processes that the task started in the background. They are in the process group of the task.
        try:
            os.killpg(item["process"].pid, signal.SIGKILL)
        except OSError:
            pass
        for handle in item["files"]:
            handle.close()
        tail = self.stderr_tail(job_id)
        seconds = round(time.time() - item["startedClock"], 3)
        log("Ended " + job_id + ": " + status)
        self.finish(job_id, item["task"], status, code, error, tail, item["started"], seconds)

    def finish(self, job_id, task, status, code, error, tail, started, seconds=0.0):
        self.write_result(job_id, task, status, code, error, tail, started, seconds)
        for name in (job_id + ".json", "." + job_id + ".pid"):
            try:
                os.remove(self.path("running", name))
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
        # SIGTERM first, so the task can stop cleanly. Then SIGKILL for all processes that stay in the group.
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except OSError:
            pass
        try:
            process.wait(KILL_GRACE_SECONDS)
        except subprocess.TimeoutExpired:
            pass
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except OSError:
            pass
        process.wait()

    def stop_all(self, reason):
        for job_id, item in list(self.active.items()):
            self.kill(item["process"])
            self.close(job_id, "failed", None, reason)

    def prune(self):
        self.last_prune = time.monotonic()
        limit = time.time() - RETENTION_SECONDS
        for name in os.listdir(self.path("done")):
            path = self.path("done", name)
            try:
                if name.endswith(".json") and os.path.getmtime(path) < limit:
                    os.remove(path)
                    shutil.rmtree(self.path("jobs", name[:-5]), ignore_errors=True)
            except OSError:
                continue  # Salesforce deleted the file in the meantime.
        # Job folders with no result: for example, Salesforce stopped polling.
        for job_id in os.listdir(self.path("jobs")):
            if job_id in self.active or os.path.exists(self.path("inbox", job_id + ".json")):
                continue
            try:
                if os.path.getmtime(self.path("jobs", job_id)) < limit:
                    shutil.rmtree(self.path("jobs", job_id), ignore_errors=True)
            except OSError:
                continue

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
