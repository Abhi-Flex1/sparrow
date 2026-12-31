#!/usr/bin/env python3
"""Pre-release Agent Protocol Smoke Test for Sparrow.

Verifies all wire protocols used by coding agent harnesses against a live
Sparrow server:
  1. GET  /v1/models                         (model discovery, context & reasoning metadata)
  2. POST /v1/chat/completions (streaming)   (reasoning_effort=none + low reasoning_content + usage)
  3. POST /v1/chat/completions (tool calls)  (tools + tool_choice=auto + multi-turn tool result)
  4. POST /v1/responses                      (OpenAI Responses API — Codex CLI)
  5. POST /v1/messages                       (Anthropic Messages API + tools — Claude Code)

Usage:
  python3 dev/smoke_agents.py [--port 8000] [--api-key KEY] [--model ID]
"""

import argparse
import json
import sys
import time
import urllib.error
import urllib.request


def _req(url: str, body=None, headers=None, timeout: int = 90):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    h = {"Content-Type": "application/json", **(headers or {})}
    r = urllib.request.Request(url, data=data, headers=h)
    t0 = time.monotonic()
    try:
        with urllib.request.urlopen(r, timeout=timeout) as resp:
            return resp.status, resp.read().decode("utf-8"), time.monotonic() - t0
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace"), time.monotonic() - t0


def _pass(name: str, dt: float, detail: str):
    print(f"  [PASS] {name:<36s} {dt:5.2f}s  {detail}")


def _fail(name: str, dt: float, detail: str):
    print(f"  [FAIL] {name:<36s} {dt:5.2f}s  {detail}", file=sys.stderr)


