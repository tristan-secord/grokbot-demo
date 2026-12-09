#!/usr/bin/env python3
"""Minimal stdio MCP server (JSON-RPC 2.0, newline-delimited, no SDK). Tools: run_task, run_status, kill_all."""
import json, subprocess, sys, tempfile, os
B = os.path.dirname(os.path.abspath(__file__))
TOOLS = [
 {"name":"run_task","description":"Start a headless Claude Code run in a fresh clone of grokbot-demo (base harness-test). Opens a PR to harness-test. Returns a run id.",
  "inputSchema":{"type":"object","properties":{"ticket":{"type":"string","description":"Full ticket text"},"branch":{"type":"string","description":"New branch name for the work"},"billing":{"type":"string","enum":["api","subscription"],"description":"api (default) or subscription"}},"required":["ticket","branch"]}},
 {"name":"run_status","description":"State, duration, cost and token usage for a run id.","inputSchema":{"type":"object","properties":{"run_id":{"type":"string"}},"required":["run_id"]}},
 {"name":"kill_all","description":"Immediately kill every agent process on this machine.","inputSchema":{"type":"object","properties":{}}},
]
def sh(cmd, **kw):
    p = subprocess.run(cmd, capture_output=True, text=True, **kw)
    return (p.stdout + p.stderr).strip()
def call(name, a):
    if name == "run_task":
        if not str(a["branch"]).replace("-", "").replace("/", "").replace("_", "").isalnum(): return "bad branch"
        with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False) as f: f.write(a["ticket"])
        billing = a.get("billing", "api")
        if billing not in ("api", "subscription"): return "bad billing"
        return sh([B + "/harness-run-task", f.name, a["branch"], billing], start_new_session=True)
    if name == "run_status":
        rid = str(a["run_id"])
        if not rid.startswith("run-") or "/" in rid: return "bad run id"
        return sh([B + "/harness-run-status", rid])
    if name == "kill_all": return sh([B + "/harness-kill-all"])
    return "unknown tool"
for line in sys.stdin:
    line = line.strip()
    if not line: continue
    m = json.loads(line); mid = m.get("id"); meth = m.get("method")
    if mid is None: continue
    if meth == "initialize":
        res = {"protocolVersion": m["params"].get("protocolVersion", "2025-03-26"), "capabilities": {"tools": {}}, "serverInfo": {"name": "harness-vm", "version": "0.1"}}
    elif meth == "tools/list": res = {"tools": TOOLS}
    elif meth == "tools/call":
        try: out = call(m["params"]["name"], m["params"].get("arguments", {})); err = False
        except Exception as e: out, err = str(e), True
        res = {"content": [{"type": "text", "text": out}], "isError": err}
    else:
        print(json.dumps({"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": "no such method"}}), flush=True); continue
    print(json.dumps({"jsonrpc": "2.0", "id": mid, "result": res}), flush=True)
