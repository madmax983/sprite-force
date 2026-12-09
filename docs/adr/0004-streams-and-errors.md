# ADR 0004: Streams and Errors

Status: Accepted. Date: 2026-12-09.

## Context

Some operations return NDJSON with status 200. An `error` event in the stream means that the operation failed. Error bodies have many shapes.

## Decision

- Status not in 200–299: throw `SpritesApiException`. The parser reads all known error shapes. The parser never throws.
- Action streams (checkpoint create and restore, exec kill, service create, start, stop, restart): throw `SpritesStreamException` on an `error` event. The exception keeps all events.
- Read streams (service logs): return all events. Do not throw.
- Ignore `keepalive` events and blank lines.
- No automatic retry. Apex cannot wait between callouts. The exception gives `retryable` and `retryAfterSeconds`. The caller can retry in a Queueable job.

## Consequences

- No silent failure in a 200 stream.
- The caller controls the retry policy.
