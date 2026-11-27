# ubuntu-24.04-systemd-toolchain

An Ubuntu 24.04 image for end-to-end tests of systemd services in a sandbox session.

## Build and register on Windows

Use the running rootless Podman Machine that hosts the sandbox wrapper. The machine needs access to Docker Hub and `snapshot.ubuntu.com` during the build. The build uses the machine's CA bundle to verify the snapshot connection and verifies APT metadata with the Ubuntu archive keyring.

From this checkout on a local Windows drive, run the build from PowerShell.

```powershell
podman machine list
.\build.ps1
```

The script defaults to `podman-machine-default`. If the wrapper uses another machine, pass its name with `-Machine`. The build uses the pinned Ubuntu 24.04 amd64 image and Noble snapshot `20261125T000000Z`.

The script builds `localhost/ubuntu-2404-systemd:1.0.0`, checks its image ID and writes `ubuntu-2404-systemd-1.0.0.json` under `%LOCALAPPDATA%\ubuntu-2404-systemd-toolchain`. Keep the recipe outside session-writable workspaces. From outside the workspace, run the registration command printed by the script.

```powershell
Set-Location $env:USERPROFILE
$recipe = Join-Path $env:LOCALAPPDATA 'ubuntu-2404-systemd-toolchain\ubuntu-2404-systemd-1.0.0.json'
codex-container --container-toolchain add $recipe
```

Registration copies the exact image ID into the shared library and checks Ubuntu 24.04 and systemd offline. A session with a container engine can use the new image immediately. If the session started before the library contained any images, open a new session.

## Verify systemd in the session

Use the image reference listed under `ubuntu-2404-systemd` in `/toolchains/toolchains.md`. Run the smoke test from this checkout inside the sandbox.

```bash
image=localhost/ubuntu-2404-systemd:1.0.0
bash tests/smoke-systemd.sh "$image"
```

The test starts the default command of the image, verifies systemd as PID 1 and waits for `running` or `degraded`. It starts a transient unit, checks its journal and removes the test container on exit.

For end-to-end service tests, start a disposable target and wait for systemd to finish booting.

```bash
target=$(podman run --detach --rm --pull=never --network=none --systemd=always "$image")
podman exec "$target" timeout 120 sh -c '
    until systemctl is-system-running 2>/dev/null | grep -qxE "running|degraded"; do
        sleep 1
    done
'
# Run the service tests with podman exec "$target" ...
podman stop "$target"
```
