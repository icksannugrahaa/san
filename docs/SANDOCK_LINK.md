# SanDock link

SanDock is a small screen (536 × 240) with one button, on the back of the iPhone or next to the Mac. SAN
tells it what the agents are doing, and its button approves a permission request or picks the answer to a
question, without unlocking anything.

Two ways to link it, off by default, one at a time (SanDock takes one connection):
- **iPhone** (App Store app): Settings → SanDock → "Link with SanDock". Works wherever the iPhone has the
  network, iPhone locked: the Mac → iCloud → iPhone → SanDock, and back.
- **Mac** (GitHub build): Settings → SanDock → "Link with SanDock". Direct, a few metres.

Shared: `SanApple/Sources/SanKit/SanDockLinkScreen.swift` (pure: what to show, what a press may decide).
Mac: `SanApple/Sources/App/SanDockLink/` — `SanDockLinkService.swift` (CoreBluetooth), `SanDockLinkSettings.swift`.
iPhone: `SanApple/Sources/Phone/SanDockBridge.swift` (see below).
Tests: `bash scripts/test-sandock-link.sh`.

## Bluetooth

SanDock advertises the name `SanDock` and one service:

| UUID | Direction | Content |
|---|---|---|
| `b07a0001-6d6f-6368-6900-626f74616e00` | service | |
| `b07a0002-…` | Mac → SanDock, write with response | the line to show (UTF-8, < 300 bytes) |
| `b07a0003-…` | SanDock → Mac, notify | the button's events |

The same lines and events also work over the USB cable (115 200 baud, one line each, ending in a newline).

## What SanDock shows: one line

    state|label|title|detail
    #token state|label|title|detail      (approvals and questions)

- `state`: `idle`, `working`, `thinking`, `approval`, `question`, `error`, `finished`, `sleeping`.
- `label`: agent and project in capitals (`CLAUDE CODE · SANDOCK`), ≤ 47 bytes.
- `title`: ≤ 95 bytes, wrapped on two lines, cut with "…".
- `detail`: ≤ 127 bytes. For `question`, the choices separated by `;` (2 to 4, ≤ 39 bytes each).
- Fields are on one line and never contain `|`; SAN replaces it with `/` and cuts long fields.

One screen at a time, the most urgent first:
1. the permission request on the island's card (`approval`, title "Run npm run build?" for a shell
   command, "Edit Button.tsx?" for a file);
2. the question Claude Code waits on, when it is one question with 2 to 4 short choices and one to pick
   (anything else stays on the Mac);
3. a session or n8n workflow in error, then one at work, then one that just finished;
4. otherwise `idle|SANDOCK|Sandroid is here.|Nothing running on your Mac.`

The demo mode of the island is not real: SanDock is told nothing runs.

## The button

| Event | Meaning |
|---|---|
| `approve\|#token` | short press on an approval (sent 350 ms after the release, once no second press came) |
| `deny\|#token` | double press on an approval (firmware 0.8.3+) |
| `choose\|i\|label\|#token` | button held on choice `i` (0-based) |
| `press` | a press with nothing to decide (SanDock's own little game) |
| `tick` | heartbeat, every 15 s while linked: decides nothing, wakes a locked iPhone |

The token is the start of the request id (8 letters or digits), sent with the screen. SAN applies a
decision only if its token is the one of the request still pending, and checks it again on the main
actor right before answering the hook, exactly as a click on the island's card does. A press on an old
screen never answers a newer request. SanDock denies only on a double press on the approval it shows, never
types, never answers what it was not shown; the Mac's own card keeps working all along. A denied action shows as "Denied" in the iPhone's
turn (it never ran).

## Pairing, and which SanDock

The first time an iPhone or a Mac links, SanDock shows a 6-digit code on its screen (a new random one for
each attempt) and the system asks for it (Bluetooth passkey entry, LE Secure Connections, bonded). SanDock's
characteristics need that encrypted, authenticated link: nothing can be written to its screen or heard
from its button without it, and nobody can pass for SanDock to a device that paired with the real one.
SAN says "Pairing: type the code shown on SanDock" until SanDock takes its first line, and retries the
write and the subscription every 1.5 s while the code is being typed.

SAN also remembers the first SanDock it paired with (its Bluetooth identifier) and only links to that one.
"Forget this SanDock" (Mac and iPhone settings) links the next one met; to pair again from scratch, also
remove SanDock from the system's Bluetooth settings, and send `forget` to SanDock over USB (it clears its
pairings).

## The iPhone, locked

`SanApple/Sources/Phone/SanDockBridge.swift`, with `UIBackgroundModes` `bluetooth-central` and
`remote-notification`:

- iCloud's pushes (the silent one for sessions, the alert one for approvals) wake the app: it fetches,
  and writes SanDock's new line before anything else;
- SanDock's events wake the app: a press becomes the same `Decision` / `Answer` record a tap sends, inside a
  background task; the Mac checks the fingerprint before applying it, as for a tap;
- the `tick` wakes the app every 15 s: when iOS holds back iCloud's quiet pushes, the app looks for news
  itself (at most every 8 s);
- state restoration (`CBCentralManagerOptionRestoreIdentifierKey`): when iOS ends the app to free memory,
  it relaunches it for SanDock;
- AccessorySetupKit: SanDock is picked once in the system's accessory sheet (Settings → SanDock → Find SanDock),
  and SAN only links to that one (no scanning around). Since iOS 26, iOS relaunches only apps that set
  their accessory up this way after the user swiped them away in the app switcher (TN3115), so SanDock stays
  linked with SAN closed. On iOS 18 to 25, a swipe stops the link until SAN is opened again.
  "Forget this SanDock" removes the accessory (iOS forgets the pairing too).

The screen comes from the sessions the Mac publishes (`SessionItem`): the newest approval (token: the
approval fingerprint), then the newest question, then the sessions. A press on SanDock does not ask for Face
ID: that is what the switch's description says.
