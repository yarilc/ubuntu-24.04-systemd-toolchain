# Design

## Context

`ubuntu-24.04-systemd-toolchain` already builds `localhost/ubuntu-2404-systemd:1.0.0` from a digest-pinned Ubuntu 24.04 base and fixed Noble APT snapshot using a `build-ca` build secret, and `build.ps1` already executes `build.sh` inside the Windows Podman Machine via `podman machine ssh`. However, `build.sh` is currently an internal helper that requires a positional image argument and only prints the built image ID, while `build.ps1` constructs the JSON recipe itself. See [proposal.md](proposal.md) for motivation and [specs/ubuntu-2404-systemd-toolchain/spec.md](specs/ubuntu-2404-systemd-toolchain/spec.md) for updated requirements.

## Goals / Non-Goals

**Goals:**
- Turn `build.sh` into a first-class Linux and standalone WSL2 operator script matching `docgen-toolchain/build.sh`'s interface and safety checks.
- Make `build.sh` the single source of truth for generating the schema 2 recipe, and have `build.ps1` delegate recipe generation to `build.sh` inside the Podman Machine.
- Preserve `--secret id=build-ca` even when Podman runs against a local `unix://` `CONTAINER_HOST`.
- Document complete Linux, standalone WSL2, and Windows Podman Machine operator and test instructions in `README.md`, and make `tests/smoke-systemd.sh` platform-neutral.

**Non-Goals:**
- Changing the pinned Ubuntu 24.04 base digest, Noble APT snapshot timestamp (`20261125T000000Z`), installed packages, or recipe schema/check semantics.

## Decisions

1. **Promote `build.sh` to the `docgen-toolchain` operator contract.**
   - Interface: `./build.sh [--recipe-dir DIR] [--ca-bundle FILE] [--no-register-hint] [-h|--help]`.
   - Default recipe directory: `${XDG_CONFIG_HOME:-$HOME/.config}/ubuntu-24.04-systemd-toolchain`, writing `ubuntu-2404-systemd-1.0.0.json`.
   - Safety checks before building:
     - Resolve `recipe_dir=$(realpath -m -- "$recipe_dir")` and refuse if equal to or inside `$kit`.
     - Require `podman` in `PATH`.
     - Refuse `CONTAINER_CONNECTION` (non-empty) and `CONTAINER_HOST` unless it starts with `unix://` (matching `docgen-toolchain/build.sh`, rather than silently bypassing with `--remote=false`).
     - Refuse `$(id -u) == 0` and verify `podman info --format '{{.Host.Security.Rootless}}'` returns `true`.
     - Resolve CA bundle from `--ca-bundle` or `/etc/ssl/certs/ca-certificates.crt` then `/etc/pki/tls/certs/ca-bundle.crt`, checking readability.
   - Build and inspection: run `podman build --secret "id=build-ca,src=$ca_bundle" --tag "$image" --file "$kit/Containerfile" "$kit"`, inspect exact ID via `podman image inspect --format '{{.Id}}' "$image"`, validate `^(sha256:)?[0-9a-f]{64}$`, and normalize to `sha256:<hex>`.
   - Recipe generation: atomically stage (`mktemp` inside `$recipe_dir`, `chmod 0644`, `mv -f` with `EXIT` cleanup trap) UTF-8 JSON without BOM. Because `version` (`1.0.0`) and `image_id` (validated 64-hex `sha256:`) contain no JSON-escapable characters, writing the JSON directly from `build.sh` avoids requiring Python or `jq` inside the Podman Machine while keeping a single recipe definition for Linux, WSL2, and Windows.
   - Output: print built image and ID, and unless `--no-register-hint` is passed, print the absolute recipe path and `sandbox-container --container-toolchain add <quoted-recipe>` while noting all shared wrappers (`sandbox-container`, `claude-container`, `codex-container`, `opencode-container`, `pi-container`, `antigravity-container`).

2. **Refactor `build.ps1` to delegate recipe creation to `build.sh` (matching `docgen-toolchain/build.ps1`).**
   - Parameters: `[string]$Machine = 'podman-machine-default'` and `[string]$RecipeDir = ''` (default `%LOCALAPPDATA%\ubuntu-24.04-systemd-toolchain`).
   - Validate that neither the kit nor `-RecipeDir` is inside the kit and that both live on a local Windows drive letter (`ConvertTo-MachinePath`).
   - Verify the target Podman Machine is `running` via `podman.exe machine inspect $Machine` (same PowerShell 5.1/7 safe JSON unrolling as `docgen-toolchain/build.ps1`).
   - Invoke `podman.exe machine ssh $Machine "bash '<machineKit>/build.sh' --recipe-dir '<machineRecipeDir>' --no-register-hint"`.
   - Detect failure both by `$LASTEXITCODE -ne 0` and by checking that the recipe's UTC write timestamp changed (guards against `podman machine ssh` exit-code inconsistencies without duplicating recipe logic in PowerShell).
   - Print the Windows recipe path and PowerShell registration command naming all shared wrappers.
   - *Alternative considered*: Keeping JSON serialization in `build.ps1` and adding a second copy in `build.sh`. Rejected because duplicating the recipe schema across PowerShell and Bash invites drift.

3. **Switch `.containerignore` to a deny-list.**
   - Current `.containerignore` uses `**` with `!Containerfile`. As documented in `docgen-toolchain/.containerignore`, a remote Podman client (including Linux `CONTAINER_HOST=unix://...`) transports `--secret` inputs through the build context, which an allow-list drops.
   - Replace with a deny-list excluding `.git`, `.agents`, `.claude`, `openspec`, `tests`, `*.md`, `build.sh`, and `build.ps1` (keeping the context minimal while preserving `build-ca` secret transport).

4. **Documentation and smoke-test updates.**
   - Structure `README.md` into `## Operators` (`### Linux and WSL`, `### Windows (Podman Machine)`) and `## Verify systemd in the session`, covering nested systemd prerequisites (`cgroup v2`, `systemd` manager, `systemd=true` in `/etc/wsl.conf`, native WSL2 Linux FS vs `/mnt/c`), corporate CA setup, `--container-toolchain list|verify|remove`, upgrades while sessions are closed, Podman Machine recreation, and running `tests/smoke-systemd.sh` in a sandbox session.
   - Update `tests/smoke-systemd.sh` missing-image error to reference `README.md` without mentioning Windows PowerShell exclusively.

## Risks / Trade-offs

- **Internal `build.sh` CLI change** -> Previous positional-argument form was only an internal contract called by `build.ps1`; updating `build.sh` and `build.ps1` together keeps all operator entry points clean, while `build.ps1 -Machine` stays backwards-compatible.
- **No `podman.exe` / Windows PowerShell in Linux test environments** -> Verify `build.sh` statically (`bash -n`, `shellcheck`) and with a fake `podman` test harness plus real Linux/WSL2 build and session smoke tests; validate `build.ps1` statically and on a Windows host when available.
- **WSL2 distro without `systemd=true` or cloned on `/mnt/c`** -> Document the `podman info` checks and native Linux filesystem requirement prominently in `### Linux and WSL`.
