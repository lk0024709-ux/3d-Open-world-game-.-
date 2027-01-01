# Horizon District 3D — Android Godot 4 Edition

An Android-native 3D open-world action and exploration game built with **Godot 4.3** (`scenes/` + `scripts/`), featuring realistic PBR assets synthesized via **C++20 (`pbr_texgen.cpp`)** and **Blender `bpy` (`upgrade_assets.py`, `generate_world_assets.py`, `rig_meshy_hero.py`)**.

## Realistic Asset Pipeline (`asset_pipeline/`)
1. **C++20 PBR Texture Synthesizer ([`pbr_texgen.cpp`](asset_pipeline/cpp/pbr_texgen.cpp))**:
   - Multithreaded generator (`libpng`, tileable 4D torus noise + Voronoi + Sobel normals) producing 26 PBR texture sets (Albedo, Normal, ORM).
2. **Blender `bpy` Geometry, Rigging & Prop Pipeline**:
   - [`rig_meshy_hero.py`](asset_pipeline/bpy/rig_meshy_hero.py): Optimizes, welds seams, and binds automatic armature weights + animations onto `Male_Hero_Realistic.glb` (default playable character).
   - [`upgrade_assets.py`](asset_pipeline/bpy/upgrade_assets.py): Bevels, subdivides, unwraps metric box UVs, and bakes cavity AO on characters, weapons, and buildings.
   - [`generate_world_assets.py`](asset_pipeline/bpy/generate_world_assets.py): Generates tactical `fps_arms.glb`, 3D pine trees, cliff gorge outcrops, log cabin, cedar canoe, granite plaza fountain, vehicles, sandbag bunkers, watchtowers, and fuel barrels.

## Android Optimization & Export
- **Target ABI**: `arm64-v8a` release APK (`export_presets.cfg`).
- **Mobile Asset Footprint**: 256px Lossy WebP compressed model textures (`compress/mode=1`), decimated architectural geometry, `asset_pipeline/.gdignore` exclusion, and Auto Graphics dynamic resolution/shadow scaling.
- **Export**: Open `project.godot` in Godot 4.3+ or run `godot --headless --export-release "Android" build/horizon-district-3d.apk`.

## Asset Attribution
Base models converted and upgraded from [Quaternius](https://www.patreon.com/quaternius) under **CC0 1.0 Universal (Public Domain)** — see [`assets/LICENSE_QUATERNIUS_CC0.txt`](assets/LICENSE_QUATERNIUS_CC0.txt).
