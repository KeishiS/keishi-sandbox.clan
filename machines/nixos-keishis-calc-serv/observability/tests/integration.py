"""Disposable VM checks; all credentials and telemetry below are synthetic."""

import base64
import json
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


def auth(user, password):
    return "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode()


INGEST = auth("ingest", "test-only-observability-ingest-password")
ADMIN = auth("admin", "test-only-observability-admin-password")


def request(port, path, data=None, credential=None, content_type="application/json"):
    headers = {"Content-Type": content_type}
    if credential:
        headers["Authorization"] = credential
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data, headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            return response.status, response.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode()


def grafana(path, data=None):
    status, body = request(3000, path, data, ADMIN)
    assert status == 200, (status, body)
    return json.loads(body)


def query(expression):
    status, body = request(9428, "/select/logsql/query",
                           urllib.parse.urlencode({"query": expression}).encode(),
                           INGEST, "application/x-www-form-urlencoded")
    assert status == 200, (status, body, expression)
    return [json.loads(line) for line in body.splitlines()]


def varint(number):
    result = bytearray()
    while number > 127:
        result.append((number & 127) | 128)
        number >>= 7
    result.append(number)
    return bytes(result)


def field(number, value):
    if isinstance(value, str):
        value = value.encode()
    return varint(number * 8 + 2) + varint(len(value)) + value


def protobuf(events):
    records = b""
    for attributes, body in events:
        record = varint(9) + struct.pack("<Q", time.time_ns())
        if body is not None:
            record += field(5, field(1, body))
        for key, value in attributes.items():
            record += field(6, field(1, key) + field(2, field(1, str(value))))
        records += field(2, record)
    return field(1, field(2, records))


def endpoint(agent):
    return "/insert/opentelemetry/v1/logs?" + urllib.parse.urlencode({
        "_stream_fields": "agent,host",
        "extra_fields": f"agent={agent},host=test-host",
    })


def expression(panel, agent=".*", host=".*", session=".*"):
    return (panel["targets"][0]["expr"].replace("$agent", agent)
            .replace("${host:doublequote}", json.dumps(host))
            .replace("${session:doublequote}", json.dumps(session)))


for attempt in range(60):
    try:
        if request(3000, "/api/health")[0] == 200:
            break
    except urllib.error.URLError:
        pass
    time.sleep(1)
else:
    raise AssertionError("Grafana did not become ready")

assert request(3000, "/api/datasources")[0] == 401
for credential in [None, auth("ingest", "incorrect-password")]:
    assert request(9428, endpoint("codex"), protobuf([]), credential,
                   "application/x-protobuf")[0] == 401
    assert request(9428, "/select/logsql/query?query=*", credential=credential)[0] == 401

if "--verify-existing" not in sys.argv:
    common = {"conversation.id": "codex-session", "agent": "wrong", "host": "wrong"}
    codex = [
        ({**common, "event.name": "codex.user_prompt", "prompt": "[REDACTED]"}, None),
        ({**common, "event.name": "codex.tool_decision", "call_id": "shell-call",
          "decision": "approved", "tool_name": "exec_command"}, None),
        ({**common, "event.name": "codex.tool_result", "call_id": "shell-call",
          "tool_namespace": "functions", "tool_name": "exec_command",
          "arguments": json.dumps({"cmd": "printf fixture"}), "success": "true",
          "output": "fixture output; Process exited with code 2\nsecond-line detail marker",
          "detail_marker": "extra-attribute-preserved", "output_truncated": "true"}, None),
        ({**common, "event.name": "codex.tool_result", "call_id": "wrapper-call",
          "tool_namespace": "functions", "tool_name": "exec", "success": "true",
          "arguments": "text(await tools.exec_command({cmd: 'printf fixture'}));",
          "output": "wrapper output"}, None),
        ({**common, "event.name": "codex.agent_response", "turn_id": "test-turn",
          "response": "fixture response", "response_truncated": "false"}, None),
        ({**common, "event.name": "codex.sse_event", "event_kind": "response.completed",
          "input_token_count": "10", "output_token_count": "5"}, None),
        ({**common, "event.name": "codex.websocket_request", "success": "false"}, None),
        ({}, "runtime metrics reset skipped: fixture"),
    ]
    claude = [
        ({"event.name": "tool_result", "session.id": "claude-session", "tool_name": "Bash",
          "tool_use_id": "claude-call", "request_id": "claude-request", "success": "true",
          "tool_parameters": json.dumps({"full_command": "printf claude"})}, "claude_code.tool_result"),
        ({"event.name": "assistant_response", "session.id": "claude-session",
          "request_id": "claude-request", "response": "claude response"}, "claude_code.assistant_response"),
    ]
    for agent, events in [("codex", codex), ("claude-code", claude)]:
        status, body = request(9428, endpoint(agent), protobuf(events), INGEST, "application/x-protobuf")
        assert status == 200, (status, body)
    assert request(9428, "/internal/force_flush", b"", INGEST)[0] == 200

