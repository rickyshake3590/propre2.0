# ProPre2.0

Timers for the big screen, made for church services and conferences. Countdowns, count-ups, altar calls, messages and a clock. You control it from a Mac or from your phone.

![The dashboard: slides in the middle, the big screen and the timers on the right](docs/dashboard.png)

## Download

**[Get the newest version](https://github.com/rickyshake3590/propre2.0/releases/latest)**, for macOS 13 or newer, Intel and Apple silicon.

1. Under Assets, download the file that ends in **.dmg** and open it. (The .update file is for the app itself. You do not need it.)
2. Double-click **Install ProPre2.0**.
3. If macOS says it could not check the file, press **Done**. Open System Settings > Privacy & Security, scroll down, and press **Open Anyway**. The app is not registered with Apple, so this is normal the first time.
4. Open ProPre2.0 from Applications. A short guide and a quick tour show you around.

## Use it

| You want to | Do this |
|---|---|
| Show a slide | Click it. The orange outline is what the big screen shows. |
| Start or pause | Press the round button in Timer Controls, or Space. |
| Change the time | Drag the bar, or press Jump and type the time. |
| Change a slide's length | Hold Command and click the slide twice, or right-click it, then Change length. |
| Make a slide | Pick a template on the left, then press Create. |
| Change a slide | Open Edit. A running timer keeps its time, unless you say otherwise. |
| Make the screen black | Press Output on. Press it again to come back. Timers keep running. |
| Use the projector for something else | Right-click Output, then Close big screen. |
| Use your phone | Settings > Phone remote > Connect a phone. Scan the code on the same Wi-Fi. |
| No second screen | Settings > Big screen > Mirror. Esc or the X to leave. |
| Use two Macs | Connect them with a network cable, then Settings > Link to a Mac. |
| Keep two Macs the same | Press Sync now after a change, or turn on Settings > Link to a Mac > Keep slides synced while linked, on both Macs. |
| Undo | Command-Z |
| Get old slides back | Settings > Slides & backups > Go back |
| Take slides to another Mac | Settings > Slides & backups > Export slides |

Keys can be changed in Settings > Keys.

## Updates

From version 2.12, the app updates itself, but only when you say so: Settings > Updates & help. Version 2.11 and older need the installer one more time. Your own slides and settings always stay.

## If something is wrong

- **Nothing on the big screen:** is the button at the top "Output on"? In System Settings > Displays, the screen must be an extended display, not a mirror.
- **The phone cannot connect:** the phone and the Mac must be on the same Wi-Fi. Guest Wi-Fi often blocks this.
- **Slides are gone or wrong:** press Command-Z, or go back to an earlier day in Settings > Slides & backups.
- **Anything else:** press Restart Output Window in the Output menu, or close the app and open it again. It goes on where it was after a crash.

## For developers

- [HANDOVER.MD](HANDOVER.MD): how it works, the rules that were decided, tests, and how to release. **Start here.**
- [CHANGELOG.md](CHANGELOG.md): what is new in each version.
- [CLAUDE.md](CLAUDE.md): for working on it with Claude Code.

The Mac app is on the `mac-app` branch. `main` and `staging` have the older version that runs in a browser.
