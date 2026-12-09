# Offload Examples

These examples send heavy work from Salesforce to a sprite. The sprite runs the work. Salesforce gets the result back as a file.

Use a sprite when the work is too large for Apex limits: CPU time, heap, or a library that Apex does not have (for example Python, `ffmpeg`, or a compiler).

## Contents

| Class | Purpose |
| --- | --- |
| `SpritesOffloadSpec` | Job settings: job ID, command, input files, output file, handler, context, and polling. |
| `SpritesOffloadHandler` | Interface. The job calls it one time at the end, with the output or the error. |
| `SpritesQuickOffloadJob` | Queueable. Runs the command with `exec` and waits for it. For short work. |
| `SpritesBackgroundOffloadJob` | Queueable chain. Starts the command as a sprite service. Polls until it ends. For long work. |
| `SpritesOffloadSteps` | Shared steps: get or create the sprite, upload, read, clean up, call the handler. |
| `SpritesOffloadFinalizer` | Cleans up and calls `onFailure` when a job stops with an error that it cannot catch. |
| `SpritesSaveAsFileHandler` | Handler. Saves the output (or the error) as a File on a record. |
| `SpritesWorker` | Sets up a worker sprite: a service that stays on the sprite and runs jobs from a folder queue. |
| `SpritesWorkerJob` | Queueable chain. Sends a job to the worker and polls for the result. With `startWithEvents`, it does not poll. |
| `SpritesWorkerProtocol` | The queue file protocol of the worker: job file, result file, cleanup. |
| `Sprites_Job__c` | Custom object. One record for each job that reports with an event. |
| `Sprites_Job_Event__e` | Platform Event. The worker publishes it when a job ends. |
| `SpritesJobEvents` | The logic of the trigger `SpritesJobEventTrigger`. Claims the job and starts the result step. |
| `SpritesWorkerResultJob` | Queueable. Reads the result of one job, cleans up, and calls the handler. |
| `SpritesWorkerResultFinalizer` | Marks the job Failed and calls `onFailure` when a result step stops with an error. |
| `SpritesWorkerSweeper` | Schedulable. Ends jobs that got no event. |
| `SpritesJobRecords` | Reads and writes `Sprites_Job__c`. |
| `SpritesPipelineForecastExample` | Full example. Runs a Monte Carlo forecast of the open opportunities of an account. |
| `SpritesForecastScript` | Static resource. The Python script for the forecast. It uses only the standard library. |
| `SpritesWorkerScript` | Static resource. The Python worker. It uses only the standard library. |

## Choose a Job

| | Quick job | Background job | Worker job | Worker job with events |
| --- | --- | --- | --- | --- |
| Run time | Less than about 80 seconds | Minutes or hours (`pollMinutes` × `maxPolls`) | Minutes or hours (`pollMinutes` × `maxPolls`) | Minutes or hours (`pollMinutes` × `maxPolls`) |
| Sprite | New for each job, or yours | New for each job, or yours | Your worker sprite. Set up one time. | Your worker sprite, with Salesforce settings |
| What runs | Any command | Any command | Only the tasks that you installed | Only the tasks that you installed |
| Callouts for each job | About 6 | About 8, plus 2 for each poll | About 9, plus 1 for each poll | About 11 |
| Apex jobs | 1 | 1 + one for each poll | 1 + one for each poll | 2 (submit, result) |
| Delay after the end | None | Up to `pollMinutes` | Up to `pollMinutes` | Seconds |
| Limit | The 120 s total callout time for each transaction | The depth of the Queueable chain in your org | The depth of the Queueable chain in your org | Platform Event limits of your org |

Use the worker job when you send many jobs of the same kind. The sprite, the service, and the scripts are already there. A job sends only its data. Use events when you send many jobs, or when you need the result soon: no Apex job waits and polls.

## How the Background Job Works

