# linux-setup

Rebuild my workstation from a freshly installed system, without spending a day on it.

Target: **CachyOS**, single-user workstation (not a server). Plain Arch is a
deliberate second target and shapes some decisions, but it is not supported yet.

## Status

Early. The bootstrap, the packages and the toolchains are written, and the
dotfiles and desktop settings have started; system configuration and secrets come
next.

| Layer | What it covers | State |
|---|---|---|
| Bootstrap | Hard dependencies so Ansible can run at all | done — `bootstrap.sh` |
| Packages | pacman, AUR (paru), Flatpak, official installers, Brave extensions | written — `roles/packages` |
| Toolchains | Node through fnm, Java and Maven through SDKMAN | written — `roles/toolchains` |
| Dotfiles | files in `dotfiles/`, copied into the home directory | started — `roles/dotfiles` |
| Desktop | default browser, wallpaper, login screen, splash screens | started — `roles/desktop` |
| System config | services, kernel parameters | planned |
| Secrets | SSH and GPG keys via 1Password | planned |

The bootstrap passes shellcheck, and has been checked with `--dry-run` on a live
CachyOS install in every way it can be invoked: from a clone, from another
directory, piped from curl, and as a copy downloaded on its own. Its clone update
has run for real against a local git remote: a fast-forward, local changes kept or
in the way, a branch with no upstream, and the restart when `bootstrap.sh` itself
changes.

The playbook passes `ansible-lint` on its strictest profile. A `--check` run against
the reference machine wants only what is new to it: three packages, SDKMAN, the
AUR build account, the session PATH file, the Brave extensions policy, the
wallpaper's installed copy, and the login screen pointed at the packaged
GreenSpace image instead of a copy of it.

Everything that runs as the user has also run for real, against an empty home
directory set up like a fresh machine: Node, Java, Maven, pnpm, Claude Code, Codex
and the dotfiles all landed and worked, and a second run changed nothing. The
desktop settings are the exception, since applying them here would change the desktop in
use: the splash screen and the login screen have been written for real, to an
empty home and to a copy of `/etc/plasmalogin.conf`, but applying the wallpaper and
switching the Plymouth theme have only been checked. The steps that
need root — pacman, the AUR builds, Flatpak — have only been through `--check`,
and the sudoers rule for the AUR account not even that: reading `/etc/sudoers.d`
already takes root. The Brave extensions policy has been written for real, but to
a scratch path rather than `/etc/brave`.

On a freshly installed machine, the bootstrap and an earlier version of the
playbook have run, which is how VMware turned out to break. The current version
has not run there yet.

## Quick start

On a freshly installed machine, one command does everything: it installs what
Ansible needs, clones this repository into `~/Git/linux-setup` (or updates the
clone already there) and runs the playbook from it.

```sh
curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash
```

From a clone, `./bootstrap.sh` does the same with that clone. Either way the
clone is brought up to date first, so the playbook that runs is the one on GitHub.
It asks for your sudo password twice: once for pacman, and again at Ansible's
`BECOME password` prompt. Log out and back in after the first run: that is when
the session picks up the default Node, Java and Maven.

To see what it would do, without touching anything:

```sh
curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash -s -- --dry-run
```

Or step by step, to review the playbook's changes before it makes them. From
the clone:

```sh
./bootstrap.sh --no-playbook                          # the bootstrap alone
ansible-playbook ansible/site.yml -K --check --diff   # what the playbook would change
ansible-playbook ansible/site.yml -K                  # then for real
```

Run `ansible-playbook` from the repository root: that is where `ansible.cfg`
lives. Do not run the bootstrap with `sudo`: it needs to know which user it is
setting up, and asks for the password itself. The piped form is safe against a
download cut short: nothing runs until the last line of the script is reached.

## What it installs

