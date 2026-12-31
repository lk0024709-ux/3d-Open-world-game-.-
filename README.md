# Horizon District 3D (Godot 4.3+)

A 3D open-world action and exploration game built in **Godot 4.3+** using converted **GLB** assets from the five Quaternius CC0 asset packs.

## Features
- **Seamless 420x420 Open World with Procedural PBR Textures**: Slope/height-blended terrain shader (grass, cliff rock, snow peaks + normal maps), textured asphalt avenues & stone plaza pavers, alpine lake with animated water normals, Fresnel reflections & waterfall cliff, wooden dock with lanterns, alpha-cutout pine trees, and 1,500+ instanced grass/wildflower tufts with golden-hour height fog and emissive bloom.
- **All 9 Building Models**: Uses `Building1_Large`, `Building1_Small`, `Building2_Large`, `Building2_Small`, `Building3_Big`, `Building3_Small`, `Building4`, `House1`, and `House2` with calibrated PBR materials, surface detail normals, warm porch lamps, and trimesh collision.
- **First-Person & Third-Person Shooter (`FPS` / `TPS`)**:
  - **FPS**: Animated FPS weapon viewmodels (`Pistol`, `Revolver`, `P90`, `Rifle`, `Shotgun`, `SniperRifle`) with fire/reload animations, ADS zoom, recoil, muzzle flash light, and procedural bob/sway.
  - **TPS**: Over-the-shoulder `SpringArm3D` camera with ADS shoulder zoom, held `guns_pack` 3D weapons, and animated characters (`Idle`, `Walk`, `Run`, `Jump`) across 8 selectable avatars.
- **3 Raider Outposts & Friendly NPCs**: Talk to **Commander Vance** (`E`) in the Central Plaza, explore the **Industrial Yard**, **Old Suburbs**, and **Hilltop Camp**, defeat patrolling raiders, and collect weapon/ammo/medkit drops (`Ultimate Gun Pack` models).
- **Auto Graphics Optimization (Target 60 FPS)**: Real-time `AutoGraphics` tuner dynamically adjusts 3D resolution scale (`65%`–`100%`), shadows, fog, MSAA, and draw distance to maintain smooth FPS on Android and desktop, with manual presets (`Auto`, `Performance`, `Balanced`, `High`, `Ultra`) in Start/Pause menus.
- **Android Mobile Touch Controls**: Multi-touch left virtual thumbstick (push to edge to sprint), right-side drag-to-look, ergonomic `FIRE`, `AIM`, `JUMP`, `RLD`, `CRCH`, `GUN ↻`, `VIEW`, `TALK`, and `PAUSE` buttons, plus `GL Compatibility` rendering & ETC2/ASTC compression.
- **Dynamic Day/Night Cycle & HUD**: Rotating sun, procedural sky/fog transitions, streetlamps that turn on at dusk, circular radar minimap, compass, live FPS/quality badge, health/stamina bars, tappable weapon hotbar, and procedural WAV sound effects.

## Controls
- **Mobile / Android**: Left thumbstick to move (push outward to sprint), drag right side to look, tap `FIRE` / `AIM` / `JUMP` / `RLD` / `CRCH` / `GUN ↻` / `VIEW [1P/3P]` / `TALK [E]`, or tap weapon slots `[1]`–`[6]`.
- **Desktop**: `W A S D` Move | `Shift` Sprint | `Space` Jump | `C`/`Ctrl` Crouch | `LMB` Fire | `RMB` Aim | `R` Reload | `1`–`6`/Wheel Weapons | `V` 1st/3rd Person | `E` Interact | `Esc` Pause

## Running & Exporting
1. Open **Godot 4.3+** (or newer 4.x) and import `project.godot`.
2. Press **F5** (Play) to run `res://scenes/main.tscn`.
3. For Android APK export, use the included `export_presets.cfg` (`Android` preset, `GL Compatibility` + ETC2/ASTC).

## Asset Attribution
All 3D models (`assets/models/**/*.glb`) are converted from [Quaternius](https://www.patreon.com/quaternius) low-poly packs under **CC0 1.0 Universal (Public Domain)** — see [`assets/LICENSE_QUATERNIUS_CC0.txt`](assets/LICENSE_QUATERNIUS_CC0.txt).
