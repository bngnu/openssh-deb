# bngnu fork: signed APT repository for Ubuntu 26.04

`.github/workflows/daily.yml` checks Debian sid every day at 07:17 UTC. A new OpenSSH
version is verified, built for amd64 and arm64, tested, and published to
<https://bngnu.github.io/openssh-deb> (suite `resolute`, component `main`).
It opens an issue when a version is published or when anything fails.

## What must pass before anything is built

1. **Debian archive signature.** apt checks the sid source index and every file with the
   key from Ubuntu's `debian-archive-keyring`.
2. **Debian uploader signature** on the `.dsc`, against `keys/openssh.dsc.gpg`
   (tag2upload key 1, `374D8CE4DB96E9CBD4C0972A606D084E4683C079`; the same key is in
   Debian's `debian-tag2upload-keyring` package).
3. **OpenSSH developers' signature.** The upstream tarball must be signed by
   `keys/openssh-release.gpg` (Damien Miller,
   `7168B983815A5EEF59A4ADFD2A3F414E736060BA`), and Debian's tarball must contain exactly
   the same files.

Not covered: Debian's own patches and packaging are trusted on Debian's signatures alone.

After the build, a booted container checks that login on a custom port works after the
upgrade and after a reboot. The signing key is stored only in the `github-pages`
environment, which only the `master` branch can use.

## When a check fails

Nothing is published and the previous version stays available. Do not bypass a check.
If Debian or OpenSSH rotated a key, confirm the new fingerprint from two independent
sources before changing `keys/`.

## Installing on a machine

Debian's sshd does not have Ubuntu's `sshd-socket-generator`, so with `ssh.socket` it
ignores `Port` and `ListenAddress`. The package refuses to replace Ubuntu's sshd until
the plain service is in use. Keep a second session open and run:

```bash
sudo systemctl disable --now ssh.socket && sudo systemctl enable --now ssh.service
```

Repository key: `E3FE 5695 A246 F584 9E87  7F9D FDA5 C1D0 7246 ECCB`

```bash
curl -fsSLO https://bngnu.github.io/openssh-deb/openssh-deb.gpg
gpg --show-keys openssh-deb.gpg      # must match the fingerprint above
sudo install -m 644 openssh-deb.gpg /etc/apt/keyrings/
sudo tee /etc/apt/sources.list.d/openssh-deb.sources <<'S'
Types: deb
URIs: https://bngnu.github.io/openssh-deb
Suites: resolute
Components: main
Signed-By: /etc/apt/keyrings/openssh-deb.gpg
S
```

These versions sort above Ubuntu's, so Ubuntu's OpenSSH security updates no longer
apply. If this pipeline stops for good, go back to Ubuntu's packages.

GitHub disables schedules in public repositories after 60 days without activity. If that
happens, run `gh workflow enable daily.yml -R bngnu/openssh-deb`.

## Going back to Ubuntu's OpenSSH

Tested from 10.6p2-2. Keep a second session open, and remove the repository first:

```bash
sudo rm /etc/apt/sources.list.d/openssh-deb.sources && sudo apt update
V=$(apt-cache madison openssh-client | awk 'NR==1{print $3}')
sudo apt install --allow-downgrades openssh-client=$V openssh-server=$V openssh-sftp-server=$V ssh- openssh-common-
```

On a machine without a server, leave out `openssh-server`, `openssh-sftp-server` and `ssh-`.
