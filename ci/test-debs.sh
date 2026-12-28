#!/usr/bin/env bash
# Upgrade stock Ubuntu sshd to the built packages inside a booted container.
# Usage: ci/test-debs.sh <dir-with-debs>   (PODMAN="sudo podman" to override)
#   1. ssh.socket enabled: the upgrade must refuse and the old sshd keep working.
#   2. ssh.service in use: port 2222, key login and ML-KEM must work after the
#      install and after a reboot, and port 22 must stay closed.
set -euo pipefail
debs=$(realpath "$1"); read -ra P <<< "${PODMAN:-podman}"
want=$(dpkg-deb -f "$(ls "$debs"/openssh-server_*.deb)" Version)
here=$(cd "$(dirname "$0")" && pwd)
img=openssh-deb-test:$$ c=openssh-deb-test-$$
trap '"${P[@]}" rm -f -t 1 $c >/dev/null 2>&1; "${P[@]}" rmi -f $img >/dev/null 2>&1' EXIT

sed "s|@IMAGE@|$(cat "$here/ubuntu-image")|" <<'F' | "${P[@]}" build -q -t $img -
FROM @IMAGE@
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq systemd systemd-sysv dbus openssh-server >/dev/null \
 && rm -f /usr/sbin/policy-rc.d && echo "Port 2222" > /etc/ssh/sshd_config.d/10-port.conf \
 && mkdir -p -m 700 /root/.ssh && ssh-keygen -q -t rsa -b 3072 -N "" -f /root/.ssh/k && cp /root/.ssh/k.pub /root/.ssh/authorized_keys
CMD ["/sbin/init"]
F
"${P[@]}" run -d --name $c --systemd=always -v "$debs:/debs:ro" $img >/dev/null
in_c() { "${P[@]}" exec $c "$@"; }
booted() { for _ in $(seq 60); do in_c systemctl is-active -q "$1" 2>/dev/null && return 0; sleep 0.5; done; echo "FAIL: $1 did not start"; exit 1; }
# login <banner>: log in on 2222 and require this server version and ML-KEM
login() {
  local log; log=$(in_c timeout 15 ssh -v -p 2222 -i /root/.ssh/k -o BatchMode=yes -o StrictHostKeyChecking=no 127.0.0.1 echo LOGIN-OK 2>&1) || { echo "$log"; echo "FAIL: login"; exit 1; }
  grep -q '^LOGIN-OK' <<< "$log" && grep -q 'kex: algorithm: mlkem768' <<< "$log" && grep -qF "remote software version OpenSSH_$1" <<< "$log" ||
    { echo "$log"; echo "FAIL: expected OpenSSH_$1 with ML-KEM"; exit 1; }
  if in_c bash -c 'exec 3<>/dev/tcp/127.0.0.1/22' 2>/dev/null; then echo "FAIL: port 22 is open"; exit 1; fi
  echo "ok: $2"
}
install() { in_c env DEBIAN_FRONTEND=noninteractive bash -c 'apt-get install -y /debs/*.deb' 2>&1; }

booted ssh.socket
stock=$(in_c dpkg-query -W -f '${Version}' openssh-server); stock=${stock#1:}
login "${stock%%-*}" "stock $stock on port 2222"
if log=$(install); then echo "$log"; echo "FAIL: installed despite ssh.socket"; exit 1; fi
grep -q 'ssh.socket is enabled' <<< "$log" || { echo "$log"; echo "FAIL: failed for another reason"; exit 1; }
in_c apt-get check >/dev/null && [[ -z $(in_c dpkg --audit) ]] && [[ $(in_c dpkg-query -W -f '${Version}' openssh-client) == "1:$stock" ]] ||
  { echo "FAIL: the refusal left packages half-upgraded"; exit 1; }
login "${stock%%-*}" "install refused with ssh.socket enabled, old sshd still works"

in_c bash -c 'systemctl disable --now ssh.socket; systemctl enable --now ssh.service' >/dev/null 2>&1
log=$(install) || { echo "$log"; echo "FAIL: install"; exit 1; }
[[ $(in_c dpkg-query -W -f '${Version}' openssh-server) == "$want" ]] || { echo "FAIL: wrong version installed"; exit 1; }
new=${want#1:}; booted ssh.service
login "${new%%-*}" "upgraded to $want"
"${P[@]}" restart -t 5 $c >/dev/null; booted ssh.service
login "${new%%-*}" "after reboot"
