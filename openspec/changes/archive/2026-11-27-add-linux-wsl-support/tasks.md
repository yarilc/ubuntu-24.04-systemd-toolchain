# Tasks

## 1. Promote `build.sh` to a standalone Linux/WSL2 operator script

- [x] 1.1 Rewrite `build.sh` to implement the operator CLI (`--recipe-dir DIR`, `--ca-bundle FILE`, `--no-register-hint`, `-h|--help`), refuse recipe directories inside the kit, refuse root, rootful Podman, `CONTAINER_CONNECTION`, and non-`unix://` `CONTAINER_HOST`, auto-detect or load `--ca-bundle`, build `localhost/ubuntu-2404-systemd:1.0.0` with `--secret id=build-ca`, inspect and validate the `sha256:` image ID, atomically write `ubuntu-2404-systemd-1.0.0.json` (UTF-8 without BOM, schema 2) to `${XDG_CONFIG_HOME:-$HOME/.config}/ubuntu-24.04-systemd-toolchain` by default, and print the registration command naming all shared wrappers unless `--no-register-hint` is passed. Verify with `bash -n build.sh`, `shellcheck build.sh` (if installed), and fake-`podman` tests covering success, `--recipe-dir`, `--ca-bundle`, `--no-register-hint`, recipe-dir-in-kit refusal, rootful refusal, remote-engine refusal, failed build (no recipe written), and sandbox recipe schema validation.
- [x] 1.2 Replace `.containerignore` with a deny-list excluding `.git`, `.agents`, `.claude`, `openspec`, `tests`, `*.md`, `build.sh`, and `build.ps1` so `--secret id=build-ca` works over local `unix://` Podman connections. Verify `Containerfile` remains included and repository metadata/scripts are excluded from the build context.

## 2. Delegate Windows recipe writing from `build.ps1` to `build.sh`

- [x] 2.1 Refactor `build.ps1` to accept `-Machine` (default `podman-machine-default`) and `-RecipeDir` (default `%LOCALAPPDATA%\ubuntu-24.04-systemd-toolchain`), refuse a recipe directory inside the kit or paths not on a local Windows drive letter, verify the machine state is `running`, run `build.sh --recipe-dir <machineRecipeDir> --no-register-hint` inside the machine via `podman.exe machine ssh`, detect failure via exit status and updated recipe write time, and print the Windows registration command naming all shared wrappers. Verify PowerShell syntax/logic (via `pwsh` / PSScriptAnalyzer if available, or static review against `docgen-toolchain/build.ps1`) and ensure no duplicate recipe JSON remains in `build.ps1`.

## 3. Update documentation and smoke-test diagnostics

- [x] 3.1 Update `README.md` with `## Operators` (`### Linux and WSL` and `### Windows (Podman Machine)`) and `## Verify systemd in the session`, covering prerequisites (rootless Podman, CA bundle / `--ca-bundle` / `podman machine set --import-native-ca`, cgroup v2 with `systemd` manager, `systemd=true` in `/etc/wsl.conf` on WSL2, keeping kit and recipes on the native WSL2 Linux filesystem outside workspaces), all `build.sh` and `build.ps1` options, library management (`add`, `list`, `verify`, `remove`, upgrades while sessions are closed, Podman Machine recreation), and end-to-end session smoke tests. Verify every documented flag, default path, and command matches `build.sh`, `build.ps1`, and `tests/smoke-systemd.sh`.
- [x] 3.2 Update `tests/smoke-systemd.sh` so the missing-image error message is platform-neutral and points to `README.md` instead of Windows PowerShell only. Verify with `bash -n tests/smoke-systemd.sh` and a missing-image diagnostic check.

## 4. End-to-end validation on Linux, WSL2, and Windows

- [x] 4.1 Verify in-session readiness and offline checks: confirm `ubuntu-2404-systemd` in `/toolchains/toolchains.md`, confirm no build CA file exists in `localhost/ubuntu-2404-systemd:1.0.0`, confirm the offline recipe check passes, confirm `./build.sh` refuses the session's remote `CONTAINER_HOST`, run `bash tests/smoke-systemd.sh localhost/ubuntu-2404-systemd:1.0.0`, and confirm clean container removal.

Verified on 2026-11-27 in the offline sandbox session:
- Confirmed `ubuntu-2404-systemd 1.0.0` in `/toolchains/toolchains.md`.
- Confirmed `localhost/ubuntu-2404-systemd:1.0.0` has no `/tmp/build-ca.pem` and passes the offline recipe check (`systemd 255 (255.4-1ubuntu8.19)`).
- Confirmed `./build.sh` refuses the session's `CONTAINER_HOST=tcp://127.0.0.1:2375` with exit code 1 before invoking Podman, and passed all 9 fake-`podman` unit checks plus `sandbox-container/setup/toolchains.py` `validate_recipe`.
- Ran `bash tests/smoke-systemd.sh localhost/ubuntu-2404-systemd:1.0.0`: `systemd boot state: running`, `ubuntu-2404-systemd-smoke.service` active with journal verified, `Ubuntu 24.04 systemd smoke test passed.`, no remaining containers.

## Workflow follow-up

- On a native Linux host and/or standalone WSL2 Linux distribution with rootless Podman and network access, follow `README.md` to run `./build.sh`, confirm the rebuilt image contains no build CA bundle, register the generated recipe from `~` with `--container-toolchain add`, and rerun `bash tests/smoke-systemd.sh localhost/ubuntu-2404-systemd:1.0.0` in a sandbox session.
- On a Windows host with a running Podman Machine, run `.\build.ps1` (and `.\build.ps1 -RecipeDir ...`) to verify the refactored PowerShell delegation end to end.
