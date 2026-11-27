# Tasks

## 1. Build and register the Ubuntu image

- [x] 1.1 Add `Containerfile` with the Ubuntu 24.04 amd64 digest, Noble snapshot, signed APT source and CA secret described in the design. Verify the pins and configuration, then check the installed package versions, default init command and absence of the build CA bundle in the resulting image when a build is available.
- [x] 1.2 Add the rootless `build.sh` invoked inside Podman Machine and restrict the build context to image inputs. Verify Bash syntax and check that the build passes the CA as a secret and returns the full ID only after success.
- [x] 1.3 Add `build.ps1` to invoke the build on the selected machine, check the returned ID and generate the schema 2 recipe outside the workspace. Verify the recipe with the sandbox parser and check that a failed build or inspection produces a diagnostic without publishing a recipe.
- [x] 1.4 Document building from PowerShell and registering the generated recipe. Check that the commands, recipe location and local image reference agree with the build scripts.

## 2. Run systemd in a nested container

- [x] 2.1 Add `tests/smoke-systemd.sh` for the registered local image. Verify Bash syntax, the missing-image diagnostic and cleanup after a failed check using the session's available tools.
- [x] 2.2 Document running the smoke test and the Ubuntu target for end-to-end service tests. Check the examples against the registered image reference and the offline and cleanup options.

## 3. Validate on Windows Podman Machine

- [x] 3.1 Confirm that the recipe imports the built image and that the running session sees the same ID. Run the offline recipe check and smoke test in that session, then record the real boot, unit, journal and cleanup results and any check unavailable in the session.

Verified in the Windows Podman Machine development session with rootless
Podman 6.2.0 on WSL2. The Containerfile matches the DocGen digest and Noble
snapshot. Bash syntax, the simulated build paths, the sandbox recipe parser,
and the smoke test's missing-image and cleanup checks passed. PowerShell
failure guards were checked by inspection because PowerShell is unavailable
in the session.

The session's proxy returned HTTP 502 for the Ubuntu snapshot before the
operator built and registered the image on Windows Podman Machine. The
running session then resolved `localhost/ubuntu-2404-systemd:1.0.0` to the
registered image ID `4f8bf34a0910` (linux/amd64). The offline recipe check and
the configured `/sbin/init` command matched the design. The image uses Noble
snapshot `20261125T000000Z` and both systemd packages report
`255.4-1ubuntu8.19`. The build CA bundle was absent at the secret and
temporary paths. The offline smoke test verified systemd as PID 1, boot to
`running`, an active transient unit, its journal entry, and container
cleanup.
