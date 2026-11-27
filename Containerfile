# Ubuntu 24.04 LTS, linux/amd64
FROM docker.io/library/ubuntu@sha256:9a04f13b3f80ef056361e30868593b1cfd2279fe19e4081cb93a90bf56819d6a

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
