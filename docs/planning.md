# Planning: Sprites API Client for Apex

Source: `https://api.sprites.dev/openapi.json` (OpenAPI 3.1, version `2026-01-09`).
Scope: 52 operations in 8 areas.

## 1. Brainstorming

Goal: list all possible functions and qualities. Do not judge yet.

- Typed request and response classes for each schema.
- One client object with one accessor for each API area.
- Authenticate with a Named Credential. For scripts and tests, authenticate with a bearer token.
- Encode the path and the query in one location.
- Repeated query parameters (`cmd`, `env`, `labels`).
- One exception type for API errors. Parse all error shapes (`MessageError`, `Error`, `Problem`, rate limit, start error, `FsError`, plain text).
- Expose `retryable` and `retry_after_seconds` to the caller.
- NDJSON stream parsing for checkpoints, services, kill, and sprite list.
- Decode the binary exec output into stdout, stderr, and exit code.
- Raw file read and write with `Blob`.
- Page helper for `listSprites`.
- Keep the raw JSON map on each model for new fields.
- A test mock that records each request and returns queued responses.
- Static checks: semantic compile (apex-ls), PMD, Prettier.
- CI: static checks on each push. Org tests when an org secret exists.

## 2. Reverse Brainstorming

Question: "How can we make this client fail?" Each answer gives a control.

| Way to fail | Control |
| --- | --- |
| Put the token in code or in debug logs. | Named Credential is the default. `SpritesConfig.toString()` and request models hide secrets. |
| Send a blank sprite name. The URL becomes `/v1/sprites/`, and the call lists sprites. | Validate all path parameters. Throw `SpritesException` before the callout. |
| A name with `/` or `?` changes the URL. | Encode each path segment. |
| Ignore an `error` event in a 200 stream. The caller thinks the checkpoint is created. | Action streams throw `SpritesStreamException` on an `error` event. |
| Ignore a non-JSON error body. The parser fails and hides the real error. | Error parse never throws. Plain text becomes the message. |
| Use a reserved word (`limit`) as a field. Deploy fails. | Map JSON keys manually. Use camelCase Apex names. |
| Parse a date format that Apex does not know. All calls fail. | Tolerant date parse. Return `null` on failure. Keep the raw value. |
| Loop on pages with no stop. Hit the 100 callout limit. | `listAllSprites` stops at a page limit. It checks `Limits.getCallouts()`. |
| Read stdout as stderr, because HTTP chunk borders are lost. | Exit code comes from the fixed 2-byte tail. Raw output is always available. Document the limit. |
| Convert invalid UTF-8 to `String`. Runtime error. | `getStdout()` uses a safe convert. Binary users read `getRawOutput()`. |
| Retry with no delay. Use all callouts. | No automatic retry. Expose retry data on the exception. |
| Send a JSON body with `DELETE`. Some stacks drop it. | Use query parameters for `DELETE /fs/delete`. |
| Change a test mock that no test checks. | Each test asserts the method, path, query, and body that the client sends. |

## 3. Six Thinking Hats

**White (facts).**
- 52 operations. 105 schemas.
- The API authenticates with a bearer token.
- Some `GET` operations show a JSON body in the spec. The server reads them as query parameters.
- Stream responses use `application/x-ndjson`. Apex reads the full body after the stream ends.
- Apex limits: 100 callouts, 120 s timeout, 6 MB sync body, 12 MB async body.
- HTTP exec frames: `0x01` stdout, `0x02` stderr, `0x03 <code>` exit. Frames have no length field. Source: sprites-js `execFileHTTP`.
- This container has no Salesforce org. Local checks are static only.

**Red (feelings).**
- Developers want `client.sprites().createSprite(...)` and no JSON maps.
- A failure that is silent is the worst result.

**Black (risks).**
- Tests cannot run here. Logic errors can stay hidden until CI runs in an org.
- Exec output decoding is a heuristic.
- The spec can change. New enum values must not break parsing.

**Yellow (benefits).**
- One transport class gives one location for auth, errors, and limits.
- Typed models give compile-time checks in the subscriber org.
- The mock lets subscribers test their own code.

**Green (ideas).**
- `raw` map on each model gives access to new fields.
- `SpritesExecModels.ExecResult.isSuccess()` for short scripts.
- Builder methods on requests (`withLabels`, `withEnv`).

**Blue (process).**
1. Write tests first (RED). Run apex-ls: missing types prove RED.
2. Write the minimum code (GREEN). apex-ls must show zero errors.
3. Refactor. Run Prettier, PMD, and apex-ls again.
4. Review with agents from different angles. Fix each valid finding. Record each finding that you do not fix, and the reason.
5. Map each AC to evidence.

## 4. Design

```mermaid
flowchart LR
    Caller --> Client[SpritesClient]
    Client --> SA[SpritesSpriteApi]
    Client --> CA[SpritesCheckpointApi]
    Client --> EA[SpritesExecApi]
    Client --> FA[SpritesFileSystemApi]
    Client --> PA[SpritesPolicyApi]
    Client --> SVA[SpritesServiceApi]
    Client --> UA[SpritesUsageApi]
    Client --> CNA[SpritesConnectorApi]
    SA & CA & EA & FA & PA & SVA & UA & CNA --> Http[SpritesHttp]
    Http --> Cfg[SpritesConfig]
    Http --> Json[SpritesJson]
    Http -->|non-2xx| Ex[SpritesApiException]
    Http --> Callout((Http.send))
```

