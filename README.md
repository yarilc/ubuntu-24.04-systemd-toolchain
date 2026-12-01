# ubuntu-24.04-systemd-toolchain

An Ubuntu 24.04 image (`localhost/ubuntu-2404-systemd:1.0.0`) for end-to-end
tests of systemd services in a sandbox session.

The build starts from the pinned multi-arch Ubuntu 24.04 OCI index
(`linux/amd64` and `linux/arm64/v8`), installs `systemd` and `systemd-sysv`
from Noble snapshot `20261125T000000Z` verified with the Ubuntu archive
keyring, confines the build CA bundle to a Podman build secret, and configures
`/sbin/init` as the default command.

## Architecture status

| Target Linux architecture | Base OCI index | APT snapshot | Status |
| --- | --- | --- | --- |
| `x86_64` (`amd64`) | `ubuntu@sha256:562111b8...` (`linux/amd64`) | `20261125T000000Z` (`binary-amd64`) | Reviewed and pinned (`1.0.0`) |
| `aarch64` (`arm64`) | `ubuntu@sha256:562111b8...` (`linux/arm64/v8`) | `20261125T000000Z` (`binary-arm64`) | Reviewed and pinned (`1.0.0`) |

## Operators

An operator builds the image on the host and registers the generated recipe in
the shared sandbox toolchain library. Every sandbox wrapper
(`sandbox-container`, `claude-container`, `codex-container`,
`opencode-container`, `pi-container`, or `antigravity-container`) shares that
library.

**Keep this kit and the generated recipe files outside every sandbox workspace.**
The build runs on the host with network access, and the sandbox refuses recipe
files inside a session's writable mounts.

### Linux and WSL

