#!/usr/bin/env bash
# Verify a downloaded OpenSSH source: ci/verify-source.sh <dir> <version>
set -euo pipefail
keys=$(cd "$(dirname "$0")/../keys" && pwd); cd "$1"; ver=$2; up=${ver%-*}
dsc=openssh_$ver.dsc; orig=openssh_$up.orig.tar.xz; rel=openssh-$up.tar.gz
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT

echo "== Debian uploader signature on $dsc"
gpgv --keyring "$keys/openssh.dsc.gpg" --output "$t/dsc" "$dsc"
grep -qx "Version: 1:$ver" "$t/dsc"
# Hashes come from the signed text only; exactly these two files are allowed.
sed -n '/^Checksums-Sha256:/,/^[^ ]/s/^ \([0-9a-f]\{64\}\) [0-9]* \(.*\)$/\1  \2/p' "$t/dsc" > "$t/sums"
diff <(cut -c67- "$t/sums" | sort) <(printf '%s\n' "$orig" "openssh_$ver.debian.tar.xz" | sort)
sha256sum --strict -c "$t/sums"

echo "== OpenSSH developers' signature on $rel"
gpgv --keyring "$keys/openssh-release.gpg" "$rel.asc" "$rel"

echo "== Debian's $orig has the same content as the signed release"
mkdir "$t/a" "$t/b"
tar xzf "$rel" -C "$t/a" --strip-components=1
tar xJf "$orig" -C "$t/b" --strip-components=1
[[ -s $t/a/sshd.c ]]
diff -r --no-dereference "$t/a" "$t/b"
diff <(cd "$t/a" && find . -printf '%p %y %m\n' | sort) <(cd "$t/b" && find . -printf '%p %y %m\n' | sort) >/dev/null || echo "note: only file modes differ"
echo "== source verified: $ver"
