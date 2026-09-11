# linux-setup

Rebuild my workstation from a freshly installed system, without spending a day on it.

Target: **CachyOS**, single-user workstation (not a server). Plain Arch is a
deliberate second target and shapes some decisions, but it is not supported yet.

## Status

Early. Only the bootstrap exists; the playbook is the next step.

The bootstrap has been checked with `--dry-run` on a live CachyOS install, in every
way it can be invoked: from a clone, from another directory, and piped from curl.
It has not yet run on a freshly installed system, which is its only real use case.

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

Or straight from GitHub, without cloning first:

```sh
curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash
curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash -s -- --dry-run
```

The piped form only bootstraps. It leaves no clone behind, so the playbook still
needs the `git clone` above, and it skips the Ansible collections step because
there is no `requirements.yml` to read. It is safe against a download cut short:
nothing runs until the last line of the script is reached.

Do not run it with `sudo`: it needs to know which user it is setting up, and it
asks for the password itself when pacman needs it.

## What the bootstrap does

`bootstrap.sh` does only what Ansible cannot do for itself: exist, and be able to
reach the AUR and Flathub. In order:

1. **Preflight checks** — CachyOS, not root, sudo available, network reachable.
2. **System upgrade** — a full `-Syu`, with `archlinux-keyring` and
   `cachyos-keyring` in the same transaction.
3. **Hard dependencies** — `base-devel git python ansible flatpak paru`, only the
   ones missing.
4. **Flathub remote** — added system-wide if it is not there yet.
5. **Ansible collections** — from `ansible/requirements.yml`, only when running
   from a clone and the file exists. The `ansible` package already bundles
   `community.general`, so today there is nothing to install.

Everything past that point — application packages, dotfiles, services, secrets —
is the playbook's job. If the script starts growing, something has ended up on
the wrong side of the boundary.

### Options

| Option | Effect |
|---|---|
| `--dry-run` | Prints what it would run and touches nothing. Does not ask for the sudo password. |
| `--no-upgrade` | Refreshes the databases instead of the full `-Syu`. For testing only: installing on merely refreshed databases is a partial upgrade. |
| `-h`, `--help` | Usage. Piped from curl it prints a short summary, since there is no file to read the full header from. |

### Idempotency

Running it twice does no harm, but not every step is idempotent in the same way.

The installing steps converge. Dependencies and the Flathub remote are checked
before acting, and the commands carry `--needed` and `--if-not-exists` anyway, so
a second run reports that there is nothing to do. What makes this hold is that
nothing in the script appends to a file or accumulates state: every step is
"make sure this is there".

The `-Syu` is the exception. It is safe to repeat, but it is not a no-op: right
after a run it finds nothing to do, a week later it upgrades the whole system. On
a rolling release the target moves on its own.

Running `--dry-run` twice proves nothing about any of this: it never changes the
system, so the second pass is identical by construction.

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