ADRs: [0001 structure](adr/0001-client-structure.md), [0002 auth](adr/0002-authentication.md), [0003 exec decode](adr/0003-exec-output-decoding.md), [0004 streams and errors](adr/0004-streams-and-errors.md), [0005 workload offload](adr/0005-workload-offload.md), [0006 worker sprite](adr/0006-worker-sprite.md), [0007 Platform Events](adr/0007-platform-events.md).

## 5. Acceptance Criteria

| ID | Criterion |
| --- | --- |
| AC-01 | The client supports all 52 operations in the spec. |
| AC-02 | The default config uses the Named Credential `callout:Sprites`. |
| AC-03 | A config with a token sends `Authorization: Bearer <token>`. `toString()` does not show the token. |
| AC-04 | The config rejects a blank base URL and a timeout out of the range 1–120000 ms. |
| AC-05 | The client encodes path segments and query values. It sends repeated query keys for lists. |
| AC-06 | The client validates required arguments before the callout. It throws `SpritesException`. |
| AC-07 | A non-2xx response throws `SpritesApiException` with status, code, message, `retryable`, `retryAfterSeconds`, request ID, and raw body. |
| AC-08 | The error parser reads `MessageError`, `Error`, `Problem`, rate limit, start error, `FsError`, `ChangesetError`, and plain text. It never throws. |
| AC-09 | Response models map all spec fields. Each model keeps the `raw` map. |
| AC-10 | Date parse accepts ISO 8601 with 0–9 fraction digits and `Z` or offset. It returns `null` on bad input. |
| AC-11 | NDJSON parse skips blank lines and `keepalive` events. |
| AC-12 | Action streams throw `SpritesStreamException` on an `error` event. Log reads do not throw. |
| AC-13 | Exec decode returns the exit code from the last 2 bytes. It splits stdout and stderr. It keeps the raw body. |
| AC-14 | File read returns a `Blob`. File write sends a `Blob` with `application/octet-stream`. Range read sends a `Range` header. |
| AC-15 | `listAllSprites` follows continuation tokens. It stops at a page limit and before the callout limit. |
| AC-16 | `createService` returns `alreadyRunning = true` for a JSON response, and events for NDJSON. |
| AC-17 | Each public method has a test that asserts the HTTP method, path, query, and body. |
| AC-18 | Tests cover a happy path, an edge case, and an error path for each area. |
| AC-19 | apex-ls reports zero errors. PMD reports zero high-priority issues. Prettier check passes. |
| AC-20 | CI runs static checks. CI runs org tests with a coverage gate (90 %) when the secret `SF_AUTH_URL` exists. |
| AC-21 | Docs use ASD-STE100 style: README, CLAUDE.md, ADRs, and short doc comments on public APIs. |
| AC-22 | A test mock (`SpritesHttpMock`) is available to subscribers. |
| AC-23 | Request models that hold secrets (API key, tokens, OAuth code) hide them in `toString()`. |
| AC-24 | Example: a quick offload job uploads inputs, runs a command with `exec`, reads the output, cleans up, and calls a handler. |
| AC-25 | Example: a background offload job starts a service, polls for a marker file, handles exit codes, timeouts, and temporary errors, cleans up, and calls a handler. A full example forecasts the pipeline of an account. |
| AC-26 | Example: a worker script runs as a service on a sprite. It takes jobs from a folder queue, runs only installed tasks, stops a task after its timeout, and writes a result. `SpritesWorker` installs or updates it. |
| AC-27 | Example: `SpritesWorkerJob` sends a job to the worker, polls for the result, reads the output, cleans up, and calls a handler. The forecast example can run on a worker. |
| AC-28 | Example: the worker publishes `Sprites_Job_Event__e` when a job with `"notify": "event"` ends. It gets a token with the OAuth client credentials flow, keeps failed events in an outbox and tries again with a backoff, refreshes an expired token, and never logs the secret or the token. |
| AC-29 | Example: `SpritesWorkerJob.startWithEvents` saves a `Sprites_Job__c` record and sends the job without polling. The event trigger claims the job. `SpritesWorkerResultJob` reads the result file as the source of truth, cleans up, and calls the handler. A false or early event does not end a job. A failed handler fails only its job. |
| AC-30 | Example: `SpritesWorkerSweeper` ends jobs that got no event, and starts result steps that stopped. A finalizer marks the record Failed when the submit step stops with an error that it cannot catch. |

## 6. Test Strategy

- Unit tests use `SpritesHttpMock`. The mock records each `HttpRequest`.
- Each test asserts the request and the parsed result.
- Static gate in this container: apex-ls semantic check, PMD, Prettier.
- Runtime gate: CI job in a scratch org or a sandbox. It needs `SF_AUTH_URL`.
