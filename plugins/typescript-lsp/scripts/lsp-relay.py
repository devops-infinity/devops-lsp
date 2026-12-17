#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import logging
import os
import queue
import shutil
import signal
import subprocess
import sys
import threading
from collections.abc import Callable, Sequence
from typing import IO, Any

Message = dict[str, Any]
Send = Callable[[Message], None]

EXIT_OK = 0
EXIT_FAILURE = 1
EXIT_USAGE = 2
EXIT_NOT_FOUND = 127
MINIMUM_PYTHON = (3, 11)
DEBOUNCE_SECONDS = 0.2
SHUTDOWN_SECONDS = 5.0
MAXIMUM_PULLED_DOCUMENTS = 20
HINT_SEVERITY = 4
RETRYABLE_CODES = {-32801, -32802}
REQUEST_PREFIX = "lsp-relay:"

log = logging.getLogger("lsp-relay")


class ProtocolError(Exception):
    pass


def read_message(stream: IO[bytes]) -> Message | None:
    length: int | None = None
    while True:
        line = stream.readline()
        if not line:
            return None
        if line == b"\r\n":
            break
        name, _, value = line.partition(b":")
        if name.strip().lower() == b"content-length":
            try:
                length = int(value.strip())
            except ValueError as error:
                raise ProtocolError(f"bad Content-Length header: {value!r}") from error
    if length is None:
        raise ProtocolError("a message arrived with no Content-Length header")
    body = stream.read(length)
    if len(body) < length:
        return None
    try:
        return json.loads(body)
    except json.JSONDecodeError as error:
        raise ProtocolError(f"a message body is not valid JSON: {error}") from error


def encode_message(message: Message) -> bytes:
    body = json.dumps(message, separators=(",", ":")).encode("utf-8")
    return b"Content-Length: %d\r\n\r\n" % len(body) + body


def relevant(*groups: list[Message]) -> list[Message]:
    unique: dict[str, Message] = {}
    for diagnostic in (item for group in groups for item in group):
        if diagnostic.get("severity") == HINT_SEVERITY:
            continue
        key = json.dumps(
            [diagnostic.get("range"), diagnostic.get("message")], sort_keys=True
        )
        unique.setdefault(key, diagnostic)
    return sorted(
        unique.values(),
        key=lambda item: (
            item.get("severity", 1),
            item.get("range", {}).get("start", {}).get("line", 0),
        ),
    )


