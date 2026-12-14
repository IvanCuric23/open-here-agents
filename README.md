# open-here-agents

Right-click a folder in Windows Explorer and open it with a coding agent: in the
[Herdr](https://herdr.dev) desktop app, or in a plain terminal window.

| # | Entry | What it does |
|---|---|---|
| 1 | **Open in Herdr** | Adds a new **space** for that folder to the open Herdr desktop window. |
| 2 | **Open in Herdr + Claude** | The same, with Claude Code started in the space's first terminal. |
| 3 | **Open in Herdr + Copilot** | The same, with GitHub Copilot CLI started in the space's first terminal. |
| 4 | **Open Claude here** | A plain terminal window in that folder: `claude update`, then `claude`. No Herdr needed. |
| 5 | **Open Copilot here** | A plain terminal window in that folder: `copilot update`, then `copilot`. No Herdr needed. |

Pick only the entries you use: Claude users typically pick `4`, Copilot users `5`, Herdr users `2` or `3`.

Not affiliated with Herdr; it calls the `herdr-app` command the Herdr desktop app ships.

## Install

1. Download this repository (green **Code** button → **Download ZIP**, or a release zip) and unzip it.
2. Double-click `install.cmd`.
   If Windows warns about it: **More info** → **Run anyway**
   (or, before unzipping: right-click the zip → **Properties** → tick **Unblock**).
3. Type the numbers of the entries you want and press Enter, e.g. `4`, `24` or `2345`. Enter alone installs all five.
4. Right-click any folder (or empty space inside one) → **Show more options** (Windows 11) → pick the entry.

- Current user only, no admin rights needed. The entries live under `HKCU\Software\Classes\Directory`, and
  `herdr-here.ps1` is copied to `%LOCALAPPDATA%\herdr-context-menu\`.
- Change the choice: run `install.cmd` again. Entries you did not pick this time are removed.
- Without the question: pass the numbers, e.g. `install.cmd 24`.
- Remove everything: double-click `uninstall.cmd`.
- Entries 4–5 use the same registry keys as the older `add-claude-context-menu.bat` /
  `add-copilot-context-menu.bat`, so installing them replaces those instead of adding duplicates.

### Requirements

- Windows 10 or 11.
- Entries 1–3: the Herdr desktop app (`herdr-app.exe` on `PATH` or in `%LOCALAPPDATA%\Programs\herdr-app\`).
- Claude entries (2, 4): Claude Code (`claude` on `PATH`).
- Copilot entries (3, 5): GitHub Copilot CLI (`copilot` on `PATH`).

## How the Herdr entries work

```mermaid
flowchart LR
    A[Right-click folder] --> B["herdr-here.ps1 [-Agent claude|copilot] -Folder path"]
    B --> C["herdr-app do space.new --name folder --folder path"]
    C -->|window open| D[Space added to that window]
    C -->|no window| E[Start herdr-app, retry] --> D
```

- It never opens a second Herdr window. If none is open, it starts the Herdr desktop app and adds the space once
  the window answers (up to 30 seconds).
- The space is named after the folder.
- Errors are shown in a message box, because Explorer starts the script without a console window.

## Tests

```
python tests/test_herdr_here.py
```

Needs Python 3.10+ and Windows PowerShell (PowerShell 7 is used too when installed).

- Runs `herdr-here.ps1` with `-DryRun` and checks the command line it builds: folder names with spaces, the agent
  argument, an unknown agent, a drive root, a missing folder.
- Runs the real `install.cmd` and `uninstall.cmd` with different choices (argument and typed answer, invalid input,
  command characters such as `&`) into a throwaway key, `HKCU\Software\HerdrMenuTest`, deleted afterwards. Then
  runs every registered command on a drive root, exactly as Explorer would pass it.
- Sends nothing to a Herdr window. The "no window open" branch is not covered, because testing it would open a
  real window. `herdr-app` exits 2 when no window answers, and the script starts the app only on that code.

## License

[MIT](LICENSE)
