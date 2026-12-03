# Trackpad Notify

A macOS menu bar app that taps your MacBook’s built-in Force Touch trackpad for Zulip messages and ChatGPT Work events. Choose a pattern and color for each event in **Patterns…**.

Open **Haptics Explorer…** and click the graph to add taps. Drag a point to set its time and strength. Taps stay at least 35 ms apart. Drag the grip above a selected pulse left or right to adjust its **Width** from 1 to 10.5 ms in half-millisecond steps. The timeline draws pulse widths at 3× their time scale, centered on each peak. The detail beside Width shows the actual duration in milliseconds. **Tone** replaces the click with a pitched pulse of the same width (100–2,400 Hz) that rises and falls with the graph’s envelope. Slide it fully left for the original click. **Preview volume** applies to Play and Queue in the explorer. **Save to Patterns** updates **My Rhythm** wherever you’ve assigned it.

In **Patterns…**, **Global volume** sets the default. Choose a notification under **Editing** and enable **Override volume** to set its own volume for previews and incoming notifications.

## How a notification plays

| When the notification arrives | What the trackpad does |
| --- | --- |
| Fingers off | Plays the pattern from the arrival queue, then queues it again for your next touch. |
| Already touching | Plays it once from the touch queue. If you lift before it starts, it waits for your next touch. |

Both queues play newest first. The arrival queue waits **1.5 seconds** between patterns. The touch queue waits **200 ms** and drains while you keep touching. Lifting lets the current pattern finish and pauses the rest.

The icon takes the color of the newest alert waiting for touch. **Play** previews a pattern once. **Queue** and **Test Tap** follow the notification rules above.

## Build and set up

Build from the checkout on macOS 26 with Apple’s Command Line Tools.

```sh
./Scripts/test.sh
./Scripts/build.sh
```

Move `build/Trackpad Notify.app` to Applications and open it. **Start at Login** is enabled on first launch.

- **Zulip** uses its public Events API for DMs and personal mentions. Select your downloaded `zuliprc` in the menu, or save it at `~/.config/zulip/zuliprc` or `~/.zuliprc`. [Get your Zulip credentials](https://zulip.com/api/api-keys).
- **ChatGPT Work** can tap for completed turns and question cards even while focused. For approvals and blocking questions, run `python3 Scripts/install-codex-hooks.py "/Applications/Trackpad Notify.app"`, then trust the hooks in **ChatGPT → Settings → Hooks**.

## Public and private APIs

Apple’s public AppKit API offers preset haptics and can suppress feedback when fingers are lifted. A separate helper uses Apple’s **private MultitouchSupport framework** to detect contact and play custom pulses with fingers on or off the trackpad. [AppKit haptic feedback](https://developer.apple.com/documentation/appkit/nshapticfeedbackmanager).

Codex approval hooks use its documented lifecycle API. Turn completions and question cards come from read-only queries against Codex’s internal history database. The macOS banner fallback reads Notification Center’s internal database and may require Full Disk Access. OS or ChatGPT updates can change these private interfaces.
