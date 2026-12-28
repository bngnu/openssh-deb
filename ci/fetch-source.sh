#!/usr/bin/env bash
# Download the newest OpenSSH source in Debian sid into <outdir> and verify it.
# Runs as root in the pinned ubuntu image. Every check must pass:
#   1. apt: Debian's archive signature covers the source index and every file.
#   2. ci/verify-source.sh: Debian uploader signature, and the tarball matches
#      the release signed by the OpenSSH developers.
# Writes the version to <outdir>/VERSION only after all checks.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$(realpath "$1")
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq -o APT::Update::Error-Mode=any
apt-get install -y -qq --no-install-recommends debian-archive-keyring ca-certificates curl dpkg-dev gpgv xz-utils >/dev/null

d=$(mktemp -d); mkdir "$d/parts" "$d/lists"
cat > "$d/parts/sid.sources" <<S
Types: deb-src
URIs: https://deb.debian.org/debian
Suites: sid
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
S
# Only the signed sid source index is visible to these calls.
o=(-o Dir::Etc::sourcelist=/dev/null -o "Dir::Etc::sourceparts=$d/parts"
   -o "Dir::State::lists=$d/lists" -o APT::Sandbox::User=root -o APT::Update::Error-Mode=any)
apt-get "${o[@]}" update

ver=0
while read -r v; do
  if dpkg --compare-versions "$v" gt "$ver"; then ver=$v; fi
done < <(apt-cache "${o[@]}" showsrc --only-source openssh | sed -n 's/^Version: //p')
[[ $ver =~ ^1:[0-9]+\.[0-9]+p[0-9]+-[0-9.]+$ ]] || { echo "unexpected sid version: '$ver'" >&2; exit 1; }

cd "$out"
apt-get "${o[@]}" source --download-only --only-source "openssh=$ver"
up=${ver#1:}; up=${up%-*}
for f in "openssh-$up.tar.gz" "openssh-$up.tar.gz.asc"; do
  curl -fsS --proto =https --retry 3 -O "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/$f"
done
"$here/verify-source.sh" "$out" "${ver#1:}"
echo "${ver#1:}" > VERSION