On top of what CachyOS already ships, grouped by profile. `ansible/manifest/` is
the source of truth and this list mirrors it; Node, Java and Maven are the
exception, set up by the `toolchains` role.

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
| ArtCraft | `artcraft-launcher` | from the AUR; the launcher, which installs and updates the ArtCraft apps you pick in it |
| Brave | `brave-bin` | |
| 1Password in Brave | `aeblfdkhhhdcdjpifhhbdiojplfjncoa` | Brave extension, through a managed policy |
| Nextcloud | `nextcloud-client` | |
| Shelly | `shelly`, `shelly-flatpak-backend` | the backend is its Flatpak support |
| Microsoft Teams | `com.github.IsmaelMartinez.teams_for_linux` | Flatpak; a community client, since Microsoft ships none for Linux |
| Spotify | `com.spotify.Client` | Flatpak |
| Wayland clipboard | `wl-clipboard` | `wl-copy` and `wl-paste` on the command line |
| Printing | `cups`, `cups-filters`, `ghostscript`, `gsfonts`, `print-manager`, `system-config-printer` | enables `cups.socket`, so CUPS starts on demand; printers are added in System Settings |

**`dev`**

| What | Package | Notes |
|---|---|---|
| Node | `fnm`, then the latest LTS through it | fnm's default, on the session PATH |
| pnpm | `pnpm`: its official installer, into `~/.local/share/pnpm` | updates itself; not the `pnpm` package, which depends on `node-gyp` and brings a system Node in |
| Java | SDKMAN, then its default JDK | Temurin 25 LTS as of September 2026, on the session PATH |
| Maven | SDKMAN's `maven` candidate | not the `maven` package, which would pull a second JDK in as a dependency |
| Claude Code | `claude-code`: its official installer, into `~/.local` | updates itself |
| Claude Desktop | `claude-desktop` | the official app, still in beta on Linux; from `[cachyos]` |
| Codex | `codex`: its official installer, into `~/.local` | also packaged as `openai-codex`, but the installer matches what the reference machine runs |
| Herdr | `herdr-app`: its official installer, into `~/.local` | the desktop app for running coding agents, with `herdr-core`; not `herdr`, the terminal one |
| Go | `go` | |
| uv | `uv` | Python packages and projects |
| zip, unzip | `zip`, `unzip` | SDKMAN's installer requires both |
| VS Code | `visual-studio-code-bin` | |
| JetBrains Toolbox | `jetbrains-toolbox` | |
| Postman | `postman-bin` | |
| GitHub CLI | `github-cli` | the `gh` command |
| GitHub Desktop | `github-desktop` | |
| Git LFS | `git-lfs` | |
| lazygit | `lazygit` | git in the terminal, from any shell |
| Podman | `podman`, `podman-compose` | |
| Podman Desktop | `io.podman_desktop.PodmanDesktop` | Flatpak, published there by its developers; drives the podman above |
| Distrobox | `distrobox` | |

