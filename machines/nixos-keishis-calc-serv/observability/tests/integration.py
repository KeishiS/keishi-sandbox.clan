"""Disposable VM checks; all credentials and telemetry below are synthetic."""

import base64
from datetime import datetime, timedelta, timezone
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
        attributes = dict(attributes)
        timestamp_ns = attributes.pop("_test_timestamp_ns", time.time_ns())
        record = varint(9) + struct.pack("<Q", timestamp_ns)
        if body is not None:
            record += field(5, field(1, body))
        for key, value in attributes.items():
            record += field(6, field(1, key) + field(2, field(1, str(value))))
        records += field(2, record)
    return field(1, field(2, records))


def endpoint(agent, host="test-host"):
    return "/insert/opentelemetry/v1/logs?" + urllib.parse.urlencode({
        "_stream_fields": "agent,host",
        "extra_fields": f"agent={agent},host={host}",
    })


def expression(panel, agent=".*", host=".*", session=".*", scope=".*"):
    return (panel["targets"][0]["expr"].replace("$agent", agent)
            .replace("${host:doublequote}", json.dumps(host))
            .replace("${session:doublequote}", json.dumps(session))
            .replace("${log_scope:doublequote}", json.dumps(scope)))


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
        ({**common, "event.name": "codex.sse_event", "event.kind": "response.completed",
          "input_token_count": "10", "output_token_count": "5"}, None),
        ({**common, "event.name": "codex.websocket_request", "success": "false"}, None),
        ({"scope.name": "codex_otel::events::session_telemetry"},
         "runtime metrics reset skipped: runtime metrics snapshot reader is not enabled"),
        ({"event.name": "codex.unrecognized_event"}, "unknown fixture"),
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

# Minimal, synthetic versions of the supplied records plus unknown-event boundaries.
# event_name is source-location metadata, not the semantic event.name attribute.
classification_cases = [
    ({"event.name": "codex.api_request", "event_name": "event model-provider/src/models_endpoint.rs:427"}, None, "api"),
    ({"event.name": "codex.sse_event", "event.kind": "response.completed", "event_kind": "different"}, None, "usage"),
    ({"event.name": "codex.sse_event", "event.kind": "response.output_text.delta", "event_kind": "response.completed"}, None, "api"),
    ({"event.name": "codex.turn_ttft"}, None, "latency"),
    ({"event.name": "codex.sandbox_outcome", "outcome": "denied"}, None, "rejection"),
    ({"event.name": "codex.sandbox_outcome", "outcome": "unknown"}, None, "other"),
    ({"event.name": "codex.tool_decision", "tool_namespace": "functions", "tool_name": "exec", "decision": "denied"}, None, "rejection"),
    ({"event.name": "codex.websocket_request"}, None, "request"),
    ({"event.name": "codex.websocket_connect"}, None, "api"),
    ({"event.name": "codex.api_request", "endpoint": "/responses"}, None, "request"),
    ({"event.name": "codex.api_request", "endpoint": "/models"}, None, "api"),
    ({"event.name": "api_refusal"}, None, "api"),
    ({"event.name": "codex.future_event", "tool_namespace": "functions", "tool_name": "exec"}, None, "other"),
    ({"event.name": "codex.startup_phase", "startup.phase": "startup_prewarm_total"}, None, "internal"),
    ({"event.name": "codex.conversation_starts"}, None, "internal"),
    ({"scope.name": "codex_otel::auth_storage", "event_name": "event otel/src/auth_storage.rs:101"},
     "credential storage file fallback completed", "internal"),
    ({"scope.name": "codex_otel::metrics::client"}, "flushing OTEL metrics", "internal"),
    ({"event.name": "codex.future_event", "event.kind": "response.completed"}, None, "other"),
    ({"event.name": "codex.websocket_future_event"}, None, "other"),
    ({}, "unrecognized diagnostic", "other"),
    ({"scope.name": "codex_otel::auth_storage"}, "unrecognized auth diagnostic", "other"),
    ({"event_name": "codex.tool_result"}, None, "other"),
    ({"event.name": "internal"}, None, "other"),
    ({"event.name": "usage"}, None, "other"),
    ({"event.name": "codex.future_event", "scope.name": "codex_otel::auth_storage"},
     "credential storage file fallback completed", "other"),
]
classification_cases.extend(
    ({"event.name": "codex.tool_decision", "decision": decision}, None, category)
    for decision, category in [
        ("approved", "approval"), ("approved_for_session", "approval"),
        ("approved_with_amendment", "approval"), ("approved_mcp_policy_amendment", "approval"),
        ("approved_with_network_policy_allow", "approval"), ("accept", "approval"),
        ("denied_with_network_policy_deny", "rejection"), ("reject", "rejection"),
        ("abort", "other"), ("timed_out", "other"), ("unknown", "other"),
    ]
)
if "--verify-existing" not in sys.argv:
    events = [({**attributes, "case_id": str(index)}, body)
              for index, (attributes, body, _) in enumerate(classification_cases)]
    status, body = request(9428, endpoint("codex", "classification-host"), protobuf(events),
                           INGEST, "application/x-protobuf")
    assert status == 200, (status, body)
    assert request(9428, "/internal/force_flush", b"", INGEST)[0] == 200

