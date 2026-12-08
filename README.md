# Omarchy Window Switcher

macOS-style **Cmd+Tab** for [Omarchy](https://omarchy.org): hold Super, tap Tab, and you are in your previous window. The switch happens the instant Tab goes down, and a switcher showing your open windows stays up for as long as Super is held.

![The switcher with two windows open, the terminal highlighted](preview.png)

## How it works

- **Super+Tab** switches to your most recently used other workspace right away, and shows the switcher with that window highlighted.
- **Tab again** (still holding Super) moves on to the next one, again instantly. **Super+Shift+Tab** goes backwards.
- **Let go of Super** and the switcher disappears; you stay where you landed.
- A quick Super+Tab tap flips between your last two windows, just like on a Mac.
- One entry per workspace, most recently used first. Tiles side by side, tabbed groups and floating windows on a workspace all count as one entry; switching to it lands on the window you used there last. The label shows that window, plus how many others share the workspace (`+1`). Special workspaces (scratchpads) are left out.
- **Escape** closes the switcher; clicking an icon jumps there.

The window list is kept up to date in the background from Hyprland's events, so pressing Super+Tab never waits on anything.

## Dependencies

- Omarchy 4.5 / 4.6+ with the Omarchy shell (plugins in `~/.config/omarchy/plugins/`)
- The Lua Hyprland config (`~/.config/hypr/bindings.lua`), which provides `o.rebind` and `o.bind_hold`
- `hyprctl` (ships with Hyprland)

Nothing else to install.

## Install

1. Add and enable the plugin:

   ```bash
   omarchy plugin add https://github.com/the-Indefatigable/omarchy-window-switcher.git --enable
   ```

2. Bind the keys. Add this to the end of `~/.config/hypr/bindings.lua`:

   ```lua
   -- ── macOS-style window switcher (window switcher plugin) ───────────────────────
   -- Replaces Super+Tab / Super+Shift+Tab (Omarchy default: next / previous workspace).
   o.rebind("SUPER + TAB", "Window switcher: next window", hl.dsp.global("window-switcher:next"))
   o.rebind("SUPER + SHIFT + TAB", "Window switcher: previous window", hl.dsp.global("window-switcher:prev"))

   -- Backup for closing the switcher when Super is let go.
   local function switcher_hide()
     hl.dispatch(hl.dsp.global("window-switcher:commit"))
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
hyprctl globalshortcuts | grep window-switcher
```

You should see `next`, `prev` and `commit`. If not, make sure the plugin is enabled (`omarchy plugin list | grep window-switcher`) and run `omarchy restart shell`.

**Changes to the plugin's code don't show up.** The shell keeps the loaded version until it restarts: `omarchy restart shell`.

**Something else looks off.** Turn on logging and watch what the switcher does:

```bash
omarchy-shell shell call io.github.the-indefatigable.window-switcher setDebug 1
journalctl --user -f | grep window-switcher:
```

Logging turns itself off at the next shell restart.

## Uninstall

```bash
omarchy plugin remove io.github.the-indefatigable.window-switcher
```

Then delete the window switcher block from `~/.config/hypr/bindings.lua` to get Omarchy's Super+Tab workspace switching back.

## License

[MIT](LICENSE)
