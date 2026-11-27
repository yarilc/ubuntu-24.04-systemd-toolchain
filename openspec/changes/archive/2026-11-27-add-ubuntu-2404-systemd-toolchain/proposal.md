# Proposal

## Why

End-to-end tests for Ubuntu 24.04 services need a target that boots systemd as PID 1 in the sandbox. A dedicated image gives these tests a consistent Ubuntu release and systemd installation.

## What Changes

- Build a versioned Ubuntu 24.04 init image on the rootless Windows Podman Machine from an official base digest and a fixed Noble APT snapshot.
- Generate an image-only `ubuntu-2404-systemd` recipe for the exact built image and document registration through the shared toolchain library.
- Provide an offline smoke test for systemd boot, transient unit execution and journal output in the session's nested Podman engine.

## Capabilities

### New Capabilities

- `ubuntu-2404-systemd-toolchain` covers building, registering and verifying an Ubuntu 24.04 target for end-to-end service tests.

### Modified Capabilities

## Impact

The Windows Podman Machine needs access to the official Ubuntu image and archive snapshot during the build. The recipe uses the existing `--container-toolchain add` command. The working session on Windows Podman Machine validates the registered image offline.
