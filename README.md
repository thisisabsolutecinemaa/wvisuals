# wvisuals v1

Roblox Studio visual-effects library (Luau). This package is source code for your own Roblox experience.
It is not an executor script and does not modify other people's games.

## Contents
- `Client/WVisuals.client.lua` — black GUI, tabs, preset buttons, refreshable asset lists.
- `Client/Presets.lua` — 20 shader-style Lighting presets, 21 fog presets (20 + Rainbow), 5 color-correction presets.
- `Assets/Characters/` — put character Models here.
- `Assets/Weapons/` — put weapon Models here (for example, an AWP Model).

## Install
1. In Roblox Studio, create `ReplicatedStorage/WVisualsAssets`.
2. Inside it, create two Folders: `Characters` and `Weapons`.
3. Copy the contents of `Assets/Characters` into the Studio `Characters` folder, and likewise for `Weapons`.
4. Put `Client/Presets.lua` in `ReplicatedStorage` as a ModuleScript named `Presets`.
5. Put `Client/WVisuals.client.lua` in `StarterPlayer/StarterPlayerScripts` as a LocalScript.
6. Press Play. The menu appears in the top-left. Use Refresh in Character and Models Weapon to rescan folders.

## Adding models
Upload/import a Roblox Model into the relevant Studio folder:
- Character models: `ReplicatedStorage/WVisualsAssets/Characters`
- Weapon models: `ReplicatedStorage/WVisualsAssets/Weapons`

Name the AWP model `AWP` if you want it easy to identify. Models are not included in this ZIP; no third-party model files were supplied.
For character models, set `PrimaryPart` if you plan to preview or clone them elsewhere. This library only lists available models; it does not replace player characters or equip weapons automatically.

## Notes
- “Shaders” are Roblox Lighting/post-processing presets, not GLSL shaders.
- Rainbow Fog animates Atmosphere color while the preset is active.
- Effects are client-side and intended for your own experience.
