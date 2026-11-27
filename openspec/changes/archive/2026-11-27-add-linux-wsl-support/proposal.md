# Proposal

## Why

Operators need to build, register, and test `ubuntu-24.04-systemd-toolchain` on native Linux hosts and inside standalone WSL2 Linux distributions as well as Windows Podman Machine. Currently `README.md` covers only Windows PowerShell, and `build.sh` is only an internal helper for `build.ps1` that prints an image ID without generating the toolchain recipe or accepting operator options.

## What Changes

- Promote `build.sh` to a standalone Linux and WSL2 operator build script matching the `docgen-toolchain` contract (`--recipe-dir DIR`, `--ca-bundle FILE`, `--no-register-hint`), enforcing local rootless Podman (rejecting root, rootful engines, `CONTAINER_CONNECTION`, and non-`unix://` `CONTAINER_HOST`), building `localhost/ubuntu-2404-systemd:1.0.0`, writing the schema 2 recipe outside the kit (default `${XDG_CONFIG_HOME:-~/.config}/ubuntu-24.04-systemd-toolchain/ubuntu-2404-systemd-1.0.0.json`), and printing the registration command for any sandbox wrapper.
- Refactor `build.ps1` to delegate recipe writing to `build.sh` inside the Podman Machine (`--recipe-dir` and `--no-register-hint`), add an optional `-RecipeDir` parameter (defaulting to `%LOCALAPPDATA%\ubuntu-24.04-systemd-toolchain`), and print the Windows registration command from a single recipe source of truth.
- Switch `.containerignore` from an allow-list to a deny-list so `--secret id=build-ca` is preserved even when building over a local `unix://` `CONTAINER_HOST` socket.
- Update `README.md` with complete Linux, standalone WSL2, and Windows Podman Machine build, registration, library management (`list`, `verify`, `remove`), nested systemd prerequisites, and end-to-end session smoke-test instructions.
- Update `tests/smoke-systemd.sh` so its missing-image diagnostic is platform-neutral rather than Windows-only.

## Capabilities

### New Capabilities

### Modified Capabilities

- `ubuntu-2404-systemd-toolchain`: Broaden build, recipe generation, registration, and documentation requirements to cover native Linux and standalone WSL2 hosts via `build.sh` alongside Windows Podman Machine via `build.ps1`.

## Impact

- `build.sh` and `build.ps1`: unified recipe generation and consistent operator flags across Linux, WSL2, and Windows; `build.sh` no longer takes a positional image argument (previously an internal `build.ps1` contract).
- `.containerignore`: deny-list compatible with local `unix://` Podman connections and build secrets.
- `README.md` and `tests/smoke-systemd.sh`: full Linux, WSL2, and Windows operator and test instructions.
- `Containerfile`: unchanged base digest, Noble snapshot, and systemd package installation.
