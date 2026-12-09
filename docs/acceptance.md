# Acceptance Criteria Evidence

This file maps each acceptance criterion (AC) in [planning.md](planning.md) to its evidence.

Status values:

- **Met**: the code and a test exist, and a static gate checks them.
- **Met (static)**: the code and a test exist. The test runs only in an org. See [Open Items](#open-items).
- **Partial**: a part of the AC needs an action outside this repository.

## Gates

| Gate | Command | Result | Log |
| --- | --- | --- | --- |
| Prettier, apex-ls, PMD, worker tests | `bash scripts/static-check.sh` | Pass. 0 issues. | [23-green-events-review.txt](evidence/23-green-events-review.txt) |
| Operation trace | `python3 scripts/trace-operations.py` | 52 operations, 0 errors. | [operations.md](operations.md) |
| Apex tests and coverage | CI job `org-tests` | Not run. The secret `SF_AUTH_URL` does not exist. | — |

The RED logs show the gates failing before each change: [01](evidence/01-red-core.txt), [03](evidence/03-red-resources.txt), [05](evidence/05-red-review.txt), [07](evidence/07-review-runtime.txt), [08](evidence/08-review-round2.txt). The GREEN logs show the gates passing after the change: [02](evidence/02-green-core.txt), [04](evidence/04-green-all.txt), [06](evidence/06-green-review.txt), [07](evidence/07-review-runtime.txt), [08](evidence/08-review-round2.txt).

## Matrix

| AC | Criterion | Status | Evidence |
| --- | --- | --- | --- |
| AC-01 | All 52 spec operations | Met | [operations.md](operations.md) maps each `operationId` to one Apex method and one test. The trace fails if an operation, method, or test is missing. CI runs the trace and fails on drift (`.github/workflows/ci.yml:24`). |
| AC-02 | Default Named Credential `callout:Sprites` | Met (static) | `SpritesConfig.cls:7`. Tests: `SpritesConfigTest.defaultConfigUsesNamedCredential`, `SpritesClientTest.defaultClientUsesNamedCredential`, `SpritesHttpTest.namedCredentialSendsNoAuthorizationHeader`. |
| AC-03 | Bearer header. `toString()` hides the token. | Met (static) | `SpritesConfig.cls:42`, `SpritesConfig.cls:104`. Tests: `SpritesConfigTest.bearerTokenSetsAuthorizationHeader`, `toStringHidesToken`, `bearerTokenWithNamedCredentialIsRejected`; `SpritesHttpTest.sendBuildsHttpRequest`. |
| AC-04 | Reject a blank base URL and a timeout outside 1–120000 ms | Met (static) | `SpritesConfig.cls:26`, `SpritesConfig.cls:60`. Tests: `SpritesConfigTest.blankBaseUrlIsRejected`, `timeoutBoundaries`, `blankTokenIsRejected`. |
| AC-05 | Encode path and query. Repeat query keys for lists. | Met (static) | `SpritesRequest.cls:37` (path), `SpritesRequest.cls:73` (repeated keys), `SpritesRequest.cls:176` (encoding). Tests: `SpritesRequestTest.buildsPathWithEncodedParams`, `buildsQueryInOrderAndSkipsNull`, `dotSegmentPathParamIsRejected`; `SpritesExecApiTest.execCommandSendsQueryAndDecodesOutput` (repeated `cmd` and `env`). |
| AC-06 | Validate arguments before the callout | Met (static) | `SpritesValidator.cls:10`. Each area has a `...Validates` test. These tests install no mock, or assert `mock.requests.size() == 0` (`SpritesPolicyApiTest.setPoliciesValidate`). A callout without a mock fails, so a missing check fails the test. |
| AC-07 | `SpritesApiException` fields | Met (static) | `SpritesApiException.cls:44`. Tests: `SpritesApiExceptionTest.parsesMessageError`, `parsesErrorEnvelope`, `parsesRateLimit`, `requestIdFromHeader`, `plainTextUsesRetryAfterHeader`, `explicitRetryableFalseWins`; `SpritesHttpTest.non2xxThrowsApiException`. |
| AC-08 | Parse all error shapes. Never throw. | Met (static) | `SpritesApiException.cls:94`. One test for each shape: `parsesMessageError`, `parsesErrorEnvelope`, `parsesProblem`, `titleIsFallbackText`, `parsesRateLimit`, `creationRateLimitErrorGivesCodeAndRetry`, `concurrentLimitErrorGivesCode`, `spriteStartErrorGivesCode`, `parsesFsError`, `parsesChangesetError`, `parsesErrorList`, `singleWordErrorIsNotCode`, `invalidJsonIsTreatedAsText`, `jsonStringBodyIsMessage`, `emptyBodyUsesStatus`. Bad input: `hugeRetryAfterHeaderIsIgnored`, `badFieldKeepsOtherFields`, `badRetryAfterHeaderIsIgnored`, `longTextIsTruncatedInMessage`. |
| AC-09 | Models map all spec fields and keep `raw` | Met (static) | The OpenAPI review compared each response schema with each model. It found 2 missing fields. Both are now mapped: `SpriteList.nextPageToken` and `ServiceStartResult.name`. Tests: `SpritesSpriteApiTest.listSpritesSendsQueryAndMapsPage`, `SpritesServiceApiTest.createServiceAlreadyRunning`, and the `...MapsAllFields` and `...Maps...` tests in each area. Two fields stay unmapped. `SpriteListResponse.data` and `org` repeat mapped values, and `raw` keeps them. |
| AC-10 | Tolerant date parse | Met (static) | `SpritesJson.cls:276`. Tests: `SpritesJsonTest.parseDatetimeVariants` (0–9 fraction digits, `Z`, `z`, offsets, space), `parseDatetimeBadInputReturnsNull`, `getDatetimeReadsMap`. |
| AC-11 | NDJSON skips blank lines and `keepalive` | Met (static) | `SpritesJson.cls:48`. Tests: `SpritesJsonTest.parseNdjsonSkipsBlankAndKeepalive`, `parseNdjsonHandlesCrLfAndNoFinalNewline`, `parseNdjsonReadsManyLines`, `parseNdjsonRejectsBadLine`, `parseNdjsonRejectsLineThatIsNotObject`. |
| AC-12 | Action streams throw. Log reads do not throw. | Met (static) | `SpritesHttp.cls:102`, `SpritesHttp.cls:122`. Tests: `SpritesHttpTest.actionStreamThrowsOnErrorEvent`, `readStreamReturnsErrorEvents`; `SpritesCheckpointApiTest.createCheckpointErrorEventThrows`; `SpritesExecApiTest.killExecSessionErrorThrows`; `SpritesServiceApiTest.createServiceErrorEventThrows`, `getServiceLogsKeepsErrorEvents`. |
| AC-13 | Exec decode: exit code, split, raw body | Met (static) | `SpritesExecModels.cls` `ExecResult`. [ADR 0003](adr/0003-exec-output-decoding.md). Tests: `SpritesExecApiTest.execCommandSendsQueryAndDecodesOutput`, `decodeNonZeroExit`, `decodeHighExitCode`, `decodeMissingExitFrame`, `decodeEmptyBody`, `decodeInterleavedFrames`, `decodeIgnoresOddAlignedMarkers`, `decodeUnknownFrameTypeThrows`, `decodeInvalidUtf8GivesNullText`. The runtime review ran the decoder logic in Python on each test input. It also compared the old and new decoder on 200,000 random inputs. The results were equal. |
| AC-14 | File `Blob` read and write. `Range` header. | Met (static) | `SpritesFileSystemApi.cls:22`, `:42`, `:53`. Tests: `SpritesFileSystemApiTest.readFileReturnsBlob`, `readFileRangeSendsHeader`, `writeFileSendsBlob`. |
| AC-15 | `listAllSprites` page and callout limits | Met (static) | `SpritesSpriteApi.cls:40`. Tests: `SpritesSpriteApiTest.listAllSpritesFollowsTokens`, `listAllSpritesStopsAtPageLimit`, `listAllSpritesStopsAtCalloutLimit`, `listAllSpritesStopsWhenTokenMissing`, `listAllSpritesValidatesPageLimit`. |
| AC-16 | `createService` `alreadyRunning` or events | Met (static) | `SpritesServiceApi.cls:49`. Tests: `SpritesServiceApiTest.createServiceAlreadyRunning`, `createServiceStreamsStart`, `createServiceContentTypeWithCharset`, `createServiceReadsNdjsonWithJsonContentType`, `createServiceSingleEventWithJsonContentType`. |
| AC-17 | Each public method has a test that asserts the method, path, query, and body | Met | `scripts/trace-operations.py` checks the mapped test of each operation. The test must call the method and assert `getMethod()` with the spec verb and `getEndpoint()` (path and query). If the spec has a JSON body, the test must assert the body. If the spec has a binary body, the test must assert `getBodyAsBlob()`. The first run of this check found 20 tests without a method assertion ([05-red-review.txt](evidence/05-red-review.txt)). All 20 are fixed. Query-only `GET` and `DELETE` operations assert an empty body. |
| AC-18 | Happy, edge, and error test for each area | Met (static) | See [Area Coverage](#area-coverage). |
| AC-19 | apex-ls 0, PMD 0, Prettier passes | Met | [08-review-round2.txt](evidence/08-review-round2.txt). CI job `static` (`.github/workflows/ci.yml:9`) passes on the pull request. |
| AC-20 | CI static checks and org tests with a 90% gate | Partial | The static job runs and passes. The org job (`.github/workflows/ci.yml:32`) deploys, runs `RunLocalTests`, and fails below 90% coverage (`scripts/check-coverage.js`). The job skips all steps because the repository has no `SF_AUTH_URL` secret. To close this item, add the secret. |
| AC-21 | Docs in ASD-STE100 | Met | README, CLAUDE.md, ADRs, planning, and doc comments. A review agent checked the style. All its findings are fixed except item 14. See [Review Findings Not Fixed](#review-findings-not-fixed). |
| AC-22 | `SpritesHttpMock` for subscribers | Met (static) | `SpritesHttpMock.cls:6` (`@IsTest public`). The README section "Test Your Code" shows how to use it. Each API test uses it. |
| AC-23 | Request models hide secrets in `toString()` | Met (static) | `SpritesConnectorModels.cls:200`, `:254`, `:306`, `:532`; `SpritesExecModels.cls:81`; `SpritesServiceModels.cls:111`, `:194`. Tests: `SpritesConnectorApiTest.createApiKeyConnector`, `createCustomApiConnector`, `testCustomApiConnectorAllFields`, `completeOAuthConnector`; `SpritesExecApiTest.execRequestToStringHidesSecrets`; `SpritesServiceApiTest.serviceModelsToStringHideEnv`. |
| AC-24 | Quick offload example | Met (static) | `SpritesQuickOffloadJob`, `SpritesOffloadSpec`, `SpritesOffloadSteps`, `SpritesSaveAsFileHandler` in `force-app/examples/classes`. Tests: `SpritesQuickOffloadJobTest` (happy path with all 6 requests asserted, non-zero exit, named sprite kept, API error with cleanup warning, spec check), `SpritesOffloadSpecTest` (named sprite is kept, reserved names, paths, polling), `SpritesSaveAsFileHandlerTest`, `SpritesOffloadFinalizerTest` (cleanup and `onFailure` after an uncaught error). RED and GREEN logs: [09](evidence/09-red-examples.txt), [10](evidence/10-green-examples.txt), [11](evidence/11-red-examples-review.txt), [12](evidence/12-green-examples-review.txt). |
| AC-25 | Background offload example and forecast | Met (static) | `SpritesBackgroundOffloadJob`, `SpritesPipelineForecastExample`, static resource `SpritesForecastScript`. Tests: `SpritesBackgroundOffloadJobTest` (submit with old folder delete, service already runs, not done, real enqueue with delay, done, exit code, stderr tail with `Range`, timeout, failed service, retryable and callout errors, other errors not retried, kept sprite), `SpritesPipelineForecastExampleTest` (CSV, arguments, no pipeline, bad count, work size limit). The Python script ran locally with 200000 simulations. Design: [ADR 0005](adr/0005-workload-offload.md). |
| AC-26 | Worker sprite setup and worker script | Met | Worker: static resource `SpritesWorkerScript`. Python tests `tests/worker/test_worker.py` (26 tests: success, failure with stderr, unknown task, path traversal, bad job file, bad file name, new line in a name, temporary file, timeout, deadline, expired job, background children on timeout and on exit, restart that stops old tasks, duplicate job ID, parallel limit, prune and prune errors, old job folders, error in one loop step, start error, folder modes, missing job folder, usage). They run in the static gate. An end-to-end run of the worker process with the forecast task passed, and SIGTERM marked the running job as failed. Setup: `SpritesWorker`. Tests: `SpritesWorkerTest` (install with all requests asserted, including `chmod`; restart of a running worker; stop and create after a 409; argument checks; task names; status). Design: [ADR 0006](adr/0006-worker-sprite.md). |
| AC-27 | Worker job | Met (static) | `SpritesWorkerJob`. Tests: `SpritesWorkerJobTest` (submit with all 6 requests and the deadline asserted, worker not running, no result yet, success, failure, rejected job, last poll that takes back the inbox file, retryable error, real enqueue, spec checks, job folder, timeout). Forecast: `SpritesPipelineForecastExampleTest.installWorkerInstallsTheForecastTask`, `runOnWorkerSendsOnlyTheCsvAndStartsAWorkerJob`. RED and GREEN logs: [13](evidence/13-red-worker.txt), [14](evidence/14-green-worker.txt), [15](evidence/15-red-worker-review.txt), [16](evidence/16-green-worker-review.txt). |
| AC-28 | Worker publishes Platform Events | Met | Static resource `SpritesWorkerScript` (`SalesforcePublisher`, `outbox/`, `publish_events`). Python tests `tests/worker/test_events.py` (31 tests against a local HTTP server: token form and event request, API version and event name, no `notify`, failed and rejected jobs, bad `notify`, HTTP 500 with backoff and retry, HTTP 401 with a new token, token reuse, missing settings, http URL refused, missing keys, restart that publishes the failure, restart that keeps a written result, no secret or token in the log, outbox prune, file mode `600` at start and after start, redirect not followed, only HTTP 201, bad HTTP answer, one shared pause, 4xx delays one event, 20 events for each pass, event body from the file name, backoff reset for a new job, settings retry time, settings that others can read, settings link, config folder `700`, user info and port in URLs, token with control characters). RED and GREEN logs: [17](evidence/17-red-worker-events.txt), [19](evidence/19-green-events.txt), [20](evidence/20-red-worker-events-review.txt), [21](evidence/21-green-worker-events-review.txt). Design: [ADR 0007](adr/0007-platform-events.md). |
| AC-29 | Job record, event trigger, result step | Met (static) | Metadata: `Sprites_Job__c`, `Sprites_Job_Event__e`, trigger `SpritesJobEventTrigger`, permission sets `Sprites_Job_User` and `Sprites_Worker_Publisher`. Apex: `SpritesWorkerJob.startWithEvents`, `SpritesWorkerProtocol`, `SpritesJobRecords`, `SpritesJobEvents`, `SpritesWorkerResultJob`, `SpritesOffloadSpec.toMap` and `fromMap`. Tests: `SpritesWorkerJobEventsTest` (record before the enqueue, running job ID refused, ended record used again, submit with `notify` and all 7 requests, the record deadline equals the job file deadline, a later status stays, missing settings fail and withdraw, job not queued skipped), `SpritesJobEventsTest` (claim, unknown and ended jobs ignored, one step for each job, 20 events for each run, retry count, published event through the trigger), `SpritesWorkerResultJobTest` (success with all 4 requests, failure, no result before and after the deadline, temporary error that renews the claim, last retry, old claim key, handler error to the finalizer, handler with a callout, bad spec, real chain with delay, own key for each job, at most 20 steps), `SpritesOffloadSpecTest` (map round trip). RED and GREEN logs: [18](evidence/18-red-events-apex.txt), [19](evidence/19-green-events.txt), [22](evidence/22-red-events-apex-review.txt), [23](evidence/23-green-events-review.txt). |
| AC-30 | Sweeper and finalizers | Met (static) | `SpritesWorkerSweeper`, `SpritesWorkerResultFinalizer`, `SpritesOffloadFinalizer` with a tracking record. Tests: `SpritesWorkerSweeperTest` (late waiting jobs, grace time, stuck Completing jobs, ended jobs, hourly schedule, execute), `SpritesWorkerResultFinalizerTest` (withdraw, Failed, and `onFailure`; another step owns the job; success; bad spec), `SpritesOffloadFinalizerTest` (withdraw and Failed while waiting; no change when a result step owns the job). |

## Area Coverage

| Area | Happy path | Edge case | Error path |
| --- | --- | --- | --- |
| Sprites | `createSpriteSendsBodyAndMapsResponse` | `listAllSpritesStopsWhenTokenMissing` | `getSpriteNotFoundThrows` |
| Checkpoints | `createCheckpointParsesEvents` | `listCheckpointsNullIsEmpty` | `createCheckpointErrorEventThrows` |
| Exec | `execCommandSendsQueryAndDecodesOutput` | `decodeIgnoresOddAlignedMarkers` | `killExecSessionErrorThrows` |
| Files | `readFileReturnsBlob` | `listDirectoryNullEntries` | `fsErrorIsParsed` |
| Policies | `setNetworkPolicyPostsRules` | `resourcesPolicyWithoutMemorySendsEmptyObject` | `setNetworkPolicyApiErrorThrows` |
| Services | `createServiceStreamsStart` | `createServiceReadsNdjsonWithJsonContentType` | `createServiceErrorEventThrows` |
| Usage | `getUsageSendsQueryAndMaps` | `getSpriteUsageIgnoresGroupBy` | `getUsageRateLimitThrows` |
| Connectors | `listConnectorsMapsAllFields` | `updateCustomApiConnectorAllowsPartial` | `getConnectorNotFoundThrows` |
| Core | `SpritesHttpTest.sendBuildsHttpRequest` | `SpritesJsonTest.numberGettersRejectOverflow` | `SpritesHttpTest.calloutFailureHidesQuery` |

## Review

Four agents reviewed the code in round 1. They looked at Apex runtime behavior, OpenAPI conformance, security and platform limits, and STE100 docs with test quality. A fifth agent reviewed the fix diff in round 2. It found no blocking defect. It found 6 small items. Four are fixed: the callout error no longer chains the cause, a single-word `error` is not an error code, an update with an access policy throws, and the trace checks binary bodies. One is recorded in [ADR 0002](adr/0002-authentication.md). One is not fixed (see below). The review stops at round 2.

The fixes are in commits `f7587ab`, `12fcbb2`, and the round 2 commit. The commit messages list each fix.

### Review Findings Not Fixed

| Finding | Reason |
| --- | --- |
| Add the `page_size` alias of `max_results`, and the `timeout` alias of `duration`. | The spec marks these as aliases. They add no function. |
| Stream `list_sprites` as NDJSON (`SpriteStreamEvent`). | This is a second response format of an operation that is already supported. Apex reads a stream only after it ends, so a stream gives no benefit. |
| Make `SpritesConfig.getAuthorizationHeader()` private. | `SpritesHttp` must read it. Apex has no package-private access. The config now rejects a token with a Named Credential, and the README tells users to use the Named Credential. |
| Return null for an optional field that is not a number. | Strict parse finds API changes early. `raw` keeps each value. The error parser reads its numeric fields leniently. |
| Set a shorter timeout for each `listAllSprites` page. | The README now states the 120 s total callout time for each transaction. |
| Use `inherited sharing`. | The classes run no SOQL and no DML. The sharing mode has no effect. |
| Remove short doc comments such as "Makes the API." and use only multi-line ApexDoc blocks. | The project rule requires a doc comment on each public API. A reformat changes about 300 comments and adds no information. |
| Use Long for `uid` and `gid` in file owner results. | Linux user IDs above 2147483647 are rare. A value out of range throws a clear `SpritesException`. `raw` keeps the value. |
| Decode exec frames by length. | The spec does not document the frame format. [ADR 0003](adr/0003-exec-output-decoding.md) records the limit. `getRawOutput()` always gives the full body. |

## Open Items

Apex tests did not run, because this repository has no org. The runtime review found no test that it expects to fail. These Apex behaviors need an org run to confirm:

- `HttpRequest.setMethod('PATCH')` works (`updateConnectorAccessPolicy`).
- `JSON.deserializeUntyped` accepts top-level scalars such as `"oops"` and `null`.
- `JSON.deserializeUntyped` gives Long for large integers. The number getters depend on this.
- `HttpRequest.getBody()` gives `''` after `setBody('')`.
- `Assert.areEqual` compares the bytes of two Blobs.
- `Blob.toString()` throws for bytes that are not valid UTF-8.
- A mock receives the `callout:Sprites` endpoint even when the Named Credential does not exist.
- The exec decode heap use is about 6 times the body size. The README states a safe output size.

These example behaviors also need an org run:

- A static variable that a test sets is visible in the Queueable that `Test.stopTest()` runs (`chainedForTest`).
- `System.enqueueJob(job, AsyncOptions)` with a delay works in a chained job and in a test.
- A finalizer can make callouts, and a test class can implement `FinalizerContext`.
- A sprite does not suspend while a service runs.
- Which Linux users the file system API and a service use. `chmod 777` covers the queue folders. A non-root service with another user than the API cannot write into `jobs/<id>`.
- The service PUT returns 409 when the service runs another command.
- A test can query the static resource `SpritesWorkerScript`.

These Platform Event behaviors also need an org run:

- `Test.getEventBus().deliver()` runs `SpritesJobEventTrigger`, and the trigger can enqueue a Queueable.
- `Type.forName('SpritesWorkerResultJobTest.FailingHandler')` finds an inner class of a test class.
- A callout after `SELECT ... FOR UPDATE` in the same transaction (the handler of `SpritesWorkerResultJob`).
- `FOR UPDATE` together with `WITH SYSTEM_MODE` and `WITH USER_MODE`.
- The client credentials token answer has `instance_url`, and the REST API accepts the event from the integration user.
- The setup steps in the README (app, permission sets, `PlatformEventSubscriberConfig`) on a real org.

To run the tests, add the repository secret `SF_AUTH_URL` (a Dev Hub SFDX auth URL). Then run CI again.
