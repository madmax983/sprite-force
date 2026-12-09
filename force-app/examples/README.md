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
| `SpritesPipelineForecastExample` | Full example. Runs a Monte Carlo forecast of the open opportunities of an account. |
| `SpritesForecastScript` | Static resource. The Python script for the forecast. It uses only the standard library. |

## Choose a Job

| | Quick job | Background job |
| --- | --- | --- |
| Run time | Less than about 80 seconds | Minutes or hours (`pollMinutes` × `maxPolls`) |
| API | `execCommand` | `createService`, then `listFiles` to poll |
| Apex jobs | 1 | 1 + one for each poll |
| Limit | The 120 s total callout time for each transaction | The depth of the Queueable chain in your org |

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

## Run the Forecast Example

1. Set up the Named Credential `Sprites`. See the root [README](../../README.md).
2. Deploy `force-app`. The static resource `SpritesForecastScript` deploys with it.
3. Run this in Anonymous Apex:

```apex
Id jobId = SpritesPipelineForecastExample.run('001XXXXXXXXXXXXXXX', 200000);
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
- **Idle sprites.** The examples assume that a sprite does not suspend while a service runs.
- **Tests.** Apex tests cannot chain Queueables. The background job tests read the next job from `SpritesBackgroundOffloadJob.chainedForTest`.

## Remove the Examples

The examples deploy with `force-app`. To leave them out, add this line to `.forceignore`:

```text
force-app/examples/**
```

The decision record is [ADR 0005](../../docs/adr/0005-workload-offload.md).
