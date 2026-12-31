# Horizon District 3D — Realistic C++ / bpy / Three.js & Godot Edition

A 3D open-world action and exploration game featuring an automated **C++ + Blender (`bpy`) + Three.js** pipeline that upgrades low-poly CC0 models into realistic PBR assets, powering both a **Three.js WebGL edition** (`web_game/`) and the **Godot 4 + Android APK** edition (`scenes/` + `scripts/`).

## Realistic Asset Pipeline (`asset_pipeline/`)
1. **C++20 PBR Texture Synthesizer ([`pbr_texgen.cpp`](asset_pipeline/cpp/pbr_texgen.cpp))**:
   - Multithreaded C++ generator (`libpng`, tileable 4D torus noise + Voronoi + Sobel normal derivation) producing 19 PBR texture sets (57 maps: Albedo, Normal, ORM `[AO / Roughness / Metallic]`) for skin pores, cotton/denim/suit cloth, pebbled leather, hair strands, iris eyes, gunmetal, blued steel, machined chrome, oiled walnut wood, polymer stippling, brass, stucco, brick, concrete, roof shingles, timber, and architectural glass.
2. **Blender `bpy` Geometry & UV Upgrader ([`upgrade_assets.py`](asset_pipeline/bpy/upgrade_assets.py))**:
   - **Characters (8 Men & Women rigs)**: Welds seam doubles, creases material boundaries (`0.65`) to keep collars/hems/shoes crisp, applies **Catmull-Clark Subdivision Surface** while preserving 100% of Armature bone weights and all 11 animations (`Idle`, `Walk`, `Run`, `Jump`, `Death`, etc.), unwraps Smart UVs, and binds C++ PBR maps.
   - **Weapons (6 FPS + 11 World `guns_pack`)**: Applies angle-limited Bevel chamfers, Weighted Normals, Smart UVs, restores missing `fps_guns` material zones, and wires gunmetal/blued steel/chrome/walnut/polymer/brass PBR shaders.
   - **Buildings (9 Architectural models)**: Applies Bevels, Weighted Normals, Smart UVs, and brick/stucco/concrete/shingle/timber/reflective glass PBR shaders.
3. **Three.js GLB Verifier ([`verify_and_manifest.mjs`](asset_pipeline/three/verify_and_manifest.mjs))**:
   - Verifies all 34 upgraded GLBs (665,814 vertices, 558 PBR texture bindings, UVs, normals, and animation clips) and generates `web_game/public/assets/manifest.json`.

## Features (Both Three.js Web & Godot Android)
- **Seamless 420x420 Open World**: Slope/height terrain shader (grass, cliff rock, snow peaks + normals), textured asphalt avenues & stone plaza pavers, alpine lake with animated water normals, Fresnel sky reflections, weathered plank & rope bridge, multi-stream waterfall cliff, sunbeam rays, alpha-cutout pine forest, 1,500+ instanced grass/wildflower tufts, broadleaf ferns, heliconia flowers, and 32 fluttering butterflies.
- **First-Person (`FPS`) & Third-Person (`TPS`)**: Switch anytime (`V` or `MODE: FPS/TPS`) between animated FPS weapons and over-the-shoulder TPS showcasing your subdivided realistic character holding the matching `guns_pack` firearm.
- **Auto Graphics Optimization (Target 60 FPS)**: Real-time tuner dynamically scales render resolution (`65%`–`100%`), shadow maps, and instanced foliage density (`PERF`, `BALANCED`, `HIGH`, `ULTRA`).
- **Desktop & Mobile Touch Controls**: PointerLock + WASD on desktop; multi-touch left thumbstick, right drag-to-look, and ergonomic action buttons on mobile.

## Running
- **Three.js Edition (`web_game/`)**:
  ```bash
  cd web_game && pnpm install && pnpm dev
  ```
- **Godot 4 / Android Edition**: Open `project.godot` in Godot 4.3+ or export using `export_presets.cfg`.

## Asset Attribution
Base models converted and upgraded from [Quaternius](https://www.patreon.com/quaternius) under **CC0 1.0 Universal (Public Domain)** — see [`assets/LICENSE_QUATERNIUS_CC0.txt`](assets/LICENSE_QUATERNIUS_CC0.txt).
