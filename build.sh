#!/usr/bin/env bash
# Build localhost/ubuntu-2404-systemd:<version> with the operator's rootless
# Podman engine (directly on Linux/WSL2, or inside the running Podman Machine
# on macOS), then write its sandbox toolchain recipe outside the kit
# (README.md, Operators).
#
# Usage: ./build.sh [OPTIONS]
#
#   --machine NAME       Podman Machine name on macOS
#                        (default: $SANDBOX_CONTAINER_MACOS_MACHINE or
#                        podman-machine-default; macOS only)
#   --recipe-dir DIR     where to write ubuntu-2404-systemd-<version>.json
#                        (default: ${XDG_CONFIG_HOME:-$HOME/.config}/ubuntu-24.04-systemd-toolchain)
#   --ca-bundle FILE     CA bundle that verifies the build's downloads
#                        (default: the system bundle on Linux, or the Podman
#                        Machine's system bundle on macOS)
#   --no-register-hint   leave the recipe path and the registration command out
#                        of the final message; build.ps1 and macOS delegation
#                        use this inside the Podman machine
#   -h, --help           show this help text
#
# The build needs network access to Docker Hub and snapshot.ubuntu.com.
# The script never changes the sandbox toolchain library: it prints the command
# that registers the recipe.
set -Eeuo pipefail

TOOL='ubuntu-2404-systemd'
VERSION='1.0.0'
IMAGE="localhost/$TOOL:$VERSION"
CA_CANDIDATES=(/etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt)
CONTAINER_FILE_TYPE='container_file_t'
WRAPPERS='sandbox-container, claude-container, codex-container, opencode-container, pi-container or antigravity-container'

die() { printf 'build.sh: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,/^[^#]/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"
}

kit=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
default_config_root=${XDG_CONFIG_HOME:-${HOME:+$HOME/.config}}
recipe_dir=${default_config_root:+$default_config_root/ubuntu-24.04-systemd-toolchain}
machine=''
machine_set=false
ca_bundle=''
register_hint=true

