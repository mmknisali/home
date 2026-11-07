"""Regression tests for offline validation and instance discovery. No live IPC."""

import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPTS = Path(os.environ.get("DOTS_SCRIPT_ROOT", Path(__file__).resolve().parents[1] / "scripts"))
HYPR = Path(os.environ.get("DOTS_HYPR_ROOT", Path(__file__).resolve().parents[1] / "config/hypr"))
WAYBAR = Path(os.environ.get("DOTS_WAYBAR_ROOT", Path(__file__).resolve().parents[1] / "config/waybar"))


def load(name):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


reload_hyprland = load("reload-hyprland")
jsonc = load("jsonc-check")


class ReloadTests(unittest.TestCase):
    def test_runtime_directory_falls_back_to_uid(self):
        with patch.dict(os.environ, {}, clear=True):
            with patch.object(os, "getuid", return_value=1234):
                with patch.object(Path, "is_dir", return_value=True):
                    with patch.object(subprocess, "check_output", return_value="[]") as ipc:
                        self.assertEqual(reload_hyprland.main(), 0)
                        self.assertEqual(ipc.call_args.kwargs["env"]["XDG_RUNTIME_DIR"], "/run/user/1234")

    def test_no_graphical_session_does_not_call_ipc(self):
        with tempfile.TemporaryDirectory() as runtime:
            with patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime}, clear=True):
                with patch.object(subprocess, "check_output") as ipc:
                    self.assertEqual(reload_hyprland.main(), 0)
                    ipc.assert_not_called()

    def test_multiple_instances_without_signature(self):
        with tempfile.TemporaryDirectory() as runtime:
            Path(runtime, "hypr").mkdir()
            replies = [json.dumps([{"instance": "first"}, {"instance": "second"}]), "ok\n", "\n", "ok", ""]
            with patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime}, clear=True):
                with patch.object(subprocess, "check_output", side_effect=replies) as ipc:
                    self.assertEqual(reload_hyprland.main(), 0)
                    self.assertEqual(ipc.call_count, 5)
                    self.assertEqual(ipc.call_args_list[1].args[0], ["hyprctl", "-i", "first", "reload", "full-reset"])
                    self.assertEqual(ipc.call_args_list[3].args[0], ["hyprctl", "-i", "second", "reload", "full-reset"])
                    self.assertNotIn("HYPRLAND_INSTANCE_SIGNATURE", ipc.call_args.kwargs["env"])

    def test_empty_instance_list(self):
        for response in ("[]", "\n]\n\n"):
            with self.subTest(response=response), tempfile.TemporaryDirectory() as runtime:
                Path(runtime, "hypr").mkdir()
                with patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime}, clear=True):
                    with patch.object(subprocess, "check_output", return_value=response) as ipc:
                        self.assertEqual(reload_hyprland.main(), 0)
                        self.assertEqual(ipc.call_count, 1)

    def test_reload_or_config_errors_are_failures(self):
        for replies in (["not JSON"], ["null"], ["{}"], ['[{"instance":"first"}]', "error"], ['[{"instance":"first"}]', "ok", "invalid rule"]):
            with self.subTest(replies=replies), tempfile.TemporaryDirectory() as runtime:
                Path(runtime, "hypr").mkdir()
                with patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime}, clear=True):
                    with patch.object(subprocess, "check_output", side_effect=replies), patch("sys.stderr", new_callable=io.StringIO):
                        self.assertEqual(reload_hyprland.main(), 1)


class JsoncTests(unittest.TestCase):
    def test_comments_and_trailing_commas(self):
        raw = '{"url": "https://example.test", /* comment */ "items": [1, 2,],}'
        parsed = json.loads(jsonc.strip_trailing_commas(jsonc.strip_comments(raw)))
        self.assertEqual(parsed, {"url": "https://example.test", "items": [1, 2]})

    def test_root_garbage_is_not_a_trailing_comma(self):
        with self.assertRaises(ValueError):
            json.loads(jsonc.strip_trailing_commas("[],"))


class WaybarTests(unittest.TestCase):
    def test_css_imports_have_their_dependencies(self):
        styles = list(WAYBAR.rglob("*.css"))
        self.assertTrue(styles, "No styles found; the dependency test must not be vacuous")
        for style in styles:
            for dependency in re.findall(r"@import\s+['\"]([^'\"]+)['\"]", style.read_text()):
                with self.subTest(style=style, dependency=dependency):
                    self.assertTrue((style.parent / dependency).is_file())

    def test_hypr_command_targets_are_executable(self):
        targets = set()
        for config in WAYBAR.rglob("*"):
            if config.is_file() and config.suffix != ".css":
                targets.update(re.findall(r'\$HOME/\.config/hypr/([^"\s]+?\.(?:sh|py))', jsonc.strip_comments(config.read_text())))
        self.assertTrue(targets, "No command targets found")
        for target in targets:
            with self.subTest(target=target):
                self.assertTrue(os.access(HYPR / target, os.X_OK), f"Not executable: {target}")


class DesktopScriptTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.home = self.root / "home"
        self.wallpapers = self.home / "Pictures/wallpapers"
        self.wallpapers.mkdir(parents=True)
        self.wallpaper = self.wallpapers / "winter scene.png"
        self.wallpaper.touch()
        self.dots = self.root / "dots with spaces; $(exit 99)"
        self.dots.mkdir()
        self.log = self.root / "commands.jsonl"
        mock = self.bin / "mock"
        mock.write_text(f"#!{sys.executable}\n" + '''import json
import os
import sys
from pathlib import Path

name = Path(sys.argv[0]).name
with open(os.environ["COMMAND_LOG"], "a") as log:
    log.write(json.dumps([name, sys.argv[1:], os.getcwd()]) + "\\n")
if name == "kitty":
    os.execvp(sys.argv[2], sys.argv[2:])
elif name == "sudo":
    os.execvp(sys.argv[1], sys.argv[1:])
elif name == "rofi":
    print("winter scene.png")
elif name == "notify-send":
    sys.exit(int(os.environ["NOTIFY_STATUS"]))
elif name == "hyprctl" and sys.argv[1:] == ["-j", "monitors"]:
    print(os.environ["MONITORS"])
    sys.exit(int(os.environ["MONITORS_STATUS"]))
sys.exit(int(os.environ.get("FAIL_STATUS", "0")) if name in ("nix", "nixos-rebuild", "hyprctl") else 0)
''')
        mock.chmod(0o755)
        for name in ("hyprctl", "rofi", "notify-send", "kitty", "sudo", "nix", "nixos-rebuild"):
            (self.bin / name).symlink_to(mock)
        self.env = {
            **os.environ,
            "PATH": f"{self.bin}:{os.environ['PATH']}",
            "HOME": str(self.home),
            "DOTS_DIR": str(self.dots),
            "COMMAND_LOG": str(self.log),
            "FAIL_STATUS": "0",
            "NOTIFY_STATUS": "0",
            "MONITORS": '[{"name": "eDP-1"}, {"name": "HDMI-A-1"}]',
            "MONITORS_STATUS": "0",
        }

    def run_script(self, script):
        self.log.unlink(missing_ok=True)
        result = subprocess.run([shutil.which("bash"), str(HYPR / script)], env=self.env, capture_output=True, text=True)
        commands = [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []
        return result, commands

    def test_wallpaper_commands_use_current_api_and_preserve_spaces(self):
        for script in ("WallpaperSelect.sh", "WallpaperRandom.sh"):
            with self.subTest(script=script):
                result, commands = self.run_script(f"UserScripts/{script}")
                self.assertEqual(result.returncode, 0, result.stderr)
                requests = [command[1] for command in commands if command[0] == "hyprctl"]
                self.assertEqual(requests, [
                    ["-j", "monitors"],
                    ["hyprpaper", "wallpaper", f"eDP-1,{self.wallpaper}"],
                    ["hyprpaper", "wallpaper", f"HDMI-A-1,{self.wallpaper}"],
                ])

    def test_monitor_discovery_failure_does_not_send_wallpaper_requests(self):
        self.env["MONITORS_STATUS"] = "8"
        for script in ("WallpaperSelect.sh", "WallpaperRandom.sh"):
            with self.subTest(script=script):
                result, commands = self.run_script(f"UserScripts/{script}")
                self.assertEqual(result.returncode, 8)
                self.assertFalse(any(command[1][:1] == ["hyprpaper"] for command in commands))

    def test_wallpaper_ipc_failures_are_propagated(self):
        self.env["FAIL_STATUS"] = "7"
        for script in ("WallpaperSelect.sh", "WallpaperRandom.sh"):
            with self.subTest(script=script):
                result, _ = self.run_script(f"UserScripts/{script}")
                self.assertEqual(result.returncode, 7)

    def test_rebuild_passes_flake_as_one_literal_argument(self):
        result, commands = self.run_script("scripts/Distro_update.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        rebuild = next(command for command in commands if command[0] == "nixos-rebuild")
        self.assertEqual(rebuild[1], ["switch", "--flake", f"path:{self.dots}#clara"])
        self.assertIn("Rebuild completed successfully", result.stdout)

    def test_rebuild_failure_is_not_reported_as_success(self):
        self.env["FAIL_STATUS"] = "42"
        result, _ = self.run_script("scripts/Distro_update.sh")
        self.assertEqual(result.returncode, 42)
        self.assertIn("Rebuild failed (exit 42)", result.stderr)
        self.assertNotIn("successfully", result.stdout)

    def test_flake_update_runs_in_repository(self):
        result, commands = self.run_script("scripts/UpdateFlake.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        update = next(command for command in commands if command[0] == "nix")
        self.assertEqual(update, ["nix", ["flake", "update"], str(self.dots)])
        self.assertEqual(commands[-1][1][0], "Inputs updated")

    def test_flake_update_failure_is_not_reported_as_success(self):
        self.env["FAIL_STATUS"] = "23"
        result, commands = self.run_script("scripts/UpdateFlake.sh")
        self.assertEqual(result.returncode, 23)
        self.assertEqual(commands[-1][1][:2], ["--urgency=critical", "Flake update failed"])

    def test_notifications_do_not_control_update_execution_or_exit_status(self):
        self.env["NOTIFY_STATUS"] = "9"
        for script, command in (("Distro_update.sh", "nixos-rebuild"), ("UpdateFlake.sh", "nix")):
            for status in (0, 19):
                with self.subTest(script=script, status=status):
                    self.env["FAIL_STATUS"] = str(status)
                    result, commands = self.run_script(f"scripts/{script}")
                    self.assertEqual(result.returncode, status, result.stderr)
                    self.assertTrue(any(entry[0] == command for entry in commands))

    def test_missing_repository_does_not_start_an_update(self):
        self.env["DOTS_DIR"] = str(self.root / "missing")
        for script in ("Distro_update.sh", "UpdateFlake.sh"):
            with self.subTest(script=script):
                result, commands = self.run_script(f"scripts/{script}")
                self.assertEqual(result.returncode, 1)
                self.assertTrue(all(command[0] == "notify-send" for command in commands))


if __name__ == "__main__":
    unittest.main()
