# .rc

Dotfiles for Darwin, Debian and NixOS. `README.txt` holds the layout and the
bootstrap; this file holds the rules for changing them.

## Principles

- **Keyboard only.** Every feature has a key path; nothing depends on the
  mouse.
- **Optimized.** Startup time and per-keystroke cost are budgets, defended
  for slow machines and million-line codebases. `time zsh -i -c exit`
  stays under 80 ms: measure it before and after touching a startup file,
  and nothing heavy goes in one.
- **Profiled.** Time matters across the whole setup: startup, each prompt,
  each key, each command. Profile before optimizing, part by part, and give
  the median before and after. Count the processes first: starting one costs
  about 5 ms, reading a file next to nothing.
- **Simple first.** Code is for the human who maintains it: the plainest
  version that is still complete, read top to bottom, in the tool's
  everyday idiom. A few repeated lines beat a helper, a flag or a layer of
  indirection; three plain lines beat one clever one. Only a measured
  budget or a case that must be handled buys complexity, and a comment
  then says which.
- **Preferably no framework.** Plain zsh, small composed tools, an `rc.d`
  fragment before a plugin; tpm and lazy.nvim are the exception, at level 3.
- **Screen-centric, zen.** One centred text column (`ghostty` padding, set
  by `wx`), hidden titlebar, quiet status lines. New UI adds no chrome,
  borders or colour that competes with the text.
- **Darwin first, then Debian and NixOS.** Modules branch on `$RC_OS`
  (`darwin`, `debian`, `nixos`); a Darwin-only tool says so instead of
  failing elsewhere, and boot.sh refuses any other system.

## Delivery

- No PRs: land on `main` and push, per the `landing-on-main` skill. Work in
  your own worktree on a `<type>/<scope>/<slug>` branch.
- `~/.rc-main` is shared by several sessions. Never switch branches or merge
  there, except `git merge --ff-only` on `main` after checking the branch.
- `~/.rc` is the live checkout on `setup/<machine>`. Skill and rule changes
  take effect once `main` is merged there ("Merge main into
  setup/<machine>").
- Commit scope is the tool's directory: `feat(tmux)`, `fix(nvim)`,
  `feat(darwin)`.

## Versioning

- `VERSION` holds `x.y.z`; `LOG.txt` holds the release notes, newest first.
- Every landing on `main` bumps z by one, in the landing's last commit.
  Merging `main` into `setup/<machine>` bumps nothing.
- If the rebase onto `origin/main` conflicts on `VERSION`, take
  `origin/main`'s value plus one.
- y is a milestone and x a major version (1.0 first); only the user calls
  either. Then: bump it, zero what follows, write a `LOG.txt` entry, and
  push an annotated tag `vx.y.0` with `main`.
- 1.0 is due when the user can boot any machine by hand, steering it to its
  use case, and get a working peer of the others in their network.
- Propose a milestone or a major when a landing looks like one, with the
  reason, and draft its `LOG.txt` entry; never make one unasked.
- When a patch changes something the user sees or does (a key, a command,
  the banner), propose a one-line `LOG.txt` entry; write it only on a yes.

## Layout

- One tool per top-level directory, or `darwin/<tool>` when it can only
  exist on Darwin (a Darwin-only module alone doesn't count), installed by
  `.rc/<tool>/module.sh` (`link`, or `seed` when the tool rewrites its
  file) and registered in `.rc/modules` at the lowest level it
  fits: 1 downloads nothing, 2 adds static binaries, 3 adds runtimes,
  plugins and GUI apps.
- `.rc/` is the setup itself, not a config: the installers, and `.rc/rcd`,
  the Rust daemon behind `rc` and the banner.
- Shell, tmux, vim and nvim behaviour goes in a numbered `rc.d/NN-name`
  fragment, enabled with `fragment` in its module.
- Packages go in `darwin/Brewfile` under their level with a why-comment, and
  in `.rc/packages/debian.sh` where Debian has them, and in
  `nixos/packages.nix`; `.rc/packages/commands.sh` lists the commands
  every system must end up with.
- Every install has an ensure function, so `boot.sh --ensure` reports drift.
- Machine-only facts go in `~/.zshrc.local` or a `*.local` file; per-machine
  state (`*-active.*`) stays gitignored.

## Theme

- Colours come from `theme/palette.sh` and `theme/templates/`. Don't edit
  generated theme files: run `bash theme/generate.sh` and commit its output.
- Never call the generator from a startup file.

## Tests

- Tests are `*_test.sh` beside their subject. Run the matching one after a
  change, and add one for new logic. rcd's are `cargo test` in `.rc/rcd`.

## Tool rules

- tmux: no `unbind` for keys an older config bound; clear those by hand on
  the live server. Unbinding tmux's own defaults is fine.
- zsh banner: the log lines stay in the default foreground on purpose. zsh
  has no `grey` name, so a real grey needs a number.
- Comments: no emoji or key glyphs; spell keys out (Globe, Ctrl+Shift).
