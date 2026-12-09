# ADR 0002: Authentication

Status: Accepted. Date: 2026-12-09.

## Context

The API uses a bearer token. Salesforce stores secrets safely in Named Credentials and External Credentials.

## Decision

- Default base URL: `callout:Sprites`. The Named Credential adds the `Authorization` header.
- `SpritesConfig.withBearerToken(token)` is an option for a direct URL. Use it only with a secret that the org protects.
- `SpritesConfig.toString()` hides the token.
- The package includes a Remote Site Setting for `https://api.sprites.dev`. The direct URL mode needs it. The setting is not active. An admin activates it only for the direct URL mode.
- `withBearerToken` rejects a `callout:` base URL. This stops two `Authorization` headers. It also blocks a Named Credential that gives only the URL while code gives the token. That setup keeps the token in code or in data, so the client does not support it.
- Callout error messages hide the query. The client does not chain the `CalloutException`, because its message can hold the full endpoint.
- The README gives the steps to make the Named Credential. The package does not deploy it, because each org sets its own principal and permission set.

## Consequences

- No secret is in the source code.
- An admin must do the Named Credential setup one time.
