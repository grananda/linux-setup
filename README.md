# linux-setup

Rebuild my workstation from a freshly installed system, without spending a day on it.

Target: **CachyOS**, single-user workstation (not a server). Plain Arch is a
deliberate second target and shapes some decisions, but it is not supported yet.

## Status

Early. Only the bootstrap exists; the playbook is the next step.

| Layer | What it covers | State |
|---|---|---|
| Bootstrap | Hard dependencies so Ansible can run at all | done — `bootstrap.sh` |
| Packages | pacman, AUR (paru), Flatpak | planned |
| Dotfiles | chezmoi | planned |
| System config | services, kernel parameters, desktop settings | planned |
| Secrets | SSH and GPG keys via 1Password | planned |

## Quick start

On a freshly installed machine:

```sh
git clone https://github.com/grananda/linux-setup.git
cd linux-setup
./bootstrap.sh --dry-run   # see what it would do
./bootstrap.sh             # do it
```

Do not run it with `sudo`: it needs to know which user it is setting up, and it
asks for the password itself when pacman needs it.

## The bootstrap boundary

`bootstrap.sh` does only what Ansible cannot do for itself: exist, and be able to
reach the AUR and Flathub. Six packages (`base-devel git python ansible flatpak
paru`), a full `-Syu` with both keyrings, and the Flathub remote. Nothing else.

Everything past that point — application packages, dotfiles, services, secrets —
is the playbook's job. If the script starts growing, something has ended up on
the wrong side of the boundary.

It is idempotent: running it twice does no harm. `--dry-run` touches nothing and
does not ask for credentials; `--no-upgrade` skips the full `-Syu` and is for
testing only, since installing on merely refreshed databases is a partial upgrade.

## Notes on the design

**The keyrings go inside the `-Syu`, not in a separate `-Sy`.** The widely
repeated `pacman -Sy archlinux-keyring` is a partial upgrade, which on a rolling
release is exactly how a system gets broken.

**Only two of the six packages are really missing on a fresh CachyOS install.**
`git`, `python`, `base-devel` and `flatpak` ship with the ISO; only `ansible` and
`paru` do not. All six are declared anyway — with `--needed` it costs nothing and
it protects against a future change in what the ISO ships.

**One line diverges between CachyOS and plain Arch.** `paru` comes from the
`[cachyos]` repo as a binary, so nothing is built from the AUR here. On plain Arch
it only exists in the AUR and has to be built with `makepkg`. That is the whole
distance between the two distributions, as far as this repo is concerned.

**The package list is curated, not dumped.** Of the 228 explicitly installed
packages on the reference machine, around 170 are ISO noise; only about 70 are
actual decisions. Copying `pacman -Qqe` wholesale would carry the noise forward
into every future install.
