# Game Booster

One file. Any game. Any Windows 10/11 PC or laptop. **Nothing to edit.**

Game Booster frees up your PC while you play. It switches to max power, turns on Game Mode, closes Microsoft background apps, pauses Windows background services and gives your game top priority. When the game closes, it puts everything back. It **never touches your in-game settings.**

## How to use

1. **[Download GameBooster.bat](https://github.com/XJIV/Game-Booster/releases/latest/download/GameBooster.bat)** (always the latest version). Release notes are on the [Releases page](https://github.com/XJIV/Game-Booster/releases/latest).
2. Double-click `GameBooster.bat`.
   - If Windows shows **"Windows protected your PC"**, click **More info**, then **Run anyway**. This appears for any downloaded script that isn't from a big company.
   - Click **Yes** on the admin prompt. The booster needs admin rights to change power and service settings.
3. Pick your game from the list. It shows your Steam, Epic and GOG games automatically. If your game isn't listed, pick **0 - I will start the game myself** and launch it any way you like.
4. Play. **Keep the booster window open.** When you quit the game, your settings and services are put back. Apps it closed stay closed until you open them.

## It adapts to your PC

On start it reads your CPU, RAM and graphics card, then picks a tier:

| Tier | When | What it does |
|---|---|---|
| **LOW** | under 12 GB RAM, 4 threads or fewer, or a GPU with under 4 GB | Boosts hardest: closes the most background apps, pauses 5 services, and lowers browser priority |
| **MID** | most gaming PCs | Closes Microsoft background apps (including Edge) and pauses 5 services |
| **HIGH** | 24 GB+ RAM, 12+ threads and a GPU with 8 GB+ | Light touch: closes only a few apps and pauses 3 services |

**Laptops on battery:** the power plan is left alone and you're reminded to plug in.

## What it changes (all temporary)

- **Power plan:** High Performance. If your PC hides that plan, it uses a temporary copy and deletes it afterwards.
- **Game Mode:** on. **Game DVR / background recording:** off.
- **Microsoft background apps closed:** OneDrive, Teams, Widgets, Phone Link and Edge Update. MID and LOW also close **Edge** (save anything open in it first), its WebView2 helpers, Xbox Game Bar helpers, Search and Start menu hosts (Windows reopens these by itself). LOW also closes Copilot and Cortana. Apps are closed at once, without asking, because the goal is the most performance for your game.
- **Background services paused:** telemetry (DiagTrack), Delivery Optimization (DoSvc), Windows Update (wuauserv), SysMain and Windows Search. Only services that were running get paused, and only those get restarted. Windows Update is left running while an update is installing, so the update can't break.
- **Priority:** your game is set to High and Spotify to Below Normal. LOW tier also sets browsers to Below Normal.

## What it never touches

- Your game's settings, graphics options or config files.
- **Discord**, so voice chat stays smooth.
- Game memory or game files. If a game's anti-cheat blocks the priority change, the booster just skips that step.

## If something goes wrong

- **You closed the booster window while playing:** run it again. It notices and puts your PC back first. What to put back is kept in the registry under `HKLM\SOFTWARE\GameBooster`, which only administrators can change, and the booster only restores the settings it changes itself.
- **Any step that can't be done on your PC** shows `SKIPPED` and the booster keeps going.

## Light vs HIGH

Game Booster comes in two editions. The boost is the same in both.

| | Light | HIGH |
|---|---|---|
| Files | `GameBooster.bat` | `GameBooster-HIGH.bat`, `GameBooster-HIGH.ps1` and `GameBooster.bat`, all in one folder |
| Looks | A console window | A dark "Radar Room" window: green terminal text, framed panels, a slowly moving radar background |
| What it changes | Everything listed above | Exactly the same. The HIGH window has no copy of the boost: it loads the functions of `GameBooster.bat` and runs them in the same order. A test checks this. |
| Admin rights | Asked for at the start | Asked for only when you press **BOOST** or **RESTORE NOW** |
| Before you boost | Shows your tier | Shows your tier and every app, service and setting it will touch (tabs **WHAT IT CHANGES** and **DEBLOAT**) |
| "Debloat" | Closes the Microsoft background apps and pauses the services listed above | The same, nothing more. Apps are closed, not uninstalled. Services are started again when the game closes. |
| Undo | When the game closes, or the next run | The same, plus **END BOOST** in the window, and **RESTORE NOW** if an earlier boost did not finish |

To use HIGH: put the three files in one folder, double-click `GameBooster-HIGH.bat`, pick your game, press **BOOST**, click **Yes** on the admin prompt. Keep the window open while you play.

`GameBooster-HIGH.bat -Preview` opens the window with a made-up PC so you can look around. **BOOST** is switched off there.

**MOTION** (top right) switches the animation: **LIVE**, **CALM** (half speed) or **OFF**. It stops when the window is minimized, and during a boost it also stops when the window is behind your game. If Windows animations are turned off, it starts paused. The animation uses a little CPU while it runs. If you want every last bit for your game, pick **OFF** or minimize the window.

### Antivirus (HIGH)

The HIGH files are plain text: open `GameBooster-HIGH.bat` and `GameBooster-HIGH.ps1` in Notepad to read every line. There is no .exe, nothing is downloaded, no window is hidden and no command is encoded. The launcher only runs the local file with `powershell -NoProfile -ExecutionPolicy Bypass -File`.

Some antivirus programs still warn about any script that asks for admin rights and stops services. To check the files yourself:

- Right-click a file and pick **Scan with Microsoft Defender**.
- Or compare the SHA256 with the list below: `Get-FileHash .\GameBooster-HIGH.ps1` in PowerShell.

SHA256 of this version (Windows line endings, as in the release):

```
BED4CD4EB07158D352B3FC08490A351C38CF2020B270AE7D77E17A7EE0DAFB28  GameBooster.bat
F27E269C7313B5DA57DD3498D52F8F689AC05881452F9E12C662267F660B1C34  GameBooster-HIGH.bat
75E58830E7F819C1AFA6BBFA7A34724E4D46FC474681BACF52D54B488CF861A0  GameBooster-HIGH.ps1
```

## For testing (optional)

Run the booster from a command prompt with `GameBooster.bat -tier low` (or `-tier mid`, `-tier high`) to force a tier.

Set `GB_DRYRUN=1` first to see what it would do without changing anything:

```bat
set GB_DRYRUN=1
GameBooster.bat
```

Tests: `powershell -NoProfile -ExecutionPolicy Bypass -File tests\GameBooster.Tests.ps1` and `tests\GameBooster-HIGH.Tests.ps1` (the HIGH window's logic, and that it runs the same steps as `GameBooster.bat`).

## License

[MIT](LICENSE): free to use, change and share. Keep the license notice with it.
