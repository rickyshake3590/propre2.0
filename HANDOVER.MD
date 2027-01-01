# ProPre2.0: handover

For anybody who works on this next, with Claude Code or without. Written for version 2.12.3 (1 January 2027).

## What it is

A timer app for church broadcasts and conferences. One Mac shows countdowns, count-ups, altar calls and messages on a big screen. Students and volunteers run it live, so **stable and obvious beats clever**. A phone can be a remote, and a second Mac can be linked as a backup.

## Start here

1. A Mac with macOS 13 or newer and Apple's command line tools (`xcode-select --install`). There are no packages to install: Swift, Perl and plain web pages.
2. `./make_desktop_app.command /tmp/try` builds the app into a folder. Without a folder it goes on the Desktop, and an older one there goes to the Trash.
3. To look at the dashboard only: `PROPRE_PORT=3300 PROPRE_HOST=127.0.0.1 PROPRE_DATA=/tmp/t/timers.json perl server.pl`, then open `http://127.0.0.1:3300`.
4. `tests/run.sh` before and after a change.

`README.md` is for people who use the app. `start_propre.command`, `stop_propre.command`, `watch_propre.sh` and `start_mirror.command` are the older way, in a browser.

Open Claude Code in this folder and it reads `CLAUDE.md`, which points here.

## The parts

| Part | Files | What it does |
|---|---|---|
| Mac app | `app/` | The window, menus, start and quit, logs, updates. It runs the two parts below as separate programs and starts them again if they stop. |
| Server | `server.pl` | Holds the slides and running timers, saves them, and answers the pages. Perl is on every Mac. Port 3000, or the next free one. |
| Big screen | `output-app/`, `output.html` | A window that fills the chosen screen. `Cover.swift` is Mirror: the same picture on the Mac's own screen. |
| Dashboard | `index.html`, `js/` | What the operator sees. The first lines of each file in `js/` say what it is for. |
| Phone | `remote.html` | The remote, for a phone on the same Wi-Fi that was paired with a QR code. |
| Link | `app/Link.swift`, rules in `server.pl`, `js/link.js`, `js/sync.js` | Keeps two Macs the same over a network cable. |
| Updates | `app/Update.swift`, `js/update.js` | Finds, checks and installs a new version. |
| First start | `js/setup.js`, `js/tour.js`, `timers.json`, `starter-settings.json` | The guide, the quick tour, and what a new Mac starts with. |
| Close big screen | `js/big-screen.js`, `output-app/main.swift` | Hides the big screen window and shows it again. |
| Backups | `js/days.js`, `keep_day` in `server.pl` | A copy for each day with a change, and Go back. |
| Name for phones | `app/PhoneName.swift`, `moveToName` in `remote.html` | An address that does not change. |
| Installer | `installer/`, `make_installer.command` | The .dmg for new Macs. |

A click travels like this: dashboard (or phone) → `server.pl` → `output.html` asks ten times a second → big screen.

### Where things are kept

`~/Library/Application Support/ProPre2.0`, never inside the app, so a new version cannot overwrite them:
`timers.json` (slides), `dashboard.json` (settings of the dashboard), `output-settings.json`, `link.json`, `remote.json` (paired phones), `fade.json`, `carry-on.json` (to go on after a crash), `logs/app.log`, and `Backups/` (the slides of the last 14 days with a change, for Go back).

`timers.json` and `starter-settings.json` **in this folder** are only the start for a Mac that has no slides yet. `use_my_setup.command` makes them from the slides and settings on your own Mac. They are public, so look at the names in them first.

### Who may do what

`server.pl` decides, never the pages. Only ProPre2.0's own pages on this Mac may change things (`own_page` and `is_local_client`). Every other computer, and every other website in a browser on this Mac, may only look at the big screen. A phone needs the key it got from the QR code. A name on a slide is always shown as text: use `escapeHtml()` in the dashboard. `tests/attack.py` tries to break all of this.

### Settings for tests

`PROPRE_PORT`, `PROPRE_HOST`, `PROPRE_DATA`, `PROPRE_SUPPORT` (the whole folder above), `PROPRE_LINK_DATA`, `PROPRE_OUTPUT_DATA`, and `PROPRE_TEST_ONE_SCREEN=1` (acts as if no other screen is connected).

## Rules that were decided. Please keep them.

**Live safety**
- One click on a slide always shows it. It stays until another one is chosen.
- Every change on the big screen is a crossfade, never through black. A saved edit too.
- Editing never touches a running timer. Only a new length or type does, and then the operator is asked: keep going, or start again.
- "Output off" is only black. Timers keep running. "Close big screen" gives the projector back to the desktop, and only a person opens it again: a click on a slide must never put the timer on top of a video. Tabs never change the big screen.
- A cable that falls out never covers the dashboard. Mirror starts by itself only when there was no screen at all.
- The Mac stays awake as long as the app is open.
- Nothing installs while the app is in use.