Along the way the playbook also creates `aur_builder`, the account that builds AUR
packages, and `~/.config/environment.d/60-toolchains.conf`, which puts Node, Java,
Maven, pnpm and `~/.local/bin` on the session PATH. SDKMAN's installer adds its
init line to `~/.bashrc` and `~/.zshrc`. And the files in `dotfiles/` are copied
into the home directory: see [Dotfiles](#dotfiles).

## What the bootstrap does

`bootstrap.sh` does what Ansible cannot do for itself — exist, reach the AUR and
Flathub, and find its playbook — and then hands over. In order:

1. **Preflight checks** — CachyOS, not root, sudo available, network reachable.
2. **System upgrade** — a full `-Syu`, with `archlinux-keyring` and
   `cachyos-keyring` in the same transaction.
3. **Hard dependencies** — `base-devel git python ansible flatpak paru`, only the
   ones missing.
4. **Flathub remote** — added system-wide if it is not there yet.
5. **Repository** — brought up to date with `git pull --ff-only`, the clone the
   script runs from or, piped from curl, the one in `$LINUX_SETUP_DIR` (default
   `~/Git/linux-setup`), cloned there the first time. Local commits and
   uncommitted changes are never overwritten: if the clone cannot fast-forward,
   the script stops and says why. If `bootstrap.sh` itself changed, it starts
   over with the new version.
6. **Ansible collections** — from `ansible/requirements.yml`: `kewlfft.aur`, which
   the playbook uses for the AUR. `community.general` already comes with the
   `ansible` package.
7. **The playbook** — `ansible-playbook ansible/site.yml -K`, from the clone.

What the playbook does — application packages, toolchains, dotfiles, desktop
settings, and later services and secrets — is its job, not the script's. If the
script starts growing, something has ended up on the wrong side of the boundary.

### Options

| Option | Effect |
|---|---|
| `--dry-run` | Prints what it would run and touches nothing. Does not ask for the sudo password. |
| `--no-playbook` | Stops before the playbook, so it can be run by hand — with `--check --diff` first, for instance. |
| `--no-upgrade` | Refreshes the databases instead of the full `-Syu`. For testing only: installing on merely refreshed databases is a partial upgrade. |
| `LINUX_SETUP_DIR` | Environment variable: where the piped form clones the repository, or finds the clone to update. Defaults to `~/Git/linux-setup`. |
| `-h`, `--help` | Usage. Piped from curl it prints a short summary, since there is no file to read the full header from. |

### Idempotency

Running it twice does no harm, but not every step is idempotent in the same way.

The installing steps converge. Dependencies and the Flathub remote are checked
before acting, and the commands carry `--needed` and `--if-not-exists` anyway, so
a second run reports that there is nothing to do. What makes this hold is that
nothing in the script appends to a file or accumulates state: every step is
"make sure this is there".

The exceptions are what tracks "latest": the `-Syu`, the clone, and the Node LTS
Java and Maven the playbook installs. They are safe to repeat, but they are not no-ops:
right after a run they find nothing to do, a week later the `-Syu` upgrades the
whole system and a new LTS gets installed. On a rolling release the target moves
on its own.

Running `--dry-run` twice proves nothing about any of this: it never changes the
system, so the second pass is identical by construction.

## The package manifest

What gets installed lives in `ansible/manifest/`, one plain YAML file per profile.
No Ansible knowledge is needed to edit it: adding a package is adding a line.

There are two profiles, `base` and `dev`, listed in full under
[What it installs](#what-it-installs). Each machine picks its profiles in
`ansible/inventory/localhost.yml`.

**Only what is added on top of CachyOS.** Anything the installer already ships
stays the installer's business, and the six packages `bootstrap.sh` installs are
not repeated. When a package needs something else to be useful, that goes in
too, with a comment saying why: Shelly's Flatpak backend, or the `zip` and
`unzip` SDKMAN refuses to install without.

**The manifest never says where a package comes from.** That depends on the
distro: `brave-bin` is a binary in `[cachyos]` and an AUR package on plain Arch.
The role asks the sync repositories at run time; whatever they provide goes through
pacman, the rest through the AUR. The same manifest works on both.

**Services are listed too.** The systemd units a package needs running go under
`services:`, and the role enables and starts them once the repository packages are
in. Units that come from an AUR package do not belong there: those install later.

**Some tools come from their vendors' installers.** Claude Code, Codex, Herdr and pnpm
are listed under `installers:` rather than `packages:`. Each entry is an official
install script and the file it creates: the script runs once, as you, puts the
tool in the home — `~/.local/bin`, and `~/.local/share/pnpm` for pnpm — and the
tool keeps itself up to date from then on. `~/.local/bin` is on the PATH while the
scripts run, which keeps the Codex script from writing it into a shell profile.
The exception is a machine that already has another `codex` on the PATH: the
script can take it for an npm install, even when it is a native binary, and add
the PATH line to `~/.zshrc`, `~/.bashrc` or `~/.profile` anyway, depending on the
shell. A fresh machine has none.

**pnpm's own PATH line does not survive, and does not need to.** Its installer
writes one into the config file of the login shell whatever is done to it, and
the `dotfiles` role replaces that file later in the same run. What puts pnpm on
the PATH is `environment.d`, the same place Node and Java come from, which also
reaches the apps that read no shell config at all.

**Brave extensions go through a managed policy.** They are listed by their Chrome
Web Store id under `brave_extensions:`, and the role writes them into
`/etc/brave/policies/managed/linux-setup.json`. Brave installs them on its next
start without asking; they can be turned off but not removed, and Brave's menu
says the browser is "managed by your organization".

**AUR packages are built by a dedicated account.** `makepkg` refuses to run as
root, so the playbook creates `aur_builder`, a system account whose one privilege
is running pacman without a password. That is root-equivalent, but only for
whoever can already become the account, which takes root to begin with. Its
system uid keeps it off the login screen.

**AUR packages build in the manifest's order.** An AUR package that another one
needs in order to build goes right before it.

**One broken AUR package does not stop the run.** Each builds on its own; the
failures are collected and reported at the very end, once every other layer is
done. The run still ends in error, so nothing fails silently, and the report
gives the command that rebuilds one by hand, to see its whole error.

## Toolchains

Node, Java and Maven are not pacman packages here: they live in your home, managed
by fnm and SDKMAN with a default version set, and the `toolchains` role runs as you.

- **Node** is the latest LTS, set as fnm's default. The default points at the
  `lts-latest` alias rather than at a version, so a run that finds a newer LTS
  installs it and the default follows.
- **Java** is SDKMAN's own default, the current Temurin LTS, set as SDKMAN's
  default. Pin a version with `toolchains_java_version`.
- **Maven** is SDKMAN's own default too. The distribution packages it as well, but
  that package depends on `java-environment`, which would install a system JDK
  beside the one SDKMAN manages. Another SDKMAN candidate — Gradle, Kotlin — is a
  line in `toolchains_sdkman`, and lands the same way.

**They all reach the session through `environment.d`, not a shell rc file.** SDKMAN
only writes its init line for bash and zsh, the login shell here is fish, and
apps started from the desktop — VS Code, JetBrains — read no rc file at all.
`~/.config/environment.d/60-toolchains.conf` sets `JAVA_HOME` and `PNPM_HOME`, and
puts Node, every SDKMAN candidate and the directories the installers use —
`~/.local/bin` and pnpm's own — on the PATH, ahead of any system Node or Java
pulled in as a dependency. It applies from the next login, in every shell and app.
The `sdk` command itself still needs SDKMAN's init line, which its installer adds
to `~/.bashrc` and `~/.zshrc`.

**In fish, fnm itself is active too**, through a dotfile: `node` is the version fnm
selects, `fnm use` works, and entering a directory with a `.node-version`, an
`.nvmrc` or a `package.json` that names a Node version switches to that version.
The default from `environment.d` stays behind it, for everything that is not fish.

## Dotfiles

`dotfiles/` mirrors the home directory: `dotfiles/.config/alacritty/alacritty.toml`
lands in `~/.config/alacritty/alacritty.toml`. Adding a dotfile is putting it in
the matching place there; the `dotfiles` role picks it up on the next run.

**They are copied, not linked**, so the home directory does not depend on where
the clone lives. The price is that an edit made in place is overwritten by the
next run. It is never lost — the overwritten file stays next to the new one, with
a timestamp in its name — but the change belongs in the repository. On a fresh
install that always happens once, since CachyOS puts its own defaults in the new
user's home.

Permissions come from the repository, which only tracks the executable bit, so the
files that need exact ones are listed in `dotfiles_modes`: `~/.ssh` gets 700 and
`~/.ssh/config` 600.

Only what is right before anyone signs in to anything, and what no app writes on
its own, goes here. Autostart entries stay out, for instance: each app creates its
own when its "start at login" option is turned on.

| File | What it is |
|---|---|
| `~/.gitconfig` | Name and email, `gh` as the credential helper for GitHub, and Git LFS. On a new machine it needs `gh auth login` before pushing |
| `~/.ssh/config` | Sends SSH to 1Password's agent. Holds no key: those stay in 1Password. Key-based SSH works once 1Password is signed in, with its SSH agent and start at login turned on |
| `~/.config/fish/config.fish` | The login shell: loads CachyOS's fish configuration only where it exists, and puts `~/.local/bin` on the PATH |
| `~/.config/fish/conf.d/fnm.fish` | Activates fnm in fish, switching Node version on entering a project that sets one. Does nothing where fnm is not installed, as on a machine without the `dev` profile |
| `~/.claude/settings.json` | Claude Code: the `aidd-marketplace` plugins, theme and effort level. Settings changed from `/config` are overwritten by the next run |
| `~/.config/alacritty/alacritty.toml` | CachyOS's default with two changes: font size 10 instead of 12, and Shift+Enter sending Escape and Enter, which terminal apps such as Claude Code read as a new line |

No file needs values that differ per machine, or secrets, so plain copies are
enough. A tool such as chezmoi earns its place when one does.

## Desktop

Plasma settings that CachyOS does not already carry. Each is checked first and only
set when it differs, so a run on a machine that already has them changes nothing.

- **Brave is the default web browser.** `xdg-settings` sets the handlers for web
  links and pages, and the browser KDE itself opens links with.
- **The wallpaper** is `roles/desktop/files/wallpaper.jpg`, the one the reference
  machine uses. It is installed in `~/.local/share/wallpapers/`, where Plasma looks
  for the user's own, and applied to every desktop. Replacing the file changes it.
- **Other wallpapers** are installed beside it, to pick from in Plasma's settings, but
  not applied: `desktop_extra_wallpapers` lists them, from the same `files/`.
- **The boot splash is CachyOS's**, the Plymouth theme `cachyos`. It is a system
  setting built into the initramfs, so changing it takes root and rebuilds the
  initramfs of every kernel: it only happens when the theme differs.
- **The splash screen while Plasma starts is CachyOS Nord**, the look-and-feel
  package `CachyOS-Nord`, set in `~/.config/ksplashrc`.
- **The login screen shows CachyOS's GreenSpace wallpaper.** The login screen is
  plasma-login-manager's, so this is a system setting, in `/etc/plasmalogin.conf`.
  It points straight at the image the `cachyos-wallpapers` package installs, which
  the greeter can read. System Settings copies images into
  `/var/lib/plasmalogin/wallpapers` instead, but only because they may come from a
  home folder the greeter cannot read.

The two themes and the GreenSpace wallpaper ship with CachyOS and not with plain
Arch. Where one is not installed, the setting is left as it is and the run says so.

Plasma is asked which wallpaper each desktop shows, so applying it needs a running
Plasma session: run the playbook from a terminal inside the desktop, as the
bootstrap is meant to be run anyway. Without one, the wallpaper is installed but not
applied, and the run says so instead of failing.

## Layout

```
bootstrap.sh              hard dependencies, so Ansible can run at all
ansible.cfg               at the root, so the playbook runs from here
dotfiles/                 copied into the home directory, with the same layout
ansible/
  site.yml                the playbook: one tagged role per layer
  inventory/localhost.yml this machine, and the profiles it gets
  requirements.yml        collections beyond the ansible package (kewlfft.aur)
  manifest/*.yml          what to install, one file per profile
  roles/packages/         how to install it: pacman, AUR, Flatpak, installers,
                          Brave extensions
  roles/toolchains/       Node through fnm, Java and Maven through SDKMAN
  roles/dotfiles/         copies dotfiles/ into the home directory
  roles/desktop/          browser, wallpapers, login and splash screens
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
declares 30 packages, 3 flatpaks and 4 installers: what was added on top, plus
what those need. Copying `pacman -Qqe` wholesale would carry the installer's
choices — Intel drivers, filesystem tools for disks that are not there — into
every future install, and onto machines they do not fit.

**VMware Workstation is installed by hand.** It was automated, and it broke on an
unattended install. Its AUR package needs `uefitool` to build, which only the AUR
has and four packages there provide; it builds kernel modules through DKMS for
every installed kernel; and it downloads its installer from a third-party mirror,
since Broadcom closed direct downloads. When it is needed, with the headers of
each installed kernel in place: `paru -S uefitool vmware-workstation
vmware-keymaps`, then `sudo systemctl enable --now vmware-networks.path
vmware-usbarbitrator.path` to start networking and USB on demand.
