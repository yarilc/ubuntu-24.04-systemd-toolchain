# Tasks

## 1. Multi-Arch Containerfile & Installer
- [x] 1.1 Update `Containerfile` `FROM` to multi-arch Ubuntu 24.04 OCI index `docker.io/library/ubuntu@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b`.
- [x] 1.2 Update `build.sh` to replace GNU `realpath -m` with `python3 -I`, add SELinux-safe build CA staging (`SELinuxEnabled`, `container_accessible`, `chcon`, `0400` `build-ca.pem`, trap cleanup), and add native macOS (`Darwin`) Podman Machine delegation (`--machine`).

## 2. Documentation & Tests
- [x] 2.1 Update `README.md` with architecture status table, SELinux CA staging, `--machine`, macOS Apple Silicon Podman Machine (Model B, `sandbox-ref-47+` / `sandbox-ref-48+`) section, and host unit test instructions.
- [x] 2.2 Add `tests/test_build_sh.py` covering `Containerfile`, LF/no-BOM, Linux build, SELinux CA staging & cleanup, macOS `Darwin` delegation, real `sandbox-container` recipe cross-validation, and `README.md` assertions.

## 3. Verification
- [x] 3.1 Validate OpenSpec change strictly (`openspec validate add-aarch64-selinux-and-macos-support --strict`).
- [x] 3.2 Run `tests/test_build_sh.py` in `localhost/docgen:1.0.0` with `SANDBOX_CONTAINER_DIR=/sandbox`, run ShellCheck 0.11.0 on `build.sh` and `tests/smoke-systemd.sh`, and run `git diff --check`.
- [ ] 3.3 Follow-up after closure: run live `./build.sh` and `tests/smoke-systemd.sh` on a real Apple Silicon macOS Podman Machine (`Enforcing` SELinux) and verify `build.ps1` on Windows PowerShell.
