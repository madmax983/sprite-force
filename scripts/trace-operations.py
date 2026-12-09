#!/usr/bin/env python3
"""Checks that each spec operation has an Apex method and a test. Writes docs/operations.md.

The test of each operation must call the method, assert the HTTP method, and assert the endpoint.
If the operation has a request body, the test must also assert the body.
For GET and DELETE, the server reads the body fields from the query, so the test must assert an empty body.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLASSES = ROOT / "force-app/main/default/classes"
SPEC = ROOT / "docs/spec/openapi-2026-01-09.json"

# operationId -> (Apex class, method, test class, test method)
MAP = {
    "list_sprites": ("SpritesSpriteApi", "listSprites", "SpritesSpriteApiTest", "listSpritesSendsQueryAndMapsPage"),
    "create_sprite": ("SpritesSpriteApi", "createSprite", "SpritesSpriteApiTest", "createSpriteSendsBodyAndMapsResponse"),
    "get_sprite": ("SpritesSpriteApi", "getSprite", "SpritesSpriteApiTest", "getSpriteMapsMinimalResponse"),
    "update_sprite": ("SpritesSpriteApi", "updateSprite", "SpritesSpriteApiTest", "updateSpriteSendsPut"),
    "delete_sprite": ("SpritesSpriteApi", "deleteSprite", "SpritesSpriteApiTest", "deleteSpriteSendsDelete"),
    "create_checkpoint": ("SpritesCheckpointApi", "createCheckpoint", "SpritesCheckpointApiTest", "createCheckpointParsesEvents"),
    "list_checkpoints": ("SpritesCheckpointApi", "listCheckpoints", "SpritesCheckpointApiTest", "listCheckpointsSendsFlagsAndMaps"),
    "get_checkpoint": ("SpritesCheckpointApi", "getCheckpoint", "SpritesCheckpointApiTest", "getCheckpointMapsHistory"),
    "restore_checkpoint": ("SpritesCheckpointApi", "restoreCheckpoint", "SpritesCheckpointApiTest", "restoreCheckpointPosts"),
    "list_exec_sessions": ("SpritesExecApi", "listExecSessions", "SpritesExecApiTest", "listExecSessionsMaps"),
    "exec_command": ("SpritesExecApi", "execCommand", "SpritesExecApiTest", "execCommandSendsStdinAndPath"),
    "kill_exec_session": ("SpritesExecApi", "killExecSession", "SpritesExecApiTest", "killExecSessionSendsSignal"),
    "change_file_mode": ("SpritesFileSystemApi", "changeMode", "SpritesFileSystemApiTest", "changeModePostsJson"),
    "change_file_owner": ("SpritesFileSystemApi", "changeOwner", "SpritesFileSystemApiTest", "changeOwnerPostsJson"),
    "copy_file": ("SpritesFileSystemApi", "copyFile", "SpritesFileSystemApiTest", "copyFilePostsJson"),
    "delete_file": ("SpritesFileSystemApi", "deleteFile", "SpritesFileSystemApiTest", "deleteFileUsesQuery"),
    "list_directory": ("SpritesFileSystemApi", "listDirectory", "SpritesFileSystemApiTest", "listDirectoryMapsEntries"),
    "read_file": ("SpritesFileSystemApi", "readFile", "SpritesFileSystemApiTest", "readFileReturnsBlob"),
    "rename_file": ("SpritesFileSystemApi", "renameFile", "SpritesFileSystemApiTest", "renameFilePostsJson"),
    "write_file": ("SpritesFileSystemApi", "writeFile", "SpritesFileSystemApiTest", "writeFileSendsBlob"),
    "get_network_policy": ("SpritesPolicyApi", "getNetworkPolicy", "SpritesPolicyApiTest", "getNetworkPolicyMapsRules"),
    "set_network_policy": ("SpritesPolicyApi", "setNetworkPolicy", "SpritesPolicyApiTest", "setNetworkPolicyPostsRules"),
    "get_privileges_policy": ("SpritesPolicyApi", "getPrivilegesPolicy", "SpritesPolicyApiTest", "privilegesPolicyRoundTrip"),
    "set_privileges_policy": ("SpritesPolicyApi", "setPrivilegesPolicy", "SpritesPolicyApiTest", "privilegesPolicyRoundTrip"),
    "delete_privileges_policy": ("SpritesPolicyApi", "deletePrivilegesPolicy", "SpritesPolicyApiTest", "privilegesPolicyRoundTrip"),
    "get_resources_policy": ("SpritesPolicyApi", "getResourcesPolicy", "SpritesPolicyApiTest", "resourcesPolicyRoundTrip"),
    "set_resources_policy": ("SpritesPolicyApi", "setResourcesPolicy", "SpritesPolicyApiTest", "resourcesPolicyRoundTrip"),
    "delete_resources_policy": ("SpritesPolicyApi", "deleteResourcesPolicy", "SpritesPolicyApiTest", "resourcesPolicyRoundTrip"),
    "list_services": ("SpritesServiceApi", "listServices", "SpritesServiceApiTest", "listServicesMapsState"),
    "get_service": ("SpritesServiceApi", "getService", "SpritesServiceApiTest", "getServiceWithoutState"),
    "create_service": ("SpritesServiceApi", "createService", "SpritesServiceApiTest", "createServiceStreamsStart"),
    "get_service_logs": ("SpritesServiceApi", "getServiceLogs", "SpritesServiceApiTest", "getServiceLogsKeepsErrorEvents"),
    "start_service": ("SpritesServiceApi", "startService", "SpritesServiceApiTest", "startStopRestart"),
    "stop_service": ("SpritesServiceApi", "stopService", "SpritesServiceApiTest", "startStopRestart"),
    "restart_service": ("SpritesServiceApi", "restartService", "SpritesServiceApiTest", "startStopRestart"),
    "get_usage": ("SpritesUsageApi", "getUsage", "SpritesUsageApiTest", "getUsageSendsQueryAndMaps"),
    "list_usage_sprites": ("SpritesUsageApi", "listUsageSprites", "SpritesUsageApiTest", "listUsageSprites"),
    "get_sprite_usage": ("SpritesUsageApi", "getSpriteUsage", "SpritesUsageApiTest", "getSpriteUsageIgnoresGroupBy"),
    "list_connectors": ("SpritesConnectorApi", "listConnectors", "SpritesConnectorApiTest", "listConnectorsMapsAllFields"),
    "create_api_key_connector": ("SpritesConnectorApi", "createApiKeyConnector", "SpritesConnectorApiTest", "createApiKeyConnector"),
    "create_custom_api_connector": ("SpritesConnectorApi", "createCustomApiConnector", "SpritesConnectorApiTest", "createCustomApiConnector"),
    "test_custom_api_connector": ("SpritesConnectorApi", "testCustomApiConnector", "SpritesConnectorApiTest", "testCustomApiConnector"),
    "update_custom_api_connector": ("SpritesConnectorApi", "updateCustomApiConnector", "SpritesConnectorApiTest", "updateCustomApiConnectorAllowsPartial"),
    "provision_connector": ("SpritesConnectorApi", "provisionConnector", "SpritesConnectorApiTest", "provisionConnector"),
    "delete_connector": ("SpritesConnectorApi", "deleteConnector", "SpritesConnectorApiTest", "getAndDeleteConnector"),
    "get_connector": ("SpritesConnectorApi", "getConnector", "SpritesConnectorApiTest", "getAndDeleteConnector"),
    "update_connector": ("SpritesConnectorApi", "updateConnectorAccessPolicy", "SpritesConnectorApiTest", "updateAndReplaceAccessPolicy"),
    "put_connector": ("SpritesConnectorApi", "replaceConnectorAccessPolicy", "SpritesConnectorApiTest", "updateAndReplaceAccessPolicy"),
    "get_connector_balance": ("SpritesConnectorApi", "getConnectorBalance", "SpritesConnectorApiTest", "getConnectorBalance"),
    "get_connector_usage": ("SpritesConnectorApi", "getConnectorUsage", "SpritesConnectorApiTest", "getConnectorUsage"),
    "authorize_oauth_connector": ("SpritesConnectorApi", "authorizeOAuthConnector", "SpritesConnectorApiTest", "authorizeOAuthConnector"),
    "complete_oauth_connector": ("SpritesConnectorApi", "completeOAuthConnector", "SpritesConnectorApiTest", "completeOAuthConnector"),
}


def has_method(cls: str, method: str, test: bool) -> bool:
    text = (CLASSES / f"{cls}.cls").read_text()
    if test:
        return re.search(rf"@IsTest\s+static void {method}\(", text) is not None
    return re.search(rf"public [\w.<>, ]+ {method}\(", text) is not None


def test_body(cls: str, method: str) -> str:
    text = (CLASSES / f"{cls}.cls").read_text()
    match = re.search(rf"@IsTest\s+static void {method}\(", text)
    if match is None:
        return ""
    rest = text[match.end() :]
    end = re.search(r"@IsTest|\n    (?:private |public )?static ", rest)
    return rest[: end.start() if end else len(rest)]


def check_test(op_id: str, verb: str, method: str, tcls: str, tmethod: str, body_type) -> list:
    has_body = body_type is not None
    body = test_body(tcls, tmethod)
    if not body:
        return []
    errors = []
    if f".{method}(" not in body:
        errors.append(f"test {tcls}.{tmethod} does not call {method} for {op_id}")
    if not re.search(rf"Assert\.areEqual\(\s*'{verb}',[^;]*getMethod\(\)", body):
        errors.append(f"test {tcls}.{tmethod} does not assert HTTP method {verb} for {op_id}")
    if not re.search(r"Assert\.areEqual\([^;]*getEndpoint\(\)", body):
        errors.append(f"test {tcls}.{tmethod} does not assert the endpoint for {op_id}")
    if has_body and verb in ("GET", "DELETE"):
        # The server reads these values from the query. The test must assert an empty body.
        if not re.search(r"String\.isBlank\([^;]*getBody\(\)\)", body):
            errors.append(f"test {tcls}.{tmethod} does not assert an empty body for {op_id}")
    elif body_type == "application/octet-stream":
        if not re.search(r"Assert\.areEqual\([^;]*getBodyAsBlob\(\)", body):
            errors.append(f"test {tcls}.{tmethod} does not assert the binary body for {op_id}")
    elif has_body and not re.search(r"lastJsonBody\(\)|getBodyAsBlob\(\)|Assert\.areEqual\([^;]*getBody\(\)", body):
        errors.append(f"test {tcls}.{tmethod} does not assert the request body for {op_id}")
    return errors


def main() -> int:
    spec = json.loads(SPEC.read_text())
    ops = []
    for path, item in spec["paths"].items():
        for verb, op in item.items():
            if verb in ("get", "post", "put", "delete", "patch"):
                content = op.get("requestBody", {}).get("content")
                body_type = next(iter(content), None) if content else None
                ops.append((op["operationId"], verb.upper(), path, body_type))
    errors = []
    rows = ["| # | operationId | HTTP | Apex method | Test |", "| --- | --- | --- | --- | --- |"]
    for i, (op_id, verb, path, body_type) in enumerate(ops, 1):
        if op_id not in MAP:
            errors.append(f"no mapping: {op_id}")
            continue
        cls, method, tcls, tmethod = MAP[op_id]
        if not has_method(cls, method, False):
            errors.append(f"missing method {cls}.{method} for {op_id}")
        if not has_method(tcls, tmethod, True):
            errors.append(f"missing test {tcls}.{tmethod} for {op_id}")
        errors += check_test(op_id, verb, method, tcls, tmethod, body_type)
        rows.append(f"| {i} | `{op_id}` | `{verb} {path}` | `{cls}.{method}` | `{tcls}.{tmethod}` |")
    extra = set(MAP) - {o[0] for o in ops}
    errors += [f"mapping for unknown operation: {e}" for e in sorted(extra)]
    out = ROOT / "docs/operations.md"
    out.write_text(
        "# Operation Trace\n\n"
        "Generated by `scripts/trace-operations.py`. Do not edit by hand.\n\n"
        f"Spec operations: {len(ops)}. Mapped: {len(ops) - len([e for e in errors if e.startswith('no mapping')])}.\n\n"
        + "\n".join(rows)
        + "\n"
    )
    for e in errors:
        print("ERROR:", e)
    print(f"{len(ops)} operations, {len(errors)} errors")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
