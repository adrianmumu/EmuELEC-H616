#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 port CI: free disk space on a GitHub-hosted ubuntu-22.04 runner, mount
# the biggest free filesystem at /work (same absolute path in every stage, the
# build tree contains absolute paths) and install the host packages of
# tools/docker/jammy/Dockerfile plus what the checks need.
set -eu

echo "::group::disk before"
df -h
echo "::endgroup::"

echo "::group::free disk space"
sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /usr/local/.ghcup \
            /opt/hostedtoolcache/CodeQL /usr/local/share/boost /usr/share/swift \
            /usr/local/share/powershell /usr/local/share/chromium /usr/local/lib/node_modules \
            /opt/microsoft /opt/google /opt/az /usr/lib/jvm || true
sudo docker image prune --all --force >/dev/null 2>&1 || true
sudo swapoff -a || true
sudo rm -f /mnt/swapfile /swapfile || true
echo "::endgroup::"

# pick the filesystem with the most free space for /work
best=""; bestfree=0
for d in / /mnt; do
  [ -d "$d" ] || continue
  free=$(df --output=avail -k "$d" | tail -1)
  if [ "$free" -gt "$bestfree" ]; then best="$d"; bestfree=$free; fi
done
echo "biggest free filesystem: $best ($((bestfree / 1024 / 1024)) GiB)"
sudo mkdir -p "${best%/}/h616-work" /work
sudo chown "$(id -u):$(id -g)" "${best%/}/h616-work"
sudo mount --bind "${best%/}/h616-work" /work
mkdir -p /work/build /work/sources /work/target /work/out

echo "::group::host packages"
sudo apt-get update -q
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
  wget bash bc gcc sed patch patchutils tar bzip2 gzip xz-utils zstd perl gawk gperf \
  zip unzip diffutils lzop make file g++ xfonts-utils xsltproc default-jre-headless \
  python3 libc6-dev libncurses5-dev libjson-perl libxml-parser-perl libparse-yapp-perl \
  golang-go git openssh-client rsync locales \
  device-tree-compiler gcc-aarch64-linux-gnu bison flex libssl-dev libgnutls28-dev \
  swig python3-dev python3-setuptools python3-pyelftools python3-pip python3-venv \
  squashfs-tools mtools dosfstools fdisk parted
sudo locale-gen en_US.UTF-8 >/dev/null
echo "::endgroup::"

echo "::group::disk after"
df -h / /work
echo "::endgroup::"
