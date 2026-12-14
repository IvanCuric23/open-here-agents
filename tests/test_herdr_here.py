"""Tests for herdr-here.ps1: the herdr-app command line it builds from an Explorer folder.

Runs the script in -DryRun mode, so nothing is sent to a Herdr window. Each test runs under
every PowerShell found (Windows PowerShell 5.1 is what Explorer starts; PowerShell 7 is optional).
Skipped off Windows, where the script does not apply.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

# The scripts sit in the repository root, one level above this tests folder.
SCRIPT = Path(__file__).resolve().parent.parent / "herdr-here.ps1"
SHELLS = [s for s in ("powershell", "pwsh") if shutil.which(s)]


def split_windows_args(command_line: str) -> list[str]:
    """Parse a Windows command line the way the C runtime (and Rust std) does."""
    import ctypes
    from ctypes import wintypes

    argc = ctypes.c_int()
    shell32 = ctypes.windll.shell32
    shell32.CommandLineToArgvW.restype = ctypes.POINTER(wintypes.LPWSTR)
    # CommandLineToArgvW treats the first token as the program name, so prepend one.
    argv = shell32.CommandLineToArgvW("prog " + command_line, ctypes.byref(argc))
    try:
        return [argv[i] for i in range(1, argc.value)]
    finally:
        ctypes.windll.kernel32.LocalFree(argv)


@unittest.skipUnless(sys.platform == "win32", "Windows Explorer integration")
@unittest.skipUnless(SHELLS, "no PowerShell on PATH")
class HerdrHereDryRunTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="herdr here "))  # a space in the path on purpose
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)

    def run_script(self, shell: str, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(SCRIPT), *args, "-DryRun"],
            capture_output=True,
            text=True,
            timeout=60,
        )

    def test_space_in_folder_named_after_folder(self) -> None:
        folder = self.tmp / "my app"
        folder.mkdir()
        for shell in SHELLS:
            with self.subTest(shell=shell):
                result = self.run_script(shell, "-Folder", str(folder))
                self.assertEqual(result.returncode, 0, result.stderr)
                args = split_windows_args(result.stdout.strip())
                self.assertEqual(args, ["do", "space.new", "--name", "my app", "--folder", str(folder)])

    def test_agent_passes_json_argv_intact(self) -> None:
        for shell in SHELLS:
            for agent in ("claude", "copilot"):
                with self.subTest(shell=shell, agent=agent):
                    result = self.run_script(shell, "-Agent", agent, "-Folder", str(self.tmp))
                    self.assertEqual(result.returncode, 0, result.stderr)
                    args = split_windows_args(result.stdout.strip())
                    self.assertEqual(args[-2:], ["--argv", f'["{agent}"]'])

    def test_unknown_agent_is_rejected(self) -> None:
        for shell in SHELLS:
            with self.subTest(shell=shell):
                result = self.run_script(shell, "-Agent", "notepad", "-Folder", str(self.tmp))
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("space.new", result.stdout)

    def test_trailing_quote_from_drive_root_is_removed(self) -> None:
        # Explorer passes "C:\" for a drive root; the backslash escapes the quote and leaves C:".
        drive = os.environ.get("SystemDrive", "C:")
        for shell in SHELLS:
            with self.subTest(shell=shell):
                result = self.run_script(shell, "-Folder", drive + '"')
                self.assertEqual(result.returncode, 0, result.stderr)
                args = split_windows_args(result.stdout.strip())
                self.assertEqual(args[3], drive)
                self.assertEqual(args[5], drive + "\\")

    def test_missing_folder_fails(self) -> None:
        for shell in SHELLS:
            with self.subTest(shell=shell):
                result = self.run_script(shell, "-Folder", str(self.tmp / "does-not-exist"))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Folder not found", result.stdout + result.stderr)


INSTALL = SCRIPT.with_name("install.cmd")
UNINSTALL = SCRIPT.with_name("uninstall.cmd")
# A throwaway key: the real menu lives under HKCU\Software\Classes\Directory and is never touched here.
TEST_CLASSES = r"Software\HerdrMenuTest\Directory"
# Herdr menu key -> agent it must start (None: a terminal only).
ENTRIES = {"HerdrHere": None, "HerdrHereClaude": "claude", "HerdrHereCopilot": "copilot"}
# Plain-terminal menu key -> agent it updates and starts (same keys as the older add-*-context-menu.bat).
TERMINAL_ENTRIES = {"ClaudeHere": "claude", "CopilotHere": "copilot"}
ALL_ENTRIES = set(ENTRIES) | set(TERMINAL_ENTRIES)


def delete_key_tree(root, path: str) -> None:
    import winreg

    try:
        with winreg.OpenKey(root, path) as key:
            while True:
                try:
                    child = winreg.EnumKey(key, 0)
                except OSError:
                    break
                delete_key_tree(root, path + "\\" + child)
        winreg.DeleteKey(root, path)
    except FileNotFoundError:
        pass


def run_install(target: Path, choice: str | None, answer: str = "") -> subprocess.CompletedProcess:
    """Runs install.cmd into the throwaway key and target folder; with no choice, answer goes to the prompt."""
    env = dict(
        os.environ,
        HERDR_MENU_TARGET=str(target),
        HERDR_MENU_CLASSES="HKCU\\" + TEST_CLASSES,
        HERDR_MENU_NOPAUSE="1",
    )
    args = ["cmd.exe", "/c", str(INSTALL)] + ([choice] if choice is not None else [])
    return subprocess.run(args, input=answer, capture_output=True, text=True, timeout=60, env=env)


def run_uninstall(target: Path) -> subprocess.CompletedProcess:
    """Runs uninstall.cmd against the throwaway key and target folder."""
    env = dict(
        os.environ,
        HERDR_MENU_TARGET=str(target),
        HERDR_MENU_CLASSES="HKCU\\" + TEST_CLASSES,
        HERDR_MENU_NOPAUSE="1",
    )
    return subprocess.run(["cmd.exe", "/c", str(UNINSTALL)], capture_output=True, text=True, timeout=60, env=env)


def registered_entries() -> set[str]:
    """Menu keys present under the throwaway key, on both the folder and the background menu."""
    import winreg

    found = []
    for place in ("shell", "Background\\shell"):
        names = set()
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, f"{TEST_CLASSES}\\{place}") as key:
                i = 0
                while True:
                    try:
                        names.add(winreg.EnumKey(key, i))
                    except OSError:
                        break
                    i += 1
        except FileNotFoundError:
            pass
        found.append(names)
    assert found[0] == found[1], f"folder and background menus differ: {found}"
    return found[0]


@unittest.skipUnless(sys.platform == "win32", "Windows Explorer integration")
class InstallChoiceTests(unittest.TestCase):
    """The installer adds only the chosen entries and removes the others."""

    def setUp(self) -> None:
        import winreg

        self.target = Path(tempfile.mkdtemp(prefix="herdr menu choice "))
        delete_key_tree(winreg.HKEY_CURRENT_USER, r"Software\HerdrMenuTest")
        self.addCleanup(shutil.rmtree, self.target, ignore_errors=True)
        self.addCleanup(delete_key_tree, winreg.HKEY_CURRENT_USER, r"Software\HerdrMenuTest")

    def test_claude_only_installs_one_entry(self) -> None:
        result = run_install(self.target, "2")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(registered_entries(), {"HerdrHereClaude"})

    def test_new_choice_replaces_old_one(self) -> None:
        self.assertEqual(run_install(self.target, "12345").returncode, 0)
        result = run_install(self.target, "34")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(registered_entries(), {"HerdrHereCopilot", "ClaudeHere"})

    def test_prompt_answer_is_used(self) -> None:
        result = run_install(self.target, None, "13\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Which right-click entries", result.stdout)
        self.assertEqual(registered_entries(), {"HerdrHere", "HerdrHereCopilot"})

    def test_prompt_enter_installs_all_five(self) -> None:
        result = run_install(self.target, None, "\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(registered_entries(), ALL_ENTRIES)

    def test_choice_with_command_characters_is_not_run(self) -> None:
        # As an argument and as a prompt answer: the text after & must never run as a command.
        for choice, answer in (("1&echo INJECTED", ""), (None, "1&echo INJECTED\n"), ("2|echo INJECTED", "")):
            with self.subTest(choice=choice, answer=answer):
                result = run_install(self.target, choice, answer)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("INJECTED", result.stdout + result.stderr)
                self.assertIn("not a valid choice", result.stdout)
                self.assertEqual(registered_entries(), set())

    def test_uninstall_removes_entries_and_script(self) -> None:
        self.assertEqual(run_install(self.target, "12345").returncode, 0)
        result = run_uninstall(self.target)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(registered_entries(), set())
        self.assertFalse((self.target / "herdr-here.ps1").exists())

    def test_invalid_choice_installs_nothing(self) -> None:
        for choice in ("6", "0", "1a", "2 3"):
            with self.subTest(choice=choice):
                result = run_install(self.target, choice)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("not a valid choice", result.stdout)
                self.assertEqual(registered_entries(), set())
                self.assertFalse((self.target / "herdr-here.ps1").exists())


@unittest.skipUnless(sys.platform == "win32", "Windows Explorer integration")
@unittest.skipUnless(shutil.which("powershell"), "Explorer runs Windows PowerShell")
class InstallCmdTests(unittest.TestCase):
    """Runs the real install.cmd into a throwaway registry key and runs what it registered."""

    @classmethod
    def setUpClass(cls) -> None:
        import winreg

        cls.winreg = winreg
        cls.target = Path(tempfile.mkdtemp(prefix="herdr menu target "))
        delete_key_tree(winreg.HKEY_CURRENT_USER, r"Software\HerdrMenuTest")
        # Registered before the install runs, so a failing install still cleans up.
        cls.addClassCleanup(shutil.rmtree, cls.target, ignore_errors=True)
        cls.addClassCleanup(delete_key_tree, winreg.HKEY_CURRENT_USER, r"Software\HerdrMenuTest")
        cls.install = run_install(cls.target, "12345")
        if cls.install.returncode != 0:
            raise AssertionError("install.cmd 12345 failed:\n" + cls.install.stdout + cls.install.stderr)

    def registered(self, place: str, entry: str) -> tuple[str, str]:
        """(menu text, command) stored for one entry; place is 'shell' or 'Background\\shell'."""
        path = f"{TEST_CLASSES}\\{place}\\{entry}"
        with self.winreg.OpenKey(self.winreg.HKEY_CURRENT_USER, path) as key:
            text = self.winreg.QueryValueEx(key, "")[0]
            self.assertEqual(self.winreg.QueryValueEx(key, "MultiSelectModel")[0], "Single")
        with self.winreg.OpenKey(self.winreg.HKEY_CURRENT_USER, path + "\\command") as key:
            return text, self.winreg.QueryValueEx(key, "")[0]

    def test_install_succeeds_and_copies_script(self) -> None:
        self.assertEqual(self.install.returncode, 0, self.install.stdout + self.install.stderr)
        self.assertTrue((self.target / "herdr-here.ps1").is_file())

    def test_each_entry_registers_folder_last_with_its_agent(self) -> None:
        for entry, agent in ENTRIES.items():
            for place, placeholder in (("shell", "%1"), ("Background\\shell", "%V")):
                with self.subTest(entry=entry, place=place):
                    text, command = self.registered(place, entry)
                    self.assertTrue(text.startswith("Open in Herdr"))
                    # The folder must be last: Explorer's C:\ escapes the closing quote.
                    self.assertTrue(command.endswith(f'-Folder "{placeholder}"'), command)
                    self.assertIn(f'-File "{self.target / "herdr-here.ps1"}"', command)
                    if agent:
                        self.assertIn(f"-Agent {agent} ", command)
                    else:
                        self.assertNotIn("-Agent", command)

    def test_plain_terminal_entries_match_the_older_bat_files(self) -> None:
        for entry, agent in TERMINAL_ENTRIES.items():
            for place, placeholder in (("shell", "%1"), ("Background\\shell", "%V")):
                with self.subTest(entry=entry, place=place):
                    text, command = self.registered(place, entry)
                    self.assertEqual(text, f"Open {agent.capitalize()} here")
                    self.assertEqual(command, f'cmd.exe /k cd /d "{placeholder}" & {agent} update & {agent}')

    def test_registered_command_on_drive_root_keeps_agent(self) -> None:
        drive = os.environ.get("SystemDrive", "C:")
        script = f'-File "{self.target / "herdr-here.ps1"}"'
        for entry, agent in ENTRIES.items():
            for place, placeholder in (("shell", "%1"), ("Background\\shell", "%V")):
                with self.subTest(entry=entry, place=place):
                    _, command = self.registered(place, entry)
                    line = (
                        command.replace(script, script + " -DryRun")
                        .replace(placeholder, drive + "\\")
                        .replace("-WindowStyle Hidden ", "")
                    )
                    # A string is passed to CreateProcess unchanged, exactly as Explorer passes it.
                    result = subprocess.run(line, capture_output=True, text=True, timeout=60)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    args = split_windows_args(result.stdout.strip())
                    self.assertEqual(args[5], drive + "\\")
                    expected = ["--argv", f'["{agent}"]'] if agent else ["--folder", drive + "\\"]
                    self.assertEqual(args[-2:], expected)


# Not covered here: the "no window open" branch (start herdr-app, then retry). Testing it would open a real
# Herdr window. It was checked by hand: with no window, herdr-app exits 2 ("no Herdr window at ..."); a
# refused command exits 1 with a JSON error, and the script only starts the app on exit code 2.

if __name__ == "__main__":
    unittest.main()
