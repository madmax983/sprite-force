# ADR 0003: Exec Output Decoding

Status: Accepted. Date: 2026-12-09.

## Context

`POST /v1/sprites/{name}/exec` returns binary frames:

- `0x01 <data>`: stdout.
- `0x02 <data>`: stderr.
- `0x03 <code>`: exit code. Always the last 2 bytes.

Frames have no length field. The server uses HTTP chunk borders as frame borders (source: sprites-js `execFileHTTP`). Apex gets one `Blob`. The chunk borders are lost.

## Decision

- Exit code: read the last 2 bytes. If byte 1 is `0x03`, byte 2 is the exit code. If not, the exit code is `null`.
- Output split: each `0x01` or `0x02` byte starts a new frame. This is correct for text output, because text does not contain these control bytes.
- `getRawOutput()` always returns the full body.
- `getStdout()` and `getStderr()` return `null` if the bytes are not valid UTF-8.
- An unknown first byte causes `SpritesException`.
- The decode runs at the first call to a getter other than `getRawOutput()`. The decode uses about 6 times the body size on the heap. A caller that needs only the raw bytes does not pay this cost.

## Consequences

- Text output decodes correctly.
- Binary output that contains `0x01` or `0x02` can split incorrectly. Use `getRawOutput()` for binary data.
- A bad frame throws at the getter call, not at the `execCommand` call.
- If the server adds length fields to frames, replace the decoder. The spec does not document the frame format.
