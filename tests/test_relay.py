import importlib.util
import io
import subprocess
import sys
import time
from pathlib import Path
from types import ModuleType
from typing import Any

import pytest

RELAY_PATH = (
    Path(__file__).resolve().parent.parent
    / "plugins/typescript-lsp/scripts/lsp-relay.py"
)
URI = "file:///work/a.ts"


def load_relay() -> ModuleType:
    spec = importlib.util.spec_from_file_location("lsp_relay", RELAY_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


relay_module = load_relay()


class Session:
    def __init__(self, *, pull: bool = True) -> None:
        self.to_server: list[dict[str, Any]] = []
        self.to_client: list[dict[str, Any]] = []
        self.relay = relay_module.Relay(
            self.to_server.append, self.to_client.append, debounce_seconds=0.01
        )
        self.relay.from_client(
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
        )
        capabilities = {"diagnosticProvider": {}} if pull else {}
        self.relay.from_server(
            {"jsonrpc": "2.0", "id": 1, "result": {"capabilities": capabilities}}
        )

    def open(self, uri: str = URI) -> None:
        self.relay.from_client(
            {
                "jsonrpc": "2.0",
                "method": "textDocument/didOpen",
                "params": {"textDocument": {"uri": uri}},
            }
        )

    def pulls(self) -> list[dict[str, Any]]:
        time.sleep(0.1)
        return [
            m for m in self.to_server if m.get("method") == "textDocument/diagnostic"
        ]

    def answer(self, request: dict[str, Any], items: list[dict[str, Any]]) -> None:
        self.relay.from_server(
            {
                "jsonrpc": "2.0",
                "id": request["id"],
                "result": {"kind": "full", "items": items},
            }
        )

    def published(self) -> list[dict[str, Any]]:
        return [
            m["params"]
            for m in self.to_client
            if m.get("method") == "textDocument/publishDiagnostics"
        ]


def diagnostic(message: str, severity: int = 1, line: int = 0) -> dict[str, Any]:
    position = {"line": line, "character": 0}
    return {
        "range": {"start": position, "end": position},
        "severity": severity,
        "message": message,
    }


def test_initialize_asks_the_server_for_pull_diagnostics() -> None:
    session = Session()
    capabilities = session.to_server[0]["params"]["capabilities"]
    assert capabilities["textDocument"]["diagnostic"]["relatedDocumentSupport"]
    assert capabilities["workspace"]["diagnostics"]["refreshSupport"]


def test_an_opened_document_is_pulled_and_published() -> None:
    session = Session()
    session.open()
    [request] = session.pulls()
    session.answer(request, [diagnostic("bad type")])
    assert session.published() == [
        {"uri": URI, "diagnostics": [diagnostic("bad type")]}
    ]
    assert not [m for m in session.to_client if m.get("id") == request["id"]]


def test_hints_are_dropped_and_errors_come_first() -> None:
    session = Session()
    session.open()
    [request] = session.pulls()
    session.answer(
        request,
        [diagnostic("warning", 2), diagnostic("hint", 4), diagnostic("error", 1, 5)],
    )
    messages = [d["message"] for d in session.published()[0]["diagnostics"]]
    assert messages == ["error", "warning"]


def test_a_fixed_error_is_cleared() -> None:
    session = Session()
    session.open()
    [first] = session.pulls()
    session.answer(first, [diagnostic("bad")])
    session.to_server.clear()
    session.relay.from_client(
        {
            "jsonrpc": "2.0",
            "method": "textDocument/didChange",
            "params": {"textDocument": {"uri": URI}},
        }
    )
    [second] = session.pulls()
    session.answer(second, [])
    assert session.published()[-1] == {"uri": URI, "diagnostics": []}


def test_a_stale_answer_is_ignored() -> None:
    session = Session()
    session.open()
    [first] = session.pulls()
    session.to_server.clear()
    session.open()
    [second] = session.pulls()
    session.answer(first, [diagnostic("stale")])
    assert session.published() == []
    session.answer(second, [diagnostic("fresh")])
    assert session.published()[0]["diagnostics"][0]["message"] == "fresh"


def test_a_cancelled_request_is_retried_once() -> None:
    session = Session()
    session.open()
    [first] = session.pulls()
    session.to_server.clear()
    cancelled = {"code": -32802, "message": "cancelled"}
    session.relay.from_server({"jsonrpc": "2.0", "id": first["id"], "error": cancelled})
    [second] = session.pulls()
    session.to_server.clear()
    session.relay.from_server(
        {"jsonrpc": "2.0", "id": second["id"], "error": cancelled}
    )
    assert session.pulls() == []


def test_server_refresh_is_answered_and_pulls_again() -> None:
    session = Session()
    session.open()
    session.pulls()
    session.to_server.clear()
    session.relay.from_server(
        {"jsonrpc": "2.0", "id": 9, "method": "workspace/diagnostic/refresh"}
    )
    assert session.to_server[0] == {"jsonrpc": "2.0", "id": 9, "result": None}
    assert len(session.pulls()) == 1
    assert not [m for m in session.to_client if m.get("id") == 9]


def test_pushed_config_errors_are_kept_beside_pulled_ones() -> None:
    session = Session()
    session.open()
    [request] = session.pulls()
    session.relay.from_server(
        {
            "jsonrpc": "2.0",
            "method": "textDocument/publishDiagnostics",
            "params": {"uri": URI, "diagnostics": [diagnostic("pushed")]},
        }
    )
    session.answer(request, [diagnostic("pulled", 1, 3)])
    messages = [d["message"] for d in session.published()[-1]["diagnostics"]]
    assert messages == ["pushed", "pulled"]


def test_a_server_without_pull_support_is_never_pulled() -> None:
    session = Session(pull=False)
    session.open()
    assert session.pulls() == []


def test_framing_round_trips_and_rejects_a_missing_length() -> None:
    message = {"jsonrpc": "2.0", "method": "x", "params": {"text": "é"}}
    stream = io.BytesIO(relay_module.encode_message(message))
    assert relay_module.read_message(stream) == message
    assert relay_module.read_message(stream) is None
    with pytest.raises(relay_module.ProtocolError):
        relay_module.read_message(io.BytesIO(b"X-Other: 1\r\n\r\n{}"))


def run_relay(*arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(RELAY_PATH), *arguments],
        capture_output=True,
        encoding="utf-8",
        stdin=subprocess.DEVNULL,
        timeout=30,
        check=False,
    )


def test_a_missing_server_exits_127_and_names_it() -> None:
    result = run_relay("--", "no-such-language-server")
    assert result.returncode == 127
    assert "no-such-language-server is not on PATH" in result.stderr


def test_an_old_server_is_refused(tmp_path: Path) -> None:
    stub = tmp_path / "old-server"
    stub.write_text("#!/bin/sh\necho 'Version 6.0.3'\n", encoding="utf-8")
    stub.chmod(0o755)
    result = run_relay("--require-major", "7", "--", str(stub))
    assert result.returncode == 2
    assert "version 7 or newer is required" in result.stderr


def test_no_server_command_is_a_usage_error() -> None:
    assert run_relay().returncode == 2
