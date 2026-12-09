# ADR 0006: Worker Sprite

Status: Accepted. Date: 2026-12-09.

## Context

The background job (ADR 0005) creates a sprite and a service for each job. It uploads the script each time. This is slow and costs callouts when a user sends many jobs of the same kind. Users want a sprite that has a service on it already, and that service processes the jobs.

The Sprites API has file operations and services. It has no queue. A service cannot call Salesforce without a Salesforce credential on the sprite.

## Decision

- Add a worker script (Python, standard library only) as the static resource `SpritesWorkerScript`. `SpritesWorker.install` writes it to the sprite and starts it as the service `salesforce-worker`.
- Use folders as the queue, in `/var/tmp/salesforce-worker`: `inbox/`, `running/`, `done/`, `jobs/<id>/`. `/var/tmp` is writable by all users and stays after a reboot.
- Salesforce writes `inbox/.<id>.json.tmp` and renames it to `inbox/<id>.json`. The worker writes results in the same way. A rename is atomic, so no side reads a partial file.
- The worker claims a job with a rename from `inbox/` to `running/`. Only one claim can succeed.
- The worker runs only scripts in `tasks/`. A job names a task and gives arguments. It cannot send a command. Task names and job IDs cannot contain `/` or start with `.`.
- Salesforce polls for `done/<id>.json`. One callout for each poll. The worker does not call Salesforce, so the sprite needs no Salesforce credential.
- The job sends a deadline (Unix time) 30 seconds before its last poll, counted from the submit. The worker rejects a job that is still in the inbox at the deadline, and stops a task at it. The last poll then finds a result. If it finds none, the job deletes its job file from the inbox.
- The worker uses wall-clock time for deadlines, so time while the sprite is suspended counts.
- After a restart, the worker marks the jobs in `running/` as failed and stops their tasks (it keeps a `.pid` file for each job). It does not run them again, because a task can have side effects.
- The worker catches errors in each step of its loop. One bad file does not stop it.
- `install` sets the mode `777` on the worker folder. The worker sets the same mode on the queue folders. The file system API and the service can use different Linux users.
- If the service runs another command (for example another `maxParallel`), the API returns 409. `install` then stops the service and creates it again.
- Reuse `SpritesOffloadSpec`, `SpritesOffloadHandler`, and `SpritesOffloadFinalizer`. `command[0]` is the task name. The spec gets `withWorkRoot`.
- Test the worker with Python `unittest` in `tests/worker`. The static gate and CI run these tests.

## Consequences

- A job sends only its data. The sprite and the scripts stay.
- Only installed tasks can run. A wrong job cannot run other code on the worker.
- An update of the worker restarts it. Jobs that run at that time fail.
- The worker keeps results for 7 days. Salesforce deletes the files of each job that it reads.
- Polls add delay of up to `pollMinutes`. [ADR 0007](0007-platform-events.md) adds a push to Salesforce with Platform Events. Polling stays the default: it needs no Salesforce credential on the sprite.
