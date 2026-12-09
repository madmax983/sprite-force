# ADR 0001: Client Structure

Status: Accepted. Date: 2026-12-09.

## Context

The API has 52 operations in 8 areas. Apex has no namespaces in an unpackaged org. Apex reserves some words (`limit`, `list`, `delete`).

## Decision

- Use the prefix `Sprites` for all classes.
- `SpritesClient` gives one accessor for each area: `sprites()`, `checkpoints()`, `exec()`, `files()`, `policies()`, `services()`, `usage()`, `connectors()`.
- Each area class calls `SpritesHttp`. Only `SpritesHttp` calls `Http.send`.
- Models are inner classes in one class for each area (for example `SpritesSpriteModels.Sprite`).
- Models map JSON keys manually (`fromMap` and `toMap`). Apex names use camelCase. Each response model keeps the `raw` map.
- Method names include the noun (`deleteSprite`, `listCheckpoints`). This prevents conflicts with reserved words.

## Consequences

- This design needs more code than `JSON.deserialize`. Each field has one map line and a test.
- New API fields are available through `raw` before the model changes.
