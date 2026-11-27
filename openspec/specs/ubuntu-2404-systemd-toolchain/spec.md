# ubuntu-2404-systemd-toolchain Specification

## Purpose

Provides a reproducible Ubuntu 24.04 systemd target for end-to-end service tests in a sandbox session.

## Requirements

### Requirement: Build an Ubuntu 24.04 systemd image
The project SHALL build a versioned Linux image on the sandbox's rootless Windows Podman Machine. It SHALL use an official Ubuntu 24.04 base pinned by digest and install `systemd` and `systemd-sysv` from a fixed, signed Noble APT snapshot. The build CA bundle SHALL be confined to the build. The image SHALL start `/sbin/init` by default.

#### Scenario: Build on Windows Podman Machine
- **WHEN** an operator invokes the provided PowerShell build command with the rootless machine running and the image registry and APT snapshot reachable
- **THEN** the machine has the versioned Ubuntu 24.04 image with systemd installed and `/sbin/init` as its default command

### Requirement: Generate a recipe from the built image
The build SHALL publish a schema 2 image-only recipe named `ubuntu-2404-systemd` in an operator-controlled location outside session-writable workspaces. The recipe SHALL bind the built image's full `sha256:` ID to a versioned `localhost/` reference.

#### Scenario: Build and inspect the image
- **WHEN** the build and image inspection succeed on the selected machine
- **THEN** the command writes a recipe for that exact image ID and prints the sandbox registration command

#### Scenario: Build or inspection fails
- **WHEN** the image build or inspection fails
- **THEN** the command exits nonzero, identifies the failed step and publishes no recipe for the failed attempt

### Requirement: Make the registered image available offline
The recipe SHALL use the shared toolchain library to copy the local image and check Ubuntu 24.04 and systemd offline. The documentation SHALL show PowerShell registration and how to discover the pinned local reference in `/toolchains/toolchains.md`.

#### Scenario: Register the image for a running session
- **WHEN** the operator adds the recipe from the Podman Machine that hosts a session with a container engine
- **THEN** the offline recipe check passes and the session can start the registered image without accessing a registry

### Requirement: Verify systemd in the nested container
The project SHALL provide an offline smoke test that uses the session's rootless engine. It SHALL verify systemd as PID 1, bound the boot wait, accept `running` or `degraded`, start a transient unit and check its journal output. It SHALL remove the container it starts.

#### Scenario: Boot and run a transient unit
- **WHEN** a developer runs the test with the registered image in an eligible session engine
- **THEN** the test exits successfully after verifying the boot state, unit state and journal output and removing the container

#### Scenario: Image or runtime check fails
- **WHEN** the image is missing, the container fails to start, or a check fails or exceeds its wait limit
- **THEN** the test exits nonzero, reports the failed step and removes any test container it created
