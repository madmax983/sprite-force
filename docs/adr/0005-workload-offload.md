# ADR 0005: Workload Offload Examples

Status: Accepted. Date: 2026-12-09.

## Context

Users want to send heavy work from Salesforce to a sprite. Apex has these limits:

- A transaction can do callouts for 120 s in total. One callout can wait 120 s at most.
- Apex cannot wait between callouts.
- Apex does not allow a callout after uncommitted DML.
- An async transaction has a heap of 12 MB.

`execCommand` waits until the command ends. A service runs without a connection. The Sprites API has no operation to delete a service.

## Decision

- Put the examples in `force-app/examples`. They deploy and test with the package. Users can remove them with `.forceignore`.
- Give two jobs:
  - `SpritesQuickOffloadJob`: one Queueable. It uses `execCommand` with an 80 s timeout. For work of less than about 80 s.
  - `SpritesBackgroundOffloadJob`: a Queueable chain. It starts the command as a service. It polls with `AsyncOptions.MinimumQueueableDelayInMinutes`.
- Poll for a marker file (`.done`), not the service status. The service status does not give the exit code. A runner script writes `.exit_code` and then `.done`. The runner exits at once if `.done` exists, so a restart after the end does not run the command again. A restart during the command runs it again.
- Put all job files in `/tmp/salesforce-jobs/<jobId>`. Reject absolute paths, `..`, and the job file names in the spec. Delete an old job folder before the upload.
- Clean up before the handler. The handler can then do DML. A cleanup error does not hide the result. It goes into the failure message.
- Delete the sprite by default (one sprite for each job). Never delete a sprite that the user names. Then stop the service and delete the work folder.
- Treat retryable API errors and callout errors during a poll as temporary. Poll again until `maxPolls`. Other errors end the job.
- Attach a `System.Finalizer` to each Queueable. If the job stops with an error that it cannot catch (limits, handler error, failed enqueue), the finalizer cleans up and calls `onFailure`.
- Call the handler by class name (`Type.forName`). The queued job can then store the spec.
- In tests, add the next job to a `@TestVisible` list. Apex tests cannot chain Queueables.

## Consequences

- Long work does not hold a transaction. Each poll uses a few callouts.
- The poll count is limited by the chain depth of the org (5 in Developer Edition and scratch orgs).
- A stopped service stays on a kept sprite.
- The job reads the output into the heap. Large outputs need another store.
