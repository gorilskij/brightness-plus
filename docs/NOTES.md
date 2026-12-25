# Engineering notes

Findings from building Brightness+ that aren't needed to use it, kept here so they don't have to be rediscovered.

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

## Staying on every Space

A long-lived window with `.canJoinAllSpaces` can end up listed on a single Space (seen after six days of
running; what triggers it is unknown). It then appears only there, or mid-swipe between Spaces. The window
server's sticky flag stays set, but `CGSCopySpacesForWindows` returns one Space. Ordering the window out and
in, or setting `collectionBehavior` again, does not repair it; a new window is on every Space again.

- The overlay gets a new panel each time it appears.
- The HDR trigger window is replaced when `isOnActiveSpace` turns false.
- The state can be forced for testing by calling `CGSRemoveWindowsFromSpaces` on a window of one's own process.

## Sharing the slot with the system overlay

The system's volume and keyboard-backlight overlay uses the same screen position.

- A volume, mute or keyboard-backlight key hides our overlay at once.
- The system overlay can't be dismissed from outside: it is a window of the MenuBarAgent process with
  no close action. Accessibility press/cancel and the private `OSDManager` calls were tried and had no
  effect on how long it stays up (about 1.4 s either way). So when a brightness key follows a volume
  key, our overlay draws on top (it sits at a higher window level) and turns opaque until the system
  one has gone.

## Things that don't work

- **Simulated brightness keys.** Posting synthetic brightness key events has no effect on macOS 27 (simulated volume keys do work), so key handling can only be tested with real key presses.
- **Dismissing the system overlay.** See above.

## Prior art

The technique was learned from [BrightIntosh](https://github.com/niklasr22/BrightIntosh) (GPL-3.0),
[xdr-boost](https://github.com/levelsio/xdr-boost) (MIT) and
[MonitorControl](https://github.com/MonitorControl/MonitorControl) (MIT). No code is copied from them.
