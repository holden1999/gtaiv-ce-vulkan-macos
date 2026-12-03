# Technical notes

## Why DXVK instead of D3DMetal

Rockstar Games Launcher queries Direct3D 12 to decide whether the machine can
run the game. Its Direct2D path calls `DXGID3D10CreateDevice`. Apple's
D3DMetal `dxgi.dll` returns `E_NOTIMPL` for that call, so RGL stops at
`Initializing group 1` and never loads a graphics DLL.

DXVK's `dxgi.dll` implements the missing path. The game itself is D3D9, so the
renderer that matters is DXVK's `d3d9` implementation on MoltenVK.

## How DXVK is loaded

FusionFix ships a `d3d9.dll` proxy. `GTAIV/d3d9.cfg` selects its backend:

```ini
[MAIN]
API = 1
```

`API = 1` makes the proxy load `GTAIV/vulkan.dll`. The game is started with
`d3d9=n,b`, so Wine uses the proxy instead of builtin wined3d. No extra DLL is
placed beside `GTAIV.exe`.

## Patched DXVK build

Stock DXVK 1.10.3 requests two Vulkan features that MoltenVK does not report:
`geometryShader` and `shaderCullDistance`. Device creation fails with:

```
VK_ERROR_FEATURE_NOT_PRESENT
DxvkAdapter: Failed to create device
CREATE_DEVICE hr=0x8876086a
```

The build in `dist/vulkan.dll` changes `D3D9DeviceEx::GetDeviceFeatures` so a
feature is requested only when the physical device reports it.

It also adds `DXVK_METAL_PERMUTE`, a hexadecimal bitmask. A bit enables one
optional feature; unsupported features are always dropped.

| Bit | Feature | Bit | Feature |
|---|---|---|---|
| 0 | geometryShader | 5 | multiViewport |
| 1 | shaderCullDistance | 6 | independentBlend |
| 2 | depthClamp | 7 | fullDrawIndexUint32 |
| 3 | depthBiasClamp | 8 | imageCubeArray |
| 4 | fillModeNonSolid | 9 | shaderStorageImageWriteWithoutFormat |

`0xFFFFFFFF` enables every feature Metal reports and is the default. Fallback
masks: `0x3FF` (all ten), `0x3F` (SM1-3), `0x0` (minimal).

## Tested configuration

`dist/dxvk.conf`:

```ini
dxvk.enableAsync = True
d3d9.floatEmulation = Strict
d3d9.renderTargetHazardCopies = True
dxvk.hud = 0
```

A 32-bit D3D9 stress program verified, under WineCX 11.17 with
`MVK_CONFIG_FAST_MATH_ENABLED=0`:

- device creation
- `ps_3_0` shader with 16 samplers
- render-to-texture
- sampling the bound render target (feedback)
- depth texture
- present and readback

Result: `PASS`, 0 pipeline failures, 0 `err:` lines.

## Focus loss and Alt+Tab

FusionFix's `BlockOnLostFocus` pauses the game when the window loses focus.
Under Wine this can leave the window frozen after Alt+Tab. The installer sets:

- `BlockOnLostFocus = 0`
- `-noBlockOnLostFocus` in `commandline.txt`
- `Windowed = 1`
- `BorderlessWindowed = 1`

Borderless avoids the minimize/restore path that can lose the D3D9 swapchain.

## BridgePlay gamefix

`templates/12210.conf`:

```ini
BACKEND=dxvk
ROCKSTAR_SHIM=1
DLLOVERRIDES=version=n,b;d3d9=n,b;dinput8=n,b
DXVK_METAL_PERMUTE=0xFFFFFFFF
MVK_CONFIG_FAST_MATH_ENABLED=0
DXVK_HUD=0
MTL_HUD_ENABLED=0
```

`ROCKSTAR_SHIM=1` lets the shim provide the Rockstar launcher's expected
`version.dll` and DXVK `dxgi` path. `MTL_HUD_ENABLED=0` removes Apple's
black-backed Metal FPS box.

## Known launcher limitation

RGL's `steam_api64.dll` returns 0 from `SteamAPI_Init` when Valve's
`steamclient64.dll` cannot connect to a Windows Steam client. BridgePlay stages
Valve's DLL and appends `steamclient64=n`; its `lsteamclient` trigger is only
installed for 32-bit (`syswow64`). A 64-bit bridge is not present.

Observed log:

```
[external] Creating Steam min mode launch
[launcher] Steam is not initialized
Code: 113 (LAUNCHER_ERR_STEAM_FAILED)
```

This happens before D3D9 is created. Rebuilding the BridgePlay prefix is the
supported next step. Do not install a second Steam client in the prefix.

## File map

```
GTAIV/vulkan.dll                      patched DXVK
GTAIV/dxvk.conf                       DXVK options
GTAIV/d3d9.cfg                        FusionFix backend selector
GTAIV/commandline.txt                 Focus-loss argument
GTAIV/plugins/GTAIV.EFLC.FusionFix.cfg window/API settings
gamefixes/12210.conf                  BridgePlay backend settings
```
