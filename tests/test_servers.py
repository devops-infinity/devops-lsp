import json
import re
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import pytest
from lsp_client import LspClient

REPO = Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Case:
    plugin: str
    file_name: str
    text: str
    expected: str
    needs: tuple[str, ...]
    support: tuple[tuple[str, str], ...] = ()


CASES = [
    Case(
        "typescript-lsp",
        "a.ts",
        'export const n: number = "x";\n',
        "not assignable",
        ("tsc", "python3"),
        (("tsconfig.json", '{"compilerOptions":{"strict":true}}'),),
    ),
    Case(
        "rust-lsp",
        "src/main.rs",
        "fn main( {}\n",
        "expected",
        ("rust-analyzer",),
        (
            (
                "Cargo.toml",
                '[package]\nname = "a"\nversion = "0.0.0"\nedition = "2024"\n',
            ),
        ),
    ),
    Case(
        "python-lsp",
        "a.py",
        'count: int = "x"\n',
        "not assignable",
        ("basedpyright-langserver",),
    ),
    Case(
        "shell-lsp",
        "a.sh",
        "#!/bin/sh\necho $1\n",
        "Double quote",
        ("bash-language-server", "shellcheck"),
    ),
    Case(
        "json-lsp",
        "a.json",
        '{"a": 1, "a": 2}\n',
        "Duplicate object key",
        ("vscode-json-language-server",),
    ),
    Case("yaml-lsp", "a.yaml", "a: 1\na: 2\n", "unique", ("yaml-language-server",)),
    Case("toml-lsp", "a.toml", "[a]\nb = 1\nb = 2\n", "duplicate", ("tombi",)),
    Case(
        "postgres-lsp",
        "a.sql",
        "selec 1;\n",
        "syntax error",
        ("postgres-language-server",),
    ),
]


def substitute(value: Any, plugin: Path, project: Path) -> Any:
    if isinstance(value, dict):
        return {k: substitute(v, plugin, project) for k, v in value.items()}
    if isinstance(value, list):
        return [substitute(item, plugin, project) for item in value]
    if not isinstance(value, str):
        return value
    manifest = json.loads(
        (plugin / ".claude-plugin/plugin.json").read_text(encoding="utf-8")
    )
    defaults = {
        key: str(option.get("default", ""))
        for key, option in manifest.get("userConfig", {}).items()
    }
    value = value.replace("${CLAUDE_PLUGIN_ROOT}", str(plugin))
    value = value.replace("${CLAUDE_PROJECT_DIR}", str(project))
    return re.sub(r"\$\{user_config\.(\w+)\}", lambda m: defaults[m[1]], value)


def start(case: Case, project: Path) -> tuple[LspClient, str, str]:
    missing = [name for name in case.needs if shutil.which(name) is None]
    if missing:
        pytest.skip(f"not installed: {', '.join(missing)}")
    plugin = REPO / "plugins" / case.plugin
    config = json.loads((plugin / ".lsp.json").read_text(encoding="utf-8"))
    [server] = substitute(config, plugin, project).values()
    for name, text in (*case.support, (case.file_name, case.text)):
        target = project / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")
    client = LspClient(
        [server["command"], *server.get("args", [])],
        project,
        server.get("settings"),
        server.get("env"),
    )
    response = client.initialize(server.get("initializationOptions"))
    assert "error" not in response, response["error"]
    path = project / case.file_name
    uri = client.open(path, server["extensionToLanguage"][path.suffix])
    return client, uri, path.suffix


@pytest.fixture
def stop_database_daemon() -> Any:
    yield
    if shutil.which("postgres-language-server"):
        subprocess.run(
            ["postgres-language-server", "stop"],
            capture_output=True,
            check=False,
            timeout=30,
        )


@pytest.mark.parametrize("case", CASES, ids=lambda case: case.plugin)
def test_server_reports_the_error(
    case: Case, tmp_path: Path, stop_database_daemon: None
) -> None:
    client, uri, _ = start(case, tmp_path)
    try:
        found = client.wait_for_diagnostics(uri, 90.0)
        messages = [d["message"] for d in found or []]
        assert any(case.expected.lower() in m.lower() for m in messages), messages
    finally:
        client.close()


def test_a_commented_tsconfig_is_not_reported_as_broken(tmp_path: Path) -> None:
    case = Case(
        "json-lsp",
        "tsconfig.json",
        '{\n  // note\n  "compilerOptions": {},\n}\n',
        "",
        ("vscode-json-language-server",),
    )
    client, uri, _ = start(case, tmp_path)
    try:
        found = client.wait_for_diagnostics(uri, 15.0)
        messages = [d["message"] for d in found or []]
        assert not [m for m in messages if "omma" in m], messages
    finally:
        client.close()


def test_typescript_errors_clear_after_a_fix(tmp_path: Path) -> None:
    client, uri, _ = start(CASES[0], tmp_path)
    try:
        assert client.wait_for_diagnostics(uri, 60.0)
        client.change(uri, 2, "export const n: number = 1;\n")
        assert client.wait_for_diagnostics(uri, 60.0, empty=True) == []
    finally:
        client.close()
    assert client.exit_code == 0
