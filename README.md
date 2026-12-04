# dotfiles

This repo is the mise-managed source of truth for this machine's shell and app
configuration. It lives at `~/.dotfiles` and its layout mirrors `$HOME`, so the
file at `.config/fish/config.fish` here deploys to `~/.config/fish/config.fish`.
It also declares the Homebrew formulae, casks and App Store apps in
`[bootstrap.packages]` and the tool versions in `[tools]`, split one file per
topic under `.config/mise/conf.d/`, with macOS-only declarations in
`config.macos.toml`. The fragments load in every directory whatever `MISE_ENV`
a project sets, and `auto_env` loads the macOS file on macOS alone; neither
needs an environment list in `miserc.toml`. `~/.config/mise` is a symlink into
this repo (`~/.config/mise -> ../.dotfiles/.config/mise`), so editing the live
mise config is editing the repo. `[dotfiles]` is the exception to the topic
split: its tracked and absent entries stay in `config.toml`, the macOS copy
entries in `config.macos.toml`. Nothing here is generated: there is no merge
step and no second copy to drift. Deployment is `mise dot apply`.

Where things live: binary `/opt/m/bin/mise` (curl install, so `mise self-update` upgrades
it), tool installs and mise's data both under `/opt/m`, shims `/opt/m/shims`, state
`~/.local/state/mise`, and package/version declarations in this repo under `.config/mise/`.

## Verify and deploy

```
mise dot status --missing    # exits 0 when every entry is where it should be
mise dot diff                # exact content diff per entry
mise dot apply               # write what differs
```

