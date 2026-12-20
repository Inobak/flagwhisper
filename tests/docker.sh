#!/bin/sh
# Run the test-suite in several distributions (needs docker). Usage: tests/docker.sh
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
t() { # name image install-command     (all the distributions run at the same time)
  { docker run --rm -v "$root":/src:ro "$2" sh -c "$3 >/tmp/i.log 2>&1 || { echo INSTALL-FAILED; tail -3 /tmp/i.log; exit 1; }
    cp -r /src /fw && cd /fw && zsh tests/run.zsh 2>&1 | grep -A2 '^FAIL\|^passed'" 2>&1 | grep -A9 '^FAIL\|^passed\|^INSTALL' >"$out/$1"; } &
}
t debian   debian:stable       "apt-get update && apt-get install -y zsh man-db gawk"
t debian-mawk debian:stable    "apt-get update && apt-get install -y zsh man-db mawk"
t ubuntu   ubuntu:latest       "apt-get update && apt-get install -y zsh man-db groff-base gawk unminimize && yes | unminimize"
t fedora   fedora:latest       "dnf install -y zsh man-db groff-base gawk util-linux"
t opensuse opensuse/leap:latest "zypper -n install zsh man gawk"
t arch     archlinux:latest    "pacman -Sy --noconfirm zsh man-db gawk"
t alpine   alpine:latest       "apk add zsh mandoc coreutils"
wait
for f in "$out"/*; do printf '%-12s ' "${f##*/}"; cat "$f"; done
