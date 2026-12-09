# ADR 0002: Authentication

Status: Accepted. Date: 2026-12-09.

## Context

The API uses a bearer token. Salesforce stores secrets safely in Named Credentials and External Credentials.

## Decision

- Default base URL: `callout:Sprites`. The Named Credential adds the `Authorization` header.
- `SpritesConfig.withBearerToken(token)` is an option for a direct URL. Use it only with a secret that the org protects.
- `SpritesConfig.toString()` hides the token.
- The package includes a Remote Site Setting for `https://api.sprites.dev`. The direct URL mode needs it.
- The README gives the steps to make the Named Credential. The package does not deploy it, because each org sets its own principal and permission set.

## Consequences

- No secret is in the source code.
- An admin must do the Named Credential setup one time.
