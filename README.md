# brightness+

A macOS app that extends the brightness bar past both ends: the brightness keys keep
dimming below the system minimum and keep brightening into HDR above the system maximum,
shown in an overlay that mimics the native brightness overlay.

It replaces the combination of Vivid (HDR boost) and MonitorControl Lite (sub-minimum dimming).

## Status

Prototype stage. Built-in displays only; external displays are out of scope for now.

| Step | State |
|---|---|
| 1. Replicate both effects | Done (`proto/`) |
| 2. Overlay and key handling | In progress (`proto2/`) |
| 3. Real app with settings | Not started |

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

## Planned settings

- Dim steps (default 6)
- Boost steps (default 8)
- Maximum boost (default 4×)

## Building and running

Requires Xcode command line tools. Quit Vivid and MonitorControl Lite first.

```sh
# Step 1: slider test panel
swiftc -O proto/main.swift -o proto/brightness-proto && proto/brightness-proto

# Step 2: key handling and overlay (quit from the sun icon in the menu bar)
swiftc -O proto2/main.swift -o proto2/hud-proto && proto2/hud-proto

# Show the overlay at a fixed level without touching the keys
proto2/hud-proto --demo 19
```

Quitting either prototype restores the display's colour settings.

## Known gaps

- Overlay look and animation don't yet match the native one closely.
- If macOS changes brightness by itself (auto-brightness) while in the dim or boost zone, the
  app doesn't react.
- No hardening for sleep/wake, Night Shift or True Tone resetting the gamma table.
- On square-cornered HDR displays the trigger pixel may be visible.

## Prior art

Technique learned from [BrightIntosh](https://github.com/niklasr22/BrightIntosh) (GPL-3.0),
[xdr-boost](https://github.com/levelsio/xdr-boost) (MIT) and
[MonitorControl](https://github.com/MonitorControl/MonitorControl) (MIT). No code is copied from them.