`mise dot apply` refuses to overwrite a target it has written before and that has been
edited since. It prints `nothing keeps the current content` and points at `mise dot add`;
`--yes` accepts the overwrite anyway. A *tracked* target (see
[History and rollback](#history-and-rollback)) instead warns and overwrites, and the old
content stays in the history repo.

The asymmetry is worth knowing before a first `mise dot apply` on a new machine: a target
mise has *no* record of writing, such as one that predates its entry, is not warned about
and is overwritten silently. `mise dot diff` is the only pre-flight check for that case.

## Updating everything

`m` is a fish function that wraps mise: `m out` previews an update run, `m up`
performs it, and any other argument is passed straight through to mise
(`m run pkg …`, `m install`, `m self-update`). The two update actions:

| step | preview (`m out`, `m up -n`) | act (`m up`) |
|---|---|---|
| mise tools | `mise outdated` | `mise upgrade` |
| brew formulae and mas apps | `mise bootstrap packages upgrade --dry-run <list>` | `mise bootstrap packages upgrade <list>` |
| brew casks | `brew upgrade --cask --dry-run <casks>` | `brew upgrade --cask <casks>` |
| leftovers | — | `brew cleanup` |

`m out` exits 1 whenever an update is available, because its last step is
`mise outdated`, which uses 1 to mean "there is something to update" — a non-zero
preview is not a fault.

The cask step is separate because mise does not update casks: its `brew-cask`
manager only ensures a cask is installed, and `upgrade` answers
`installed and managed by Homebrew; leaving unchanged` for every one of them.
`m.fish` therefore drives brew directly, naming only the casks that are
declared **and** outdated. That keeps the output honest — brew warns once per
up-to-date cask and exits non-zero if a pinned one is named — and leaves
undeclared trial installs alone; `brew outdated` omits pinned casks, so
`karabiner-elements` and `thebrowsercompany-dia` stay where they are.

Two packages are withheld from mise's list. **`brew:kanata`** is a HEAD build
(`HEAD-f1ea695`) driving the keyboard remapper LaunchDaemon: unfiltered, mise wants to
pour the `kanata/1.12.0` bottle, silently replacing HEAD, and Homebrew itself leaves
it alone. **`brew:aisk/tap/timeout`** declares only an `arm64_sonoma` bottle, so on a
newer macOS mise takes its source path and pours its `depends_on "ghc" => :build` --
2.2 GB, installed as an unneeded dependency and flagged by `brew autoremove` -- on
every run, even though the formula itself is already current. Filtering it is what
stops that; Homebrew's own `brew upgrade` still covers it. Upgrading either one
remains an explicit decision, never part of a bulk run.

### Pinned packages

Bulk runs must also not *float* the packages whose version is load-bearing. Those
pins are declared in [`hooks/brew-pins.txt`](hooks/brew-pins.txt) and are machine
state that a repository cannot inherit: Homebrew keeps formula pins as symlinks in
`/opt/homebrew/var/homebrew/pinned` and cask pins in Caskroom metadata, so the
haven -> mise migration dropped them without a trace and `brew upgrade` quietly
started floating the package versions this machine is tuned around.

`hooks/ensure-brew-pins.sh` restores them. It runs from
`[bootstrap.hooks.pre-packages]` and `[bootstrap.hooks.post-packages]`: pinning
before the packages step stops an upgrade from moving an already-installed package,
pinning after it covers anything the step just installed, and a run where every pin
already matches is a no-op. Pins found outside the declared list are reported but
left alone, because unpinning is as explicit a decision as upgrading.

Pinning is not sufficient on its own for `brew:kanata` -- mise's package step calls
`brew install`, which pours the bottle over a pinned HEAD keg. That is why the
formula is filtered out of `m up` as well, and why
`hooks/reload-kanata-daemon.sh` re-points `/opt/homebrew/bin/kanata` at the HEAD keg
and forces a daemon reload whenever it finds the bottle linked instead. The builds
are not interchangeable: `1.12.0` ships `karabiner-driverkit` 0.3.1, whose Karabiner
driver IPC differs from the installed driver's, so the remapper runs, grabs nothing
and silently types nothing.

mise itself is not in the list either, because it is no longer a Homebrew package: it is
the curl install at `/opt/m/bin/mise` and upgrades with `mise self-update`.

## Adding a package or tool

```
m run pkg <manager:package> <topic>   # e.g. m run pkg brew-cask:zed macos
m run tool <tool[@version]> <topic>   # e.g. m run tool node@22 languages
```

Topic names, one file each under `~/.config/mise/conf.d/`: `shell`, `utilities`,
`vcs`, `cloud`, `k8s`, `ai`, `languages`. macOS-only declarations are the
exception: they live in `~/.config/mise/config.macos.toml`, which `auto_env` loads
on macOS alone. The task resolves the name to `conf.d/<topic>.toml` and falls back
to `config.<name>.toml`, reaching that exact file with `-p/--path`. `-g/--global`
is not per-topic, and `-e/--env` writes `./mise.<name>.toml` in the current
directory — neither can target the global directory, which is why `-p` is the
mechanism. A bare `mise use -g` or `mise bootstrap packages use -g` bypasses both
and lands in `conf.d/99-unsorted.toml` (`write_targets`), to be triaged into a
topic file.

Package keys take a manager prefix: `brew:`, `brew-cask:`, `mas:<adam-id>`,
`nix:` and so on. Version pins are `@`-suffixed for most managers, but Homebrew
puts versions in the name (`brew:postgresql@17`) and mas takes a numeric App
Store id only.

## Removing a package

Delete the declaration from the topic file, then:

```
mise bootstrap packages prune --dry-run     # review first — always
mise bootstrap packages prune
```

**Prune is global.** It proposes removing every installed package that no config
declares, not just the one you deleted, so the dry-run is mandatory. An
installed package with no declaration may simply be under evaluation — bare
`brew install` is a deliberate trial path on this machine — so do not read an
undeclared package as oversight and do not prune it without asking.

## Trial, then formalize

```
brew install <x>                # evaluate it
m run pkg brew:<x> <topic>      # keep it
```

mise counts a formula Homebrew installed as installed, so formalizing writes the
declaration and installs nothing.

## Searching

```
mise search <q>     # tools
brew search <q>     # formulae and casks
```

No wrapper wraps both. Two commands for seven uses in five months is not worth
a third function.

## History and rollback

`mise dot paths` lists the tracked files — the ones actually edited live and pushed
back into the repo with `mise dot add`. A watcher service checkpoints them as they
change:

```
mise bootstrap services status         # confirm the watcher is running
mise dot history                       # checkpoints, newest first
mise dot undo                          # reverse the last operation's tracked-file changes
mise dot rollback --to <ref> --all     # return everything a checkpoint covers
```

The history repository is local (`~/.local/state/mise/history/repo.git`) with no
origin; `mise dot sync`/`pull` only become relevant once one is set.

Everything else in `[dotfiles]` is deployed but not tracked, and is versioned by
this git repo instead. Tracked files are edited in place and pulled back; the
rest are edited here and deployed out.

## New machine

```
mise bootstrap --dry-run     # what would be cloned, installed, linked, hooked
mise bootstrap
```

`mise bootstrap` never runs on its own; neither `mise install` nor
`mise dot apply` covers it.

One deployed file is root-owned and needs sudo: the kanata LaunchDaemon plist at
`/Library/LaunchDaemons/com.example.kanata.plist`, declared in
`[bootstrap.files]` with `owner = "root"`. Its reload hook
(`hooks/reload-kanata-daemon.sh`) runs on every bootstrap but reloads the daemon
only when the plist content hash changes, so an unchanged run costs no sudo and
does not restart the keyboard remapper. It also re-points `/opt/homebrew/bin/kanata`
at the HEAD keg and forces a reload when it finds the release bottle linked there
instead -- see [Pinned packages](#pinned-packages).

Homebrew pins are restored by `hooks/ensure-brew-pins.sh` from the `pre-packages`
and `post-packages` hooks; the list lives in `hooks/brew-pins.txt`. Both scripts
are idempotent, so they are safe on every run and are the only thing that carries
the pins across a machine rebuild or a migration between dotfiles managers.

## Known warts

- **mise's directories are environment variables, and mise is not on every PATH.** The
  binary is the curl install at `/opt/m/bin/mise`; installs and data both live under
  `/opt/m` via `MISE_INSTALLS_DIR` and `MISE_DATA_DIR`, which are set only in
  `fish/conf.d/00_mise.fish`, `.bashrc` and `.zshenv`. Nothing else provides them — a
  launchd job, GUI app or non-interactive shell that invokes mise falls back to
  `~/.local/share/mise`, finds no tools there and, because `auto_install = true`, can
  rebuild a whole second tool tree. A reappearing `~/.local/share/mise/installs` is a
  bug signal, not a curiosity. Shims are pinned to `/opt/m/shims` by `shims_dir`, so at
  least those are context-independent.
- **mise installs its own updates, and nothing pins it.** `self_update.auto = true`
  means the binary upgrades itself, so the mise that runs tomorrow is whatever shipped
  since — a release can change behaviour on a run that changed nothing here. That is
  the deliberate trade for not managing mise by hand, and it leaves no rollback: the
  answer to a release that breaks the config is to pin a version on purpose.
- **An empty Source column in `mise ls` is not an orphan.** `mise ls` resolves only
  the configs in scope for the current directory, so a tool declared by a *project*
  shows no source when it runs from `$HOME` — `/opt/m` holds zig for `neorex`, bun for
  `pmm-iris`, lua and luajit for `rex-config`, node for the `pi-*` repos. The
  question "is this version unused?" is answered by `mise ls --prunable`, or by
  `mise prune --dry-run` for the same list, and both read every config mise has
  loaded — project ones included — rather than just this directory's.