class Relay:
    def __init__(
        self,
        send_server: Send,
        send_client: Send,
        debounce_seconds: float = DEBOUNCE_SECONDS,
    ) -> None:
        self._send_server = send_server
        self._send_client = send_client
        self._debounce_seconds = debounce_seconds
        self._lock = threading.RLock()
        self._initialize_id: Any = None
        self._pull_enabled = False
        self._open: dict[str, None] = {}
        self._pushed: dict[str, list[Message]] = {}
        self._pulled: dict[str, list[Message]] = {}
        self._pending: dict[str, tuple[str, bool]] = {}
        self._latest: dict[str, str] = {}
        self._dirty: dict[str, None] = {}
        self._timer: threading.Timer | None = None
        self._sequence = 0

    def from_client(self, message: Message) -> None:
        method = message.get("method")
        with self._lock:
            if method == "initialize":
                self._initialize_id = message.get("id")
                self._advertise_pull(message)
            self._send_server(message)
            if method in (
                "textDocument/didOpen",
                "textDocument/didChange",
                "textDocument/didSave",
            ):
                self._touch(message["params"]["textDocument"]["uri"])
            elif method == "textDocument/didClose":
                self._forget(message["params"]["textDocument"]["uri"])

    def from_server(self, message: Message) -> None:
        method = message.get("method")
        identifier = message.get("id")
        with self._lock:
            if method is None and identifier in self._pending:
                self._receive_pull(str(identifier), message)
            elif method == "workspace/diagnostic/refresh":
                self._send_server({"jsonrpc": "2.0", "id": identifier, "result": None})
                self._schedule(list(self._open))
            elif method == "textDocument/publishDiagnostics":
                params = message["params"]
                self._pushed[params["uri"]] = params.get("diagnostics", [])
                self._publish(params["uri"])
            else:
                self._observe(message)
                self._send_client(message)

    def close(self) -> None:
        with self._lock:
            if self._timer is not None:
                self._timer.cancel()
                self._timer = None

    def _advertise_pull(self, message: Message) -> None:
        capabilities = message.setdefault("params", {}).setdefault("capabilities", {})
        capabilities.setdefault("textDocument", {})["diagnostic"] = {
            "dynamicRegistration": False,
            "relatedDocumentSupport": True,
        }
        capabilities.setdefault("workspace", {})["diagnostics"] = {
            "refreshSupport": True
        }

    def _observe(self, message: Message) -> None:
        if message.get("method") == "client/registerCapability":
            registrations = message.get("params", {}).get("registrations", [])
            if any(
                item.get("method") == "textDocument/diagnostic"
                for item in registrations
            ):
                self._pull_enabled = True
        elif "method" not in message and message.get("id") == self._initialize_id:
            capabilities = (message.get("result") or {}).get("capabilities", {})
            if capabilities.get("diagnosticProvider") is not None:
                self._pull_enabled = True

    def _touch(self, uri: str) -> None:
        self._open.pop(uri, None)
        self._open[uri] = None
        recent = list(self._open)[-MAXIMUM_PULLED_DOCUMENTS:]
        self._schedule(recent)

    def _forget(self, uri: str) -> None:
        for table in (
            self._open,
            self._dirty,
            self._pushed,
            self._pulled,
            self._latest,
        ):
            table.pop(uri, None)

    def _schedule(self, uris: Sequence[str]) -> None:
        for uri in uris:
            self._dirty[uri] = None
        if self._timer is not None:
            self._timer.cancel()
        self._timer = threading.Timer(self._debounce_seconds, self._flush)
        self._timer.daemon = True
        self._timer.start()

    def _flush(self) -> None:
        with self._lock:
            dirty, self._dirty = list(self._dirty), {}
            if not self._pull_enabled:
                return
            for uri in reversed(dirty):
                self._pull(uri, retried=False)

    def _pull(self, uri: str, *, retried: bool) -> None:
        self._sequence += 1
        identifier = f"{REQUEST_PREFIX}{self._sequence}"
        self._pending[identifier] = (uri, retried)
        self._latest[uri] = identifier
        self._send_server(
            {
                "jsonrpc": "2.0",
                "id": identifier,
                "method": "textDocument/diagnostic",
                "params": {"textDocument": {"uri": uri}},
            }
        )

    def _receive_pull(self, identifier: str, message: Message) -> None:
        uri, retried = self._pending.pop(identifier)
        if self._latest.get(uri) != identifier or uri not in self._open:
            return
        error = message.get("error")
        if error is not None:
            if error.get("code") in RETRYABLE_CODES and not retried:
                self._pull(uri, retried=True)
            else:
                log.warning(
                    "diagnostics request failed for %s: %s", uri, error.get("message")
                )
            return
        report = message.get("result") or {}
        for related_uri, related in report.get("relatedDocuments", {}).items():
            self._store_report(related_uri, related)
        self._store_report(uri, report)

    def _store_report(self, uri: str, report: Message) -> None:
        if report.get("kind") == "unchanged":
            return
        items = report.get("items", [])
        if not items and not self._pulled.get(uri):
            return
        self._pulled[uri] = items
        self._publish(uri)

    def _publish(self, uri: str) -> None:
        self._send_client(
            {
                "jsonrpc": "2.0",
                "method": "textDocument/publishDiagnostics",
                "params": {
                    "uri": uri,
                    "diagnostics": relevant(
                        self._pushed.get(uri, []), self._pulled.get(uri, [])
                    ),
                },
            }
        )


