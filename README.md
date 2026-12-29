# TabCtl

A lightweight window switcher for macOS. It replaces Command-Tab and switches
between individual windows instead of apps, most recently used first.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" width="528" alt="The TabCtl panel: a grid of windows, each with its app icon and title, one of them selected">
</picture>

It is made to run all day without being noticed. The window list is kept up to
date by system notifications rather than by polling, so TabCtl uses no
measurable CPU while idle and about 18 MB of memory (measured on an M4 Pro). It
makes no network connections.

## Install

There is no download yet; you build it yourself. You need macOS 14 or later and
the Command Line Tools for Xcode 16 or later (`xcode-select --install`).

```bash
git clone https://github.com/zzyyj2t2vk-jpg/tabctl.git
cd tabctl
make install
```

This builds TabCtl, puts it in `/Applications` and starts it. macOS then asks
for Accessibility access, which TabCtl needs to list windows and bring them to
the front. It starts working as soon as you allow it. To have it start by
itself, choose **Start at Login** from its menu bar icon.

## Use

| Keys | Action |
|---|---|
| Hold Command, press Tab | Open the panel, then step forward |
| Command-Shift-Tab | Step backward |
| Command-arrow keys | Move the selection |
| Release Command | Switch to the selected window |
| Command-Escape | Close the panel without switching |
| Move the pointer, click | Select a window, switch to it right away |
| Command-S | Search by app name or title; Return switches, Escape closes |
| Command-W / Command-M | Close / minimize or restore the selected window |
| Command-H / Command-Q | Hide or show / quit its app |

A quick tap goes straight to the previous window without showing the panel.
Minimized windows are dimmed, and are restored when you switch to them. A window
with tabs, as in Ghostty or Finder, is one entry with the title of its selected
tab. To search, you can let go of Command and just type.

**Settings…** in the menu bar icon lets you use Option-Tab instead, which leaves
Command-Tab to macOS, set how long to hold before the panel appears, and turn
Liquid Glass off.

## Good to know

- **Command-Tab relies on an undocumented system call**, because macOS has no
  public way to replace its switcher. If a macOS update breaks it, TabCtl falls
  back to Option-Tab. When TabCtl quits or crashes, a small second process gives
  Command-Tab back to macOS.
- **So does telling tabs from windows.** If that breaks, every tab is listed as a
  window of its own.
- **Liquid Glass:** on macOS 26 and later the panel uses the system's glass. You
  can turn it off in **Settings…**. When you close them, TabCtl restarts itself
  once, so that nothing of the glass stays in memory.
- **Other Spaces:** windows that were already open on another Space when TabCtl
  started may be missing until you visit that Space and use a window there.
- **No thumbnails.** They would need Screen Recording access and more memory.

## Updating

Run `git pull` and `make install` again. Without a signing certificate, macOS
treats every build as a new app and forgets the Accessibility access. Run
`make reset-access` and allow it again, or avoid this for good with a certificate
of your own:

1. In Keychain Access, choose **Certificate Assistant → Create a Certificate…**
2. Name it `TabCtl Dev`, with the type **Code Signing**.
3. Run `make install`. It finds the certificate by its name. If macOS asks whether
   `codesign` may use the key, choose **Always Allow**.

## Uninstall

Turn off **Start at Login**, quit TabCtl from its menu, and delete it from
`/Applications`. To remove its permission and settings as well:

```bash
make reset-access
defaults delete dev.tabctl.TabCtl
```

## Development

`make run` starts a build from `dist/`, `make test` runs the unit tests and
`make preview` draws the panel with sample windows, no permission needed. A good
place to start reading is
[`SwitcherController.swift`](Sources/TabCtl/Switcher/SwitcherController.swift).

## License

[MIT](LICENSE)