```mermaid
sequenceDiagram
    participant SF as Salesforce (Queueable chain)
    participant API as Sprites API
    participant VM as Sprite
    SF->>API: getSprite, or createSprite if 404
    SF->>API: writeFile (inputs and runner script)
    SF->>API: createService (sh runner.sh command)
    API->>VM: Start the command
    loop Every pollMinutes, up to maxPolls
        SF->>API: listFiles(work folder)
        API-->>SF: .done is there?
    end
    VM-->>VM: Write .exit_code and .done
    SF->>API: readFile(.exit_code), readFile(output)
    SF->>API: deleteSprite (or stopService and deleteFile)
    SF->>SF: handler.onComplete or onFailure
```

1. The submit job uploads the input files and a small runner script to `/tmp/salesforce-jobs/<jobId>`.
2. The submit job starts the service `sf-<jobId>`. The service runs `sh .sprites-runner.sh <command>`.
3. The runner writes `.stdout.log`, `.stderr.log`, `.exit_code`, and then `.done`. If the service starts again after the command ends, the runner sees `.done` and exits. If the service starts again while the command runs, the command starts again. Write commands that can run again safely.
4. Each poll job lists the work folder. If `.done` is not there, it enqueues the next poll with a delay of `pollMinutes`.
5. When `.done` is there, the job reads the exit code. Exit code 0: it reads the output file. Other codes: it reads the last 4000 bytes of `.stderr.log`.
6. The job cleans up. Then it calls the handler. The handler runs last, because Apex does not allow a callout after DML.
7. If a job stops with an error that it cannot catch (for example a limit error), `SpritesOffloadFinalizer` cleans up and calls `onFailure`.

## How the Worker Job Works

```mermaid
sequenceDiagram
    participant SF as Salesforce (SpritesWorkerJob)
    participant API as Sprites API
    participant W as Worker service on the sprite
    Note over W: Set up one time with SpritesWorker.install
    SF->>API: getService(salesforce-worker): is it running?
    SF->>API: writeFile(jobs/<id>/inputs)
    SF->>API: writeFile(inbox/.<id>.json.tmp), renameFile to inbox/<id>.json
    W->>W: Claim inbox/<id>.json (rename to running/)
    W->>W: Run tasks/<task> in jobs/<id>
    W->>W: Write done/<id>.json
    loop Every pollMinutes, up to maxPolls
        SF->>API: readFile(done/<id>.json)
        API-->>SF: 404 (not yet) or the result
    end
    SF->>API: readFile(jobs/<id>/output)
    SF->>API: deleteFile(jobs/<id>), deleteFile(done/<id>.json)
    SF->>SF: handler.onComplete or onFailure
```

Folders in `/var/tmp/salesforce-worker` on the sprite:

| Folder | Content |
| --- | --- |
| `bin/worker.py` | The worker script. |
| `tasks/` | The task scripts. The worker runs only these. `.py` runs with `python3`, `.sh` with `sh`. |
| `inbox/` | New job files. The worker ignores names that start with `.`. |
| `running/` | Job files of the jobs that run now. |
| `done/` | Result files. The worker deletes results after 7 days. |
| `jobs/<id>/` | Input and output files of a job. The task runs in this folder. |

The job file is `{"id", "task", "args", "timeoutSeconds", "deadline"}`. `deadline` is a Unix time in seconds. The result file is `{"id", "task", "status", "exitCode", "error", "stderrTail", "startedAt", "finishedAt", "seconds"}`. The status is `succeeded`, `failed`, `timed_out`, or `rejected`.

Rules of the worker:

- It runs at most `maxParallel` jobs at the same time (default 2). Other jobs wait in `inbox/`.
- It stops a task after `timeoutSeconds`, or at `deadline` if that comes first. It also stops the processes that the task started in the background.
- It rejects a job that is still in `inbox/` at its `deadline`. The job sets the deadline 30 seconds before its last poll, counted from the submit. So the last poll finds a result, also when the job waited in the inbox.
- If the last poll finds no result, the job deletes its job file from `inbox/`. Then the worker does not run a job that nobody waits for.
- If the worker restarts, the jobs that ran fail with "The worker restarted during the job." The new worker stops their tasks. It does not run them again, because a task can have side effects.
- An error in one step (for example, a file that Salesforce deletes during a prune) does not stop the worker.
- A second job with the ID of a running job waits until the first job ends.
- It rejects a job if the task is not installed, or if the job file is not valid.