class Writer:
    def __init__(self, stream: IO[bytes], name: str) -> None:
        self._stream = stream
        self._queue: queue.SimpleQueue[Message | None] = queue.SimpleQueue()
        self._thread = threading.Thread(target=self._drain, name=name, daemon=True)
        self._thread.start()

    def send(self, message: Message) -> None:
        self._queue.put(message)

    def close(self) -> None:
        self._queue.put(None)
        self._thread.join(timeout=SHUTDOWN_SECONDS)

    def _drain(self) -> None:
        while (message := self._queue.get()) is not None:
            try:
                self._stream.write(encode_message(message))
                self._stream.flush()
            except (BrokenPipeError, ValueError):
                return


def pump(
    stream: IO[bytes], handle: Send, done: threading.Event, failures: list[str]
) -> None:
    try:
        while (message := read_message(stream)) is not None:
            handle(message)
            if message.get("method") == "exit":
                return
    except ProtocolError as error:
        failures.append(str(error))
    finally:
        done.set()


def serve(command: Sequence[str]) -> int:
    process = subprocess.Popen(
        list(command), stdin=subprocess.PIPE, stdout=subprocess.PIPE
    )
    server_input, server_output = process.stdin, process.stdout
    if server_input is None or server_output is None:
        raise ProtocolError("the server process has no pipes")
    done = threading.Event()
    failures: list[str] = []
    to_server = Writer(server_input, "to-server")
    to_client = Writer(sys.stdout.buffer, "to-client")
    relay = Relay(to_server.send, to_client.send)
    for signum in (signal.SIGINT, signal.SIGTERM):
        signal.signal(signum, lambda _signum, _frame: done.set())
    server_reader = threading.Thread(
        target=pump,
        args=(server_output, relay.from_server, done, failures),
        daemon=True,
    )
    client_reader = threading.Thread(
        target=pump,
        args=(
            os.fdopen(os.dup(sys.stdin.fileno()), "rb"),
            relay.from_client,
            done,
            failures,
        ),
        daemon=True,
    )
    server_reader.start()
    client_reader.start()
    done.wait()
    relay.close()
    to_server.close()
    try:
        server_input.close()
    except BrokenPipeError:
        log.debug("the server closed its input first")
    try:
        process.wait(timeout=SHUTDOWN_SECONDS)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()
    server_reader.join(timeout=SHUTDOWN_SECONDS)
    to_client.close()
    for failure in failures:
        log.error("%s", failure)
    if failures:
        return EXIT_FAILURE
    return process.returncode if process.returncode > 0 else EXIT_OK


def major_version(executable: str) -> int:
    output = subprocess.run(
        [executable, "--version"],
        capture_output=True,
        encoding="utf-8",
        timeout=30,
        check=True,
    ).stdout
    digits = output.strip().split()[-1].split(".")[0]
    return int(digits)


def parse_arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="lsp-relay.py",
        description="Run a language server and publish its pull diagnostics.",
        epilog="Example: lsp-relay.py --require-major 7 -- tsc --lsp --stdio",
    )
    parser.add_argument(
        "--require-major",
        type=int,
        help="fail unless the server's --version reports at least this major version",
    )
    parser.add_argument(
        "command", nargs="+", help="the language server and its arguments"
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str] | None = None) -> int:
    logging.basicConfig(format="%(name)s: %(levelname)s: %(message)s")
    options = parse_arguments(argv)
    if sys.version_info < MINIMUM_PYTHON:
        log.error("Python %d.%d or newer is required", *MINIMUM_PYTHON)
        return EXIT_USAGE
    executable = shutil.which(options.command[0])
    if executable is None:
        log.error("%s is not on PATH; install it and restart", options.command[0])
        return EXIT_NOT_FOUND
    if options.require_major is not None:
        try:
            found = major_version(executable)
        except (OSError, subprocess.SubprocessError, ValueError, IndexError) as error:
            log.error("could not read the version of %s: %s", executable, error)
            return EXIT_FAILURE
        if found < options.require_major:
            log.error(
                "%s is major version %d; version %d or newer is required",
                executable,
                found,
                options.require_major,
            )
            return EXIT_USAGE
    return serve([executable, *options.command[1:]])


if __name__ == "__main__":
    sys.exit(main())