Use this workflow on a native Linux host (`x86_64` or `aarch64`) or inside a
standalone WSL2 Linux distribution (for example Ubuntu in WSL2) that runs its
own rootless Podman engine and Linux sandbox wrapper. On Apple Silicon macOS
with Podman Desktop, follow [macOS (Apple Silicon Podman Machine)](#macos-apple-silicon-podman-machine).
If you run the sandbox from Windows PowerShell with Podman Desktop's WSL-backed
Podman Machine instead, follow [Windows (Podman Machine)](#windows-podman-machine).

Prerequisites:
- rootless Podman running as your own non-root user:
  ```bash
  podman info --format '{{.Host.Security.Rootless}}'          # must print: true
  podman info --format '{{.Host.CgroupVersion}} {{.Host.CgroupManager}}'  # expect: v2 systemd
  ```
- cgroup v2 with the `systemd` cgroup manager for nested systemd containers (on
  standalone WSL2, ensure `[boot]` has `systemd=true` in `/etc/wsl.conf`); if
  the host is ineligible, session launch announces `systemd containers and
  explicit limits for nested containers are unavailable`;
- on standalone WSL2, keep the kit checkout, recipe directory, and test
  workspaces on the native WSL2 Linux filesystem (`~/...`, `~/.config/...`)
  rather than under `/mnt/c` (`drvfs`) for Unix permissions, performance, and
  LF line endings;
- a configured sandbox wrapper (`--container-setup`) with an engine image that
  supports nested systemd cgroup delegation;
- Python 3, which `build.sh` and the sandbox wrappers need on the host;
- network access to Docker Hub and `snapshot.ubuntu.com` during the build only.

On a network that re-signs TLS, `build.sh` trusts the host system CA bundle by
default, or the bundle you pass with `--ca-bundle`. For every Linux build,
`build.sh` stages a `0400` copy of the CA bundle inside a newly created private
`0700` temporary directory (labeled `container_file_t:s0` on SELinux-enforcing
hosts) and removes it immediately after `podman build`, so custom CA bundles
under `$HOME` work on SELinux-enforcing hosts without modifying or relabeling
your file:

```bash
./build.sh                                  # or: ./build.sh --ca-bundle /path/to/corporate-ca.pem
```

`build.sh` refuses root, a rootful engine, an unverifiable SELinux state,
`--machine` on Linux, `CONTAINER_CONNECTION`, and any `CONTAINER_HOST` that is
not a local `unix://` socket. It builds `localhost/ubuntu-2404-systemd:1.0.0`,
inspects its exact image ID, and writes `ubuntu-2404-systemd-1.0.0.json` to
`${XDG_CONFIG_HOME:-~/.config}/ubuntu-24.04-systemd-toolchain` (choose another
directory outside the kit with `--recipe-dir DIR`), then prints the recipe path
and the registration command. Run that command as printed, with any sandbox
wrapper in place of `sandbox-container`. For a kit cloned in
`~/kits/ubuntu-24.04-systemd-toolchain` it reads:

```bash
cd /home/me/kits/ubuntu-24.04-systemd-toolchain && sandbox-container --container-toolchain add /home/me/.config/ubuntu-24.04-systemd-toolchain/ubuntu-2404-systemd-1.0.0.json
```

Do not run it from `~`: `--container-toolchain add` refuses a recipe inside the
directory it runs from (or inside that directory's parent, when setup saved the
worktree scope), and the recipe directory is inside your home directory. The
printed command enters the kit directory instead, or the kit's `tests`
directory when the kit sits directly in your home directory.

Registration copies the exact image ID into the shared library and checks
Ubuntu 24.04 and systemd offline. Sessions that already have a container engine
can use the image immediately; if a session started before the library held any
images, open a new session.

Managing the toolchain:

```bash
sandbox-container --container-toolchain list
sandbox-container --container-toolchain verify ubuntu-2404-systemd
sandbox-container --container-toolchain remove ubuntu-2404-systemd
```

Close running sessions that have a container engine before replacing or
removing an image toolchain. After registering a new version, you can remove an
old image from host Podman storage with
`podman rmi localhost/ubuntu-2404-systemd:<old version>`.

### Windows (Podman Machine)

Use this workflow from Windows PowerShell when the sandbox runs in Podman
Desktop's WSL-backed Podman Machine. If you run rootless Podman and a Linux
sandbox wrapper natively inside a standalone WSL2 Linux distribution instead,
follow [Linux and WSL](#linux-and-wsl).

Prerequisites:
- a running rootless Podman Machine with the WSL provider and a configured
  sandbox wrapper (`--container-setup`);
- Windows PowerShell 5.1 or PowerShell 7 allowing local scripts (for example
  `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`);
- this checkout and the recipe directory on a local Windows drive letter;
- network access to Docker Hub and `snapshot.ubuntu.com` from the machine
  during the build.

On a network that re-signs TLS, import Windows root certificates into the
Podman Machine once while it is stopped:

```powershell
podman machine stop
podman machine set --import-native-ca
podman machine start
```

From PowerShell in this checkout on a local Windows drive, run `build.ps1`:

```powershell
podman machine list
.\build.ps1
```

`build.ps1` runs `build.sh` inside the Podman Machine via `podman machine ssh`
against the machine's rootless engine and CA bundle. It defaults to
`-Machine podman-machine-default` and writes `ubuntu-2404-systemd-1.0.0.json`
under `%LOCALAPPDATA%\ubuntu-24.04-systemd-toolchain` (override with
`-RecipeDir`), then prints the recipe path and the registration commands. Run
both lines as printed, with any sandbox wrapper (for example
`sandbox-container` or `codex-container`). For a kit cloned in
`C:\Kits\ubuntu-24.04-systemd-toolchain` they read:

```powershell
Set-Location -LiteralPath 'C:\Kits\ubuntu-24.04-systemd-toolchain'
sandbox-container --container-toolchain add 'C:\Users\me\AppData\Local\ubuntu-24.04-systemd-toolchain\ubuntu-2404-systemd-1.0.0.json'
```

Do not run them from your home folder, which contains `%LOCALAPPDATA%`: the
wrappers refuse a recipe inside the directory they run from. The printed
commands enter the kit folder instead, or the kit's `tests` folder when the
kit sits directly in your home folder.

Listing, verifying, upgrading, and removing work the same way from PowerShell
(`list`, `verify ubuntu-2404-systemd`, `remove ubuntu-2404-systemd`). If you
recreate the Podman Machine, its images and toolchain library are removed:
rerun `--container-setup`, then `.\build.ps1` and `--container-toolchain add`.

### macOS (Apple Silicon Podman Machine)

Use this workflow from a native macOS terminal (`zsh` or `bash`) on Apple
Silicon (`arm64` / `aarch64`) when running Podman Desktop's Linux Podman
Machine with a `sandbox-ref-47+` managed sandbox command (`sandbox-ref-48+`
required for SELinux-enforcing Podman Machine Linux guests).

Prerequisites:
- a running rootless Podman Machine (`podman machine list`) and a configured
  macOS sandbox wrapper (`--container-install` / `--container-setup`,
  `sandbox-ref-48+` recommended) with an engine image that supports nested
  systemd cgroup delegation;
- Python 3 on macOS (also required by the sandbox wrapper);
- keep this checkout and `--recipe-dir` under a host path shared with the
  Podman Machine at the same absolute path (such as
  `~/kits/ubuntu-24.04-systemd-toolchain` and the default
  `~/.config/ubuntu-24.04-systemd-toolchain`, or an explicitly shared
  `--volume`), outside every sandbox workspace;
- network access to Docker Hub and `snapshot.ubuntu.com` from the Podman
  Machine during the build (behind a TLS-intercepting proxy, import your CA
  into the Podman Machine and enable host CA trust in `--container-setup`, or
  pass `--ca-bundle` on a shared path).

From a native macOS terminal:

```bash
git clone https://github.com/yarilc/ubuntu-24.04-systemd-toolchain.git ~/kits/ubuntu-24.04-systemd-toolchain
cd ~/kits/ubuntu-24.04-systemd-toolchain
./build.sh
```

`build.sh` automatically detects `Darwin`, checks that the selected rootless
Podman Machine (`--machine`, defaulting to `$SANDBOX_CONTAINER_MACOS_MACHINE`
or `podman-machine-default`) is running, delegates the native `aarch64` build
inside the machine automatically (with SELinux-safe CA staging), writes
`ubuntu-2404-systemd-1.0.0.json` under
`~/.config/ubuntu-24.04-systemd-toolchain`, and prints the exact command to run
directly from your macOS terminal — no manual `podman machine ssh` is required.
Run the printed `--container-toolchain add` command with any configured sandbox
wrapper (`sandbox-container`, `claude-container`, `codex-container`, etc.),
never from `~`.

If you recreate the Podman Machine, its images and toolchain library are
removed: rerun `--container-install` / `--container-setup`, then rerun
`./build.sh` and `--container-toolchain add`.

## Verify systemd in the session

Start a sandbox session from this checkout (for example `sandbox-container`,
`claude-container`, or `codex-container`), check the image reference under
`ubuntu-2404-systemd` in `/toolchains/toolchains.md`, and run the offline smoke
test:

```bash
# On the host (Linux, WSL2, or PowerShell), from this checkout:
sandbox-container

# Inside the sandbox session:
grep -A6 '^## ubuntu-2404-systemd' /toolchains/toolchains.md
image=localhost/ubuntu-2404-systemd:1.0.0
bash tests/smoke-systemd.sh "$image"
```

You can also run the smoke test non-interactively with
`sandbox-container -c 'bash tests/smoke-systemd.sh localhost/ubuntu-2404-systemd:1.0.0'`.

The test starts the default command of the image, verifies systemd as PID 1,
waits for `running` or `degraded`, starts a transient unit, checks its journal
output, and removes the test container on exit.

For end-to-end service tests, start a disposable target without network access
and wait for systemd to finish booting:

```bash
image=localhost/ubuntu-2404-systemd:1.0.0
target=$(podman run --detach --rm --pull=never --network=none --systemd=always "$image")
podman exec "$target" timeout 120 sh -c '
    until systemctl is-system-running 2>/dev/null | grep -qxE "running|degraded"; do
        sleep 1
    done
'
# Run the service tests with podman exec "$target" ...
podman stop "$target"
```

## Host unit tests

Run the installer and `Containerfile` test suite on the host (no network or live
Podman build required):

```bash
UBUNTU_TOOLCHAIN_TEST_TMPDIR="$HOME/.cache" \
    SANDBOX_CONTAINER_DIR=../sandbox-container \
    python3 -m unittest discover -s tests -v
```