jst = timezone(timedelta(hours=9))
midnight = datetime.now(jst).replace(hour=0, minute=0, second=0, microsecond=0)
token_events = {name: [] for name in ["codex", "claude-code", "gemini", "local-llm"]}
for seconds, codex_input, claude_input, cache_read, cache_write, gemini_input, local_input in [
    (-1, 100, 10, 7, 3, 300, 50), (1, 200, 20, 8, 2, 400, 60)
]:
    stamp = int((midnight + timedelta(seconds=seconds)).timestamp()) * 1_000_000_000
    for agent, input_count, output_count in [("codex", codex_input, 50 if seconds < 0 else 80),
                                            ("local-llm", local_input, 10 if seconds < 0 else 12)]:
        token_events[agent].append(({"_test_timestamp_ns": stamp, "event.name": "codex.sse_event",
                                     "event.kind": "response.completed", "input_token_count": input_count,
                                     "cached_token_count": input_count - 1, "output_token_count": output_count}, None))
    token_events["claude-code"].append(({"_test_timestamp_ns": stamp, "event.name": "api_request",
                                        "input_tokens": claude_input, "cache_read_tokens": cache_read,
                                        "cache_creation_tokens": cache_write,
                                        "output_tokens": 4 if seconds < 0 else 5}, None))
    token_events["gemini"].append(({"_test_timestamp_ns": stamp, "event.name": "gemini_cli.api_response",
                                   "input_token_count": gemini_input, "cached_content_token_count": 250,
                                   "thoughts_token_count": 99, "output_token_count": 30 if seconds < 0 else 40}, None))
# The daily aggregate must scan beyond the 200-row activity limit.
for index in range(201):
    token_events["codex"].append(({"_test_timestamp_ns": int(midnight.timestamp() - 2) * 1_000_000_000 + index,
                                   "event.name": "codex.sse_event", "event.kind": "response.completed",
                                   "input_token_count": 1, "output_token_count": 2}, None))
token_events["codex"].extend([
    ({"event.name": "codex.sse_event", "event.kind": "response.output_text.delta", "input_token_count": 9999, "output_token_count": 9999}, None),
    ({"event.name": "codex.sse_event", "event.kind": "response.completed", "input_token_count": 9999}, None),
    ({"event.name": "codex.sse_event", "event.kind": "response.completed", "input_token_count": "invalid", "output_token_count": 9999}, None),
])
token_events["claude-code"].append(({"event.name": "api_error", "input_tokens": 9999, "output_tokens": 9999}, None))
token_events["gemini"].append(({"event.name": "gen_ai.client.inference.operation.details",
                               "gen_ai.usage.input_tokens": 9999, "gen_ai.usage.output_tokens": 9999}, None))
token_events["gemini"][0][0]["response_text"] = "gemini response fixture"
token_events["gemini"].append(({"event.name": "gemini_cli.api_request", "input_token_count": 9999,
                               "output_token_count": 9999}, None))
# An old main event must survive even when more than 200 newer supplemental events exist.
token_events["local-llm"].append(({"_test_timestamp_ns": int(midnight.timestamp() - 4) * 1_000_000_000,
                                  "event.name": "codex.user_prompt", "prompt": "old main fixture"}, None))
if "--verify-existing" not in sys.argv:
    for agent, events in token_events.items():
        status, body = request(9428, endpoint(agent, "token-host"), protobuf(events), INGEST, "application/x-protobuf")
        assert status == 200, (status, body)
    assert request(9428, "/internal/force_flush", b"", INGEST)[0] == 200

link_stamp = int(midnight.timestamp() + 2) * 1_000_000_000
link_base = {"event.name": "codex.tool_result", "call_id": "link-call", "tool_namespace": "functions",
             "tool_name": "exec_command", "arguments": 'quotes " & # + / \\ and newline\n',
             "_test_timestamp_ns": link_stamp}
