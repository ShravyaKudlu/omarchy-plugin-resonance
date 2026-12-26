# Resonance — spectrum + radio panel for Omarchy

A summoned panel with a large cava spectrum header and three tabs.
Open it with its shortcut, close it with the ✕, `Esc`, or a click outside.

- **Now Playing**: any MPRIS player — cover art, title/artist/album,
  transport (shuffle where the player supports it, prev/play-pause/stop/
  next), and a player picker. Opens by default.
- **Radio** (cliamp): playing state, live search, and station rows for
  curated Stations, Favorites, and History. Heart toggles a favorite;
  clicking a row plays it. Radio and apps never play at the same time —
  starting one pauses the other, even across windows/displays.
- **Settings** (gear): 23 visual styles (wave, bars, bloom, blocks, dots,
  blob, radar, tide, stars, helix, aurora, lightning, particles, pulse,
  ecg, vinyl, prism, cascade, kaleido, plinko, formation, pendulum,
  spiral), sensitivity, FPS, and music-player picker.

Keys while open: `Space` play/pause, `Tab` switch tab, `←`/`→` cycle
style, `Esc` close. Settings persist to
`~/.config/omarchy/mystaryo.media.json`. Colors come live from the
active theme.

## Requires

- `cava`, `parecord`/`pactl`, and the `cliamp` daemon (`cliamp -d`,
  auto-started from the Radio tab) for radio features. Everything
  degrades gracefully without them.
- cliamp **v3** protocol (`queue.add`, `player.*`, `history.list`).

Installing this plugin does not remove, uninstall, or unpin cliamp or
any other app — it only adds the panel. Dock pinning stays your own
`shell.json` choice.

## Install

```bash
omarchy plugin add https://github.com/ShravyaKudlu/omarchy-plugin-resonance.git --enable
```

Bind the shortcut in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + M", "Resonance", { panel = "mystaryo.media" })
```

Then reload Hyprland (`hyprctl reload`).

## Update

Installed copies update in place:

```bash
omarchy plugin update mystaryo.media
```

(equivalently `git pull` inside `~/.config/omarchy/plugins/mystaryo.media`).
The panel hot-reloads on file changes; run
`omarchy-shell shell reloadPlugins` or restart the shell if it doesn't.

## Removal

```bash
omarchy plugin remove mystaryo.media
```

Optionally delete the shortcut line from `~/.config/hypr/bindings.lua`
and the settings file `~/.config/omarchy/mystaryo.media.json`.
