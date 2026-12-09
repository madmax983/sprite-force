# CLAUDE.md

Apex client for the Sprites API. Source spec: `docs/spec/openapi-2026-01-09.json`.

## Rules

- Write the test first (RED). Then write the minimum code (GREEN). Then refactor.
- Write a test for each public method. The test must assert the HTTP method, URL, query, and body.
- Only `SpritesHttp` calls `Http.send`.
- Map JSON manually (`toMap`, map constructors). Use camelCase for Apex names.
- Do not use reserved words as names: `limit`, `list`, `delete`, `update`, `end`. Apex names ignore case.
- Inner classes cannot have static methods. Put factories in the outer class.
- Validate arguments with `SpritesValidator` before the callout.
- In models that hold secrets, override `toString()`. Do not show the secrets.
- Write comments and docs in ASD-STE100 style: short sentences, active voice, simple words.

## Commands

```bash
npm ci
```

```bash
npm run check
```

```bash
python3 scripts/trace-operations.py
```

`npm run check` runs Prettier, apex-ls, PMD, and the Python tests of the worker script (`tests/worker`). The first run downloads jars to `tools/lib` with Maven.

## Layout

- `force-app/main/default/classes`: Apex classes and tests.
- `force-app/examples`: offload examples. They use only the public client API. They deploy with the package. The Platform Event example adds `objects/`, `triggers/`, and `permissionsets/`.
- `docs/planning.md`: plan and acceptance criteria.
- `docs/acceptance.md`: evidence for each acceptance criterion.
- `docs/adr/`: decisions.
- `docs/evidence/`: RED and GREEN logs of the static gates.
- `scripts/`: static checks, operation trace, coverage gate.
- `tests/worker`: Python tests of the worker script (static resource `SpritesWorkerScript`).
- `tools/`: PMD rules and the Maven file for the check tools.

## Runtime Tests

This repository has no org. CI runs Apex tests in a scratch org when the secret `SF_AUTH_URL` exists.
