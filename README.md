# wvisuals v1

Client-side visual menu for Roblox. The standalone Lua entry point targets executor-style client environments, but executor APIs vary and compatibility with Arceus X Neo is not guaranteed.

## Repository contents

- `wvisuals-v1-arceus.lua` — standalone visual menu.
- `tung_tung_tung_sahur.glb` — Tung Tung Sahur source model.
- `worker-in-hazmat-suit.glb` — hazmat/OЗК source model.
- `csgo_awp.glb` — AWP source model.
- `ak47.glb` — AK-47 source model.

## Features in the Lua menu

- 20 Lighting/Bloom visual presets (these are post-processing presets, not GLSL shaders).
- 20 Atmosphere fog presets plus animated rainbow fog.
- 5 color-correction presets.
- Character and weapon catalogs with local GLB file checks.
- Optional local spawning of Roblox-uploaded models when valid asset IDs are configured in `MODEL_IDS`.

## Important: local GLB limitation

The four GLB files are stored in this repository. The script can check whether the executor exposes `isfile` and `readfile`, and can verify the GLB file signature. **That does not import the model into Roblox.** Roblox Luau has no supported runtime API for turning arbitrary local GLB vertex/index buffers into a MeshPart. Arceus X executor filesystem access, if available, only makes the bytes readable; it does not add a mesh importer to the Roblox engine.

To display these models in a Roblox session, they must first be imported/uploaded as Roblox assets using a supported asset pipeline. Then put each numeric asset ID in the corresponding `MODEL_IDS` entry. The script's optional asset path uses `game:GetObjects`; availability and permissions depend on the game and executor. Spawned objects are client-side only and may not replicate to other players.

## Run

Use the standalone `wvisuals-v1-arceus.lua` file in your compatible client executor. No Roblox Studio folders or ModuleScripts are required for this standalone entry point. Executor APIs differ, so test in a private experience first.

The legacy Studio folder/module workflow is not included in this repository revision.
