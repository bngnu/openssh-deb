#!/usr/bin/env bash
# Build and sign the APT repository from every .deb under <debs>.
# Usage: ci/build-repo.sh <debs> <out>     (secret key already in $GNUPGHOME)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); debs=$(realpath "$1"); mkdir -p "$2"; cd "$2"
suite=resolute name=openssh-deb pub=$here/keys/apt-repo.asc
allowed=" openssh-client openssh-common openssh-server openssh-sftp-server ssh "
fpr=$(gpg --batch --show-keys --with-colons "$pub" | awk -F: '$1=="fpr"{print $10; exit}')

mkdir -p pool
while IFS= read -r -d '' f; do
  p=$(dpkg-deb -f "$f" Package) v=$(dpkg-deb -f "$f" Version) a=$(dpkg-deb -f "$f" Architecture)
  [[ $allowed == *" $p "* && $v == *"~$suite"* ]] || { echo "refusing $f ($p $v)" >&2; exit 1; }
  t=pool/${p}_${v#*:}_$a.deb
  [[ ! -e $t ]] || cmp "$f" "$t"
  cp "$f" "$t"
done < <(find "$debs" -name '*.deb' -print0)

for a in amd64 arm64; do
  d=dists/$suite/main/binary-$a; mkdir -p "$d"
  dpkg-scanpackages --multiversion --arch "$a" pool > "$d/Packages"
  [[ -s $d/Packages ]] || { echo "no $a packages" >&2; exit 1; }
  gzip -9nk "$d/Packages"
  for f in Packages Packages.gz; do   # by-hash: safe against a stale CDN copy
    mkdir -p "$d/by-hash/SHA256"; cp "$d/$f" "$d/by-hash/SHA256/$(sha256sum < "$d/$f" | cut -d' ' -f1)"
  done
done
r=APT::FTPArchive::Release
apt-ftparchive -o $r::Origin=$name -o $r::Label=$name -o $r::Suite=$suite -o $r::Codename=$suite \
  -o "$r::Architectures=amd64 arm64" -o $r::Components=main -o $r::Acquire-By-Hash=yes \
  release dists/$suite > Release.tmp
mv Release.tmp dists/$suite/Release
grep -q '^Acquire-By-Hash: yes' dists/$suite/Release || sed -i '/^Codename:/a Acquire-By-Hash: yes' dists/$suite/Release
gpg --batch --yes -u "$fpr" --digest-algo SHA512 --clearsign -o dists/$suite/InRelease dists/$suite/Release
gpg --batch --yes -u "$fpr" --digest-algo SHA512 --armor --detach-sign -o dists/$suite/Release.gpg dists/$suite/Release
gpg --batch --yes --dearmor -o $name.gpg < "$pub"
touch .nojekyll
printf '<!DOCTYPE html><meta charset="utf-8"><title>%s</title><h1>%s</h1><p>Personal APT repository, unsupported. Source: <a href="https://github.com/bngnu/openssh-deb">bngnu/openssh-deb</a></p><p>Signing key: %s</p><pre>%s</pre>\n' \
  $name $name "$fpr" "$(sed -n 's/^Filename: pool.//p' dists/$suite/main/binary-*/Packages | sort -V)" > index.html
