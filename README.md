# Omarchy Window Switcher

macOS-style **Cmd+Tab** for [Omarchy](https://omarchy.org): hold Super, tap Tab, and you are in your previous window. The switch happens the instant Tab goes down, and a switcher showing your open windows stays up for as long as Super is held.

![The switcher with two windows open, the terminal highlighted](screenshots/switcher.png)

## How it works

- **Super+Tab** switches to your most recently used other window right away, and shows the switcher with that window highlighted.
- **Tab again** (still holding Super) moves on to the next window, again instantly. **Super+Shift+Tab** goes backwards.
- **Let go of Super** and the switcher disappears; you stay where you landed.
- A quick Super+Tab tap flips between your last two windows, just like on a Mac.
- One entry per window, most recently used first. Windows tabbed together in a group count once. Windows on special workspaces (scratchpads) are left out.
- **Escape** closes the switcher; clicking an icon jumps to that window.

The window list is kept up to date in the background from Hyprland's events, so pressing Super+Tab never waits on anything.

## Requirements

An Omarchy install with the Omarchy shell (plugins in `~/.config/omarchy/plugins/`) and the Lua Hyprland config (`~/.config/hypr/bindings.lua`).

## Install

1. Add and enable the plugin:

   ```bash
   omarchy plugin add https://github.com/the-Indefatigable/omarchy-window-switcher.git --enable
   ```

2. Bind the keys. Add this to the end of `~/.config/hypr/bindings.lua`:

   ```lua
   -- ── macOS-style window switcher (map.switcher plugin) ───────────────────────
   -- Replaces Super+Tab / Super+Shift+Tab (Omarchy default: next / previous workspace).
   o.rebind("SUPER + TAB", "Window switcher: next window", hl.dsp.global("map-switcher:next"))
   o.rebind("SUPER + SHIFT + TAB", "Window switcher: previous window", hl.dsp.global("map-switcher:prev"))

   -- Backup for closing the switcher when Super is let go.
   local function switcher_hide()
     hl.dispatch(hl.dsp.global("map-switcher:commit"))
   end
   for _, key in ipairs({ "Super_L", "Super_R" }) do
     o.bind_hold("SUPER + " .. key, "Window switcher: Super down", function() end,
       "Window switcher: hide (Super released)", switcher_hide,
       { ignore_mods = true, non_consuming = true })
   end
   ```

   Check it loads cleanly:

   ```bash
   hyprctl reload && hyprctl configerrors
   ```

3. Restart the shell once so the plugin's shortcuts register:

   ```bash
   omarchy restart shell
   ```

This takes over Super+Tab and Super+Shift+Tab, which Omarchy uses for next/previous workspace by default. Super+1…0 still switch workspaces.

## Troubleshooting

**Nothing happens on Super+Tab.** Check the shortcuts are registered:

```bash
hyprctl globalshortcuts | grep map-switcher
```

You should see `next`, `prev` and `commit`. If not, make sure the plugin is enabled (`omarchy plugin list | grep map.switcher`) and run `omarchy restart shell`.

**Changes to the plugin's code don't show up.** The shell keeps the loaded version until it restarts: `omarchy restart shell`.

**Something else looks off.** Turn on logging and watch what the switcher does:

```bash
omarchy-shell shell call map.switcher setDebug 1
journalctl --user -f | grep map.switcher
```

Logging turns itself off at the next shell restart.

## Uninstall

```bash
omarchy plugin remove map.switcher
```

Then delete the window switcher block from `~/.config/hypr/bindings.lua` to get Omarchy's Super+Tab workspace switching back.

## License

[MIT](LICENSE)
