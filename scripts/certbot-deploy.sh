#!/bin/sh
set -eu
umask 077

: "${RENEWED_LINEAGE:?Certbot did not provide a certificate lineage}"
name=${RENEWED_LINEAGE##*/}
case "$name" in
    ""|.*|*[!a-zA-Z0-9.-]*)
        printf 'Invalid Certbot lineage name: %s\n' "$name" >&2
        exit 1
        ;;
esac

if [ "$(stat -c %d /haproxy)" != "$(stat -c %d /haproxy/certs)" ]; then
    printf 'HAProxy certificate staging and destination must be on the same filesystem\n' >&2
    exit 1
fi

bundle=/haproxy/certs/"$name".pem
tmp=$(mktemp /haproxy/.certbot-pem.XXXXXXXX)
trap 'rm -f "$tmp"' EXIT
cat "$RENEWED_LINEAGE/fullchain.pem" "$RENEWED_LINEAGE/privkey.pem" > "$tmp"
mv -fT "$tmp" "$bundle"
touch /run/certbot/restart-haproxy