Set up a worker (Anonymous Apex, one time):

```apex
SpritesWorker.install('report-worker', new Map<String, Blob>{
    'render.py' => [SELECT Body FROM StaticResource WHERE Name = 'MyRenderScript'].Body
});
```

Run `install` again to add or change tasks. If the worker runs, `install` restarts it, and jobs that run during the restart fail. If you change `maxParallel`, `install` stops the old service and starts the new one.

`install` sets the mode `777` on the worker folder and its content. The worker sets the same mode on the queue folders. Then the file system API and the service can both write there, also if they use different Linux users.

Send a job. `command[0]` is the task name. The other items are its arguments:

```apex
SpritesOffloadSpec spec = new SpritesOffloadSpec(
        'render-43',
        new List<String>{ 'render.py', 'data.json', 'report.pdf' },
        'report.pdf',
        'MyReportHandler')
    .withSprite('report-worker')
    .withInput('data.json', Blob.valueOf(JSON.serialize(data)))
    .withPolling(1, 20);
SpritesWorkerJob.start(spec);
```

## Get the Result with Platform Events

`SpritesWorkerJob.startWithEvents(spec)` does not poll. The worker publishes the Platform Event `Sprites_Job_Event__e` when the job ends. Salesforce then reads the result.

```mermaid
sequenceDiagram
    participant U as Your Apex
    participant SF as Salesforce
    participant API as Sprites API
    participant W as Worker service on the sprite
    U->>SF: SpritesWorkerJob.startWithEvents(spec)
    SF->>SF: Insert Sprites_Job__c (Queued), enqueue the submit step
    SF->>API: Check the service and config/salesforce.json, upload inputs
    SF->>API: Write inbox/<id>.json with "notify": "event"
    SF->>SF: Sprites_Job__c: Submitted
    W->>W: Run the task, write done/<id>.json and outbox/<id>.json
    W->>SF: OAuth client credentials: get a token
    W->>SF: POST Sprites_Job_Event__e {Job_Id__c, Status__c}
    SF->>SF: SpritesJobEventTrigger: Completing, enqueue SpritesWorkerResultJob
    SF->>API: readFile(done/<id>.json), readFile(output), delete the job files
    SF->>SF: handler.onComplete or onFailure. Succeeded or Failed.
```

The event is only a signal. Salesforce always reads the result file from the sprite. An event for an unknown job, or for a job that has ended, does nothing.

What happens when something goes wrong:

- The publish fails: the event stays in `outbox/`. The worker tries again after 5 s, 10 s, 20 s, and so on, up to 10 minutes. If Salesforce or the network fails, all events wait, so the worker loop stays fast. It sends at most 20 events in one pass, with a 10 s timeout for each request, and it does not follow redirects. It keeps events for 7 days. It never logs the secret or the token.
- The result is not there yet (for example, a false event): the job goes back to Submitted.
- No event comes: `SpritesWorkerSweeper` finds the job 5 minutes after its deadline. If there is no result, it takes the job back from the inbox and calls `onFailure`.
- A temporary API error: the result step tries again each minute, up to 30 times. Then the sweeper starts a new step after 60 minutes.
- A handler throws, or a result step stops at a limit: all its DML is rolled back. `SpritesWorkerResultFinalizer` deletes the job files, marks the job Failed, and calls `onFailure`. This is the same as in poll mode: the output is lost, and the handler gets the reason.
- Two result steps for the same job: each step has a claim key. Only the step with the current key calls the handler.
- The trigger fails (for example, a record lock): the platform sends the events again, up to 4 times.
- The worker stops after it wrote the result: the new worker keeps the result and publishes the event.

Set up (one time):