link_events = [
    ({**link_base, "output": "unique-link-fixture"}, None),
    ({**link_base, "output": "unique-link-fixture", "_test_timestamp_ns": link_stamp + 1}, None),
    ({**link_base, "output": "duplicate-link-fixture"}, None),
    ({**link_base, "output": "duplicate-link-fixture"}, None),
]
if "--verify-existing" not in sys.argv:
    status, body = request(9428, endpoint("codex", "link-host"), protobuf(link_events), INGEST, "application/x-protobuf")
    assert status == 200, (status, body)
    assert request(9428, "/internal/force_flush", b"", INGEST)[0] == 200

raw = query("*")
assert len(raw) == 11 + len(classification_cases) + sum(map(len, token_events.values())) + len(link_events), len(raw)
assert {row["host"] for row in raw} == {"test-host", "classification-host", "token-host", "link-host"}
assert any(row.get("conversation.id") == "codex-session" for row in raw)
assert all("category" not in row for row in raw), "Display enrichment must not change stored records"

dashboard_info = grafana("/api/dashboards/uid/agent-activity")
assert dashboard_info["meta"]["provisioned"]
dashboard = dashboard_info["dashboard"]
assert len(grafana("/api/search?query=Agent%20activity")) == 1
datasource = grafana("/api/datasources/uid/victorialogs")
assert datasource["readOnly"] and datasource["secureJsonFields"]["basicAuthPassword"]
assert grafana("/api/datasources/uid/victorialogs/health")["status"] == "OK"
activity, detail, tokens, output_tokens = dashboard["panels"]
rows = query(expression(activity, host="^test-host$"))
assert len(rows) == 11, rows
shell = next(row for row in rows if row.get("command") == "printf fixture")
assert shell["tool"] == "functions.exec_command" and shell["is_wrapper"] == "false"
assert next(row for row in rows if row.get("tool") == "functions.exec")["is_wrapper"] == "true"
assert next(row for row in rows if row.get("summary", "").startswith("runtime metrics"))["category"] == "internal"
assert next(row for row in rows if row.get("event.name") == "codex.sse_event")["category"] == "usage"
assert next(row for row in rows if row.get("event.name") == "codex.unrecognized_event")["category"] == "other"
assert shell["category"] == "tool"
assert next(row for row in rows if row.get("tool") == "functions.exec")["category"] == "orchestration"
assert next(row for row in rows if row.get("event.name") == "codex.tool_decision")["category"] == "approval"
assert next(row for row in rows if row.get("event.name") == "codex.user_prompt")["category"] == "input"
assert next(row for row in rows if row.get("event.name") == "codex.agent_response")["category"] == "response"
assert next(row for row in rows if row.get("command") == "printf claude")["tool"] == "Bash"
major = query(expression(activity, host="^test-host$", scope="main"))
assert len(major) == 8 and all(row["log_group"] == "main" for row in major), major
assert {row["category"] for row in rows if row["log_group"] == "appendix"} == {"usage", "internal", "other"}
assert len(query(expression(activity, agent="claude-code", host="^test-host$"))) == 2
assert len(query(expression(activity, host="nonexistent"))) == 0
assert len(query(expression(activity, session="^codex-session$"))) == 7
for index, (_, _, expected) in enumerate(classification_cases):
    classified = query(f'case_id:="{index}" ' + expression(activity, host="^classification-host$"))
    assert len(classified) == 1 and classified[0]["category"] == expected, (index, expected, classified)
    expected_group = "main" if expected in {"input", "request", "response", "tool", "orchestration", "approval", "rejection"} else "appendix"
    assert classified[0]["log_group"] == expected_group, classified
    if classification_cases[index][0].get("event.name") == "codex.sandbox_outcome" and expected == "rejection":
        original = query(f'case_id:="{index}" ' + expression(detail, host="^classification-host$"))
        assert original[0]["outcome"] == "denied", original
details = query(expression(detail, host="^test-host$"))
assert len(details) == 11, details
assert len(query(expression(detail, host="^test-host$", scope="main"))) == 8
shell_detail = next(row for row in details if row.get("call_id") == "shell-call" and "output" in row)
assert shell_detail["success"] == "true"
assert shell_detail["conversation.id"] == "codex-session" and shell_detail["output_truncated"] == "true"
assert any(row.get("tool_use_id") == "claude-call" for row in details)
assert any(row.get("turn_id") == "test-turn" for row in details)
assert any(row.get("request_id") == "claude-request" for row in details)
assert any(row.get("output_truncated") == "true" for row in details)
assert next(row for row in details if row.get("call_id") == "shell-call" and "output" in row)["detail_marker"] == "extra-attribute-preserved"
for row in details:
    original = next(item for item in raw if item["_time"] == row["_time"])
    packed = json.loads(row["_msg"])
    assert all(packed.get(key) == value for key, value in original.items()), (original, packed)
    matching = next(item for item in rows if item["_time"] == row["_time"])
    assert row["log_id"] == matching["log_id"], (row, matching)

