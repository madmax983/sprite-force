# sprite-force

Apex client for the [Sprites API](https://api.sprites.dev/openapi.json) (Fly.io sprites). API version `2026-01-09`.

The client supports all 52 operations of the API. See [docs/operations.md](docs/operations.md).

## Contents

| Class | Purpose |
| --- | --- |
| `SpritesClient` | Entry point. One accessor for each API area. |
| `SpritesConfig` | Base URL, token, and timeout. |
| `SpritesSpriteApi` | List, get, create, update, and delete sprites. |
| `SpritesCheckpointApi` | Create, list, get, and restore checkpoints. |
| `SpritesExecApi` | Run commands. List and kill exec sessions. |
| `SpritesFileSystemApi` | Read, write, list, delete, rename, copy, chmod, and chown. |
| `SpritesPolicyApi` | Network, privileges, and resources policies. |
| `SpritesServiceApi` | Create, start, stop, restart, and read logs of services. |
| `SpritesUsageApi` | Organization and sprite usage. |
| `SpritesConnectorApi` | API-key, custom API, provisioned, and OAuth connectors. |
| `Sprites*Models` | Request and response models. |
| `SpritesApiException` | Error for a status that is not 2xx. |
| `SpritesStreamException` | Error for an `error` event in a 200 stream. |
| `SpritesException` | Base error. Bad arguments and callout failures. |
| `SpritesHttpMock` | Test mock for your own tests. |

## Install

Deploy the `force-app` folder:

```bash
sf project deploy start --target-org <your-org>
```

## Set Up Authentication

The default base URL is the Named Credential `callout:Sprites`. Do these steps one time.

1. Get an organization token from the Fly.io dashboard.
2. In Setup, open **Named Credentials**. Open the **External Credentials** tab. Click **New**.
   - Label and name: `Sprites`.
   - Authentication protocol: **Custom**.
3. In the external credential, add a **Principal**.
   - Name: `SpritesToken`. Identity type: **Named Principal**.
   - Add the authentication parameter `Token`. Set the value to the organization token.
4. In the external credential, add a **Custom Header**.
   - Name: `Authorization`.
   - Value: `{!'Bearer ' & $Credential.Sprites.Token}`.
5. Open the **Named Credentials** tab. Click **New**.
   - Label and name: `Sprites`. URL: `https://api.sprites.dev`.
   - External credential: `Sprites`.
   - Clear **Generate Authorization Header**.
6. Give users access. In a permission set, open **External Credential Principal Access**. Add `Sprites - SpritesToken`.

### Direct URL Mode

Use this mode only for scripts and tests. Do not put a token in code.

```apex
SpritesConfig config = new SpritesConfig('https://api.sprites.dev').withBearerToken(token);
SpritesClient client = new SpritesClient(config);
```

The package includes the Remote Site Setting `Sprites_API` for this mode. It is not active. To use this mode, activate it in Setup.

Do not set a token with the default Named Credential URL. The config rejects this. The Named Credential sends the token.

## Use the Client

```apex
SpritesClient client = new SpritesClient();

// Create a sprite.
SpritesSpriteModels.Sprite sprite = client.sprites()
    .createSprite(new SpritesSpriteModels.CreateSpriteRequest('my-sprite')
        .withLabels(new List<String>{ 'demo' }));

// Run a command.
SpritesExecModels.ExecResult result = client.exec()
    .execCommand('my-sprite', new SpritesExecModels.ExecRequest(new List<String>{ 'ls', '-la' }));
System.debug(result.getExitCode() + ': ' + result.getStdout());

// Write and read a file.
client.files().writeFile('my-sprite',
    new SpritesFileSystemModels.WriteFileRequest('hello.txt', Blob.valueOf('hi')));
Blob content = client.files().readFile('my-sprite', 'hello.txt');

// Make a checkpoint.
SpritesCheckpointModels.CheckpointResult cp = client.checkpoints().createCheckpoint('my-sprite', 'before deploy');

// Allow only GitHub.
client.policies().setNetworkPolicy('my-sprite', new SpritesPolicyModels.NetworkPolicy()
    .addRule(SpritesPolicyModels.allowRule('*.github.com')));

// List all sprites. Stop after 5 pages.
List<SpritesSpriteModels.Sprite> all = client.sprites().listAllSprites(null, 5);
```

## Handle Errors

```apex
try {
    client.sprites().getSprite('missing');
} catch (SpritesApiException e) {
    // e.statusCode, e.errorCode, e.requestId, e.retryAfterSeconds, e.isRetryable(), e.responseBody
} catch (SpritesStreamException e) {
    // e.events, e.errorCode
} catch (SpritesException e) {
    // Bad argument, bad response, or callout failure.
}
```

The client does not retry. Apex cannot wait between callouts. To retry, use a Queueable job. Use `isRetryable()` to decide if you retry. Use `retryAfterSeconds` to set the delay.

## Limits

- An Apex transaction can make 100 callouts. Each operation uses one callout.
- The total callout time in one transaction is 120 s. One long command uses time that later callouts need.
- The maximum response size is 6 MB (synchronous) or 12 MB (asynchronous).
- The exec decoder uses about 6 times the output size on the heap. Keep exec output below about 1 MB (synchronous) or 2 MB (asynchronous). The decode runs at the first getter call. `getRawOutput()` does not decode.
- `execCommand` sends `env`, `dir`, and `path` in the URL. Debug logs and server logs can show the URL. Do not send secrets in `env`. The client removes the query from callout error messages.
- Apex reads a stream only after it ends. Use a short `duration` for service operations.
- `execCommand` splits stdout and stderr by frame bytes. Output bytes `0x01` and `0x02` can split incorrectly. Use `getRawOutput()` for binary data. See [ADR 0003](docs/adr/0003-exec-output-decoding.md).
- Each model keeps the full JSON in `raw`. Use it for fields that the model does not have.

## Examples

[force-app/examples](force-app/examples/README.md) shows how to send heavy work to a sprite. A quick job runs a command with `exec`. A background job starts a service and polls until it ends. A worker job sends jobs to a service that stays on a sprite and runs only the tasks that you installed. A full example runs a Monte Carlo forecast of the pipeline of an account. The examples deploy with `force-app`. You can leave them out with `.forceignore`.

## Test Your Code

```apex
@IsTest
static void myTest() {
    SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"id":"spr_1","name":"a"}');
    Test.startTest();
    SpritesSpriteModels.Sprite s = SpritesHttpMock.client().sprites().getSprite('a');
    Test.stopTest();
    Assert.areEqual('GET', mock.lastRequest().getMethod());
}
```

## Develop

To run the static checks, install Java 17 or later, Node 18 or later, and Maven. Then run these commands:

```bash
npm ci
```

```bash
npm run check
```

The check runs Prettier, the apex-ls semantic check, PMD, and the Python tests of the worker script. It needs Python 3.9 or later.

To make the operation trace, run this command:

```bash
python3 scripts/trace-operations.py
```

CI runs the static gates on each push. CI runs the Apex tests in a scratch org when the repository secret `SF_AUTH_URL` (a Dev Hub SFDX auth URL) exists. The minimum Apex test coverage is 90%.

## Documents

- [Planning and acceptance criteria](docs/planning.md)
- [Acceptance criteria evidence](docs/acceptance.md)
- [ADRs](docs/adr/)
- [Offload examples](force-app/examples/README.md)
- [Operation trace](docs/operations.md)

## License

See [LICENSE](LICENSE).
