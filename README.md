# linux-setup

Rebuild my workstation from a freshly installed system, without spending a day on it.

Target: **CachyOS**, single-user workstation (not a server). Plain Arch is a
deliberate second target and shapes some decisions, but it is not supported yet.

## Status

Early. The bootstrap, the packages, the toolchains and VMware are written;
dotfiles, system configuration and secrets come next.

| Layer | What it covers | State |
|---|---|---|
| Bootstrap | Hard dependencies so Ansible can run at all | done — `bootstrap.sh` |
| Packages | pacman, AUR (paru), Flatpak | written — `roles/packages` |
| Toolchains | Node through fnm, Java through SDKMAN | written — `roles/toolchains` |
| VMware | kernel headers, on-demand services | written — `roles/vmware` |
| Dotfiles | chezmoi | planned |
| System config | services, kernel parameters, desktop settings | planned |
| Secrets | SSH and GPG keys via 1Password | planned |

The bootstrap has been checked with `--dry-run` on a live CachyOS install, in every
way it can be invoked: from a clone, from another directory, and piped from curl.

The playbook passes `ansible-lint` on its strictest profile. A `--check` run against
the reference machine wants to install only the three packages that are new to it,
and to add the configuration nothing had done yet: the AUR build account, the
session PATH file and VMware's on-demand services. Check mode cannot see inside
the tasks that need root or only run for real — the sudoers rule, the key import,
fnm and SDKMAN — so those have only been linted.

Neither has run on a freshly installed system yet, which is their only real use case.

## Quick start

On a freshly installed machine:

```sh
git clone https://github.com/grananda/linux-setup.git
cd linux-setup
./bootstrap.sh --dry-run   # see what it would do
./bootstrap.sh             # do it
```

Then the playbook, from the same directory:

```sh
ansible-playbook ansible/site.yml -K --check --diff   # see what it would change
ansible-playbook ansible/site.yml -K                  # do it
```

`-K` asks for your sudo password once. Run it from the repository root: that is
where `ansible.cfg` lives. Log out and back in after the first run: that is when
the session picks up the default Node and Java.

Or the bootstrap straight from GitHub, without cloning first:

```sh
curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash
curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash -s -- --dry-run
```

The piped form only bootstraps. It leaves no clone behind, so the playbook still
needs the `git clone` above; the collections the playbook needs are installed
anyway, from the `requirements.yml` on GitHub. It is safe against a download cut
short: nothing runs until the last line of the script is reached.

Do not run it with `sudo`: it needs to know which user it is setting up, and it
asks for the password itself when pacman needs it.

## What it installs

On top of what CachyOS already ships, grouped by profile. `ansible/manifest/` is
the source of truth; this list mirrors it.

**Bootstrap**, so that Ansible can run at all:

| What | Package | Notes |
|---|---|---|
| Ansible | `ansible` | |
| AUR helper | `paru` | |
| Flatpak | `flatpak` | plus the Flathub remote |
| Build tools, git, Python | `base-devel`, `git`, `python` | already on a fresh CachyOS; declared anyway |

**`base`**

| What | Package | Notes |
|---|---|---|
| 1Password | `1password`, `1password-cli` | the secrets layer will read SSH and GPG keys from it |
| Brave | `brave-bin` | |
| Nextcloud | `nextcloud-client` | |
| OnlyOffice | `onlyoffice-bin` | |
| Shelly | `shelly`, `shelly-flatpak-backend` | the backend is its Flatpak support |
| Microsoft Teams | `com.github.IsmaelMartinez.teams_for_linux` | Flatpak; a community client, since Microsoft ships none for Linux |
| Wayland clipboard | `wl-clipboard` | `wl-copy` and `wl-paste` on the command line |

**`dev`**

| What | Package | Notes |
|---|---|---|
| Node | `fnm`, then the latest LTS through it | fnm's default, on the session PATH |
| Java | SDKMAN, then its default JDK | Temurin 25 LTS as of September 2026, on the session PATH |
| Go | `go` | |
| uv | `uv` | Python packages and projects |
| zip, unzip | `zip`, `unzip` | SDKMAN's installer requires both |
| VS Code | `visual-studio-code-bin` | |
| JetBrains Toolbox | `jetbrains-toolbox` | |
| Postman | `postman-bin` | |
| GitHub CLI | `github-cli` | the `gh` command |
| GitHub Desktop | `github-desktop` | |
| Git LFS | `git-lfs` | |
| Podman | `podman`, `podman-compose` | |
| Distrobox | `distrobox` | |