# Validate the exact provisioned data link, including nanoseconds and URL/JSON escaping.
detail_override = next(o for o in activity["fieldConfig"]["overrides"] if o["matcher"].get("options") == "詳細")
link_template = next(p["value"][0]["url"] for p in detail_override["properties"] if p["id"] == "links")
link_rows = query(expression(activity, host="^link-host$"))
assert len(link_rows) == 4 and len({row["log_id"] for row in link_rows}) == 3, link_rows
for row in link_rows:
    assert row["log_id"].startswith("v1-")
    url = link_template
    for name in ["log_id", "log_time", "log_stream_id"]:
        url = url.replace("${__data.fields." + name + ":percentencode}", urllib.parse.quote(row[name], safe=""))
    url = url.replace("${__org.id}", "1").replace("${__from}", "0").replace("${__to}", str(int(time.time() * 1000)))
    assert "${" not in url, url
    panes = json.loads(urllib.parse.parse_qs(urllib.parse.urlparse(url).query)["panes"][0])
    linked = query(panes["detail"]["queries"][0]["expr"])
    expected_count = 2 if row["summary"] == "duplicate-link-fixture" else 1
    assert len(linked) == expected_count, (row, linked)
    assert all(item["log_id"] == row["log_id"] and item["_time"] == row["log_time"] for item in linked)
    assert all(json.loads(item["_msg"])["output"] == row["summary"] for item in linked)
    # Querying again with a different field order must produce the same identifier.
    assert query(panes["detail"]["queries"][0]["expr"] + " | fields log_id")[0]["log_id"] == row["log_id"]

daily = query(expression(tokens, host="^token-host$"))
expected = {}
for day, values in [((midnight - timedelta(days=1)).date(), {"codex": (301, 452), "claude-code": (20, 4), "gemini": (300, 30), "local-llm": (50, 10)}),
                    (midnight.date(), {"codex": (200, 80), "claude-code": (30, 5), "gemini": (400, 40), "local-llm": (60, 12)})]:
    expected.update({(str(day), agent): counts for agent, counts in values.items()})
actual = {}
for row in daily:
    day = datetime.fromisoformat(row["_time"].replace("Z", "+00:00")).astimezone(jst)
    assert (day.hour, day.minute, day.second) == (0, 0, 0), row
    actual[(str(day.date()), row["agent"])] = (int(row["input_tokens"]), int(row["output_tokens"]))
assert actual == expected, (actual, expected)
assert daily == query(expression(output_tokens, host="^token-host$"))
assert [row["_time"] for row in daily] == sorted(row["_time"] for row in daily)
assert len(query(expression(tokens, agent="local-llm", host="^token-host$"))) == 2
assert query(expression(tokens, host="^no-telemetry$")) == []
assert daily == query(expression(tokens, host="^token-host$", scope="main")), "Log visibility must not change usage totals"
token_major = query(expression(activity, host="^token-host$", scope="main"))
assert len(token_major) == 5, token_major
assert any(row.get("summary") == "old main fixture" and row["category"] == "input" for row in token_major)
assert all(row["category"] == "request" for row in token_major if row["agent"] == "claude-code"), token_major
assert any(row.get("summary") == "gemini response fixture" and row["category"] == "response" for row in token_major)

# Query through the signed datasource plugin, not just directly against VictoriaLogs.
for panel in dashboard["panels"]:
    target = {**panel["targets"][0], "expr": expression(panel, host="^token-host$" if panel["id"] in (3, 4) else "^test-host$")}
    result = grafana("/api/ds/query", json.dumps({
        "queries": [target], "from": str(int((time.time() - 2 * 86400) * 1000)),
        "to": str(int((time.time() + 10) * 1000)),
    }).encode())["results"]["A"]
    assert not result.get("error"), result
    assert result.get("frames"), result
    assert ("local-llm" if panel["id"] in (3, 4) else "fixture response") in json.dumps(result), result

print("PASS: authentication, OTLP, queries, identifiers, truncation, filters, provisioning, datasource")
