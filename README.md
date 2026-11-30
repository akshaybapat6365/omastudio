# Studio Audio (`omastudio`)

![Studio Audio](docs/screenshot.png)

A native Omarchy desktop console (C++17 / Qt 6 / Qt Quick) crafted in a **Smoked Liquid Glass** aesthetic for controlling the **Studio Ultra v2.0** 64-bit AVX2 speaker DSP, sculptural 2.5D soundstage, per-app playback mixer, and real-time 60 fps audio visualizations over PipeWire.

## Features

- **Flagship Studio Ultra v2.0 Profiles & Instant A/B Bypass:** Switch between `Studio Deep`, `Studio Spatial`, `Studio Reference`, and `Studio Voice` (plus legacy EQ and raw speaker profiles) via luminous sculpted glass cards, or press `Space` to A/B compare processed vs. raw speakers instantaneously.
- **Five Live 60 fps Visualization Modes (`V`) in One Deep-Well Glass Stage:**
  - **Aurora** — Volumetric silk light-curtain stereo frequency wave with multi-pass outer bloom, dark-glass mirrored reflection, and glowing peak orbs.
  - **Bars** — 64-band pill-rounded segmented OLED jewel spectrum bars with falling peak capsules and mirrored horizon glass reflection.
  - **FIR Curve** — Exact 20 Hz–20 kHz pure C++ radix-2 FFT plot of the deployed 32,768-tap true-stereo Yeti FIR kernel with a translucent live 64-band RTA glowing behind it, live knob anchor nodes (`physicalBassHz`, `250 Hz`), `2.3 kHz LR4` crossover beam, and floating hover crosshair readout.
  - **3D Stage** — Interactive sculptural 2.5D Dell XPS 17 (`34 cm` quad-speaker deck to `55 cm` sweet spot) acoustic projection stage: drag horizontally to sweep 3D XTC width and vertically to sweep Haas room depth, with glowing `L′`/`R′` phantom orbs, live sub-bass aura, and translucent Excursion Guard halo.
  - **Vectorscope** — Circular Fresnel-bezel phosphor Mid/Side Lissajous goniometer with outer Stereo Width % and Phase Correlation arc gauges.
- **Five Curated Smoked Liquid Glass Palettes (`C`) & Live Omarchy Integration:** Follows your active Omarchy theme accent and Hyprland window rounding live (`Omarchy Live`), or cycle through `Obsidian Aurora`, `Amber Studio`, `Emerald Prism`, and `Solar Velvet` with music-reactive Gaussian ambient lighting.
- **Sculptural Mastering Rack, Safe App Mixer & Unified Telemetry:** Flagship 80 px machined rotary dials, beveled glass-channel faders, 30-segment stereo OLED peak meters, and a custom glowing `Speaker Cone Guard` switch for all 8 Studio Ultra v2.0 controls (`Bass Depth`, `Low-End Reach`, `Warmth & Body`, `3D Width (XTC)`, `Room Depth`, `Mastering Drive`, `Peak Ceiling`, `Speaker Cone Guard`), undo/redo history, atomic custom presets (`~/.config/omastudio/presets.json`), per-app playback mixer safely capped at `100%`, a compact bottom telemetry capsule, and full PipeWire / `RT1316` / `SOF IPC4` diagnostics.
- **Live Omarchy Language Support:** Follows `~/.config/omarchy/language` live with 100% Danish (`da`) translations, `Qt.locale()` number formatting, CLDR plurals, and RTL layout mirroring.

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `Space` | Toggle A/B speaker bypass |
| `1` – `4` | Switch flagship Studio profile (`Studio Deep`, `Spatial`, `Reference`, `Voice`) |
| `V` | Cycle visualizer stage mode |
| `C` | Cycle studio color palette |
| `D` | Toggle ambient demo wave |
| `M` | Mute or unmute speakers |
| `Ctrl+Z` | Undo last tuning change |
| `Ctrl+Shift+Z` | Redo tuning change |
| `R` | Reset profile controls to defaults |
| `?` | Show or hide keyboard shortcuts |
| `Esc` | Close overlay, popup, or text input focus |
| `Q` | Quit Studio Audio |

> **Pointer tips:** Drag rotary dials vertically, scroll for fine steps (hold `Shift` for micro steps), double-click any control to reset to its profile default, or drag directly across the **3D Stage** to sculpt width and depth.

## Headless CLI (`--json`)

`omastudio` includes offscreen CLI subcommands that run without opening a display window, return structured JSON with `--json`, and exit `0` on success or `1` with errors on `stderr`:

```sh
# Launch GUI explicitly (default when called with no arguments)
omastudio open

# Print live profile, DSP parameters, PipeWire pipeline, and hardware telemetry
omastudio status --json

# Switch active speaker profile
omastudio profile studio-deep --json
omastudio profile studio-spatial --json
omastudio profile studio-ref --json
omastudio profile studio-voice --json
omastudio profile off --json

# Update a live Studio DSP parameter, master volume, or mute state
omastudio set bass-depth 1.0 --json
omastudio set physical-bass-hz 95 --json
omastudio set warmth-body 1.0 --json
omastudio set stage-depth 0.85 --json
omastudio set spatial-xtc 0.65 --json
omastudio set drive-db 7.0 --json
omastudio set ceiling-dbfs -0.8 --json
omastudio set excursion-guard 1 --json
omastudio set volume 55 --json
omastudio set mute 0 --json

# Version and usage
omastudio --version
omastudio --help
```

### `set` Keys & Ranges

| Key | Range / Values |
| --- | --- |
| `bass-depth` | `0.0` – `1.5` |
| `physical-bass-hz` | `65` – `180` (Hz) |
| `warmth-body` | `0.0` – `1.5` |
| `stage-depth` | `0.0` – `1.5` |
| `spatial-xtc` | `0.0` – `1.0` |
| `drive-db` | `0.0` – `12.0` (dB) |
| `ceiling-dbfs` | `-9.0` – `-0.3` (dBFS) |
| `excursion-guard` | `0` \| `1` (`off` \| `on`, `false` \| `true`) |
| `volume` | `0` – `100` (%) |
| `mute` | `0` \| `1` (`off` \| `on`, `false` \| `true`) |

## Build, Test & Install

```sh
./bin/build      # Compile build/omastudio with qmake6 + make
./bin/test       # Build and run the offscreen Qt Test suite
./bin/install    # Build and install the native Arch package via makepkg -fsi
```

Once installed, **Studio Audio** (`Studio Lyd` in Danish) appears in the Omarchy app launcher (`Super + Space`) and under the Omarchy Speakers menu.

## License

MIT License — see [LICENSE](LICENSE). Portions derived from the Omacut and Monologue Omarchy app templates (MIT, David Heinemeier Hansson).
