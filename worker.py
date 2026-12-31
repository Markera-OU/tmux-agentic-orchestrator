#!/usr/bin/env python3
"""Provider-neutral fallback worker for tmux-agentic-orchestrator.

Used by provider adapters when the official interactive CLI is unavailable,
and for deterministic mock execution in tests/demos.

Modes:
- mock: deterministic local responses; no network or key.
- api: streaming chat through the selected provider's API, key from the
  environment only. Grok/OpenAI use a Responses-style endpoint; Anthropic
  uses the Messages API.

The API fallback intentionally does not execute shell commands or edit
files. Use the official provider CLI for tool-using coding work.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ROLES = {"orchestrator", "frontend-engineer", "backend-engineer", "ai-engineer", "infra-engineer", "qa"}
PROVIDERS = {"grok", "anthropic", "openai", "mock"}

# API fallback configuration per provider. Model defaults are only set where
# the artefact already documents one (Grok); Anthropic/OpenAI require an
# explicit model environment variable so no stale model name is baked in.
API_CONFIG = {
    "grok": {
        "key_env": "XAI_API_KEY",
        "model_env": "GROK_MODEL",
        "model_default": "grok-4.7",
        "base_env": "GROK_API_BASE_URL",
        "base_default": "https://api.grok.com/v1",
        "style": "responses",
        "label": "Grok API",
    },
    "openai": {
        "key_env": "OPENAI_API_KEY",
        "model_env": "OPENAI_MODEL",
        "model_default": "",
        "base_env": "OPENAI_API_BASE_URL",
        "base_default": "https://api.openai.com/v1",
        "style": "responses",
        "label": "OpenAI API",
    },
    "anthropic": {
        "key_env": "ANTHROPIC_API_KEY",
        "model_env": "ANTHROPIC_MODEL",
        "model_default": "",
        "base_env": "ANTHROPIC_API_BASE_URL",
        "base_default": "https://api.anthropic.com/v1",
        "style": "messages",
        "label": "Anthropic API",
    },
}


def load_prompt(role: str) -> str:
    path = ROOT / "prompts" / f"{role}.md"
    return path.read_text(encoding="utf-8") if path.exists() else f"You are the {role}."


def mock_reply(provider: str, role: str, text: str) -> str:
    if text.strip().lower() in {"/status", "status"}:
        return f"{role}: ready (mock provider, selected provider: {provider})"
    return (
        f"{role}: received task. Mock provider acknowledgement "
        f"(selected provider: {provider}): {text.strip()[:240]}"
    )


def extract_responses_text(event: dict) -> str:
    if isinstance(event.get("delta"), str) and "text" in str(event.get("type", "")):
        return event["delta"]
    output = event.get("response", {}).get("output", []) if isinstance(event.get("response"), dict) else []
    chunks: list[str] = []
    for item in output:
        for part in item.get("content", []) if isinstance(item, dict) else []:
            if isinstance(part, dict) and isinstance(part.get("text"), str):
                chunks.append(part["text"])
    return "".join(chunks)


def extract_messages_text(event: dict) -> str:
    delta = event.get("delta")
    if isinstance(delta, dict) and isinstance(delta.get("text"), str):
        return delta["text"]
    return ""


def stream_sse(request: urllib.request.Request, provider_label: str, extract) -> str:
    chunks: list[str] = []
    try:
        with urllib.request.urlopen(request, timeout=300) as response:
            for raw in response:
                line = raw.decode("utf-8", errors="replace").strip()
                if not line.startswith("data:"):
                    continue
                data = line[5:].strip()
                if data == "[DONE]":
                    break
                try:
                    event = json.loads(data)
                except json.JSONDecodeError:
                    continue
                delta = extract(event)
                if delta:
                    chunks.append(delta)
                    print(delta, end="", flush=True)
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")[:500]
        raise RuntimeError(f"{provider_label} HTTP {exc.code}: {detail}") from exc
    print()
    return "".join(chunks)


def api_reply(provider: str, role: str, history: list[dict[str, str]], text: str) -> str:
    config = API_CONFIG[provider]
    api_key = os.environ.get(config["key_env"], "")
    if not api_key:
        raise RuntimeError(f"{config['key_env']} is not set")
    model = os.environ.get(config["model_env"], "") or config["model_default"]
    if not model:
        raise RuntimeError(f"{config['model_env']} is not set (required for the {provider} API fallback)")
    base_url = os.environ.get(config["base_env"], config["base_default"]).rstrip("/")

    if config["style"] == "messages":
        payload = {
            "model": model,
            "max_tokens": 4096,
            "system": load_prompt(role),
            "messages": history + [{"role": "user", "content": text}],
            "stream": True,
        }
        request = urllib.request.Request(
            f"{base_url}/messages",
            data=json.dumps(payload).encode("utf-8"),
            headers={
                "x-api-key": api_key,
                "anthropic-version": os.environ.get("ANTHROPIC_API_VERSION", "2023-06-01"),
                "Content-Type": "application/json",
                "Accept": "text/event-stream",
            },
            method="POST",
        )
        return stream_sse(request, config["label"], extract_messages_text)

    payload = {
        "model": model,
        "instructions": load_prompt(role),
        "input": history + [{"role": "user", "content": text}],
        "stream": True,
    }
    request = urllib.request.Request(
        f"{base_url}/responses",
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "Accept": "text/event-stream",
        },
        method="POST",
    )
    return stream_sse(request, config["label"], extract_responses_text)


def main() -> int:
    parser = argparse.ArgumentParser(description="tmux-agentic-orchestrator provider worker")
    parser.add_argument("role", choices=sorted(ROLES))
    parser.add_argument("--provider", choices=sorted(PROVIDERS), default="grok")
    parser.add_argument("--mock", action="store_true", help="Use deterministic mock execution")
    parser.add_argument("--once", metavar="TEXT", help="Process one message and exit")
    args = parser.parse_args()

    mock = args.mock or args.provider == "mock" or os.environ.get("TMUX_AGENTIC_ORCH_MOCK") == "1"
    label = "mock" if mock else API_CONFIG[args.provider]["label"]
    print(
        f"tmux-agentic-orchestrator worker ready: {args.role} "
        f"(provider: {args.provider}, execution: {label})",
        flush=True,
    )
    print("Type a task, /status, or /quit.", flush=True)

    history: list[dict[str, str]] = []
    prompt_lines = {line.strip() for line in load_prompt(args.role).splitlines() if line.strip()}
    suppress_prompt_lines = True

    def handle(text: str) -> bool:
        nonlocal suppress_prompt_lines
        text = text.strip()
        if not text:
            return True
        # Bootstrap pastes the role prompt into every pane for interactive
        # CLIs. This fallback worker already loads the same prompt, so
        # suppress the initial pasted copy instead of acknowledging it.
        if suppress_prompt_lines and text in prompt_lines:
            return True
        suppress_prompt_lines = False
        if text.lower() in {"/quit", "/exit", "quit", "exit"}:
            return False
        if mock:
            reply = mock_reply(args.provider, args.role, text)
            print(reply, flush=True)
        elif text.lower() in {"/status", "status"}:
            print(f"{args.role}: ready ({label} fallback)", flush=True)
            reply = "ready"
        else:
            reply = api_reply(args.provider, args.role, history, text)
        history.append({"role": "user", "content": text})
        history.append({"role": "assistant", "content": reply})
        return True

    if args.once is not None:
        handle(args.once)
        return 0

    for line in sys.stdin:
        try:
            if not handle(line):
                break
        except Exception as exc:  # keep pane alive and report honestly
            print(f"ERROR: {exc}", file=sys.stderr, flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
