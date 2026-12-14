# wvisuals v1

Client-side visual menu for Roblox. The standalone Lua entry point targets executor-style client environments, but executor APIs vary and compatibility with Arceus X Neo is not guaranteed.

## Repository contents

- `wvisuals-v1-arceus.lua` — standalone visual menu.
- `wvisuals-glb-loader.lua` — downloads the four GLB files into executor storage.
- `wvisuals-model-receiver.lua` — receives a Roblox-uploaded Model Asset ID, uniformly scales it to fit the local character bounds, and places it in Workspace.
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

## Loader and receiver

1. Run `wvisuals-glb-loader.lua` to download the GLB source files. This only stores the files locally; it does not create Roblox geometry.
2. Import each GLB through Roblox's supported asset workflow and obtain its numeric Model Asset ID.
3. Run `wvisuals-model-receiver.lua`, enter the Model Asset ID, and press **RECEIVE • SCALE • PLACE**.
4. The receiver calculates the model and character bounding dimensions, chooses one uniform scale factor using the minimum X/Y/Z size ratio, and places the result near the local character in Workspace. This preserves proportions and fits the model within the character's overall bounding dimensions.

The receiver requires `game:GetObjects` to be permitted for the asset and executor. Objects are client-side and may not replicate. It cannot receive raw local GLB bytes as Roblox geometry.

## Run

Use the standalone `wvisuals-v1-arceus.lua` file in your compatible client executor. No Roblox Studio folders or ModuleScripts are required for this standalone entry point. Executor APIs differ, so test in a private experience first.

The legacy Studio folder/module workflow is not included in this repository revision.