1. Assign the permission set **Sprites Job User** to each user that starts jobs. Assign it also to the user that runs the trigger (step 5).
2. Make an integration user with the permission set **Sprites Worker Publisher**. Give it no other access.
3. Make an External Client App (or a Connected App) with the OAuth client credentials flow. Set the integration user as the run-as user. Note the consumer key and the consumer secret.
4. Write the settings to the worker sprite. Do not send the secret through Apex: Anonymous Apex code goes to the debug log. Use the Sprites API from your computer. The worker sets the file mode to `600`.

   ```bash
   curl -X PUT -H "Authorization: Bearer $SPRITES_TOKEN" --data-binary @salesforce.json "https://api.sprites.dev/v1/sprites/report-worker/fs/write?path=%2Fvar%2Ftmp%2Fsalesforce-worker%2Fconfig%2Fsalesforce.json&mode=0600&mkdirParents=true"
   ```

   `salesforce.json`:

   ```json
   {
     "loginUrl": "https://your-domain.my.salesforce.com",
     "clientId": "<consumer key>",
     "clientSecret": "<consumer secret>"
   }
   ```

   Optional keys: `apiVersion` (default `62.0`) and `eventName` (default `Sprites_Job_Event__e`).

5. Choose the user that runs the trigger. By default it is the Automated Process user. That user must make callouts with the Named Credential `Sprites`, and the handler runs as that user. Set a `PlatformEventSubscriberConfig` for `SpritesJobEventTrigger` with a user that has access to the Named Credential and the permission set **Sprites Job User**.
6. If the sprite has a network policy, allow your Salesforce domain.
7. Schedule the sweeper (Anonymous Apex):

   ```apex
   SpritesWorkerSweeper.schedule('Sprites worker sweeper');
   ```

Send a job:

```apex
Id trackingId = SpritesWorkerJob.startWithEvents(spec);
```

The spec is the same as for `start`. `pollMinutes × maxPolls` is the time limit of the job. The method returns the `Sprites_Job__c` record. Its `Status__c` is Queued, Submitted, Completing, Succeeded, or Failed. `Message__c` holds the failure text.

A job ID can be used again after its job ended. While a job with the same ID runs, `startWithEvents` throws `SpritesException`.

## Run the Forecast Example

1. Set up the Named Credential `Sprites`. See the root [README](../../README.md).
2. Deploy `force-app`. The static resource `SpritesForecastScript` deploys with it.
3. Run this in Anonymous Apex:

```apex
Id asyncJobId = SpritesPipelineForecastExample.run('001XXXXXXXXXXXXXXX', 200000);
```

To use a worker sprite, install the forecast task one time. Then each run sends only the CSV file:

```apex
SpritesPipelineForecastExample.installWorker('forecast-worker');
Id asyncJobId = SpritesPipelineForecastExample.runOnWorker('001XXXXXXXXXXXXXXX', 200000, 'forecast-worker');
```

After the job ends, the account has a File named `Pipeline forecast`. The file holds JSON: the expected amount, the won amount at p10, p50, and p90, and the totals for each stage. If the job fails, the File is named `Pipeline forecast (failed)` and holds the error.

## Write Your Own Job

Quick job, with a shell command:

```apex
SpritesOffloadSpec spec = new SpritesOffloadSpec(
        'wordcount-1',
        new List<String>{ 'sh', 'count.sh', 'in.txt' },
        'out.txt',
        'SpritesSaveAsFileHandler')
    .withInput('count.sh', Blob.valueOf('wc -w "$1" > out.txt'))
    .withInput('in.txt', Blob.valueOf(longText))
    .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId);
SpritesQuickOffloadJob.start(spec);
```

Background job, on a sprite that you name. The job does not delete a sprite that you name:

```apex
SpritesOffloadSpec spec = new SpritesOffloadSpec(
        'render-42',
        new List<String>{ 'python3', 'render.py' },
        'result/report.pdf',
        'MyReportHandler')
    .withSprite('report-worker')
    .withInput('render.py', script)
    .withPolling(2, 5);
SpritesBackgroundOffloadJob.start(spec);
```

