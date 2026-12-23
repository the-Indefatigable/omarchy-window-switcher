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

The window list is kept up to date in the background from Hyprland's events, so pressing Super+Tab never waits on anything. If Hyprland drops the event connection, the switcher reconnects by itself, and every press rechecks the real windows.

## Dependencies

- Omarchy 4.5 / 4.6+ with the Omarchy shell (plugins in `~/.config/omarchy/plugins/`)
- The Lua Hyprland config (`~/.config/hypr/bindings.lua`), which provides `o.rebind` and `o.bind`, on a Hyprland with `hl.is_key_down`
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
   -- After each press, check the real keyboard every 20 ms and hide the switcher once
   -- Super is up. The release event alone gets lost when Super is let go before the
   -- switcher has the keyboard (very fast taps), which left the box on screen.
   local switcher_watch = nil
   local function switcher_step(name)
     return function()
       hl.dispatch(hl.dsp.global("window-switcher:" .. name))
       if switcher_watch then switcher_watch:set_enabled(false) end
       local watch
       watch = hl.timer(function()
         if hl.is_key_down("Super_L") or hl.is_key_down("Super_R") then return end
         watch:set_enabled(false)
         hl.dispatch(hl.dsp.global("window-switcher:commit"))
       end, { timeout = 20, type = "repeat" })
       switcher_watch = watch
     end
   end
   o.rebind("SUPER + TAB", "Window switcher: next window", switcher_step("next"))
   o.rebind("SUPER + SHIFT + TAB", "Window switcher: previous window", switcher_step("prev"))

   -- Also hide it as soon as Hyprland reports Super released.
   for _, key in ipairs({ "SUPER + Super_L", "SUPER + Super_R", "Super_L", "Super_R" }) do
     o.bind(key, "Window switcher: hide (Super released)", hl.dsp.global("window-switcher:commit"),
       { release = true, transparent = true, ignore_mods = true, non_consuming = true })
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

**The switcher stays on screen after a very fast tap.** You have the older key bindings. Replace the block in `~/.config/hypr/bindings.lua` with the one under [Install](#install), which checks whether Super is really held.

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
