#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf 'Ubuntu systemd build: %s\n' "$*" >&2
    exit 1
}

if [[ $# -ne 1 || $1 != localhost/ubuntu-2404-systemd:* ]]; then
    fail "Usage: bash build.sh localhost/ubuntu-2404-systemd:<version>"
fi
image=$1
kit=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)

rootless=$(podman --remote=false info --format '{{.Host.Security.Rootless}}') \
    || fail "Could not query local Podman. Use the sandbox's Podman Machine."
[[ "$rootless" == true ]] || fail "The build requires the machine's rootless Podman engine."

ca_bundle=
for candidate in /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/certs/ca-certificates.crt; do
    if [[ -f "$candidate" && -r "$candidate" ]]; then
        ca_bundle=$candidate
        break
    fi
done
[[ -n "$ca_bundle" ]] || fail "Could not find a readable CA bundle in the Podman Machine."

printf 'Building %s from the Noble APT snapshot...\n' "$image" >&2
build_output=$(podman --remote=false build --quiet --secret "id=build-ca,src=$ca_bundle" \
    --tag "$image" --file "$kit/Containerfile" "$kit") || {
    printf '%s\n' "$build_output" >&2
    fail "Podman build failed. Check the registry and Ubuntu snapshot access."
}

image_id=${build_output##*$'\n'}
[[ "$image_id" =~ ^(sha256:)?[a-f0-9]{64}$ ]] || fail "Podman did not return a full image ID."
printf 'ubuntu-2404-systemd-image-id=sha256:%s\n' "${image_id#sha256:}"