**Look and words**
- Orange = live, the time bar, and the dot for an update. Green = go or running. Red = careful. Grey = neutral. Yellow = Unsynced. Faded = cannot be clicked. Show a picture before you change colours.
- The live slide has a thick orange outline and no label. Previews are black, 16:9, with square corners.
- Linked / Unlinked / No link, never "live / standby". "Unpair" ends a pairing. One name for one thing.
- Short, plain words. The tour may joke. Clock in 12 hours.
- Size and position are fixed on purpose: there are no settings for them.

**Phone and Link**
- The phone can show, control, add and change, but never delete a slide. It can sync two linked Macs, which replaces the slides of one of them, after a backup. Undo there only takes back its own steps.
- Never use the Mac's own `.local` name for phones: macOS renames Macs. `app/PhoneName.swift` gives out a name of our own (`propre-xxxx.local`). The QR code holds the number, because some Wi-Fi does not pass names on; `remote.html` goes over to the name when it works, and back when it stops.
- Link is only over a cable. Linked Macs do not copy slides by themselves, unless a switch is on: "Sync slides before linking", or "Keep slides synced while linked" (only when one Mac was changed, never when both were).

## Things that cost us time

- In the app, replacing a button's text while the mouse is down loses the click. Use `putText()` for anything drawn often.
- macOS slows the dashboard down when it thinks nobody can see it. That is why the Mirror window is 99.9% solid, and why the real app must be tested on an unlocked Mac.
- Slides are drawn again when clicked, so do not wait for a `click` on one. `tour.js` uses `pointerup`.
- `localStorage` belongs to one port. `js/kept.js` and `dashboard.json` keep it when the port changes.
- A setting in `localStorage` must start with `propre_`, or it is not kept.
- Test copies of the app have their own identity (`com.propre.timers.test`). With the real one, macOS can open a test copy when somebody opens ProPre2.0. This happened once.
- Signals on macOS: SIGSTOP is 17 and SIGCONT is 19.
- Server memory grows about 3 KB for each edit and is free again after quitting. Harmless.

## Tests

`tests/run.sh` runs all of them on a copy, four at a time. `tests/run.sh livedit tour` runs only those. `tests/run.sh --update` builds real apps and lets them update themselves: good, damaged, fake, too old, broken, cancelled, and more.

Not covered by tests, so try these by hand: a real phone, unplugging a real HDMI cable, an Intel Mac, two real Macs on a cable, and installing with the real installer.

## Making a new version

1. In `app/Info.plist`, raise `CFBundleShortVersionString` (2.13) and `CFBundleVersion` (15).
2. Write what is new at the top of `CHANGELOG.md`, as `## 2.13 (date)`. People see this text in the app and on GitHub.
3. `tests/run.sh`, and `tests/run.sh --update` if anything about updates changed.
4. `./make_update.command`. It makes a folder on the Desktop with the installer (.dmg), the `.update` file and the text for the release.
5. Check that `README.md` and this file are still right. Commit and push your branch. Then make a GitHub release with the tag `v2.13` **on that branch**, and add the .dmg and the .update file. If you run step 4 in a Terminal after pushing, it offers to do this for you.

As soon as the release is published (not as a draft or pre-release), every Mac with 2.12 or newer offers it.

### The update key

Updates are signed. The secret key is **not here**, and must never be: anybody who has it can send an app to every Mac. It is on the Mac of the maintainer, in `~/Library/Application Support/ProPre2.0 update key/update-key.txt`. The public half is `ProPreUpdateKey` in `app/Info.plist`.

If you take over releases, get that file from the maintainer in person, for example on a USB stick. Without it you can still build the app and the installer, but installed copies refuse your updates. If the key is lost, make a new one (empty `ProPreUpdateKey`, then run `make_update.command`), and everybody has to install once more by hand.

The app is not registered with Apple, so the first installation on a Mac needs "Open Anyway". An Apple Developer account would end that.

### How an update works

`Update.swift` asks GitHub for the newest release, downloads the `.update` file, and checks the signature, the version, the macOS it needs and that it starts. Then the new app is put beside the old one, and they change places in one step at the very end of quitting. The new one has a minute to show its dashboard. If it does not, the old one is put back and opened. The old one goes to the Trash only when the new one works. Slides and settings are not part of this.

## Branches

- `main`: the older version that runs in a browser.
- `staging`: also the older version. **GitHub Pages serves the public web page from it**, so a push there changes that page.
- `mac-app`: the Mac app, with everything here. Releases are made from this branch until somebody decides to merge it.

## Ideas for later

- An Apple Developer account, for no warnings at all.
- A "ready check" before a service: screen, output, charger, phone and linked Mac on one page.
- More than two linked Macs.
- Choosing which phones may edit.
