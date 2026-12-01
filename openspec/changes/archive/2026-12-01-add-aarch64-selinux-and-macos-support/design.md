# Design: Add `aarch64`, SELinux Build-CA Staging, and macOS Model B Support

## Upstream Verification (2026-12-01)

- Multi-arch OCI index for `docker.io/library/ubuntu:24.04`:
  - `docker.io/library/ubuntu@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b`
  - `linux/amd64` child: `sha256:9a04f13b3f80ef056361e30868593b1cfd2279fe19e4081cb93a90bf56819d6a` (identical to the previous single-arch pin)
  - `linux/arm64/v8` child: `sha256:cd04f18ea6639206fcecf4c148bde909cd08098e1d0569117c2af59242059558`
- Noble snapshot `https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/`:
  - `InRelease` advertises `arm64`; `main` `binary-arm64/Packages.gz` lists both `systemd` and `systemd-sysv`; direct `.deb` HEAD check returns HTTP 200.

## Key Design Decisions

1. **Multi-arch `Containerfile`**:
   - Switch `FROM` to the verified multi-arch index `docker.io/library/ubuntu@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b`. APT automatically fetches `binary-amd64` or `binary-arm64` from the same pinned snapshot URL.
2. **Portable `build.sh` (Linux, WSL2, macOS `/bin/bash` 3.2)**:
   - Replace GNU `realpath -m` with `python3 -I` path validation, symlink rejection, and atomic JSON recipe creation (`os.replace`).
   - Add SELinux-safe CA bundle staging on Linux (`SELinuxEnabled` check, private `0700` temp dir labeled `container_file_t:s0` via `chcon` when not already accessible or on a fixed `context=` mount, `0400` `build-ca.pem` copy, `EXIT`/`INT`/`TERM`/`HUP` trap cleanup).
   - Add native macOS (`Darwin`) Podman Machine delegation (`--machine`, default `$SANDBOX_CONTAINER_MACOS_MACHINE` or `podman-machine-default`) matching `al2023-systemd-toolchain`.
3. **Host Unit Tests (`tests/test_build_sh.py`)**:
   - Add comprehensive Python `unittest` coverage matching sibling kits (Containerfile multi-arch digest & snapshot checks, LF/no-BOM checks, Linux build, SELinux CA staging + cleanup, macOS `Darwin` delegation, real `sandbox-container` cross-validation, and `README.md` checks).
