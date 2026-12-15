# wvisuals v1

Client-side visual menu for Roblox. Standalone Lua entry point for compatible client environments; executor APIs and game permissions vary.

## Features

- 20 Lighting/Bloom visual presets.
- 20 Atmosphere fog presets + animated rainbow fog.
- 5 color-correction presets.
- Character Lab: creates a local Humanoid preview clone with full-model X/Y/Z movement, X/Y/Z rotation, scale controls, and Animation ID playback.
- Weapon preview: attaches Roblox-uploaded AWP / AK-47 models vertically to the preview character's right hand (R6/R15 name lookup).
- Existing GLB library/import checks, cosmetic weapon preview, and 256/512/1024/2048 color-palette controls remain in the menu.

## Character Lab and weapon preview

All Character Lab transforms and animations apply to a local preview clone, not the live player or server-owned characters. Create the preview first, then use the Character and Models Weapon tabs. Animation playback requires a valid Roblox Animation ID with permission to load.

To attach AWP or AK-47, import/upload the model through a supported Roblox asset workflow and set its numeric Model Asset ID in the `MODEL_IDS` table in `wvisuals-v1-arceus.lua`.

## GLB limitation

The four GLB source assets are stored in this repository. Roblox Luau does not provide a supported runtime API to convert arbitrary local GLB vertex/index buffers into MeshParts. The GLB receiver can inspect/import only where the executor exposes the required file APIs and the receiver's supported conversion path; merely downloading a GLB does not guarantee it becomes Roblox geometry.

To display a GLB model in-game, import it through a supported Roblox asset pipeline first, then use the resulting Roblox asset ID. Asset loading availability depends on Roblox permissions and the client environment. Client-created objects may not replicate to other players.

## Run

Run `wvisuals-v1-arceus.lua` in a compatible client environment. Test in a private experience first. No claim is made that every executor API or game supports every feature.