raw = query("*")
assert len(raw) == 10, raw
assert all(row["host"] == "test-host" for row in raw)
assert any(row.get("conversation.id") == "codex-session" for row in raw)
assert all("category" not in row for row in raw), "Display enrichment must not change stored records"

dashboard_info = grafana("/api/dashboards/uid/agent-activity")
assert dashboard_info["meta"]["provisioned"]
dashboard = dashboard_info["dashboard"]
assert len(grafana("/api/search?query=Agent%20activity")) == 1
datasource = grafana("/api/datasources/uid/victorialogs")
assert datasource["readOnly"] and datasource["secureJsonFields"]["basicAuthPassword"]
assert grafana("/api/datasources/uid/victorialogs/health")["status"] == "OK"
activity, detail = dashboard["panels"]
rows = query(expression(activity))
assert len(rows) == 10, rows
shell = next(row for row in rows if row.get("command") == "printf fixture")
assert shell["session"] == "codex-session" and shell["invocation"] == "shell-call"
assert shell["result"] == "true" and shell["output_truncated"] == "true"
assert shell["tool"] == "functions.exec_command" and shell["is_wrapper"] == "false"
assert next(row for row in rows if row.get("invocation") == "wrapper-call")["is_wrapper"] == "true"
assert next(row for row in rows if row.get("summary", "").startswith("runtime metrics"))["category"] == "internal"
assert next(row for row in rows if row.get("event.name") == "codex.sse_event")["category"] == "usage"
assert next(row for row in rows if row.get("command") == "printf claude")["invocation"] == "claude-call"
assert len(query(expression(activity, agent="claude-code"))) == 2
assert len(query(expression(activity, host="nonexistent"))) == 0
assert len(query(expression(activity, session="^codex-session$"))) == 7
details = query(expression(detail))
assert len(details) == 6, details
assert any(row.get("turn_id") == "test-turn" for row in details)
assert any(row.get("request_id") == "claude-request" for row in details)
assert any(row.get("output_truncated") == "true" for row in details)
assert next(row for row in details if row.get("call_id") == "shell-call" and "output" in row)["detail_marker"] == "extra-attribute-preserved"
for row in details:
    original = next(item for item in raw if item["_time"] == row["_time"])
    packed = json.loads(row["_msg"])
    assert all(packed.get(key) == value for key, value in original.items()), (original, packed)

# Query through the signed datasource plugin, not just directly against VictoriaLogs.
for panel in dashboard["panels"]:
    target = {**panel["targets"][0], "expr": expression(panel)}
    result = grafana("/api/ds/query", json.dumps({
        "queries": [target], "from": str(int((time.time() - 3600) * 1000)),
        "to": str(int((time.time() + 10) * 1000)),
    }).encode())["results"]["A"]
    assert not result.get("error"), result
    assert result.get("frames"), result
    assert "fixture response" in json.dumps(result), result

print("PASS: authentication, OTLP, queries, identifiers, truncation, filters, provisioning, datasource")
