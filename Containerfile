# Ubuntu 24.04 LTS (multi-arch: linux/amd64, linux/arm64/v8)
FROM docker.io/library/ubuntu@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b

RUN --mount=type=secret,id=build-ca,required=true \
    set -eu; \
    install -m 0644 /run/secrets/build-ca /tmp/build-ca.pem; \
    printf '%s\n' \
        'Types: deb' \
        'URIs: https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/' \
        'Suites: noble noble-updates noble-security' \
        'Components: main' \
        'Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg' \
        > /etc/apt/sources.list.d/ubuntu.sources; \
    apt-get -o Acquire::https::CAInfo=/tmp/build-ca.pem update; \
    DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::https::CAInfo=/tmp/build-ca.pem \
        install -y --no-install-recommends systemd systemd-sysv; \
    test -x /sbin/init; \
    rm -f /tmp/build-ca.pem; \
    apt-get clean; \
    rm -rf /var/lib/apt/lists/*

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
