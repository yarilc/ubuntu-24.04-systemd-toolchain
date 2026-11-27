# Design

## Context

The installed DocGen image identifies the same Ubuntu 24.04 amd64 digest and Noble archive snapshot that its kit uses. DocGen already builds on Windows Podman Machine with the machine's CA bundle available during package installation. The AL2023 toolchain has exercised local-image registration and the offline systemd smoke sequence in the working session. See [the proposal](proposal.md) and [the specification](specs/ubuntu-2404-systemd-toolchain/spec.md).

## Goals / Non-Goals

- Pin both the Ubuntu base and the package inputs for the initial amd64 target.
- Register the exact built image through the existing library and use the session engine for the runtime check.

## Decisions

1. **Ubuntu inputs.** Start from `docker.io/library/ubuntu@sha256:9a04f13b3f80ef056361e30868593b1cfd2279fe19e4081cb93a90bf56819d6a`. Use snapshot `20261125T000000Z` from the signed Noble archive for `noble`, `noble-updates` and `noble-security`. Install `systemd` and `systemd-sysv` with their required dependencies. Configure `CMD ["/sbin/init"]` and stop signal `SIGRTMIN+3`. A fixed snapshot keeps package resolution stable across builds. [Ubuntu Snapshot Service](https://snapshot.ubuntu.com/) · [Ubuntu systemd-sysv package](https://packages.ubuntu.com/en/noble/systemd-sysv)

2. **Build inside the machine.** Provide `build.ps1` as the Windows entry point, following DocGen's `podman machine ssh` flow to a small `build.sh` in the running machine. Build `localhost/ubuntu-2404-systemd:1.0.0` with the local rootless engine and restrict the build context to the image inputs. The Bash entry reads the machine's CA bundle and sends it as the Podman `build-ca` secret. APT uses the bundle only in the package install step and verifies the archive with the Ubuntu archive keyring.

3. **Publish the recipe after a verified build.** Return the just-built full image ID from the machine and check it through the corresponding rootless Podman connection before generating the recipe. This lets PowerShell detect build failures even when the machine SSH command reports an ambiguous exit status. Write UTF-8 JSON without a byte order mark under `%LOCALAPPDATA%\ubuntu-2404-systemd-toolchain`. The schema 2 recipe names the local ID and versioned image with `default: false`. Its offline check verifies `ID=ubuntu`, `VERSION_ID=24.04`, executable `/sbin/init` and `systemctl --version`. Print the explicit `codex-container --container-toolchain add <recipe>` command.

4. **Exercise the registered image.** Adapt the AL2023 smoke sequence to an explicit local reference from `/toolchains/toolchains.md`. Start the image's default command in systemd mode with `--network=none --pull=never`. Verify PID 1, wait for boot with a deadline, run a transient unit and check its journal. Remove the test container on exit.

## Risks / Trade-offs

- **The registry or snapshot is unavailable to the machine** → Report the failed build step and publish a recipe only after the image has been inspected.
- **The machine build and wrapper use different image storage** → Check the built ID through the selected rootless connection and verify registration into the session's library.
- **Ubuntu's systemd startup differs from the RPM-based targets** → Use the real Ubuntu target for the boot, unit, journal and cleanup checks in the current session.
