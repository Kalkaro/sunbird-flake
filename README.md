# sunbird-flake

Standalone Nix flake packaging **Discord Phoenix** with the **Sunbird** loader (`x86_64-linux`).

## Usage

Run directly from GitHub:

```bash
nix run github:Kalkaro/sunbird-flake
```

Run locally from this repo:

```bash
nix run .
```

Pass `--no-runtime` (or `--gate-only`) to bypass the access gate without loading the Sunbird plugin runtime:

```bash
nix run . -- --no-runtime
```

## Outputs

- `packages.x86_64-linux.default` / `sunbird` — Discord Phoenix wrapped with Sunbird (`libphoenix.so` via `LD_PRELOAD`)
- `packages.x86_64-linux.discord-phoenix` — Discord Phoenix without Sunbird
- `packages.x86_64-linux.libphoenix` — Patched `libphoenix.so`
