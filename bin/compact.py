"""Compact one existing builder session without starting another task."""

import json
import os
import signal
import subprocess
import sys
import time


def compact_codex(process, session, model):
    def request(number, method, params):
        process.stdin.write(json.dumps(dict(id=number, method=method, params=params)) + "\n")
        process.stdin.flush()
        for event in messages:
            if event.get("id") == number:
                if "error" in event:
                    raise RuntimeError(f"{method} rejected")
                return event["result"]
        raise RuntimeError(f"{method} disconnected")

    messages = map(json.loads, process.stdout)
    request(1, "initialize", {"clientInfo": {"name": "factory", "version": "1"}})
    process.stdin.write('{"method":"initialized"}\n')
    resumed = request(2, "thread/resume", {
        "threadId": session, "model": model, "cwd": os.getcwd(), "excludeTurns": True,
    })
    if resumed["thread"]["id"] != session:
        raise RuntimeError("wrong builder thread")
    request(3, "thread/compact/start", {"threadId": session})
    compacted = False
    for event in messages:
        params = event.get("params", {})
        if params.get("threadId") != session:
            continue
        method = event.get("method")
        if method == "thread/compacted" or (
            method == "item/completed" and params["item"]["type"] == "contextCompaction"
        ):
            compacted = True
        if method == "turn/completed":
            if compacted and params["turn"]["status"] == "completed":
                return
            if params["turn"]["status"] == "failed":
                raise RuntimeError("Codex compaction failed")
            break
    raise RuntimeError("Codex did not confirm compaction")


def compact_claude(process, session):
    boundary = False
    for line in process.stdout:
        event = json.loads(line)
        if event.get("type") == "rate_limit_event" and event.get("rate_limit_info", {}).get("status") == "rejected":
            raise RuntimeError("Claude quota exhausted")
        if event.get("session_id") != session:
            continue
        if event.get("subtype") == "compact_boundary":
            boundary = True
        if event.get("type") == "result":
            if event.get("is_error"):
                raise RuntimeError("Claude compaction failed")
            if boundary:
                return
    raise RuntimeError("Claude did not confirm compaction")


def compact(role, session, *scope):
    cli, model, *_ = role.split(":")
    if cli == "codex":
        command = ["codex", "app-server", "--listen", "stdio://"]
    else:
        command = ["claude", "-p", "--resume", session, "--model", model,
                   "--verbose", "--output-format", "stream-json", "/compact"]
    with subprocess.Popen([*scope, *command], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as process:
        try:
            if cli == "codex":
                compact_codex(process, session, model)
            else:
                process.stdin.close()
                compact_claude(process, session)
        finally:
            if not process.stdin.closed:
                process.stdin.close()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()


def expired(*_):
    raise TimeoutError("checkpoint timed out")


if __name__ == "__main__":
    started = time.monotonic()
    signal.signal(signal.SIGALRM, expired)
    signal.alarm(180)
    try:
        compact(*sys.argv[1:])
    except RuntimeError as error:
        sys.exit(str(error))
    except (KeyError, ValueError, OSError, TypeError, AttributeError) as error:
        sys.exit(type(error).__name__)
    finally:
        print(f"provider={sys.argv[1].split(':')[0]} elapsed_ms={round((time.monotonic() - started) * 1000)}")
    print("compacted")
