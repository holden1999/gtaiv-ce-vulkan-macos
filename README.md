# GTA IV CE — Vulkan (DXVK) on macOS Steam + BridgePlay

One-command patch that moves **Grand Theft Auto IV: The Complete Edition** (Steam app `12210`) from Wine's wined3d/D3DMetal path to **DXVK on MoltenVK/Metal**.

Tested on Apple M4, macOS 27.2, BridgePlay 0.7.71, WineCX 11.17, GTA IV 1.2.0.59 with FusionFix.

## Quick start

```bash
git clone https://github.com/holden1999/gtaiv-ce-vulkan-macos.git
cd gtaiv-ce-vulkan-macos
./install.sh
```

The installer finds the Steam library, writes the DXVK files, configures FusionFix, and writes the BridgePlay gamefix. Then press **Play** in Steam.

Preview first:

```bash
./install.sh --dry-run
```

Undo:

```bash
./install.sh --rollback
```

## Requirements

- Apple Silicon Mac, macOS 26 or later.
- GTA IV: The Complete Edition installed through **Steam**.
- **FusionFix** installed in `GTAIV/` — it provides the `d3d9.dll` proxy and `dinput8.dll` ASI loader.
  Download: <https://github.com/ThirteenAG/GTAIV.EFLC.FusionFix>
- **BridgePlay** with the **WineCX 11.17** engine.
- Steam running and signed in.

The installer stops if FusionFix's proxy is missing. It does not install apps inside the Wine prefix.

## What it changes

| File | Change |
|---|---|
| `GTAIV/vulkan.dll` | Installs the patched DXVK 1.10.3 macOS build |
| `GTAIV/dxvk.conf` | Async compile, strict float emulation, render-target hazard copies, HUD off |
| `GTAIV/d3d9.cfg` | `[MAIN] API = 1` — FusionFix proxy loads `vulkan.dll` |
| `GTAIV/GTAIV.EFLC.FusionFix.ini` | `BlockOnLostFocus = 0` |
| `GTAIV/plugins/GTAIV.EFLC.FusionFix.cfg` | `GraphicsAPI = 1`, `Windowed = 1`, `BorderlessWindowed = 1` |
| `GTAIV/GTAIV.EFLC.FusionFix.cfg` | Same window/API keys when present |
| `GTAIV/commandline.txt` | Adds `-noBlockOnLostFocus` |
| `~/Library/Application Support/bridgeplay/gamefixes/12210.conf` | `BACKEND=dxvk`, `ROCKSTAR_SHIM=1`, DLL overrides, `DXVK_METAL_PERMUTE=0xFFFFFFFF`, fast-math off, HUD off |

A timestamped backup is written to `~/Library/Application Support/gtaiv-vulkan-macos/backups/` before the first apply. A second apply keeps the original backup.

## Verify

In game, the pause menu and map must render. The previous D3DMetal path produced black squares, a blank radar, or no frame at all.

The patched renderer was tested with a D3D9 stress program that exercises:

- `ps_3_0` with 16 samplers
- render-to-texture
- sampling the currently bound render target (feedback)
- depth texture
- clear, present, and pixel readback

All passed on MoltenVK with 0 pipeline failures. See [docs/TECHNICAL.md](docs/TECHNICAL.md).

## Known limitations

**Rockstar launcher Steam handshake.** RGL is 64-bit. Its `steam_api64.dll` loads `steamclient64.dll`; BridgePlay stages Valve's DLL but has no 64-bit `lsteamclient` bridge. If RGL reports `Steam is not initialized`, the renderer is not the cause. Use BridgePlay's **Rebuild Prefix** for `12210`; this is a BridgePlay/NotProton limitation, not a DXVK issue.

**Alt+Tab / lock screen.** FusionFix's focus-loss block can freeze the window after focus leaves. This installer disables it and enables borderless windowed mode. macOS lock can still suspend the Wine window independently; keep the display awake with `caffeinate -d` while playing if it happens.

## Rollback

```bash
./install.sh --rollback
```

Restores the files captured in the original backup and removes `vulkan.dll`/`dxvk.conf` if they did not exist before.

## Files

```
install.sh                 one-run patcher
dist/vulkan.dll            patched DXVK 1.10.3 (x86 32-bit, PE)
dist/dxvk.conf             tested DXVK options
dist/SHA256SUMS            checksums
templates/12210.conf       BridgePlay gamefix reference
docs/TECHNICAL.md          what was patched and why
```

## License

Installer and documentation: MIT. DXVK: zlib. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
