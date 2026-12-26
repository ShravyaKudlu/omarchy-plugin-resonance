# Resonance — standalone spectrum + radio panel

A summoned Omarchy panel (**Super+Ctrl+M**) with a large cava spectrum
header and three tabs. It is no longer a bar widget — summon it when you
want it, close it with the ✕ (top-right of the card), `Esc`, or a click
outside.

- **Now Playing**: any MPRIS player — cover art, title/artist/album,
  transport (shuffle where the player supports it, prev/play-pause/stop/
  next), and a player picker. Opens by default.
- **Radio** (cliamp): live state line, search (type to search — single
  words work best with the radio-browser backend), station rows for
  curated Stations, your Favorites and History. Click a row's heart to
  favorite/unfavorite (right-click a row works too); click a row to play.
- **Settings** (gear): visual style grid — 23 styles (wave, bars, bloom,
  blocks, dots, blob, radar, tide, stars, helix, aurora, lightning,
  particles, pulse, ecg, vinyl, prism, cascade, kaleido, plinko,
  formation, pendulum, spiral) — plus sensitivity, FPS, and music-player
  picker. Settings persist to `~/.config/omarchy/mystaryo.media.json`.

Keys while open: `Space` play/pause, `Tab` switch tab, `←`/`→` cycle
visual style, `Esc` close.

## Files

- `manifest.json` — overlay plugin `mystaryo.media`, `keepLoaded`.
- `ResonancePanel.qml` — the panel: tabs, cliamp v3 IPC, MPRIS, settings.
- `Visualizer.qml` — the 23 cava painters.
- `cava.conf` — portable cava config; audio arrives via a `parecord`
  bridge into a private runtime fifo (cava 0.10.x native inputs read
  zeros on this system).

## Requires

- `cava`, `parecord`/`pactl` (libpulse), and the `cliamp` daemon
  (`cliamp -d`, auto-started from the Radio tab) for the radio features.
  Everything degrades gracefully without them.
- cliamp **v3** protocol (`queue.add`, `player.*`, `history.list`).
  The panel translates its calls to the v3 method names.

## Install

```bash
omarchy plugin add <this-repo-url> --enable
```

Installing this plugin does not remove, uninstall, or unpin cliamp (or
any other dock app). It only adds the panel; dock pinning is your own
`shell.json` dock configuration, whatever you choose it to be.

Then bind the shortcut in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + M", "Resonance", { panel = "mystaryo.media" })
```

Colors come live from the active Omarchy theme. No absolute paths, no
hardcoded home directory, no network beyond the stations you play.
