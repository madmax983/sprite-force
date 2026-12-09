"""Job worker for a sprite. It runs as a sprite service and processes jobs from Salesforce.

SpritesWorker installs this script and starts it. SpritesWorkerJob sends the jobs.

Usage: python3 worker.py <root> [--max-parallel N] [--poll-seconds S]

Folders in <root>:
  tasks/    Task scripts. Only these can run. `.py` runs with python3, `.sh` with sh. Other files run directly.
  inbox/    New jobs: <id>.json. Salesforce writes .<id>.json.tmp, then renames it.
  running/  Jobs that run now.
  done/     Results: <id>.json.
  jobs/<id> Input and output files of a job. The task runs in this folder.
  outbox/   Platform Events that wait to go to Salesforce: <id>.json.
  config/   salesforce.json: the settings to publish Platform Events. Only the admin writes this file.

Job file: {"id": "...", "task": "name.py", "args": ["..."], "timeoutSeconds": 3600, "deadline": 1767225600,
          "notify": "event"}
          `deadline` (optional) is a Unix time in seconds. The worker rejects the job after it, and stops the
          task at it.
          `notify` (optional) must be "event". Then the worker publishes a Platform Event when the job ends.
Result:   {"id", "task", "status", "exitCode", "error", "stderrTail", "startedAt", "finishedAt", "seconds"}
Status:   succeeded, failed, timed_out, or rejected.

Platform Events: the worker gets a token with the OAuth client credentials flow. Then it sends
{"Job_Id__c": id, "Status__c": status} to the REST API. The event only tells Salesforce that the job ended.
Salesforce then reads done/<id>.json. If the publish fails, the event stays in outbox/ and the worker tries
again later.
config/salesforce.json: {"loginUrl": "https://example.my.salesforce.com", "clientId": "...",
          "clientSecret": "...", "apiVersion": "62.0", "eventName": "Sprites_Job_Event__e"}
          apiVersion and eventName are optional. The worker sets the mode of the file to 600.
"""

import datetime
import http.client
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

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
NOTIFY_EVENT = "event"
MAX_PUBLISH_WAIT_SECONDS = 600
# Publishing runs in the main loop. Short timeouts and a limit for each pass keep the loop fast, so task timeouts
# stay on time.
REQUEST_TIMEOUT_SECONDS = 10
MAX_EVENTS_PER_PASS = 20
SETTINGS_RETRY_SECONDS = 60
RESULT_STATUSES = ("succeeded", "failed", "timed_out", "rejected")
TOKEN_TEXT = re.compile(r"[\x21-\x7e]{1,4096}")
DEFAULT_API_VERSION = "62.0"
DEFAULT_EVENT_NAME = "Sprites_Job_Event__e"
API_VERSION = re.compile(r"[0-9]{2,3}\.0")
EVENT_NAME = re.compile(r"[A-Za-z][A-Za-z0-9_]{0,60}__e")
LOCAL_HOSTS = ("localhost", "127.0.0.1")


def now_iso():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def log(message):
    print(now_iso() + " " + message, flush=True)


class Rejected(Exception):
    """The job file is not valid."""


class ConfigError(Exception):
    """The settings to publish Platform Events are missing or not valid."""


class PublishError(Exception):
    """Salesforce did not accept the Platform Event. `all_events` is True if other events fail in the same way."""

    def __init__(self, message, all_events=True):
        super().__init__(message)
        self.all_events = all_events


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Refuses redirects. A redirect can send the token to another host."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, "Redirects are not allowed.", headers, fp)


def check_url(url, name):
    """Returns the URL without the last slash. Only https is valid. http is valid only for this machine (tests)."""
    if not isinstance(url, str):
        raise ConfigError(name + " must be a URL.")
    parts = urllib.parse.urlsplit(url)
    try:
        parts.port  # noqa: B018 - raises ValueError for a port out of range.
    except ValueError:
        raise ConfigError(name + " has a port that is not valid.")
    secure = parts.scheme == "https" and parts.hostname
    local = parts.scheme == "http" and parts.hostname in LOCAL_HOSTS
    if not (secure or local) or parts.query or parts.fragment or "@" in parts.netloc:
        raise ConfigError(name + " must be an https URL with no user, no query, and no fragment.")
    return url.rstrip("/")