Rules for the spec:

- `jobId`: lowercase letters, digits, and `-`. 1–40 characters. Use a new ID for each job.
- Paths of input and output files are relative to the work folder. They cannot start with `/` or contain `..`. They cannot be the job file names `.done`, `.exit_code`, `.stdout.log`, `.stderr.log`, or `.sprites-runner.sh`.
- `pollMinutes`: 1–10. `maxPolls`: 1 or more.
- The handler class must be public, have a public no-argument constructor, and implement `SpritesOffloadHandler`.
- By default the job creates the sprite `sf-<jobId>` and deletes it at the end. `keepSprite()` keeps it. With `withSprite(name)`, the job uses your sprite, never deletes it, and deletes only the work folder.
- If the sprite exists, the job deletes the old work folder of the same job ID before the upload.
- The forecast example limits deals times simulations to 500,000,000 (about 30 seconds of work).

Write a handler:

```apex
public with sharing class MyReportHandler implements SpritesOffloadHandler {
    public void onComplete(SpritesOffloadSpec spec, Blob output) {
        // Save the output. DML is allowed here.
    }
    public void onFailure(SpritesOffloadSpec spec, String message) {
        // Log the error. The message holds the exit code and the end of stderr.
    }
}
```

## Limits and Risks

- **Chain depth.** Developer Edition and scratch orgs allow a Queueable chain depth of 5. There, the background job can do only about 4 polls. Set `withPolling` to match. If the enqueue fails, the finalizer cleans up and reports the error. Other orgs have no fixed depth limit.
- **Callout time.** The quick job does all its callouts in one transaction. The total callout time is 120 s. The command callout has a timeout of 80 s, so time stays for the read and the cleanup. Use the background job for longer work.
- **Output size.** The job reads the output file into the heap. The async heap limit is 12 MB. Keep the output small, or write it to an external store from the sprite.
- **Services stay.** The Sprites API has no operation to delete a service. On a sprite that you keep, the job stops the service. The stopped service stays on the sprite.
- **Secrets.** Do not put secrets in the command or in the context. The queued job stores the spec. The exec URL and the service definition show the command. Store secrets on the sprite, or use a Sprites connector.
- **Handler class.** The job makes the handler from its class name. Do not let users set `handlerClass`.
- **Idle sprites.** The examples assume that a sprite does not suspend while a service runs, and that the service starts again when the sprite wakes.
- **File owner.** The file system API creates the job folder `jobs/<id>`. If the service uses another Linux user and is not root, the task cannot write its output there. This case is not tested.
- **Worker updates.** `SpritesWorker.install` restarts a running worker. Jobs that run at that time fail.
- **Salesforce credential on the sprite.** With events, the sprite holds a client secret. Give the integration user only the permission set Sprites Worker Publisher. Then a stolen secret can only publish job events, and a false event cannot change a result. Rotate the secret in the app if a sprite is lost.
- **Event volume.** Each job publishes one event and uses one result Queueable. Check the Platform Event and async Apex allocations of your org. The trigger takes 20 events in one run, and sets a checkpoint for the rest.
- **Handlers in event mode.** The handler runs as the trigger user (step 5 of the setup). It can make callouts before its own DML. It can enqueue one Queueable.
- **Secret on the worker.** Tasks run as the same Linux user as the worker, so a task can read the settings file. Install only tasks that you trust. The worker refuses a settings file that other users can read, and a link.
- **Tests.** Apex tests cannot chain Queueables. The tests read the next job from `chainedForTest`. The worker script has Python tests in `tests/worker`.

## Remove the Examples

The examples deploy with `force-app`. To leave them out, add this line to `.forceignore`:

```text
force-app/examples/**
```

The decision records are [ADR 0005](../../docs/adr/0005-workload-offload.md), [ADR 0006](../../docs/adr/0006-worker-sprite.md), and [ADR 0007](../../docs/adr/0007-platform-events.md).
