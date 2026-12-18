# Brightness+

A macOS app that extends the brightness bar past both ends: the brightness keys keep
dimming below the system minimum and keep brightening into HDR above the system maximum,
shown in an overlay that mimics the native brightness overlay.

It replaces the combination of Vivid (HDR boost) and MonitorControl Lite (sub-minimum dimming).

## Status

Working app, early. Built-in displays only; external displays are out of scope for now.

| Step | State |
|---|---|
| 1. Replicate both effects | Done (`proto/` keeps the slider test panel) |
| 2. Overlay and key handling | Functional; look and animation not yet matched to the native overlay |
| 3. Real app with settings | In progress (`Sources/BrightnessPlus/`) |

## How it works

- **One mechanism for both effects.** A multiplier on the display's gamma table: below 1× dims,
  above 1× brightens.
- **HDR boost.** Values above 1× only show when the display is in HDR (EDR) mode. A 1-point
  window with HDR content in the top-left corner forces that mode. The multiplier is capped at
  the headroom macOS currently grants (about 3.2× at maximum brightness on an XDR MacBook Pro).
  Displays with no headroom get no boost zone.
- **System brightness.** Read and set through the private `DisplayServices` framework.
- **Keys.** A `CGEventTap` swallows the brightness keys, so the system neither changes
  brightness nor shows its own overlay. This needs the Accessibility permission.

## The extended bar

Position is counted in segments, left to right:

| Zone | Segments (default) | What changes |
|---|---|---|
| Dim | 6 | System brightness held at one tick (1/16); gamma multiplier 0.02× to 1× |
| Normal | 16 | System brightness 1/16 to 1; multiplier 1× |
| Boost | 8 | System brightness held at max; multiplier 1× to the cap |

The normal zone bottoms out at one tick rather than zero, so the backlight never switches off.
Option+Shift moves a quarter segment, as the native keys do.

While in the dim or boost zone the system brightness is pinned, so auto-brightness can't move it.
In the normal zone the system is free to change it, and the next key press continues from there.

Hovering over the overlay turns the bar into a slider; dragging on the track sets the level.

## Settings

| Setting | Default |
|---|---|
| Dim steps (3–16) | 6 |
| Minimum dim, the brightness at the bottom of the dim range (2–50%) | 2% |
| Boost steps (3–16) | 8 |
| Maximum boost (1.5–4×) | 4× |
| Turn off dimming after sleep | Off |
| Turn off boost after sleep | On |
| Launch at login | Off |

## Building and running

Requires Xcode command line tools and macOS 13 or later. Quit Vivid and MonitorControl Lite first.

```sh
scripts/build-app.sh          # builds build/Brightness+.app (ad-hoc signed)
open "build/Brightness+.app"
```

The app lives in the menu bar (sun icon) with Settings and Quit. It asks for the Accessibility
permission on first launch, which it needs to intercept the brightness keys. Because the build is
ad-hoc signed, macOS asks for that permission again after each rebuild; during development, run
the binary from a terminal that already has the permission instead:

```sh
"build/Brightness+.app/Contents/MacOS/BrightnessPlus"
"build/Brightness+.app/Contents/MacOS/BrightnessPlus" --demo 19   # overlay only, fixed level
"build/Brightness+.app/Contents/MacOS/BrightnessPlus" --settings  # open Settings at launch
```

Quitting restores the display's colour settings.

The app icon is drawn by `swift scripts/make-icon.swift`, which regenerates `Resources/AppIcon.icns`.

## Layout

| File | Role |
|---|---|
| `Display.swift` | System brightness, gamma table, HDR trigger window |
| `BrightnessController.swift` | The extended-bar model: zones, stepping, pinning, wake handling |
| `KeyTap.swift` | Brightness key interception |
| `HUD.swift` | The overlay and its hover/drag handling |
| `Settings.swift`, `SettingsView.swift` | Preferences and their window |
| `main.swift` | App lifecycle, menu bar item, permission flow |

## Night Shift and True Tone

Neither touches the gamma table, but both reduce the HDR headroom while they are on.

Tested on macOS 27.2 by applying a table (0.5× for dim, 1.5× with the HDR trigger for boost),
toggling each feature on and off, and reading the table and headroom back:

| | Gamma table | Headroom (at the brightness tested) |
|---|---|---|
| Both off | unchanged | 8.48× |
| Night Shift on | unchanged | 5.33× (about 37% less) |
| True Tone on | unchanged | 6.52× (about 23% less) |

So dimming is unaffected. Boost keeps working, but its ceiling is lower while either is on; the app
already caps the multiplier at the current headroom, so it follows without clipping. Headroom returned
to its original value when each was switched off. The reduction at maximum system brightness, where
the boost zone actually operates, was not measured.

## Sharing the slot with the system overlay

The system's volume and keyboard-backlight overlay uses the same screen position.

- A volume, mute or keyboard-backlight key hides our overlay at once.
- The system overlay can't be dismissed from outside: it is a window of the MenuBarAgent process with
  no close action. Accessibility press/cancel and the private `OSDManager` calls were tried and had no
  effect on how long it stays up (about 1.4 s either way). So when a brightness key follows a volume
  key, our overlay draws on top (it sits at a higher window level) and turns opaque until the system
  one has gone.

## Known gaps

- Overlay look and animation don't yet match the native one closely.
- Ad-hoc signing only.
- On square-cornered HDR displays the trigger pixel may be visible.

## Prior art

Technique learned from [BrightIntosh](https://github.com/niklasr22/BrightIntosh) (GPL-3.0),
[xdr-boost](https://github.com/levelsio/xdr-boost) (MIT) and
[MonitorControl](https://github.com/MonitorControl/MonitorControl) (MIT). No code is copied from them.