**`vmware`**, on its own because it is the most fragile piece (see [VMware](#vmware)):

| What | Package | Notes |
|---|---|---|
| VMware Workstation | `vmware-workstation` | its kernel modules build through DKMS |
| Keyboard layouts | `vmware-keymaps` | layouts other than US inside the VMs |
| Kernel headers | the `-headers` of each installed kernel | what DKMS builds against |
| Services | `vmware-networks.path`, `vmware-usbarbitrator.path` | networking and USB, started on demand |

Along the way the playbook also creates `aur_builder`, the account that builds AUR
packages, and `~/.config/environment.d/60-toolchains.conf`, which puts Node and
Java on the session PATH. SDKMAN's installer adds its init line to `~/.bashrc`
and `~/.zshrc`.

## What the bootstrap does

`bootstrap.sh` does only what Ansible cannot do for itself: exist, and be able to
reach the AUR and Flathub. In order:

1. **Preflight checks** — CachyOS, not root, sudo available, network reachable.
2. **System upgrade** — a full `-Syu`, with `archlinux-keyring` and
   `cachyos-keyring` in the same transaction.
3. **Hard dependencies** — `base-devel git python ansible flatpak paru`, only the
   ones missing.
4. **Flathub remote** — added system-wide if it is not there yet.
5. **Ansible collections** — from `ansible/requirements.yml`: `kewlfft.aur`, which
   the playbook uses for the AUR. `community.general` already comes with the
   `ansible` package. Piped from curl, the file is fetched from GitHub.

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

## The package manifest

What gets installed lives in `ansible/manifest/`, one plain YAML file per profile.
No Ansible knowledge is needed to edit it: adding a package is adding a line.

There are three profiles, `base`, `dev` and `vmware`, listed in full under
[What it installs](#what-it-installs). Each machine picks its profiles in
`ansible/inventory/localhost.yml`.

**Only what is added on top of CachyOS.** Anything the installer already ships
stays the installer's business, and the six packages `bootstrap.sh` installs are
not repeated. When a package needs something else to be useful, that goes in
too, with a comment saying why: Shelly's Flatpak backend, the `zip` and `unzip`
SDKMAN refuses to install without, VMware's keyboard layouts.

**The manifest never says where a package comes from.** That depends on the
distro: `brave-bin` is a binary in `[cachyos]` and an AUR package on plain Arch.
The role asks the sync repositories at run time; whatever they provide goes through
pacman, the rest through the AUR. The same manifest works on both.

**AUR packages are built by a dedicated account.** `makepkg` refuses to run as
root, so the playbook creates `aur_builder`, a system account whose one privilege
is running pacman without a password. That is root-equivalent, but only for
whoever can already become the account, which takes root to begin with. Its
system uid keeps it off the login screen.

**One broken AUR package does not stop the run.** Each builds on its own; the
failures are collected and reported at the very end, once every other layer is
done. The run still ends in error, so nothing fails silently.

## Toolchains

Node and Java are not pacman packages here: they live in your home, managed by
fnm and SDKMAN, and the `toolchains` role runs as you.

- **Node** is the latest LTS, set as fnm's default. The default points at the
  `lts-latest` alias rather than at a version, so a run that finds a newer LTS
  installs it and the default follows.
- **Java** is SDKMAN's own default, the current Temurin LTS, set as SDKMAN's
  default. Pin a version with `toolchains_java_version`.

**Both reach the session through `environment.d`, not a shell rc file.** SDKMAN
only writes its init line for bash and zsh, the login shell here is fish, and
apps started from the desktop — VS Code, JetBrains — read no rc file at all.
`~/.config/environment.d/60-toolchains.conf` sets `JAVA_HOME` and puts both on the
PATH, ahead of any system Node pulled in as a dependency. It applies from the
next login, in every shell and app. The `sdk` command itself still needs SDKMAN's
init line, which its installer adds to `~/.bashrc` and `~/.zshrc`.

## VMware

The package comes from the `vmware` profile; the `vmware` role finishes the job,
provided the package made it in:

- **Headers for every installed kernel.** The kernels are found by asking pacman
  who owns each kernel image rather than listed: `linux-cachyos` here, `linux` on
  plain Arch. Installing headers triggers the DKMS build of VMware's modules.
- **Networking and USB passthrough on demand.** `vmware-networks.path` and
  `vmware-usbarbitrator.path` start their services when VMware creates its runtime
  files, instead of at every boot. That is what the package recommends.

The package itself loads its kernel modules at boot. Secure Boot is off on the
reference machine; with it on, DKMS would also have to sign the modules.

## Layout

```
bootstrap.sh              hard dependencies, so Ansible can run at all
ansible.cfg               at the root, so the playbook runs from here
ansible/
  site.yml                the playbook: one tagged role per layer
  inventory/localhost.yml this machine, and the profiles it gets
  requirements.yml        collections beyond the ansible package (kewlfft.aur)
  manifest/*.yml          what to install, one file per profile
  roles/packages/         how to install it: pacman, AUR, Flatpak
  roles/toolchains/       Node through fnm, Java through SDKMAN
  roles/vmware/           kernel headers and on-demand services
```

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

**The package list is curated, not dumped.** The reference machine has 229
explicitly installed packages. The pacman log tells them apart: 207 came in the
installer's batch and only 15 were installed by hand afterwards. The manifest
declares 24 packages and 1 flatpak: what was added on top, plus what those need.
Copying `pacman -Qqe` wholesale would carry the installer's choices — Intel
drivers, filesystem tools for disks that are not there — into every future
install, and onto machines they do not fit.
