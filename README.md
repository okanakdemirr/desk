# Desk

One menu bar app for three things that used to be three apps:

| | Was | Desk |
|---|---|---|
| Mouse wheel | Mos | Smooth + reversed scrolling, mouse only (trackpad untouched). Tune: `defaults write com.okan.desk scroll.step 35` / `scroll.speed 3` / `scroll.duration 3.9` |
| Microphone | MuteKey | ⌘⇧W mutes/unmutes the input device (volume to 0, restored after); stays muted when the input device changes. The menu bar icon turns red while muted |
| Clipboard | Maccy | ⌘⇧V: last 100 copies + pins. Type to search, ↑↓, ↩ copies, ⌘1–9 recent, ⌘<letter> pinned, ⌥P pin, ⌥⌫ delete, esc. Rest the mouse on a row to see the whole text or a larger picture |

Password-manager and transient copies are never kept. History: `~/Library/Application Support/Desk/`.
Maccy's pins were imported once on first launch.

## Build

```sh
./build.sh   # swift build, Desk.app signed with the local "Desk Local Signing" identity, installed to ~/Applications
```

The stable local signature keeps the Accessibility grant (needed for scrolling) across rebuilds.