class SalesforcePublisher:
    """Publishes Platform Events with the REST API. It never logs the secret or the token."""

    def __init__(self, config_path, opener=None):
        self.config_path = config_path
        self.opener = opener or urllib.request.build_opener()
        # The redirect handler runs before the default handler of the opener.
        no_redirect = NoRedirect()
        no_redirect.handler_order = 100
        self.opener.add_handler(no_redirect)
        self.settings = None
        self.token = None
        self.instance = None

    def protect(self):
        """Makes the config folder 700 and the settings file 600, if they exist. Errors stay for read_settings."""
        for path, mode in ((os.path.dirname(self.config_path), 0o700), (self.config_path, 0o600)):
            try:
                if not os.path.islink(path) and os.stat(path).st_mode & 0o777 != mode:
                    os.chmod(path, mode)
            except OSError:
                pass

    def read_settings(self):
        """Reads the settings file. Refuses a link, and a file that other users can read."""
        try:
            # O_NOFOLLOW: a link can point to a file that the admin did not write.
            descriptor = os.open(self.config_path, os.O_RDONLY | os.O_NOFOLLOW)
        except FileNotFoundError:
            raise ConfigError("There is no settings file " + self.config_path + ".")
        except OSError as error:
            raise ConfigError("Cannot open the settings file: " + type(error).__name__)
        with os.fdopen(descriptor, encoding="utf-8") as handle:
            if os.fstat(descriptor).st_mode & 0o077:
                try:
                    os.fchmod(descriptor, 0o600)
                except OSError:
                    pass
            if os.fstat(descriptor).st_mode & 0o077:
                raise ConfigError("Other users can read the settings file. Write it with the mode 0600.")
            try:
                return json.load(handle)
            except ValueError as error:
                raise ConfigError("The settings file is not valid JSON: " + type(error).__name__)

    def load(self):
        # The admin can write the file after the worker started.
        raw = self.read_settings()
        if not isinstance(raw, dict):
            raise ConfigError("The settings file must hold a JSON object.")
        for key in ("clientId", "clientSecret"):
            if not isinstance(raw.get(key), str) or not raw.get(key):
                raise ConfigError("The settings file must have " + key + ".")
        settings = {
            "loginUrl": check_url(raw.get("loginUrl"), "loginUrl"),
            "clientId": raw["clientId"],
            "clientSecret": raw["clientSecret"],
            "apiVersion": raw.get("apiVersion", DEFAULT_API_VERSION),
            "eventName": raw.get("eventName", DEFAULT_EVENT_NAME),
        }
        if not isinstance(settings["apiVersion"], str) or not API_VERSION.fullmatch(settings["apiVersion"]):
            raise ConfigError("apiVersion must look like 62.0.")
        if not isinstance(settings["eventName"], str) or not EVENT_NAME.fullmatch(settings["eventName"]):
            raise ConfigError("eventName must be the API name of a Platform Event, for example My_Event__e.")
        if settings != self.settings:
            self.settings = settings
            self.token = None

    def publish(self, event):
        self.load()
        if self.token is None:
            self.refresh()
        status = self.post_event(event)
        if status == 401:
            # The token expired or was revoked. Get a new token and try one more time.
            self.refresh()
            status = self.post_event(event)
        if status != 201:
            # A 4xx answer is about this event. Other answers are about Salesforce or the network.
            event_only = 400 <= status < 500 and status not in (401, 429)
            raise PublishError("Salesforce did not accept the event: HTTP " + str(status), not event_only)

    def refresh(self):
        self.token = None
        form = urllib.parse.urlencode(
            {
                "grant_type": "client_credentials",
                "client_id": self.settings["clientId"],
                "client_secret": self.settings["clientSecret"],
            }
        ).encode("ascii")
        request = urllib.request.Request(
            self.settings["loginUrl"] + "/services/oauth2/token",
            data=form,
            headers={"Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"},
            method="POST",
        )
        status, payload = self.send(request)
        if status != 200 or not isinstance(payload, dict) or not isinstance(payload.get("access_token"), str):
            raise PublishError("The token request failed: HTTP " + str(status))
        if not TOKEN_TEXT.fullmatch(payload["access_token"]):
            raise PublishError("The token answer has a token that is not valid.")
        try:
            instance = check_url(payload.get("instance_url"), "instance_url")
        except ConfigError as error:
            raise PublishError("The token answer is not valid: " + str(error))
        self.token = payload["access_token"]
        self.instance = instance

    def post_event(self, event):
        url = "%s/services/data/v%s/sobjects/%s/" % (
            self.instance,
            self.settings["apiVersion"],
            self.settings["eventName"],
        )
        request = urllib.request.Request(
            url,
            data=json.dumps(event).encode("utf-8"),
            headers={
                "Authorization": "Bearer " + self.token,
                "Content-Type": "application/json",
                "Accept": "application/json",
            },
            method="POST",
        )
        return self.send(request)[0]

    def send(self, request):
        try:
            with self.opener.open(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                body = response.read()
                status = response.status
        except urllib.error.HTTPError as error:
            # Do not log the answer. It can repeat parts of the request.
            error.close()
            return error.code, None
        except (urllib.error.URLError, OSError, http.client.HTTPException) as error:
            raise PublishError("Salesforce cannot be reached: " + type(error).__name__)
        try:
            return status, json.loads(body.decode("utf-8")) if body else None
        except ValueError:
            return status, None


class Worker:
    def __init__(self, root, max_parallel=2, poll_seconds=1.0, opener=None):
        self.root = os.path.abspath(root)
        self.max_parallel = max_parallel
        self.poll_seconds = poll_seconds
        self.active = {}
        self.stopping = False
        self.last_prune = None
        self.publisher = SalesforcePublisher(self.path("config", "salesforce.json"), opener)
        # Job ID -> the earliest time for the next publish try, and the number of failed tries.
        self.next_try = {}
        self.publish_failures = {}
        # A problem for all events (settings, network, Salesforce) pauses all events until this time.
        self.paused_until = 0
        self.pause_failures = 0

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
        os.makedirs(self.path("outbox"), exist_ok=True)
        self.publisher.protect()
        # A job in running/ did not end before the worker stopped. Stop its task if it still runs. Do not run the
        # job again: it can have side effects.
        for name in sorted(os.listdir(self.path("running"))):
            if name.startswith(".") and name.endswith(".pid"):
                self.stop_orphan(self.path("running", name))
        for name in sorted(os.listdir(self.path("running"))):
            if name.endswith(".json") and JOB_ID.fullmatch(name[:-5]):
                self.recover(name[:-5])
            os.remove(self.path("running", name))

    def recover(self, job_id):
        # Salesforce deletes the old result before it sends a job. So a result here is the result of this job: the
        # worker stopped after it wrote the result. Keep it.
        if not os.path.exists(self.path("done", job_id + ".json")):
            self.write_result(job_id, "", "failed", None, "The worker restarted during the job.", "", None)
        if self.wants_event(job_id):
            self.queue_event(job_id, self.result_status(job_id))

    def result_status(self, job_id):
        try:
            with open(self.path("done", job_id + ".json"), encoding="utf-8") as handle:
                status = json.load(handle).get("status")
        except (OSError, ValueError, AttributeError):
            return "failed"
        return status if status in RESULT_STATUSES else "failed"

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
            for step in (self.reap, self.claim_jobs, self.publish_events, self.prune_if_due):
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
        notify = job.get("notify")
        if notify is not None and notify != NOTIFY_EVENT:
            raise Rejected('notify must be "' + NOTIFY_EVENT + '".')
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
        # Write the event after the result: Salesforce reads the result when the event comes.
        if self.wants_event(job_id):
            self.queue_event(job_id, status)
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

    def wants_event(self, job_id):
        """True if the job file in running/ asks for a Platform Event. A file that is not valid asks for none."""
        try:
            with open(self.path("running", job_id + ".json"), encoding="utf-8") as handle:
                job = json.load(handle)
        except (OSError, ValueError):
            return False
        return isinstance(job, dict) and job.get("notify") == NOTIFY_EVENT

    def queue_event(self, job_id, status):
        # A new job with an old job ID does not wait for the old backoff.
        self.next_try.pop(job_id, None)
        self.publish_failures.pop(job_id, None)
        tmp = self.path("outbox", "." + job_id + ".json.tmp")
        try:
            with open(tmp, "w", encoding="utf-8") as handle:
                json.dump({"Job_Id__c": job_id, "Status__c": status}, handle)
            os.replace(tmp, self.path("outbox", job_id + ".json"))
        except OSError as error:
            # Salesforce finds the job later with its sweeper.
            log("Cannot queue the event of " + job_id + ": " + str(error))

    def publish_events(self):
        if time.time() < self.paused_until:
            return
        names = sorted(n for n in os.listdir(self.path("outbox")) if n.endswith(".json") and JOB_ID.fullmatch(n[:-5]))
        sent = 0
        for name in names:
            job_id = name[:-5]
            if sent >= MAX_EVENTS_PER_PASS:
                return
            if time.time() < self.next_try.get(job_id, 0):
                continue
            sent += 1
            try:
                self.publisher.publish(self.read_event(name))
            except ConfigError as error:
                log("Events wait in the outbox: " + str(error))
                self.paused_until = time.time() + SETTINGS_RETRY_SECONDS
                return
            except PublishError as error:
                log("The event of " + job_id + " is not sent: " + str(error))
                if error.all_events:
                    self.pause()
                    return
                self.delay(job_id)
                continue
            except Exception as error:  # noqa: BLE001 - one bad event must not block the others.
                # Log only the type: the text can hold request data.
                log("The event of " + job_id + " is not sent: " + type(error).__name__)
                self.delay(job_id)
                continue
            self.pause_failures = 0
            try:
                os.remove(self.path("outbox", name))
            except FileNotFoundError:
                pass
            self.next_try.pop(job_id, None)
            self.publish_failures.pop(job_id, None)
            log("Sent the event of " + job_id)

    def read_event(self, name):
        """Makes the event from the file name and a known status. Other content of the file is not sent."""
        try:
            with open(self.path("outbox", name), encoding="utf-8") as handle:
                status = json.load(handle).get("Status__c")
        except (OSError, ValueError, AttributeError):
            status = None
        return {"Job_Id__c": name[:-5], "Status__c": status if status in RESULT_STATUSES else "failed"}

    def delay(self, job_id):
        failures = self.publish_failures.get(job_id, 0)
        self.publish_failures[job_id] = failures + 1
        self.next_try[job_id] = time.time() + min(MAX_PUBLISH_WAIT_SECONDS, 5 * 2**failures)

    def pause(self):
        self.paused_until = time.time() + min(MAX_PUBLISH_WAIT_SECONDS, 5 * 2**self.pause_failures)
        self.pause_failures += 1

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
        # Events that Salesforce never got. The sweeper in Salesforce ends these jobs.
        for name in os.listdir(self.path("outbox")):
            try:
                if os.path.getmtime(self.path("outbox", name)) < limit:
                    os.remove(self.path("outbox", name))
                    self.next_try.pop(name[:-5], None)
                    self.publish_failures.pop(name[:-5], None)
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
