import json
import os
import subprocess
from pathlib import Path
from typing import Any

import pytest

REPO = Path(__file__).resolve().parent.parent
PLUGINS = sorted(path for path in (REPO / "plugins").iterdir() if path.is_dir())
LSP_FIELDS = {
    "command",
    "args",
    "extensionToLanguage",
    "transport",
    "env",
    "initializationOptions",
    "settings",
    "workspaceFolder",
    "startupTimeout",
    "shutdownTimeout",
    "requestTimeout",
    "restartOnCrash",
    "maxRestarts",
    "diagnostics",
}


def load(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def servers(plugin: Path) -> dict[str, Any]:
    return load(plugin / ".lsp.json")


@pytest.mark.parametrize("plugin", PLUGINS, ids=lambda path: path.name)
def test_lsp_config_uses_only_documented_fields(plugin: Path) -> None:
    for name, server in servers(plugin).items():
        assert set(server) <= LSP_FIELDS, name
        assert server["command"] and " " not in server["command"]
        assert server["extensionToLanguage"]
        assert all(key.startswith(".") for key in server["extensionToLanguage"])


def test_no_extension_is_claimed_twice() -> None:
    claimed: dict[str, str] = {}
    for plugin in PLUGINS:
        for server in servers(plugin).values():
            for extension in server["extensionToLanguage"]:
                assert extension not in claimed, (extension, claimed.get(extension))
                claimed[extension] = plugin.name


def test_marketplace_lists_every_plugin_with_the_manifest_description() -> None:
    entries = load(REPO / ".claude-plugin" / "marketplace.json")["plugins"]
    assert sorted(entry["name"] for entry in entries) == [p.name for p in PLUGINS]
    for entry in entries:
        manifest = load(REPO / entry["source"] / ".claude-plugin" / "plugin.json")
        assert manifest["name"] == entry["name"]
        assert manifest["version"] == entry["version"]
        assert manifest["description"] == entry["description"]


@pytest.mark.parametrize("plugin", PLUGINS, ids=lambda path: path.name)
def test_hooks_run_an_executable_script_in_exec_form(plugin: Path) -> None:
    events = load(plugin / "hooks" / "hooks.json")["hooks"]
    assert list(events) == ["PostToolUse"]
    for group in events["PostToolUse"]:
        assert group["matcher"] == "Write|Edit"
        for hook in group["hooks"]:
            assert hook["args"] == []
            script = Path(hook["command"].replace("${CLAUDE_PLUGIN_ROOT}", str(plugin)))
            assert os.access(script, os.X_OK), script


@pytest.mark.parametrize("plugin", PLUGINS, ids=lambda path: path.name)
def test_every_plugin_ships_its_parts(plugin: Path) -> None:
    assert (plugin / "README.md").is_file()
    assert list((plugin / "skills").glob("*/SKILL.md"))
    assert list((plugin / "scripts").glob("*-gate.sh"))
    for library in ("hook-lib.sh", "gate-lib.sh"):
        copy = plugin / "scripts" / library
        assert not copy.is_symlink()
        assert copy.read_bytes() == (REPO / "shared" / library).read_bytes()


# core.symlinks=false checks a link out as a file that holds only its target path
def test_no_plugin_file_is_stored_as_a_symlink() -> None:
    staged = subprocess.run(
        ["git", "ls-files", "--stage", "--", "plugins", "shared"],
        cwd=REPO,
        capture_output=True,
        text=True,
        check=True,
    ).stdout.splitlines()
    assert staged
    assert [line for line in staged if line.startswith("120000 ")] == []


@pytest.mark.parametrize("plugin", PLUGINS, ids=lambda path: path.name)
def test_user_config_defaults_are_safe(plugin: Path) -> None:
    options = load(plugin / ".claude-plugin" / "plugin.json").get("userConfig", {})
    if "lint_on_edit" in options:
        assert options["lint_on_edit"]["default"] is False
    if "database_url" in options:
        assert "database-disabled.invalid" in options["database_url"]["default"]
