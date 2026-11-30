# Studio Audio (`omastudio`)

![Studio Audio — 3D Sonic Landscape](docs/screenshot.png)

A native Omarchy desktop console (**C++17 / Qt 6 / Qt Quick 3D / RHI GLSL Shaders**) for controlling the **Studio Ultra v2.0** 64-bit AVX2 speaker DSP, interactive real-time 3D visualizations, per-app playback mixer, and a self-contained **In-App Appearance & Settings Studio** over PipeWire.

## What's New in v2.0.0

- **Zero-Lag 100% Async Architecture:** All PipeWire, `pactl`, `amixer`, `dkms`, and `speaker-profile` queries run off the GUI thread with coalesced live knob writes, zero blocking `waitForFinished()` calls on live UI paths, and zero `Canvas` software repaints (`0.0%` idle CPU when minimized).
- **Six Hardware-Accelerated GPU Visualization Modes (`V`):**
  - **3D Terrain (`QtQuick3D`)** — Real-time procedural 64×36 scrolling frequency terrain mesh (`SonicMeshGeometry`, zero per-frame heap allocations) with PBR metallic materials, dual music-reactive 3D lights, HDR ACES bloom, `Lit Solid` / `Holo Wireframe` / `Solid + Grid` mesh modes, and interactive mouse/wheel 3D orbit camera.
  - **3D Stage (`QtQuick3D`)** — Sculptural 3D Dell XPS 17 (`34 cm` quad-speaker deck to `55 cm` sweet spot) spatial soundfield with glowing 3D `L′`/`R′` phantom spheres, expanding acoustic wavefronts, Excursion Guard chassis ring, and dual **Sculpt Soundstage** / **Orbit 3D Camera** interaction modes.
  - **Aurora (GLSL RHI Shader)** — Hardware-accelerated volumetric silk stereo aurora wave with dark-glass reflection and harmonic glow peaks fed by a `1 KB` zero-copy `64×4` GPU texture.
  - **Bars (GLSL RHI Shader)** — Adjustable 24–64 band segmented OLED jewel spectrum bars with peak capsules and floor reflection.
  - **FIR Curve + GPU RTA** — Static-cached 20 Hz–20 kHz radix-2 FFT plot of the 32,768-tap true-stereo Yeti FIR kernel layered cleanly over a zero-CPU live GPU RTA shader, with live knob anchor nodes, `2.3 kHz LR4` crossover beam, and hover crosshair readout.
  - **Vectorscope (GLSL RHI Shader)** — Circular phosphor Mid/Side Lissajous goniometer with live Stereo Width and Phase Correlation glow gauges.
- **Self-Contained In-App Appearance & Settings Studio (`A` / `,`):**
  - **22 Built-In Curated Palettes:** 10 Studio Originals (`Obsidian Aurora`, `Amber Studio`, `Emerald Prism`, `Solar Velvet`, `Cobalt Master`, `Crimson Tube`, `Ultraviolet Synth`, `Monochrome OLED`, `Arctic Studio`, `Warm Paper`), 11 Classic Presets (`Tokyo Night`, `Catppuccin Mocha/Latte`, `Nord`, `Gruvbox`, `Rose Pine`, `Dracula`, `Kanagawa`, `Everforest`, `Synthwave '84`, `Sakura Light`), plus optional `Follow Omarchy System` sync.
  - **Mathematical Color Harmony Generator & Per-Token Editor:** Pick any seed color with the pure-GPU HSV picker across 8 harmony modes (`Monochromatic`, `Analogous`, `Complementary`, `Triadic`, `Split-Comp`, `Pastel`, `Neon`), override any of the 9 color roles individually, and verify legibility live with the built-in **WCAG 2.1 AAA/AA Contrast Checker**.
  - **6 Real-Time Color Grading Sliders:** Non-destructive `Hue Shift`, `Vibrance`, `Contrast`, `Temperature`, `Shadows`, and `Highlights`.
  - **Surfaces, GPU Backdrops, 3D Styling & Layout:** 5 surface materials (`Frosted Glass`, `Obsidian Matte`, `OLED Black`, `Brushed Slate`, `Soft Studio`), glass opacity, border strength, corner roundness (`Auto` / `0–24 px`), glow intensity, 4 GPU shader backdrops (`Aurora`, `Spotlight`, `Tech Grid`, `Pure Solid`), independent 3-stop visualizer gradients (`Thermal Heat`, `Prism Rainbow`, `Cyber Neon`, `Mono OLED`, or custom 3-stop), UI density, font scaling, Left/Right inspector swap, modular chrome toggles, and `60 fps GPU` / `Eco 30 fps` mode.
  - **Blueprints, JSON Import/Export & 50-Step Undo/Redo:** Save named appearance snapshots with 5-swatch previews, duplicate or share portable style JSON, and step freely through 50 levels of Undo/Redo.
- **Mastering Console, Safe App Mixer & Live Danish (`da`) i18n:** Pure-GPU `Shape.CurveRenderer` rotary knobs, optimistic zero-lag faders, GLSL OLED stereo peak meters, custom DSP presets (`~/.config/omastudio/presets.json`), per-app playback mixer capped safely at `100%`, full PipeWire / `RT1316` / `SOF IPC4` diagnostics, and 100% Danish (`da`) translations following `~/.config/omarchy/language` live.

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `Space` | Toggle A/B speaker bypass |
| `1` – `4` | Switch flagship Studio profile (`Studio Deep`, `Spatial`, `Reference`, `Voice`) |
| `V` | Cycle all 6 GPU visualizer modes |
| `C` | Cycle featured studio themes |
| `A` / `,` | Open or close Appearance & Settings Studio |
| `D` | Toggle ambient demo wave |
| `M` | Mute or unmute speakers |
| `Ctrl+Z` | Undo last tuning change |
| `Ctrl+Shift+Z` | Redo tuning change |
| `R` | Reset profile controls to defaults |
| `?` | Show or hide keyboard shortcuts |
| `Esc` | Close overlay, studio drawer, popup, or text input focus |
| `Q` | Quit Studio Audio |

> **Pointer tips:** Drag rotary dials vertically, scroll for fine steps (hold `Shift` for micro steps), double-click any control to reset to its default, orbit the **3D Terrain** with mouse drag & wheel, or drag directly across the **3D Stage** to sculpt width and depth.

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
./bin/build      # Bake GLSL RHI shaders (.frag -> .frag.qsb) and compile build/omastudio
./bin/test       # Build and run the offscreen Qt Test suite
./bin/install    # Build and install the native Arch package via makepkg -fsi
```

Once installed, **Studio Audio** (`Studio Lyd` in Danish) appears in the Omarchy app launcher (`Super + Space`) and under the Omarchy Speakers menu.

## License

MIT License — see [LICENSE](LICENSE). Portions derived from the Omacut and Monologue Omarchy app templates (MIT, David Heinemeier Hansson).
