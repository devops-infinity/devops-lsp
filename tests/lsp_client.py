import json
import os
import queue
import subprocess
import threading
import time
from collections.abc import Sequence
from pathlib import Path
from typing import Any

Message = dict[str, Any]


def frame(message: Message) -> bytes:
    body = json.dumps(message).encode("utf-8")
    return b"Content-Length: %d\r\n\r\n" % len(body) + body


def section_of(settings: Any, section: str | None) -> Any:
    value = settings
    for part in section.split(".") if section else []:
        if not isinstance(value, dict):
            return None
        value = value.get(part)
    return value


class LspClient:
    def __init__(
        self,
        command: Sequence[str],
        root: Path,
        settings: Any = None,
        env: dict[str, str] | None = None,
    ) -> None:
        self.root = root
        self.settings = settings
        self.diagnostics: dict[str, list[Message]] = {}
        self._responses: dict[int, queue.Queue[Message]] = {}
        self._published = threading.Condition()
        self._write_lock = threading.Lock()
        self._next_id = 0
        self.exit_code: int | None = None
        self._process = subprocess.Popen(
            list(command),
            cwd=root,
            env={**os.environ, **(env or {})},
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()

    def _send(self, message: Message) -> None:
        assert self._process.stdin is not None
        with self._write_lock:
            self._process.stdin.write(frame(message))
            self._process.stdin.flush()

    def _read(self) -> Message | None:
        assert self._process.stdout is not None
        length = 0
        while True:
            line = self._process.stdout.readline()
            if not line:
                return None
            if line == b"\r\n":
                break
            name, _, value = line.partition(b":")
            if name.lower() == b"content-length":
                length = int(value)
        return json.loads(self._process.stdout.read(length))

    def _read_loop(self) -> None:
        while (message := self._read()) is not None:
            method = message.get("method")
            if method == "textDocument/publishDiagnostics":
                params = message["params"]
                with self._published:
                    self.diagnostics[params["uri"]] = params["diagnostics"]
                    self._published.notify_all()
            elif method and "id" in message:
                self._answer(message)
            elif "id" in message and message["id"] in self._responses:
                self._responses[message["id"]].put(message)

    def _answer(self, message: Message) -> None:
        result: Any = None
        if message["method"] == "workspace/configuration":
            result = [
                section_of(self.settings, item.get("section"))
                for item in message["params"]["items"]
            ]
        self._send({"jsonrpc": "2.0", "id": message["id"], "result": result})

    def notify(self, method: str, params: Any) -> None:
        self._send({"jsonrpc": "2.0", "method": method, "params": params})

    def request(self, method: str, params: Any, timeout: float = 30.0) -> Message:
        self._next_id += 1
        request_id = self._next_id
        self._responses[request_id] = queue.Queue()
        self._send(
            {"jsonrpc": "2.0", "id": request_id, "method": method, "params": params}
        )
        return self._responses[request_id].get(timeout=timeout)

    def initialize(self, initialization_options: Any = None) -> Message:
        uri = self.root.as_uri()
        response = self.request(
            "initialize",
            {
                "processId": os.getpid(),
                "rootUri": uri,
                "rootPath": str(self.root),
                "workspaceFolders": [{"uri": uri, "name": self.root.name}],
                "initializationOptions": initialization_options or {},
                "capabilities": {
                    "workspace": {"configuration": True, "workspaceFolders": False},
                    "textDocument": {
                        "synchronization": {"didSave": True},
                        "publishDiagnostics": {"relatedInformation": True},
                        "hover": {"contentFormat": ["markdown", "plaintext"]},
                    },
                },
            },
            timeout=90.0,
        )
        self.notify("initialized", {})
        if self.settings is not None:
            self.notify("workspace/didChangeConfiguration", {"settings": self.settings})
        return response

    def open(self, path: Path, language_id: str) -> str:
        uri = path.as_uri()
        self.notify(
            "textDocument/didOpen",
            {
                "textDocument": {
                    "uri": uri,
                    "languageId": language_id,
                    "version": 1,
                    "text": path.read_text(encoding="utf-8"),
                }
            },
        )
        return uri

    def change(self, uri: str, version: int, text: str) -> None:
        self.notify(
            "textDocument/didChange",
            {
                "textDocument": {"uri": uri, "version": version},
                "contentChanges": [{"text": text}],
            },
        )
        self.notify("textDocument/didSave", {"textDocument": {"uri": uri}})

    def wait_for_diagnostics(
        self, uri: str, timeout: float = 30.0, *, empty: bool = False
    ) -> list[Message] | None:
        deadline = time.monotonic() + timeout
        with self._published:
            while True:
                found = self.diagnostics.get(uri)
                if found is not None and (not found) == empty:
                    return found
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return found
                self._published.wait(remaining)

    def close(self) -> None:
        try:
            self.request("shutdown", None, timeout=10.0)
            self.notify("exit", None)
            self.exit_code = self._process.wait(timeout=10.0)
        except (queue.Empty, subprocess.TimeoutExpired, BrokenPipeError):
            self._process.kill()
            self.exit_code = self._process.wait()
