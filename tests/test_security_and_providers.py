"""Automated unit, security, and daemon lifecycle tests for ORBI.

Run with:
    python3 -m unittest discover -s tests -v
"""

from __future__ import annotations

import asyncio
import json
import os
from pathlib import Path
import stat
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT_DIR = Path(__file__).resolve().parent.parent
DAEMON_DIR = ROOT_DIR / "daemon"
sys.path.insert(0, str(DAEMON_DIR))

from db import StateDB  # noqa: E402
from icons import IconResolver  # noqa: E402
from orbid import (  # noqa: E402
    ORBIDaemon,
    ensure_config_initialized,
    is_valid_keybind_combo,
    resolve_config_path,
    resolve_runtime_dir,
    resolve_sock_path,
    save_config,
    validate_keybindings_map,
)
from providers import ProviderRouter  # noqa: E402
from providers.calc import CalcProvider  # noqa: E402
from providers.clipboard import ClipboardProvider  # noqa: E402
from providers.packages import PackagesProvider, is_valid_package_name  # noqa: E402
from providers.plugins import PluginsProvider  # noqa: E402
from providers.web_shell import WebShellProvider  # noqa: E402


class TestStateDBPermissionsAndRetention(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)
        self.data_dir = self.base / "data"
        self.cache_dir = self.base / "cache"
        self.db = StateDB(self.data_dir, self.cache_dir, max_clipboard=5, clipboard_ttl_days=7)

    def tearDown(self) -> None:
        self.db.conn.close()
        self.tmp.cleanup()

    def test_restrictive_permissions_on_dirs_db_and_images(self) -> None:
        self.assertEqual(stat.S_IMODE(self.data_dir.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(self.cache_dir.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE((self.cache_dir / "clipboard").stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE((self.data_dir / "state.db").stat().st_mode), 0o600)

        fake_png = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
        cid = self.db.add_clipboard_image(fake_png, "image/png")
        self.assertIsNotNone(cid)
        item = self.db.get_clipboard_item(cid)
        assert item is not None
        img_path = Path(item["image_path"])
        self.assertTrue(img_path.is_file())
        self.assertEqual(stat.S_IMODE(img_path.stat().st_mode), 0o600)

    def test_favorites_hidden_and_frecency(self) -> None:
        self.assertTrue(self.db.toggle_favorite("app:firefox"))
        self.assertIn("app:firefox", self.db.get_favorites())
        self.assertFalse(self.db.toggle_favorite("app:firefox"))
        self.assertNotIn("app:firefox", self.db.get_favorites())

        self.db.hide_app("app:foo")
        self.assertIn("app:foo", self.db.get_hidden())
        self.db.unhide_app("app:foo")
        self.assertNotIn("app:foo", self.db.get_hidden())

        self.db.hide_app("app:a")
        self.db.hide_app("app:b")
        self.db.unhide_all()
        self.assertEqual(self.db.get_hidden(), set())

        self.db.record_use("app:kitty")
        fmap = self.db.get_frecency_map()
        self.assertGreater(fmap.get("app:kitty", 0.0), 0.0)

    def test_clipboard_pin_delete_prune_and_ttl(self) -> None:
        ids = [self.db.add_clipboard_text(f"entry {i}") for i in range(7)]
        # max_clipboard=5 should prune oldest 2 unpinned entries
        items = self.db.list_clipboard(limit=20)
        self.assertEqual(len(items), 5)

        # Pin one item and clear unpinned
        pin_id = items[0]["id"]
        self.assertTrue(self.db.toggle_pin_clipboard(pin_id))
        self.db.clear_clipboard(keep_pinned=True)
        remaining = self.db.list_clipboard(limit=20)
        self.assertEqual([r["id"] for r in remaining], [pin_id])

        # Add an expired unpinned item and verify TTL pruning removes it while keeping pinned
        old_id = self.db.add_clipboard_text("ancient secret")
        assert old_id is not None
        old_ts = time.time() - (10 * 86400)
        self.db.conn.execute("UPDATE clipboard SET created_at = ? WHERE id = ?", (old_ts, old_id))
        self.db.conn.commit()
        removed = self.db.prune_expired_clipboard()
        self.assertEqual(removed, 1)
        self.assertIsNone(self.db.get_clipboard_item(old_id))
        self.assertIsNotNone(self.db.get_clipboard_item(pin_id))

        # Full wipe clears pinned too
        self.db.clear_clipboard(keep_pinned=False)
        self.assertEqual(self.db.list_clipboard(limit=20), [])


class TestCalculatorHardening(unittest.TestCase):
    def setUp(self) -> None:
        self.calc = CalcProvider()

    def test_valid_math_and_conversions(self) -> None:
        self.assertEqual(self.calc.evaluate("24 * 18", explicit=True)[0]["title"], "432")
        self.assertEqual(self.calc.evaluate("sqrt(144)", explicit=True)[0]["title"], "12")
        self.assertEqual(self.calc.evaluate("25% of 400", explicit=True)[0]["title"], "100")
        self.assertEqual(self.calc.evaluate("255 to hex", explicit=True)[0]["title"], "0xff")
        self.assertEqual(self.calc.evaluate("fact(5)", explicit=True)[0]["title"], "120")

    def test_dos_and_malicious_inputs_rejected(self) -> None:
        self.assertEqual(self.calc.evaluate("1+" * 120 + "1", explicit=True), [])
        self.assertEqual(self.calc.evaluate("(" * 35 + "1" + ")" * 35, explicit=True), [])
        self.assertEqual(self.calc.evaluate("+" * 35 + "1", explicit=True), [])
        self.assertEqual(self.calc.evaluate("fact(100000)", explicit=True), [])
        self.assertEqual(self.calc.evaluate("fact(-5)", explicit=True), [])
        self.assertEqual(self.calc.evaluate("fact(2.5)", explicit=True), [])
        self.assertEqual(self.calc.evaluate("1 << 100000", explicit=True), [])
        self.assertEqual(self.calc.evaluate("9 ** 9 ** 9", explicit=True), [])
        self.assertEqual(self.calc.evaluate("pow(2, 5000)", explicit=True), [])
        self.assertEqual(self.calc.evaluate("__import__('os').system('id')", explicit=True), [])

    def test_delete_action_rejected(self) -> None:
        res = self.calc.execute("calc:42", "delete")
        self.assertFalse(res["ok"])
        self.assertFalse(res["close"])


class TestPackagesValidation(unittest.TestCase):
    def test_package_name_validation(self) -> None:
        for good in ("neovim", "qt6-base", "python-gobject", "lib32-mesa", "gcc-libs", "g++", "foo@1.2_bar"):
            self.assertTrue(is_valid_package_name(good), f"expected valid: {good}")
        for bad in ("", "-S", "--noconfirm", "vim; rm -rf /", "vim && id", "$(whoami)", "`id`", "a b", "UPPER"):
            self.assertFalse(is_valid_package_name(bad), f"expected invalid: {bad}")

    def test_injection_and_delete_action_never_spawn_process(self) -> None:
        prov = PackagesProvider({})
        with patch("providers.packages.subprocess.Popen") as popen:
            res_del = prov.execute("pkg:extra/neovim:0", "delete")
            self.assertFalse(res_del["ok"])
            res_inj = prov.execute("pkg:extra/neovim;id:0", "install")
            self.assertFalse(res_inj["ok"])
            res_flag = prov.execute("pkg:extra/--noconfirm:0", "install")
            self.assertFalse(res_flag["ok"])
            popen.assert_not_called()

    def test_installed_package_enter_inspects_never_removes_and_remove_is_explicit(self) -> None:
        prov = PackagesProvider({})
        with patch("providers.packages.subprocess.Popen") as popen:
            # Plain Enter (default) on an installed package MUST inspect info, NEVER remove
            res_def = prov.execute("pkg:extra/neovim:1", "default")
            self.assertTrue(res_def["ok"])
            cmd_def = " ".join(popen.call_args[0][0])
            self.assertIn("pacman -Si", cmd_def)
            self.assertNotIn("-Rns", cmd_def)

            # Explicit 'remove' on installed package runs sudo pacman -Rns
            res_rm = prov.execute("pkg:extra/neovim:1", "remove")
            self.assertTrue(res_rm["ok"])
            cmd_rm = " ".join(popen.call_args[0][0])
            self.assertIn("sudo pacman -Rns -- neovim", cmd_rm)

            # Explicit 'remove' on uninstalled package is rejected
            popen.reset_mock()
            res_bad = prov.execute("pkg:extra/neovim:0", "remove")
            self.assertFalse(res_bad["ok"])
            popen.assert_not_called()

        help_item = prov.search("")[0]
        self.assertNotIn("+ AUR", help_item["subtitle"])


class TestCtrlDAndActionAllowlists(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.db = StateDB(base / "data", base / "cache")
        self.icons = IconResolver()
        self.cfg = {"clipboard_watch": False, "plugins_enabled": True}
        self.router = ProviderRouter(ROOT_DIR, self.db, self.icons, self.cfg)
        # Seed a mock app
        self.router.apps.by_id["app:test"] = {
            "id": "app:test",
            "name": "TestApp",
            "exec": "echo should-not-run",
            "terminal": False,
            "workdir": "",
            "actions": [],
        }

    def tearDown(self) -> None:
        self.db.conn.close()
        self.tmp.cleanup()

    def test_ctrl_d_delete_action_blocked_across_non_destructive_providers(self) -> None:
        with (
            patch("providers.apps.subprocess.Popen") as p_apps,
            patch("providers.web_shell.subprocess.Popen") as p_ws,
            patch("providers.packages.subprocess.Popen") as p_pkg,
            patch("providers.calc.subprocess.Popen") as p_calc,
            patch("providers.emoji.subprocess.Popen") as p_emoji,
        ):
            for provider, item_id in (
                ("apps", "app:test"),
                ("shell", "shell:rm -rf /tmp/x"),
                ("web", "web:https://example.com"),
                ("packages", "pkg:extra/neovim:0"),
                ("calc", "calc:42"),
                ("emoji", "emoji:✨"),
                ("plugins", "plug:demo:item1"),
            ):
                res = self.router.execute(provider, item_id, "delete")
                self.assertFalse(res.get("ok"), f"{provider} must reject delete action")
                self.assertFalse(res.get("close"), f"{provider} must not close on rejected delete")
            p_apps.assert_not_called()
            p_ws.assert_not_called()
            p_pkg.assert_not_called()
            p_calc.assert_not_called()
            p_emoji.assert_not_called()

    def test_web_rejects_non_http_schemes(self) -> None:
        ws = WebShellProvider({})
        with patch("providers.web_shell.subprocess.Popen") as popen:
            self.assertFalse(ws.execute_web("web:file:///etc/passwd", "open")["ok"])
            self.assertFalse(ws.execute_web("web:javascript:alert(1)", "open")["ok"])
            popen.assert_not_called()

    def test_qml_removed_legacy_shortcuts_and_restricted_delete(self) -> None:
        qml = (ROOT_DIR / "ui" / "shell.qml").read_text(encoding="utf-8")
        for removed in ("Qt.Key_Tab", "Qt.Key_Backtab", "Qt.Key_PageUp", "Qt.Key_PageDown", "Qt.Key_D)", "Qt.Key_N)", "Qt.Key_P)"):
            self.assertNotIn(removed, qml, f"Legacy shortcut {removed} should be removed from shell.qml")
        idx = qml.find("root.keybindings.delete")
        self.assertGreater(idx, 0)
        snippet = qml[idx : idx + 700]
        self.assertIn('provider === "clipboard"', snippet)
        self.assertIn('provider === "windows"', snippet)

        settings_qml = (ROOT_DIR / "ui" / "components" / "SettingsOverlay.qml").read_text(encoding="utf-8")
        self.assertIn("KEYBINDINGS", settings_qml)
        self.assertIn("startKeybindCapture", settings_qml)
        self.assertIn("resetKeybindings", settings_qml)

        # Verify Shift+Enter and Alt+1..3 hints are wired in shell.qml
        self.assertIn('isShift ? "alt" : "default"', qml)
        self.assertIn('wantHint = "Alt+"', qml)
        self.assertIn("acts[ai].hint === wantHint", qml)

    def test_shift_enter_alt_actions_never_misfire(self) -> None:
        # Package Inspect Info (alt) on an installed package MUST inspect, NEVER remove
        with patch("providers.packages.subprocess.Popen") as p_pkg:
            res = self.router.execute("packages", "pkg:extra/neovim:1", "alt")
            self.assertTrue(res["ok"])
            argv = p_pkg.call_args[0][0]
            joined = " ".join(argv)
            self.assertIn("pacman -Si", joined)
            self.assertNotIn("-Rns", joined)

        # Shell alt MUST wrap in terminal (not bare bash -c)
        with patch("providers.web_shell.subprocess.Popen") as p_sh:
            res = self.router.execute("shell", "shell:echo hi", "alt")
            self.assertTrue(res["ok"])
            argv = p_sh.call_args[0][0]
            self.assertNotEqual(argv[0], "bash")

        # Clipboard alt MUST pin (not copy)
        cid = self.db.add_clipboard_text("pin me")
        assert cid is not None
        with patch("providers.clipboard.subprocess.Popen") as p_clip:
            res = self.router.execute("clipboard", f"clip:{cid}", "alt")
            self.assertTrue(res["ok"])
            self.assertEqual(res.get("toast"), "Pinned")
            p_clip.assert_not_called()

    def test_app_search_fuzzy_word_generic_keywords_and_typo(self) -> None:
        mock_apps = [
            {
                "id": "app:google-chrome.desktop",
                "desktop_id": "google-chrome.desktop",
                "name": "Google Chrome",
                "generic": "Web Browser",
                "comment": "Access the Internet",
                "keywords": "web browser internet",
                "categories": ["Network", "WebBrowser"],
                "exec": "google-chrome-stable",
                "terminal": False,
                "workdir": "",
                "icon_name": "google-chrome",
                "icon_path": "",
                "actions": [],
                "category": "Browser",
            },
            {
                "id": "app:libreoffice-writer.desktop",
                "desktop_id": "libreoffice-writer.desktop",
                "name": "LibreOffice Writer",
                "generic": "Word Processor",
                "comment": "Create documents",
                "keywords": "document text office docx",
                "categories": ["Office", "WordProcessor"],
                "exec": "libreoffice --writer",
                "terminal": False,
                "workdir": "",
                "icon_name": "libreoffice-writer",
                "icon_path": "",
                "actions": [],
                "category": "Office",
            },
            {
                "id": "app:org.kde.dolphin.desktop",
                "desktop_id": "org.kde.dolphin.desktop",
                "name": "Dolphin",
                "generic": "File Manager",
                "comment": "Manage your files",
                "keywords": "files folders directory",
                "categories": ["System", "FileManager"],
                "exec": "dolphin",
                "terminal": False,
                "workdir": "",
                "icon_name": "system-file-manager",
                "icon_path": "",
                "actions": [],
                "category": "Files",
            },
        ]
        self.router.apps.apps = mock_apps
        self.router.apps.by_id = {a["id"]: a for a in mock_apps}

        # Word substring matches
        chrome_hits = [r["title"] for r in self.router.apps.search("chrome")]
        self.assertEqual(chrome_hits, ["Google Chrome"])

        writer_hits = [r["title"] for r in self.router.apps.search("writer")]
        self.assertEqual(writer_hits, ["LibreOffice Writer"])

        # Small typo tolerance ("chorme" -> Google Chrome, "writre" -> LibreOffice Writer)
        self.assertIn("Google Chrome", [r["title"] for r in self.router.apps.search("chorme")])
        self.assertIn("LibreOffice Writer", [r["title"] for r in self.router.apps.search("writre")])

        # Generic name & keywords at lower weight
        self.assertIn("Google Chrome", [r["title"] for r in self.router.apps.search("browser")])
        self.assertIn("LibreOffice Writer", [r["title"] for r in self.router.apps.search("docx")])

        # Unrelated app must not leak into clean search
        self.assertNotIn("Dolphin", chrome_hits)

    def test_missing_terminal_returns_clear_error_never_execs_auto(self) -> None:
        from terminal import TerminalNotFoundError, build_exec_argv, resolve_terminal

        with patch("terminal.shutil.which", return_value=None):
            self.assertIsNone(resolve_terminal({"terminal": "auto"}))
            with self.assertRaises(TerminalNotFoundError):
                build_exec_argv({"terminal": "auto"}, ["htop"])

            with patch("providers.web_shell.subprocess.Popen") as p_sh:
                res = self.router.execute("shell", "shell:echo hi", "alt")
                self.assertFalse(res["ok"])
                self.assertIn("terminal", res["error"].lower())
                p_sh.assert_not_called()

            with patch("providers.packages.subprocess.Popen") as p_pkg:
                res = self.router.execute("packages", "pkg:extra/neovim:1", "info")
                self.assertFalse(res["ok"])
                self.assertIn("terminal", res["error"].lower())
                p_pkg.assert_not_called()

    def test_apps_watcher_detects_new_and_removed_desktop_files(self) -> None:
        from providers.apps import AppsProvider

        with tempfile.TemporaryDirectory() as td:
            app_dir = Path(td)
            prov = AppsProvider(self.db, self.icons, {}, app_dirs=[app_dir])
            self.assertEqual(prov.apps, [])
            self.assertFalse(prov.check_for_changes())

            desktop_file = app_dir / "orbi-demo.desktop"
            desktop_file.write_text(
                "[Desktop Entry]\nType=Application\nName=ORBI Demo App\nExec=true\n",
                encoding="utf-8",
            )
            self.assertTrue(prov.check_for_changes())
            self.assertEqual([a["name"] for a in prov.apps], ["ORBI Demo App"])
            self.assertFalse(prov.check_for_changes())

            desktop_file.unlink()
            self.assertTrue(prov.check_for_changes())
            self.assertEqual(prov.apps, [])

    def test_app_uninstall_supports_pacman_flatpak_local_and_rejects_unknown(self) -> None:
        from subprocess import CompletedProcess
        from providers.apps import AppsProvider

        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            sys_desktop = base / "kitty.desktop"
            sys_desktop.write_text(
                "[Desktop Entry]\nType=Application\nName=Kitty\nExec=kitty\n",
                encoding="utf-8",
            )
            prov = AppsProvider(self.db, self.icons, {"keybindings": {"uninstall": "Ctrl+Shift+U"}}, app_dirs=[base])
            item = prov.search("kitty")[0]
            act_ids = [a["id"] for a in item["preview"]["actions"]]
            self.assertIn("uninstall", act_ids)

            # 1. Arch pacman/AUR owned .desktop -> interactive sudo pacman -Rns (NEVER --noconfirm)
            with patch("providers.apps.shutil.which", side_effect=lambda b: f"/usr/bin/{b}" if b in ("pacman", "kitty") else None), \
                 patch("providers.apps.subprocess.run", return_value=CompletedProcess(["pacman"], 0, "kitty\n", "")), \
                 patch("providers.apps.subprocess.Popen") as popen:
                res = prov.execute("app:kitty.desktop", "uninstall")
                self.assertTrue(res["ok"])
                self.assertTrue(res["close"])
                cmd_joined = " ".join(popen.call_args[0][0])
                self.assertIn("sudo pacman -Rns -- kitty", cmd_joined)
                self.assertNotIn("--noconfirm", cmd_joined)

            # 2. Flatpak app -> interactive flatpak uninstall (NEVER -y)
            fp_dir = base / ".local/share/flatpak/exports/share/applications"
            fp_dir.mkdir(parents=True)
            fp_desktop = fp_dir / "org.mozilla.firefox.desktop"
            fp_desktop.write_text(
                "[Desktop Entry]\nType=Application\nName=Firefox Flatpak\nExec=flatpak run org.mozilla.firefox\nX-Flatpak=org.mozilla.firefox\n",
                encoding="utf-8",
            )
            prov_fp = AppsProvider(self.db, self.icons, {}, app_dirs=[fp_dir])
            with patch("providers.apps.shutil.which", side_effect=lambda b: f"/usr/bin/{b}" if b in ("flatpak", "kitty") else None), \
                 patch("providers.apps.subprocess.Popen") as popen:
                res_fp = prov_fp.execute("app:org.mozilla.firefox.desktop", "uninstall")
                self.assertTrue(res_fp["ok"])
                cmd_fp = " ".join(popen.call_args[0][0])
                self.assertIn("flatpak uninstall --user -- org.mozilla.firefox", cmd_fp)
                self.assertNotIn(" -y", cmd_fp)

            # 3. Unmanaged .desktop (not pacman, not flatpak, not in ~/.local/share/applications) -> rejected safely
            with patch("providers.apps.shutil.which", return_value="/usr/bin/pacman"), \
                 patch("providers.apps.subprocess.run", return_value=CompletedProcess(["pacman"], 1, "", "error: No package owns")), \
                 patch("providers.apps.subprocess.Popen") as popen:
                res_unk = prov.execute("app:kitty.desktop", "uninstall")
                self.assertFalse(res_unk["ok"])
                popen.assert_not_called()

            # 4. Delete action MUST still remain blocked in Apps mode
            res_del = prov.execute("app:kitty.desktop", "delete")
            self.assertFalse(res_del["ok"])

    def test_windows_provider_lua_dispatch_legacy_fallback_and_errors(self) -> None:
        from subprocess import CompletedProcess
        from providers.windows import parse_hyprland_version

        self.assertEqual(parse_hyprland_version('{"version":"0.57.2"}'), (0, 57))
        self.assertEqual(parse_hyprland_version("Hyprland 0.54.1 built from branch"), (0, 54))

        # Hyprland 0.57+ -> Lua hl.dsp.* syntax
        wp = self.router.windows
        wp._use_lua_dispatch = None
        calls: list[list[str]] = []

        def fake_run_lua(cmd, **_kw):
            calls.append(list(cmd))
            if cmd[:2] == ["hyprctl", "version"]:
                return CompletedProcess(cmd, 0, '{"version":"0.57.2"}', "")
            if cmd[:2] == ["hyprctl", "activeworkspace"]:
                return CompletedProcess(cmd, 0, '{"id":3,"name":"3"}', "")
            return CompletedProcess(cmd, 0, "ok\n", "")

        with patch("providers.windows.subprocess.run", side_effect=fake_run_lua):
            self.assertTrue(wp.execute("win:0x1234abcd", "focus")["ok"])
            self.assertTrue(wp.execute("win:0x1234abcd", "move")["ok"])
            self.assertTrue(wp.execute("win:0x1234abcd", "delete")["ok"])
            self.assertFalse(wp.execute("win:not-a-hex;bad", "focus")["ok"])

        dispatch_cmds = [c[2] for c in calls if c[:2] == ["hyprctl", "dispatch"]]
        self.assertEqual(dispatch_cmds[0], 'hl.dsp.focus({ window = "address:0x1234abcd" })')
        self.assertEqual(dispatch_cmds[1], 'hl.dsp.window.move({ workspace = 3, window = "address:0x1234abcd" })')
        self.assertEqual(dispatch_cmds[2], 'hl.dsp.window.close({ window = "address:0x1234abcd" })')

        # Pre-0.57 -> legacy syntax
        wp._use_lua_dispatch = None
        legacy_calls: list[list[str]] = []

        def fake_run_legacy(cmd, **_kw):
            legacy_calls.append(list(cmd))
            if cmd[:2] == ["hyprctl", "version"]:
                return CompletedProcess(cmd, 0, '{"version":"0.54.0"}', "")
            return CompletedProcess(cmd, 0, "ok\n", "")

        with patch("providers.windows.subprocess.run", side_effect=fake_run_legacy):
            self.assertTrue(wp.execute("win:0xdeadbeef", "focus")["ok"])
        self.assertIn(["hyprctl", "dispatch", "focuswindow", "address:0xdeadbeef"], legacy_calls)

        # Non-zero exit or error stdout MUST fail and NOT report "Window closed"
        wp._use_lua_dispatch = True
        with patch(
            "providers.windows.subprocess.run",
            return_value=CompletedProcess(["hyprctl"], 7, "error: syntax error\n", ""),
        ):
            res = wp.execute("win:0xdeadbeef", "delete")
            self.assertFalse(res["ok"])
            self.assertIn("syntax error", res["error"])
            self.assertNotEqual(res.get("toast"), "Window closed")

    def test_keybinding_validation_blocks_bare_typing_keys_and_duplicates(self) -> None:
        for good in ("Ctrl+F", "Alt+H", "Ctrl+Shift+D", "Ctrl+,", "Delete", "Insert", "F2", "F12"):
            self.assertTrue(is_valid_keybind_combo(good), f"expected valid: {good}")
        for bad in ("A", "a", "1", "Shift+A", "Backspace", "Space", ",", "", "Super+A", "Ctrl+UnknownKey"):
            self.assertFalse(is_valid_keybind_combo(bad), f"expected invalid: {bad}")

        ok, _ = validate_keybindings_map({"favorite": "Ctrl+F", "delete": "Delete"})
        self.assertTrue(ok)
        ok_dup, err_dup = validate_keybindings_map({"favorite": "Ctrl+F", "hide": "ctrl+f"})
        self.assertFalse(ok_dup)
        self.assertIn("Duplicate", err_dup)
        ok_bare, _ = validate_keybindings_map({"delete": "A"})
        self.assertFalse(ok_bare)

    def test_qt6_qmllint_clean_when_installed(self) -> None:
        qmllint = Path("/usr/lib/qt6/bin/qmllint")
        if not qmllint.is_file():
            self.skipTest("Qt6 qmllint not installed")
        import subprocess
        r1 = subprocess.run(
            [
                str(qmllint),
                str(ROOT_DIR / "ui/components/ResultRow.qml"),
                str(ROOT_DIR / "ui/components/PreviewDrawer.qml"),
                str(ROOT_DIR / "ui/components/SettingsOverlay.qml"),
                str(ROOT_DIR / "ui/components/CardBackdropEffects.qml"),
                str(ROOT_DIR / "ui/components/BorderEffects.qml"),
                str(ROOT_DIR / "ui/components/LogoEasterEgg.qml"),
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(r1.returncode, 0, r1.stdout + r1.stderr)
        r2 = subprocess.run(
            [
                str(qmllint),
                "--import", "disable",
                "--unresolved-type", "disable",
                "--missing-type", "disable",
                "--unqualified", "disable",
                "--uncreatable-type", "disable",
                str(ROOT_DIR / "ui/shell.qml"),
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(r2.returncode, 0, r2.stdout + r2.stderr)


class TestPluginSafeguards(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.pdir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_rejects_world_writable_and_symlinks_and_respects_toggle(self) -> None:
        good = self.pdir / "good.sh"
        good.write_text("#!/bin/sh\necho '[{\"id\":\"1\",\"title\":\"Hi\"}]'\n", encoding="utf-8")
        os.chmod(good, 0o700)

        bad_ww = self.pdir / "world.sh"
        bad_ww.write_text("#!/bin/sh\necho '[]'\n", encoding="utf-8")
        os.chmod(bad_ww, 0o777)

        bad_link = self.pdir / "link.sh"
        bad_link.symlink_to(good)

        prov = PluginsProvider(self.pdir, {"plugins_enabled": True})
        self.assertIn("good", prov._plugin_scripts)
        self.assertNotIn("world", prov._plugin_scripts)
        self.assertNotIn("link", prov._plugin_scripts)
        self.assertFalse(prov.execute("plug:good:1", "delete")["ok"])

        disabled = PluginsProvider(self.pdir, {"plugins_enabled": False})
        self.assertEqual(disabled._plugin_scripts, {})
        self.assertFalse(disabled.execute("plug:good:1", "run")["ok"])


class TestDaemonSocketLifecycle(unittest.IsolatedAsyncioTestCase):
    async def test_socket_ping_query_config_and_clean_shutdown(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            sock_path = base / "orbi.sock"
            cfg_path = base / "config.json"
            save_config({"clipboard_watch": False, "max_results": 20}, cfg_path)
            self.assertEqual(stat.S_IMODE(cfg_path.stat().st_mode), 0o600)

            daemon = ORBIDaemon(
                sock_path=sock_path,
                data_dir=base / "data",
                cache_dir=base / "cache",
                config_path=cfg_path,
            )
            task = asyncio.create_task(daemon.run())
            for _ in range(40):
                if sock_path.exists():
                    break
                await asyncio.sleep(0.025)
            self.assertTrue(sock_path.exists())
            self.assertEqual(stat.S_IMODE(sock_path.stat().st_mode), 0o600)

            reader, writer = await asyncio.open_unix_connection(str(sock_path))

            async def rpc(payload: dict) -> dict:
                writer.write((json.dumps(payload) + "\n").encode("utf-8"))
                await writer.drain()
                line = await asyncio.wait_for(reader.readline(), timeout=3.0)
                return json.loads(line.decode("utf-8"))

            pong = await rpc({"cmd": "ping"})
            self.assertTrue(pong["ok"])

            calc_res = await rpc({"cmd": "query", "req_id": 1, "text": "=6*7"})
            self.assertEqual(calc_res["event"], "results")
            self.assertEqual(calc_res["items"][0]["title"], "42")

            upd = await rpc({"cmd": "update_config", "patch": {"border_anim": "aura"}})
            self.assertTrue(upd["ok"])
            self.assertEqual(stat.S_IMODE(cfg_path.stat().st_mode), 0o600)

            # Invalid bare-letter keybinding must be rejected by daemon
            bad_kb = await rpc({"cmd": "update_config", "patch": {"keybindings": {"delete": "A"}}})
            self.assertFalse(bad_kb["ok"])
            self.assertIn("Invalid keybinding", bad_kb.get("error", ""))

            # Save failure must propagate ok=False instead of silently claiming success
            with patch("orbid.save_config", side_effect=PermissionError("read-only")):
                fail_upd = await rpc({"cmd": "update_config", "patch": {"border_anim": "orbit"}})
                self.assertFalse(fail_upd["ok"])
                self.assertIn("Failed to save config", fail_upd.get("error", ""))
                self.assertEqual(daemon.config.get("border_anim"), "aura")

            clr = await rpc({"cmd": "clear_clipboard", "keep_pinned": False})
            self.assertTrue(clr["ok"])

            quit_res = await rpc({"cmd": "quit"})
            self.assertTrue(quit_res["ok"])

            writer.close()
            await writer.wait_closed()
            await asyncio.wait_for(task, timeout=3.0)
            self.assertFalse(sock_path.exists())

    def test_runtime_dir_fallback_is_per_user_0700(self) -> None:
        with patch.dict(os.environ, {"ORBI_RUNTIME_DIR": "", "XDG_RUNTIME_DIR": ""}, clear=False):
            rdir = resolve_runtime_dir()
            self.assertEqual(rdir.name, f"orbi-{os.getuid()}")
            self.assertEqual(stat.S_IMODE(rdir.stat().st_mode), 0o700)

    def test_unified_xdg_config_and_socket_env_resolution(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cfg_home = Path(td) / "xdg_cfg"
            sock_custom = Path(td) / "custom.sock"
            with patch.dict(
                os.environ,
                {"XDG_CONFIG_HOME": str(cfg_home), "ORBI_CONFIG_PATH": "", "ORBI_SOCK_PATH": str(sock_custom)},
                clear=False,
            ):
                cfg_p = resolve_config_path()
                self.assertEqual(cfg_p, cfg_home / "orbi" / "config.json")
                init_p = ensure_config_initialized(cfg_p)
                self.assertTrue(init_p.is_file())
                self.assertEqual(stat.S_IMODE(init_p.parent.stat().st_mode), 0o700)
                self.assertEqual(stat.S_IMODE(init_p.stat().st_mode), 0o600)
                self.assertEqual(resolve_sock_path(), sock_custom)

            # Symlink parent directory must be rejected by resolve_sock_path
            real_dir = Path(td) / "real"
            real_dir.mkdir(mode=0o700)
            link_dir = Path(td) / "link"
            link_dir.symlink_to(real_dir)
            with patch.dict(os.environ, {"ORBI_SOCK_PATH": str(link_dir / "orbi.sock")}, clear=False):
                with self.assertRaises(RuntimeError):
                    resolve_sock_path()

    async def test_clipboard_sensitivity_check_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            db = StateDB(base / "data", base / "cache")
            try:
                prov = ClipboardProvider(db, {"clipboard_watch": True})

                class FakeProc:
                    def __init__(self, rc: int, out: bytes, hang: bool = False) -> None:
                        self.returncode = rc
                        self._out = out
                        self._hang = hang
                        self.killed = False
                        self.waited = False

                    async def communicate(self):
                        if self._hang:
                            await asyncio.sleep(5.0)
                        return self._out, b""

                    def kill(self) -> None:
                        self.killed = True

                    async def wait(self) -> int:
                        self.waited = True
                        return -9

                # Non-zero exit -> fail closed (True)
                with patch("providers.clipboard.asyncio.create_subprocess_exec", return_value=FakeProc(1, b"")):
                    self.assertTrue(await prov._is_sensitive_clipboard())
                # Timeout -> kills & reaps subprocess and fails closed (True)
                hanging = FakeProc(0, b"", hang=True)
                with patch("providers.clipboard.asyncio.create_subprocess_exec", return_value=hanging):
                    self.assertTrue(await prov._is_sensitive_clipboard())
                self.assertTrue(hanging.killed)
                self.assertTrue(hanging.waited)
                # Exception / missing wl-paste -> fail closed (True)
                with patch("providers.clipboard.asyncio.create_subprocess_exec", side_effect=OSError("missing")):
                    self.assertTrue(await prov._is_sensitive_clipboard())
                # Password manager hint -> True
                with patch(
                    "providers.clipboard.asyncio.create_subprocess_exec",
                    return_value=FakeProc(0, b"text/plain\nx-kde-passwordManagerHint\n"),
                ):
                    self.assertTrue(await prov._is_sensitive_clipboard())
                # Normal text/plain -> False (safe to store)
                with patch(
                    "providers.clipboard.asyncio.create_subprocess_exec",
                    return_value=FakeProc(0, b"text/plain;charset=utf-8\n"),
                ):
                    self.assertFalse(await prov._is_sensitive_clipboard())
            finally:
                db.conn.close()

    async def test_clipboard_watcher_backs_off_and_stops_on_rapid_exits(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            db = StateDB(base / "data", base / "cache")
            try:
                prov = ClipboardProvider(db, {"clipboard_watch": True})
                prov._backoff_base = 0.01
                prov._max_rapid_failures = 4
                prov._rapid_exit_threshold = 2.0
                spawns = 0

                class InstantExitStdout:
                    async def readline(self) -> bytes:
                        return b""

                class InstantExitProc:
                    def __init__(self) -> None:
                        self.stdout = InstantExitStdout()
                        self.returncode = 1

                    async def wait(self) -> int:
                        return 1

                    def terminate(self) -> None:
                        pass

                async def fake_spawn(*_args, **_kwargs):
                    nonlocal spawns
                    spawns += 1
                    return InstantExitProc()

                with patch("providers.clipboard.asyncio.create_subprocess_exec", side_effect=fake_spawn):
                    await prov._watch_text()

                self.assertEqual(spawns, 4)
                self.assertIn("text", prov.watcher_errors)
                items = prov.search("")
                self.assertTrue(any(it["id"] == "clip:error" for it in items))
            finally:
                db.conn.close()

    async def test_corrupt_config_reports_error_and_is_never_overwritten(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            sock_path = base / "orbi.sock"
            cfg_path = base / "config.json"
            broken_text = '{ "accent_color": "#7baa4a", BROKEN JSON'
            cfg_path.write_text(broken_text, encoding="utf-8")

            daemon = ORBIDaemon(
                sock_path=sock_path,
                data_dir=base / "data",
                cache_dir=base / "cache",
                config_path=cfg_path,
            )
            self.assertIsNotNone(daemon.config_error)
            task = asyncio.create_task(daemon.run())
            for _ in range(40):
                if sock_path.exists():
                    break
                await asyncio.sleep(0.025)
            try:
                reader, writer = await asyncio.open_unix_connection(str(sock_path))

                async def rpc(payload: dict) -> dict:
                    writer.write((json.dumps(payload) + "\n").encode("utf-8"))
                    await writer.drain()
                    line = await asyncio.wait_for(reader.readline(), timeout=3.0)
                    return json.loads(line.decode("utf-8"))

                pong = await rpc({"cmd": "ping"})
                self.assertTrue(pong.get("config_error"))

                upd = await rpc({"cmd": "update_config", "patch": {"show_preview": False}})
                self.assertFalse(upd["ok"])
                self.assertIn("corrupt config", upd["error"].lower())
                # Broken file MUST remain completely untouched!
                self.assertEqual(cfg_path.read_text(encoding="utf-8"), broken_text)

                await rpc({"cmd": "quit"})
                writer.close()
                await writer.wait_closed()
            finally:
                await asyncio.wait_for(task, timeout=3.0)

    def test_config_validation_handles_invalid_types_without_crashing(self) -> None:
        from orbid import validate_and_normalize_config

        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            cfg_path = base / "config.json"
            cfg_path.write_text(
                json.dumps(
                    {
                        "clipboard_max_items": "lots",
                        "clipboard_ttl_days": -5,
                        "max_results": True,
                        "clipboard_watch": "yes",
                        "accent_color": 12345,
                    }
                ),
                encoding="utf-8",
            )
            cfg, warnings = validate_and_normalize_config(json.loads(cfg_path.read_text(encoding="utf-8")))
            self.assertEqual(cfg["clipboard_max_items"], 200)
            self.assertEqual(cfg["clipboard_ttl_days"], 0)
            self.assertEqual(cfg["max_results"], 100)
            self.assertIs(cfg["clipboard_watch"], False)
            self.assertEqual(cfg["accent_color"], "#7baa4a")
            self.assertGreaterEqual(len(warnings), 5)

            # Daemon MUST initialize cleanly with invalid field values instead of crashing
            daemon = ORBIDaemon(
                sock_path=base / "orbi.sock",
                data_dir=base / "data",
                cache_dir=base / "cache",
                config_path=cfg_path,
            )
            self.assertEqual(daemon.db.max_clipboard, 200)
            self.assertEqual(daemon.db.clipboard_ttl_days, 0)
            daemon.db.conn.close()

    async def test_second_daemon_respects_lock_and_preserves_active_socket(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            sock_path = base / "orbi.sock"
            cfg_path = base / "config.json"
            save_config({"clipboard_watch": False}, cfg_path)

            d1 = ORBIDaemon(sock_path=sock_path, data_dir=base / "data", cache_dir=base / "cache", config_path=cfg_path)
            t1 = asyncio.create_task(d1.run())
            for _ in range(40):
                if sock_path.exists():
                    break
                await asyncio.sleep(0.025)
            self.assertTrue(sock_path.exists())

            try:
                # Start a second daemon on the same socket -> must exit immediately WITHOUT touching sock_path
                d2 = ORBIDaemon(sock_path=sock_path, data_dir=base / "data", cache_dir=base / "cache", config_path=cfg_path)
                await asyncio.wait_for(d2.run(), timeout=2.0)

                # First daemon's socket must still exist and answer pings!
                self.assertTrue(sock_path.exists())
                reader, writer = await asyncio.open_unix_connection(str(sock_path))
                writer.write(b'{"cmd":"ping"}\n')
                await writer.drain()
                resp = json.loads((await asyncio.wait_for(reader.readline(), timeout=2.0)).decode("utf-8"))
                self.assertTrue(resp["ok"])

                writer.write(b'{"cmd":"quit"}\n')
                await writer.drain()
                await asyncio.wait_for(reader.readline(), timeout=2.0)
                writer.close()
                await writer.wait_closed()
            finally:
                await asyncio.wait_for(t1, timeout=3.0)


if __name__ == "__main__":
    unittest.main()
