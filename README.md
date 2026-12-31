# Horizon District 3D (Godot 4.3+)

A 3D open-world action and exploration game built in **Godot 4.3+** using converted **GLB** assets from the five Quaternius CC0 asset packs.

## Features
- **Seamless 420x420 Open World**: Central downtown plaza, paved avenue & ring-road grid, residential suburbs, rolling hills, perimeter mountain ridges, trees, boulders, and night-reactive streetlamps.
- **All 9 Building Models**: Uses `Building1_Large`, `Building1_Small`, `Building2_Large`, `Building2_Small`, `Building3_Big`, `Building3_Small`, `Building4`, `House1`, and `House2` with full trimesh collision.
- **First-Person & Third-Person Camera (`V`)**:
  - **1st-Person**: Animated FPS weapon viewmodels (`Pistol`, `Revolver`, `P90`, `Rifle`, `Shotgun`, `SniperRifle`) with fire/reload animations, ADS zoom, recoil, muzzle flash light, and procedural bob/sway.
  - **3rd-Person**: Over-the-shoulder `SpringArm3D` camera showcasing your selected animated character (`Idle`, `Walk`, `Run`, `Jump`) from the Men & Women character packs (8 selectable avatars).
- **3 Raider Outposts & Friendly NPCs**: Talk to **Commander Vance** (`E`) in the Central Plaza, explore the **Industrial Yard**, **Old Suburbs**, and **Hilltop Camp**, defeat patrolling raiders, and collect weapon/ammo/medkit drops (`Ultimate Gun Pack` models).
- **Dynamic Day/Night Cycle & HUD**: Rotating sun, procedural sky/fog transitions, streetlamps that turn on at dusk, circular radar minimap, compass, health/stamina bars, weapon hotbar, and procedural WAV sound effects.

## Controls
- `W A S D` / Arrow Keys: Move
- `Shift`: Sprint
- `Space`: Jump
- `C` / `Ctrl`: Crouch
- `Left Mouse`: Fire
- `Right Mouse`: Aim Down Sights (ADS)
- `R`: Reload
- `1`–`6` / Mouse Wheel: Switch Weapons
- `V`: Toggle First-Person / Third-Person View
- `E`: Interact / Talk to NPCs
- `Esc`: Pause / Settings / Switch Character Avatar

## Running the Project
1. Open **Godot 4.3+** (or newer 4.x).
2. Import `/path/to/3d-Open-world-game-.-/project.godot`.
3. Press **F5** (Play) to launch `res://scenes/main.tscn`.

## Asset Attribution
All 3D models (`assets/models/**/*.glb`) are converted from [Quaternius](https://www.patreon.com/quaternius) low-poly packs under **CC0 1.0 Universal (Public Domain)** — see [`assets/LICENSE_QUATERNIUS_CC0.txt`](assets/LICENSE_QUATERNIUS_CC0.txt).
