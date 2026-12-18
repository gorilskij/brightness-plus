<p align="center">
  <img src="docs/banner.png" alt="Brightness+: extend your brightness bar" width="800">
</p>

Brightness+ is a small macOS menu bar app that makes the brightness bar longer at both ends.
Keep pressing the brightness-down key at minimum and the screen keeps dimming. Keep pressing
brightness-up at maximum and the screen goes into HDR brightness, on displays that have it.

It is one continuous bar, driven by the ordinary brightness keys, with an overlay modelled on the
system one:

<p align="center">
  <img src="docs/overlay-boost.png" alt="The Brightness+ overlay with the bar filled into the boost zone" width="528">
</p>

The two tick marks are where the modes switch over: extra dimming on the left, the normal
16 steps in the middle, HDR boost on the right.

## Why

macOS can already do both things, just not from the brightness keys. Until now that meant two
separate apps, each with its own shortcut and its own idea of what "brightness" means: one that
remaps the whole bar so normal maximum sits somewhere around 70%, and one that dims on a separate
shortcut at any brightness. Brightness+ leaves the normal range exactly as it is and adds to the ends.

## Features

- **Dim below minimum.** Six extra steps under the system minimum, down to 2% by default.
- **Boost above maximum.** Eight extra steps above the system maximum, up to 4× or whatever the
  display can give, whichever is lower. Only on displays with HDR headroom; elsewhere the boost
  zone simply isn't there.
- **The ordinary keys.** No new shortcuts. Option+Shift gives quarter steps, as it does natively.
- **An overlay that fits in.** Same place and style as the system one. Hover over it and it becomes
  a slider you can drag.
- **Stays out of the way.** Volume and keyboard-backlight keys hide it at once, since their overlay
  uses the same spot.
- **Settings** for the number of steps in each zone, the darkest and brightest levels, and what
  happens after sleep.

<p align="center">
  <img src="docs/overlay-dim.png" alt="The overlay in the dim zone" width="528"><br>
  <img src="docs/overlay-normal.png" alt="The overlay in the normal zone" width="528">
</p>

## Requirements

- macOS 13 or later. Developed and tested on macOS 27 only; the glass overlay needs macOS 26 and
  falls back to a plain translucent material on older versions, which is untested.
- A Mac with a built-in display. HDR boost needs an XDR display (14" and 16" MacBook Pro, 2021 or
  later). Other Macs get the dim zone only.
- External displays are not supported yet.

## Install

There is no prebuilt download yet, so you build it yourself. This needs Xcode or the Xcode
command line tools (`xcode-select --install`).

```sh
git clone https://github.com/gorilskij/brightness-plus.git
cd brightness-plus
scripts/build-app.sh --install
open "/Applications/Brightness+.app"
```

On first launch macOS asks for the **Accessibility** permission. Brightness+ needs it to see the
brightness keys before the system does; it reads nothing else. Grant it in System Settings →
Privacy & Security → Accessibility and the keys start working straight away.

If you use another app that changes the display's gamma or handles the brightness keys (Vivid,
MonitorControl, BetterDisplay, Lunar), quit it first: two apps doing this fight each other.

The build script signs the app with your "Apple Development" certificate if you have one, and ad hoc
otherwise. With an ad hoc signature macOS asks for the permission again each time you rebuild.

## Using it

Press the brightness keys. That's it.

The app lives in the menu bar, where its icon opens **Settings** and **Quit**. Quitting restores
the display to normal.

<p align="center">
  <img src="docs/settings.png" alt="The Brightness+ settings window" width="420">
</p>

| Setting | Default | What it does |
|---|---|---|
| Dim steps | 6 | Key presses between the system minimum and the darkest level (3–16) |
| Minimum dim | 2% | How dark the darkest level is (2–50%) |
| Boost steps | 8 | Key presses between the system maximum and the brightest level (3–16) |
| Maximum boost | 4× | The brightest level, as a multiple of normal maximum (1.5–4×) |
| After sleep: turn off dimming | Off | Return to the system minimum when the Mac wakes |
| After sleep: turn off boost | On | Return to the system maximum when the Mac wakes |
| Launch at login | Off | |

## Good to know

- **Boost costs battery and heat.** The display is working well beyond its normal output. macOS
  protects the panel by reducing the available brightness if it gets too warm, and Brightness+
  follows that limit.
- **Night Shift and True Tone lower the boost ceiling** while they are on, by roughly a third and
  a quarter respectively in testing. Dimming is unaffected.
- **Auto-brightness is paused in the extra zones.** While dimmed or boosted, the system brightness
  is held in place. In the normal range it behaves as usual.
- **The bar never goes fully black.** The normal range bottoms out at one tick, not zero, so the
  backlight never switches off.
- **Only the keys go through the extended bar.** The brightness slider in Control Centre still
  moves plain system brightness.
- **It uses a private macOS framework** to read and set brightness, so a future macOS update could
  break it, and it can't be distributed through the Mac App Store.

## How it works

Both effects are one multiplier on the display's gamma table: below 1× dims, above 1× brightens.
Values above 1× are only visible when the display is in HDR mode, so while boosting, the app keeps
a one-pixel HDR window in the top-left corner to hold it there. System brightness is read and set
through the private `DisplayServices` framework, and the brightness keys are intercepted with an
event tap so the system neither acts on them nor shows its own overlay.

More detail, including what was tested and what turned out not to be possible, is in
[docs/NOTES.md](docs/NOTES.md).

## Development

```sh
scripts/build-app.sh --install                             # build, sign, copy to /Applications
open "/Applications/Brightness+.app"                       # launch (quit the running copy first)
open "/Applications/Brightness+.app" --args --demo 19      # overlay only, at a fixed level
open "/Applications/Brightness+.app" --args --settings     # open Settings at launch
swift scripts/make-icon.swift                              # redraw the app icon
swift scripts/make-banner.swift                            # redraw the README banner
```

Launch through `open` rather than running the binary inside the bundle, so macOS sees the app by
its bundle ID.

## Layout

| File | Role |
|---|---|
| `Display.swift` | System brightness, gamma table, HDR trigger window |
| `BrightnessController.swift` | The extended-bar model: zones, stepping, pinning, wake handling |
| `KeyTap.swift` | Brightness key interception |
| `HUD.swift` | The overlay and its hover/drag handling |
| `Settings.swift`, `SettingsView.swift` | Preferences and their window |
| `main.swift` | App lifecycle, menu bar item, permission flow |

`proto/` holds the first prototype, a slider panel for trying the dimming and boost curves by hand.

## Acknowledgements

The approach was learned from [BrightIntosh](https://github.com/niklasr22/BrightIntosh),
[xdr-boost](https://github.com/levelsio/xdr-boost) and
[MonitorControl](https://github.com/MonitorControl/MonitorControl). No code is copied from them.

## Licence

[MIT](LICENSE)