def main():
    ap = argparse.ArgumentParser(description="Sparrow Agent Protocol Smoke Test")
    ap.add_argument("--port", type=int, default=8000)
    ap.add_argument("--api-key", default="")
    ap.add_argument("--model", default="")
    ap.add_argument("--timeout", type=int, default=90)
    args = ap.parse_args()

    base = f"http://127.0.0.1:{args.port}"
    oai_h = {"Authorization": f"Bearer {args.api_key}"} if args.api_key else {}
    ant_h = {"anthropic-version": "2023-06-01", **({"x-api-key": args.api_key} if args.api_key else {})}
    failures = 0

    print(f"Running Sparrow Agent Protocol Smoke Test against {base} ...")

    # 1. /v1/models
    code, raw, dt = _req(f"{base}/v1/models", headers=oai_h, timeout=15)
    try:
        models = json.loads(raw)
        first = (models.get("data") or [{}])[0]
        model_id = args.model or first.get("id", "")
        ctx = first.get("max_model_len") or first.get("context_length")
        assert code == 200 and model_id and ctx
        _pass("1. GET /v1/models", dt, f"id={model_id} ctx={ctx}")
    except Exception as e:
        _fail("1. GET /v1/models", dt, f"HTTP {code}: {raw[:200]} ({e})")
        sys.exit(1)

    # 2a. OpenAI /v1/chat/completions streaming (reasoning_effort=none)
    code, raw, dt = _req(
        f"{base}/v1/chat/completions",
        {
            "model": model_id,
            "messages": [{"role": "user", "content": "Reply with the exact word PONG only."}],
            "max_tokens": 16,
            "temperature": 0,
            "reasoning_effort": "none",
            "stream": True,
            "stream_options": {"include_usage": True},
        },
        headers=oai_h,
        timeout=args.timeout,
    )
    text_out, usage = "", None
    for line in raw.splitlines():
        if line.startswith("data: ") and line[6:].strip() != "[DONE]":
            try:
                chunk = json.loads(line[6:])
                if chunk.get("usage"):
                    usage = chunk["usage"]
                for ch in chunk.get("choices") or []:
                    text_out += (ch.get("delta") or {}).get("content") or ""
            except Exception:
                pass
    if code == 200 and "PONG" in text_out.upper() and usage and usage.get("completion_tokens", 0) > 0:
        _pass("2a. OAI Chat stream (effort=none)", dt, f"out={text_out.strip()!r} tok={usage['completion_tokens']}")
    else:
        _fail("2a. OAI Chat stream (effort=none)", dt, f"HTTP {code} out={text_out!r} usage={usage}")
        failures += 1

    # 2b. OpenAI /v1/chat/completions streaming (reasoning_effort=low -> reasoning_content)
    code, raw, dt = _req(
        f"{base}/v1/chat/completions",
        {
            "model": model_id,
            "messages": [{"role": "user", "content": "What is 17 * 23? Answer briefly."}],
            "max_tokens": 256,
            "temperature": 0,
            "reasoning_effort": "low",
            "stream": True,
            "stream_options": {"include_usage": True},
        },
        headers=oai_h,
        timeout=args.timeout,
    )
    r_out, c_out = "", ""
    for line in raw.splitlines():
        if line.startswith("data: ") and line[6:].strip() != "[DONE]":
            try:
                chunk = json.loads(line[6:])
                for ch in chunk.get("choices") or []:
                    d = ch.get("delta") or {}
                    r_out += d.get("reasoning_content") or ""
                    c_out += d.get("content") or ""
            except Exception:
                pass
    if code == 200 and len(r_out) > 0 and "391" in c_out:
        _pass("2b. OAI Chat stream (effort=low)", dt, f"reasoning={len(r_out)}c answer_ok=391")
    else:
        _fail("2b. OAI Chat stream (effort=low)", dt, f"HTTP {code} reasoning={len(r_out)}c out={c_out[:80]!r}")
        failures += 1

    # 3. OpenAI Tool Calling + Multi-Turn Tool Result Roundtrip (DeepSeek Harness / OpenCode)
    tools = [
        {
            "type": "function",
            "function": {
                "name": "get_weather",
                "description": "Return current temperature in Celsius for a city.",
                "parameters": {
                    "type": "object",
                    "properties": {"city": {"type": "string"}},
                    "required": ["city"],
                },
            },
        }
    ]
    t1_msgs = [{"role": "user", "content": "Use get_weather to check the temperature in Tokyo."}]
    code, raw, dt = _req(
        f"{base}/v1/chat/completions",
        {
            "model": model_id,
            "messages": t1_msgs,
            "tools": tools,
            "tool_choice": "auto",
            "max_tokens": 96,
            "temperature": 0,
            "reasoning_effort": "none",
        },
        headers=oai_h,
        timeout=args.timeout,
    )
    try:
        j1 = json.loads(raw)
        msg1 = j1["choices"][0]["message"]
        tc = msg1["tool_calls"][0]
        tc_args = json.loads(tc["function"]["arguments"])
        assert code == 200 and tc["function"]["name"] == "get_weather" and "tokyo" in str(tc_args).lower()
        _pass("3a. OAI Tool Call emission", dt, f"call={tc['function']['name']}({tc_args})")

        # Turn 2: feed tool result back
        t2_msgs = [
            *t1_msgs,
            msg1,
            {"role": "tool", "tool_call_id": tc["id"], "content": json.dumps({"city": "Tokyo", "temp_c": 21})},
        ]
        code2, raw2, dt2 = _req(
            f"{base}/v1/chat/completions",
            {
                "model": model_id,
                "messages": t2_msgs,
                "tools": tools,
                "max_tokens": 64,
                "temperature": 0,
                "reasoning_effort": "none",
            },
            headers=oai_h,
            timeout=args.timeout,
        )
        j2 = json.loads(raw2)
        ans2 = j2["choices"][0]["message"]["content"]
        assert code2 == 200 and "21" in ans2
        _pass("3b. OAI Tool Result roundtrip", dt2, f"reply={ans2.strip()[:60]!r}")
    except Exception as e:
        _fail("3. OAI Tool Calling roundtrip", dt, f"HTTP {code}: {raw[:220]} ({e})")
        failures += 1

    # 4. OpenAI /v1/responses (Codex CLI)
    code, raw, dt = _req(
        f"{base}/v1/responses",
        {
            "model": model_id,
            "input": "Reply with READY only.",
            "max_output_tokens": 16,
            "temperature": 0,
            "reasoning": {"effort": "none"},
        },
        headers=oai_h,
        timeout=args.timeout,
    )
    try:
        jr = json.loads(raw)
        assert code == 200 and jr.get("status") == "completed" and jr.get("output")
        _pass("4. OpenAI /v1/responses (Codex)", dt, f"status={jr['status']} items={len(jr['output'])}")
    except Exception as e:
        _fail("4. OpenAI /v1/responses (Codex)", dt, f"HTTP {code}: {raw[:220]} ({e})")
        failures += 1

    # 5. Anthropic /v1/messages + tools (Claude Code)
    code, raw, dt = _req(
        f"{base}/v1/messages",
        {
            "model": model_id,
            "max_tokens": 96,
            "temperature": 0,
            "tools": [
                {
                    "name": "read_version",
                    "description": "Read the package version string.",
                    "input_schema": {"type": "object", "properties": {}, "required": []},
                }
            ],
            "messages": [{"role": "user", "content": "Call read_version now."}],
        },
        headers=ant_h,
        timeout=args.timeout,
    )
    try:
        ja = json.loads(raw)
        blocks = ja.get("content") or []
        tool_use = next((b for b in blocks if b.get("type") == "tool_use" and b.get("name") == "read_version"), None)
        assert code == 200 and tool_use is not None
        _pass("5. Anthropic /v1/messages + tools", dt, f"tool_use={tool_use['name']} model={ja.get('model')}")
    except Exception as e:
        _fail("5. Anthropic /v1/messages + tools", dt, f"HTTP {code}: {raw[:220]} ({e})")
        failures += 1

    if failures:
        print(f"\nFAILED: {failures} check(s) failed.", file=sys.stderr)
        sys.exit(1)
    print("\nALL 6 AGENT PROTOCOL SMOKE CHECKS PASSED!")


if __name__ == "__main__":
    main()