while (($#)); do
    case "$1" in
        --machine) (($# >= 2)) || die '--machine needs a Podman Machine name'; machine=$2; machine_set=true; shift 2 ;;
        --recipe-dir) (($# >= 2)) || die '--recipe-dir needs a directory'; recipe_dir=$2; shift 2 ;;
        --ca-bundle) (($# >= 2)) || die '--ca-bundle needs a file'; ca_bundle=$2; shift 2 ;;
        --no-register-hint) register_hint=false; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see ./build.sh --help)" ;;
    esac
done

[[ -n "$recipe_dir" ]] || die 'cannot determine default recipe directory (HOME and XDG_CONFIG_HOME are unset); pass --recipe-dir DIR'

if [[ "$(id -u)" == 0 ]]; then
    die 'run build.sh as your own user: the sandbox needs a rootless engine, and root builds into the rootful one'
fi

command -v python3 >/dev/null || die 'python3 is not installed; the sandbox wrappers need it on this host too'

host_os=$(uname -s)

if [[ "$host_os" != 'Darwin' ]]; then
    if [[ "$machine_set" == true ]]; then
        die '--machine is only supported on macOS (Podman Machine)'
    fi
else
    machine=${machine:-${SANDBOX_CONTAINER_MACOS_MACHINE:-podman-machine-default}}
    if [[ ! "$machine" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$ ]]; then
        die "invalid --machine name: $machine"
    fi
fi

run_python_stage() {
    local mode=$1
    local image_id=${2:-}
    python3 -I - \
        "$mode" \
        "$kit" \
        "$recipe_dir" \
        "$TOOL" \
        "$VERSION" \
        "$IMAGE" \
        "$image_id" \
        "$register_hint" \
        "$WRAPPERS" <<'PY'
import json
import os
from pathlib import Path
import shlex
import stat
import sys
import tempfile

(
    mode,
    kit_arg,
    recipe_dir_arg,
    tool,
    version,
    image_ref,
    image_id,
    register_hint_arg,
    wrappers,
) = sys.argv[1:]

register_hint = register_hint_arg == 'true'


def die(message):
    print(f'build.sh: {message}', file=sys.stderr)
    sys.exit(1)


def is_same_or_inside(path, root):
    return path == root or root in path.parents


def check_target_not_symlink(target):
    resolved = target.resolve(strict=False)
    for candidate in (target, resolved):
        if os.path.lexists(candidate):
            linfo = os.lstat(candidate)
            if stat.S_ISLNK(linfo.st_mode):
                die(f'recipe directory {target} must not be a symlink; choose a real directory')
            info = os.stat(candidate)
            if not stat.S_ISDIR(info.st_mode):
                die(f'recipe directory {target} exists and is not a directory')


def write_atomic(directory, filename, data):
    fd, tmp_path = tempfile.mkstemp(prefix=f'.{filename}.', dir=str(directory))
    try:
        with os.fdopen(fd, 'wb') as handle:
            handle.write(data)
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, str(directory / filename))
    except BaseException:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


if '\n' in recipe_dir_arg or '\r' in recipe_dir_arg:
    die('recipe directory path must not contain newlines')

kit = Path(kit_arg).resolve(strict=True)
if not recipe_dir_arg.startswith('/'):
    recipe_dir_abs = Path(os.path.abspath(recipe_dir_arg))
else:
    recipe_dir_abs = Path(os.path.normpath(recipe_dir_arg))
recipe_dir_resolved = recipe_dir_abs.resolve(strict=False)

# The recipe must stay outside the kit: the sandbox refuses a recipe inside a
# session's writable mounts, and the kit must not become a workspace.
if is_same_or_inside(recipe_dir_abs, kit) or is_same_or_inside(recipe_dir_resolved, kit):
    die(f'the recipe directory {recipe_dir_abs} is inside the kit; the sandbox refuses recipes inside '
        "a session's writable mounts, so choose a directory outside it (--recipe-dir)")

check_target_not_symlink(recipe_dir_abs)

# The wrappers' --container-toolchain add refuses a recipe inside the directory
# it runs from, or inside that directory's parent when setup saved the worktree
# scope. The recipe is never inside the kit, so the kit is accepted unless its
# parent contains the recipe, as with a kit cloned directly in the home
# directory; the kit's tests directory, whose parent is the kit, is accepted
# in every case.
register_dir = kit
kit_parent = kit.parent
if kit_parent == Path('/') or is_same_or_inside(recipe_dir_abs, kit_parent) or is_same_or_inside(recipe_dir_resolved, kit_parent):
    register_dir = kit / 'tests'
    if not register_dir.is_dir():
        die(f'the kit has no tests directory ({register_dir}); clone the kit again')

if mode == 'preflight':
    print(recipe_dir_abs)
    sys.exit(0)

recipe_filename = f'{tool}-{version}.json'
if mode != 'write-macos':
    recipe_dir_abs.mkdir(parents=True, exist_ok=True)
    recipe_obj = {
        'schema': 2,
        'name': tool,
        'version': version,
        'default': False,
        'images': [
            {
                'local': image_id,
                'name': image_ref,
            }
        ],
        'check': [
            'podman',
            'run',
            '--rm',
            '--network=none',
            '--pull=never',
            '--entrypoint',
            '/bin/sh',
            image_ref,
            '-ec',
            '. /etc/os-release && test "$ID" = ubuntu && test "$VERSION_ID" = 24.04 && test -x /sbin/init && systemctl --version',
        ],
        'notes': [
            'Ubuntu 24.04 systemd target for end-to-end service tests.',
            'Start the registered image with podman run --detach --systemd=always --network=none --pull=never IMAGE.',
        ],
    }
    recipe_bytes = (json.dumps(recipe_obj, indent=2) + '\n').encode('utf-8')
    write_atomic(recipe_dir_abs, recipe_filename, recipe_bytes)

recipe_path = recipe_dir_abs / recipe_filename
image_hex = image_id[7:] if image_id.startswith('sha256:') else image_id

print(f'\nBuilt {image_ref} (image ID {image_hex}).')
if register_hint:
    print(f'Recipe: {recipe_path}\n')
    print(f'Register the toolchain with any sandbox wrapper ({wrappers}), for example:\n')
    print(f'  cd {shlex.quote(str(register_dir))} && sandbox-container --container-toolchain add {shlex.quote(str(recipe_path))}\n')
    print('Run it as printed, not from ~: the wrappers refuse a recipe inside the directory they run from.')
    print('Close running sessions that have a container engine before replacing an installed version.')
PY
}

recipe_dir_abs=$(run_python_stage preflight '')

if [[ "$host_os" == 'Darwin' ]]; then
    ca_bundle_abs=''
    if [[ -n "$ca_bundle" ]]; then
        [[ -f "$ca_bundle" && -r "$ca_bundle" ]] || die "cannot read the CA bundle $ca_bundle"
        ca_bundle_abs=$(python3 -I -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$ca_bundle")
    fi

    command -v podman >/dev/null || die 'podman is not installed; install Podman Desktop and create a rootless Podman Machine (README.md)'
    machine_json=$(env -u CONTAINER_HOST -u CONTAINER_CONNECTION -u DOCKER_HOST podman machine inspect "$machine" 2>/dev/null) \
        || die "cannot inspect Podman Machine $machine; start a rootless machine with podman machine start and retry"
    python3 -I - "$machine" "$machine_json" <<'PY' || exit 1
import json
import sys

name, raw = sys.argv[1], sys.argv[2]
try:
    data = json.loads(raw)
except ValueError:
    print(f'build.sh: Podman returned invalid metadata for machine {name}', file=sys.stderr)
    sys.exit(1)
if not isinstance(data, list) or not data or not isinstance(data[0], dict):
    print(f'build.sh: Podman returned unexpected metadata for machine {name}', file=sys.stderr)
    sys.exit(1)
entry = data[0]
state = entry.get('State') or 'missing'
if state != 'running':
    print(f'build.sh: Podman Machine {name} is {state}; start it with podman machine start {name}', file=sys.stderr)
    sys.exit(1)
if entry.get('Rootful') is not False:
    print(f'build.sh: Podman Machine {name} must use rootless Podman', file=sys.stderr)
    sys.exit(1)
PY

    recipe_target="$recipe_dir_abs/$TOOL-$VERSION.json"
    before_sig=$(python3 -I - "$recipe_target" <<'PY'
import os, sys
p = sys.argv[1]
if os.path.isfile(p):
    st = os.stat(p)
    print(f'{st.st_ino}:{st.st_mtime_ns}')
PY
)
    guest_cmd=$(python3 -I - "$kit/build.sh" "$recipe_dir_abs" "$ca_bundle_abs" <<'PY'
import shlex, sys
script_path, out_dir, ca_val = sys.argv[1:]
args = ['bash', script_path, '--recipe-dir', out_dir, '--no-register-hint']
if ca_val:
    args.extend(['--ca-bundle', ca_val])
print(shlex.join(args))
PY
)
    printf 'Running build.sh in the Podman Machine %s...\n' "$machine"
    if ! env -u CONTAINER_HOST -u CONTAINER_CONNECTION -u DOCKER_HOST podman machine ssh "$machine" "$guest_cmd"; then
        die "the build in Podman Machine $machine failed; ensure $kit and $recipe_dir_abs are shared with the machine (see README.md)"
    fi

    image_id=$(python3 -I - "$recipe_target" "$before_sig" "$TOOL" <<'PY'
import json, os, re, sys
p, before, tool = sys.argv[1:]
if not os.path.isfile(p):
    print(f'build.sh: build finished in Podman Machine, but {p} was not written (ensure the path is shared with the machine)', file=sys.stderr)
    sys.exit(1)
st = os.stat(p)
after = f'{st.st_ino}:{st.st_mtime_ns}'
if after == before:
    print(f'build.sh: build finished in Podman Machine, but {p} was not updated', file=sys.stderr)
    sys.exit(1)
try:
    obj = json.loads(open(p, encoding='utf-8').read())
    local_id = obj['images'][0]['local']
except Exception as exc:
    print(f'build.sh: cannot verify generated recipe {p}: {exc}', file=sys.stderr)
    sys.exit(1)
if obj.get('name') != tool or not isinstance(local_id, str) or not re.fullmatch(r'sha256:[0-9a-f]{64}', local_id):
    print(f'build.sh: generated recipe {p} has an invalid image ID', file=sys.stderr)
    sys.exit(1)
print(local_id)
PY
) || exit 1

    run_python_stage write-macos "$image_id"
    exit 0
fi

# On Linux/WSL2 (including inside a Podman Machine guest), the image must land
# in the storage where the sandbox's toolchain command looks for local images:
# the operator's own rootless engine on this host.
command -v podman >/dev/null || die 'podman is not installed; install rootless Podman first (README.md)'
if [[ -n "${CONTAINER_CONNECTION:-}" ]]; then
    die "CONTAINER_CONNECTION selects the remote connection $CONTAINER_CONNECTION; the sandbox uses the local" \
        'rootless engine, so unset it'
fi
if [[ -n "${CONTAINER_HOST:-}" && "${CONTAINER_HOST}" != unix://* ]]; then
    die "CONTAINER_HOST names the remote engine $CONTAINER_HOST; the sandbox uses the local rootless engine," \
        'so unset it or use a unix:// socket on this host'
fi
rootless=$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null) \
    || die 'podman info failed; check that rootless Podman works (podman info)'
[[ "$rootless" == true ]] || die 'the Podman engine is rootful; the sandbox needs a rootless engine'

selinux_raw=$(podman info --format '{{.Host.Security.SELinuxEnabled}}' 2>/dev/null) \
    || die 'podman info failed while checking SELinux state'
case "$selinux_raw" in
    true) selinux_enabled=1 ;;
    false) selinux_enabled=0 ;;
    *) die "podman info reported an unverifiable SELinux state: ${selinux_raw:-<empty>}" ;;
esac

if [[ -z "$ca_bundle" ]]; then
    for candidate in "${CA_CANDIDATES[@]}"; do
        if [[ -f "$candidate" ]]; then
            ca_bundle=$candidate
            break
        fi
    done
    [[ -n "$ca_bundle" ]] || die "no CA bundle found in ${CA_CANDIDATES[*]}; pass --ca-bundle FILE"
fi
[[ -f "$ca_bundle" && -r "$ca_bundle" ]] || die "cannot read the CA bundle $ca_bundle"

container_accessible() {
    local context options
    context=$(stat -c '%C' -- "$1" 2>/dev/null) || context=''
    [[ "$context" =~ ^[^:]+:[^:]+:$CONTAINER_FILE_TYPE:s0$ ]] && return 0
    command -v findmnt >/dev/null || return 1
    options=$(findmnt -n -o OPTIONS -T "$1" 2>/dev/null) || return 1
    [[ "$options" != *$'\n'* && ",$options," == *,context=* ]]
}

label_new_directory() {
    container_accessible "$1" && return 0
    chcon -t "$CONTAINER_FILE_TYPE" -l s0 -- "$1" \
        || die "cannot give the new build CA stage directory the container label on this SELinux host: $1"
}

build_ca_stage=''
cleanup_build_ca() {
    if [[ -n "$build_ca_stage" && -d "$build_ca_stage" ]]; then
        rm -rf -- "$build_ca_stage"
    fi
}
trap cleanup_build_ca EXIT
trap 'cleanup_build_ca; exit 130' INT
trap 'cleanup_build_ca; exit 143' TERM
trap 'cleanup_build_ca; exit 129' HUP

build_ca_stage=$(umask 077; mktemp -d) \
    || die 'cannot create a private build CA stage directory'
if (( selinux_enabled )); then
    label_new_directory "$build_ca_stage"
fi
staged_ca="$build_ca_stage/build-ca.pem"
(umask 077; cat -- "$ca_bundle" >"$staged_ca" && chmod 0400 -- "$staged_ca") \
    || die "cannot stage the CA bundle: $ca_bundle"

printf 'Building %s from the Noble APT snapshot...\n' "$IMAGE"
podman build \
    --secret "id=build-ca,src=$staged_ca" \
    --tag "$IMAGE" \
    --file "$kit/Containerfile" \
    "$kit"

cleanup_build_ca
build_ca_stage=''

raw_id=$(podman image inspect --format '{{.Id}}' "$IMAGE") || die "cannot inspect $IMAGE after the build"
[[ "$raw_id" =~ ^(sha256:)?[0-9a-f]{64}$ ]] || die "Podman did not return a full image ID for $IMAGE: $raw_id"
image_id="sha256:${raw_id#sha256:}"

run_python_stage write "$image_id"
