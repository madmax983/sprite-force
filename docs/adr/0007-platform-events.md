# ADR 0007: Push Results with Platform Events

Status: Accepted. Date: 2026-12-09. Changes the last point of [ADR 0006](0006-worker-sprite.md).

## Context

The worker job (ADR 0006) polls for the result. Each poll is a Queueable job and a callout. The result comes up to `pollMinutes` late. Many jobs mean many Apex jobs that only wait. Users want the worker to tell Salesforce when a job ends.

The worker can call Salesforce only with a Salesforce credential on the sprite. Salesforce tokens expire, so a static token does not work. The Sprites custom API connector injects only a static token.

## Options

| Option | For | Against |
| --- | --- | --- |
| Keep polling | No credential on the sprite. | Delay. One Apex job for each poll. |
| The worker updates records with the REST API | One call. | The worker needs write access to data. A bug or a stolen secret can change records. |
| The worker publishes a Platform Event (chosen) | The event is only a signal. The integration user needs only create access on one event. Salesforce does the rest with its own code. | A credential on the sprite. Event allocations. A lost event needs a sweeper. |
| Change Data Capture or Pub/Sub API | — | The worker must still write something. Pub/Sub needs gRPC, which the standard library does not have. |

Reverse brainstorming (how can this fail?): a lost event, a false event, an event before the submit step saves its status, a crash between the result and the event, a handler that throws, a result step that stops at a limit, a secret in a debug log, a flood of events in one trigger run. Each point has an answer below.

## Decision

- The worker publishes `Sprites_Job_Event__e` (`Job_Id__c`, `Status__c`) with the REST API. It gets a token with the OAuth client credentials flow. It uses only the Python standard library.
- The admin writes the settings file `config/salesforce.json` with the Sprites API, not through Apex. Anonymous Apex code goes to the debug log. The worker sets the file mode to `600`. It never logs the secret or the token.
- The event is only a signal. Salesforce reads `done/<id>.json` from the sprite as the source of truth. A false event cannot end a job with a false result. An event for an unknown or ended job does nothing.
- A job asks for an event with `"notify": "event"` in the job file. Jobs without it work as before.
- The worker writes the result, then `outbox/<id>.json`, then publishes. A failed publish stays in the outbox. The worker tries again with a backoff of 5 s to 10 minutes. After a restart, it keeps a result that the job wrote, and publishes it. Delivery is at least once.
- Publishing runs in the main loop of the worker, so it must stay short: a 10 s timeout for each request, at most 20 events in one pass, and one shared pause when the settings, the network, or Salesforce fail. A 4xx answer delays only its event.
- The worker does not follow redirects (a redirect can send the token to another host). It accepts only HTTP 201 for an event. It builds the event from the file name and a known status, not from the file content.
- The worker refuses a settings file that is a link or that other users can read. It sets the config folder to 700. Tasks run as the worker user, so a task can read the secret: install only trusted tasks.
- `Sprites_Job__c` holds the state: Queued, Submitted, Completing, Succeeded, Failed. `startWithEvents` inserts it in user mode before the enqueue, so an event always finds it. The later steps run in system mode, because the trigger runs as the Automated Process user.
- The submit step saves Submitted only if the status is still Queued. A fast event can come first.
- The trigger locks the waiting jobs (`FOR UPDATE`), sets Completing with a new random claim key, and enqueues one `SpritesWorkerResultJob` for each job. It takes 20 events in one run, and sets a resume checkpoint for the rest. If it fails, it throws `EventBus.RetryableException`, up to 4 times.
- One job for each result step. Ten handlers in one step would share the heap, the limits, and the one Queueable that a Queueable can enqueue.
- `SpritesWorkerResultJob` makes all callouts first. Then it locks the record and checks the claim key, calls the handler, and saves the status. No DML comes before the handler, so the handler can make callouts. If the handler throws, `SpritesWorkerResultFinalizer` marks the job Failed and calls `onFailure`, as in poll mode.
- A temporary error retries each minute, up to 30 times, and renews the claim time.
- `SpritesWorkerSweeper` runs each hour. It claims waiting jobs 5 minutes after their deadline, and jobs that stay in Completing for 60 minutes, at most 20 in one run. A new claim key stops an old step. With no result after the deadline, the result step takes the job back from the inbox and calls `onFailure`.
- The submit finalizer takes the job file back from the inbox and fails the job only while the job waits for the worker.
- In event mode, `pollMinutes × maxPolls` is the time limit of the job. The poll settings keep their meaning for the deadline.
- The shared protocol steps move to `SpritesWorkerProtocol`. Poll mode and event mode use the same job and result files.

## Consequences

- The result comes seconds after the job ends. No Apex job waits.
- The sprite holds a client secret. The integration user can only publish job events. Rotate the secret if a sprite is lost.
- More setup: an app with the client credentials flow, two permission sets, a `PlatformEventSubscriberConfig`, and a scheduled sweeper.
- Each job uses one event. Check the event allocations of the org.

## Why a Sprite and Not a Function Service

A function service (for example AWS Lambda) can also take work from Salesforce and publish an event. A sprite adds:

- A disk that stays. Tasks, libraries, caches, and models stay between jobs. A job sends only its data.
- Checkpoints. The Sprites API can save the sprite state and restore it. An admin can save a good worker before an update, and restore it after a bad one. These examples do not make checkpoints.
- No time limit for each call. A task can run for hours.
- A full Linux machine: any language or tool, with no build step.

A function service scales better for many short, stateless calls. Choose by the work.
