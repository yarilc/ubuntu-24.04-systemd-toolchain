# Change Proposal: Add `aarch64`, SELinux Build-CA Staging, and macOS Model B Support

## Why

`ubuntu-24.04-systemd-toolchain` currently pins a single-architecture `linux/amd64` Ubuntu 24.04 digest in `Containerfile`, relies on GNU `realpath -m` (absent on macOS), passes `--ca-bundle` directly to `podman build --secret` (denied on SELinux-enforcing hosts when custom CA files live under `$HOME`), has no native macOS Podman Machine delegation (`Darwin`), and has no host unit test suite (`tests/test_build_sh.py`).

## What Changes

- Update `Containerfile` to pin the verified multi-arch Ubuntu 24.04 OCI index `docker.io/library/ubuntu@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b` (`linux/amd64` child is identical to the previous `sha256:9a04f13b...` pin; `linux/arm64/v8` child is `sha256:cd04f18e...`). Upstream Noble snapshot `https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/` was verified to serve `binary-arm64` for `systemd` and `systemd-sysv` directly.
- Update `build.sh`:
  - Replace GNU `realpath -m` with `python3 -I` path resolution, symlink checking, and atomic JSON recipe generation (portable across Linux, WSL2, and macOS `/bin/bash` 3.2).
  - Add SELinux-safe build CA staging (`podman info --format '{{.Host.Security.SELinuxEnabled}}'`, private `0700` temp dir labeled `container_file_t:s0` via `chcon` when needed, `0400` `build-ca.pem` copy, `EXIT`/`INT`/`TERM`/`HUP` trap cleanup), never modifying the operator's CA file.
  - Add native macOS (`Darwin`) Podman Machine delegation (`--machine`, defaulting to `$SANDBOX_CONTAINER_MACOS_MACHINE` or `podman-machine-default`), verifying `State == "running"` and `Rootful == False` via `podman machine inspect`, running `build.sh --recipe-dir ... --no-register-hint` inside the machine via `podman machine ssh`, verifying the generated recipe, and printing native macOS Model B registration commands (rejecting `--machine` on Linux).
- Update `README.md` with an architecture status table, SELinux-safe CA staging notes, `--machine`, and a native macOS Apple Silicon Podman Machine (Model B, `sandbox-ref-47+` / `sandbox-ref-48+`) section plus host unit test instructions.
- Add `tests/test_build_sh.py` covering `Containerfile` multi-arch pin, LF/no-BOM checks, Linux build, SELinux CA staging + `chcon` + fixed-context mount + failure cleanup + unverifiable SELinux refusal, macOS `Darwin` delegation, real `sandbox-container` recipe cross-validation, and `README.md` coverage.

## Impact

- Byte-identical `linux/amd64` base image on `x86_64` hosts; unlocks native `aarch64` builds on ARM64 Linux and Apple Silicon macOS Podman Machine.
- Fully backward-compatible CLI and recipe format on Linux, WSL2, and Windows.
