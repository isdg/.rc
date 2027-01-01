PALACE
======

A personal knowledge vault: a note-taking system spread across four places
in this repo, tied together by one vault directory (~/palace) and one
binary (plc). The vault is the vault line of plc/plcrc, linked to
~/.plc/.plcrc; $PALACE_DIR overrides it for one process. plc only reads
the file. ~/.plc/<vault>/ holds this machine's state for each vault.

Documented here as a single named module so the pieces don't get
rediscovered from scratch later (see misc/modularize.txt).


-------------------------------------------------------------------------------
PIECES
-------------------------------------------------------------------------------

1. The plc and plc-lsp binaries, installed by .rc/plc/plc.sh (clones
   github.com/isdg/plc, cargo installs both). plc creates/resolves note
   files and prints their path; it never opens an editor itself.
   plc ledger (plc lr), graph, orphans, random, bar and earth are plugins
   from the same checkout, which plc.sh installs and enables. plc isg,
   murmur, todo and top are kinds of note, files in
   github.com/isdg/plc-isg, which it clones to ~/plc-isg and enables too.
   Any other kind you enable, recipe.kind say, is a command in nvim too,
   :Plc recipe -l, with plc 0.2.2. zsh asks plc for none, to start fast:
   add recipe() { _plc_kind recipe "$@"; } to ~/.zshrc.local.
   On Darwin .rc/plc/voice.sh adds plc-voice, a plugin, and its speech
   model: plc voice writes what you say, in Russian or English, into
   the daily note, -w into the week's, signed voice (-x TEXT: voice+TEXT).

2. zsh/palace.zsh: thin wrappers around plc that open the path it prints
   in $EDITOR, cd'd into the vault `plc config` names. Sourced by
   zsh/rc.d/15-aliases.zsh. Change the vault in plc/plcrc, or for one
   command with PALACE_DIR=PATH.

   Short alias on the left; each command opens its note, creating it
   first if it does not exist yet; a new ds or ws shot opens typing past
   a blank line at its end, -o opens at the last one:

    dl  daily [DD MM YY|YYYY]   daily note, today by default
        daily +N | -N           the note N days ahead | back
        daily --fold [DATE]     fold the ds -n shots into their day's note
                                and list them, opening nothing:
                                every day's up to today, or
                                DATE's, a range too
        daily -l | --last       fzf-pick a daily note | the last there is

    wk  weekly [+N | -N]        this week's note, N weeks ahead | back
        weekly --fold [+N|-N]   fold the ws -n shots into their week's
                                note and list them, opening
                                nothing: every week's up to this
                                one, or that week's
        weekly -l | --last      fzf-pick a weekly note | the last there is

    ds  shot [-i TEXT] [-n|-p DIR|-H]
                                timestamped block in the daily note, -i
                                its text; -n a file beside the note,
                                -p in DIR, -H with no header
        shot -i TEXT [-o]       write it, not opened unless -o (-oi,
                                -io TEXT the same)
        shot -o | --last        the last shot, in its note
        shot -l                 fzf-pick a shot, opened in its note
    ws  [-i TEXT|-n|-H|-o|-l]   the same, in the weekly note (shot -w)

    dd  [-x TEXT] [-t TAG]      a shot typed in a bar in the terminal, no
                                editor: Enter saves it (plc bar); the
                                disk copier is `command dd`
    ww  [-x TEXT] [-t TAG]      the same, in the weekly note (plc bar -w)
        dd -l | --last          the text of a daily note, fzf-picked or
                                the last, changed in the bar (plc bar
                                -e); ww, nn and mm do it for theirs

    vv  [NAME | -w -n] [-o]     what you say, in the daily note or the
                                note NAME: Enter stops; -w the weekly
                                one, -n a +voice file, -o opens it (plc
                                voice)
        vv -f FILE              the speech in FILE
        vv -i                   that in each recording synced to
                                voice.inbox, in the note of its day
                                (lists the notes)

    nt  note NAME               NAME in the notes dir that plc config
                                notes names (plc add)
        note -l | --last        fzf-pick a note there | the last changed
    nn  [NAME] [-x TEXT] [-t TAG]
                                a shot typed in dd's bar into that note,
                                its name asked for first, found or made
                                as nt does (plc bar -n)

    pt  plctop                  TOP.md, the vault landing page (plc top)

    td  todo [--last]           the last todo note
        todo -n                 new todo note for this week
        todo -l | -L NAME       fzf-pick a todo note | mark NAME last
                                (no editor)

    mu  murmur NAME             NAME as a murmur note, or the note of
                                that name anywhere in the vault
        murmur -l | --last      fzf-pick a murmur note | the last changed

    ii                          the text of the last isg note, changed in
                                dd's bar: Enter saves it (plc bar -e)
    dt                          the same, of the last todo note
        ii -l | dt -l           fzf-pick the note to change, which
                                becomes the last
    mm  [NAME]                  a murmur note typed in the bar, its name
                                asked for first; the text of the one mu
                                finds, to change (plc bar -k murmur)
        mm -l                   fzf-pick the murmur note to change

    ig  isg [--last]            the last isg note (isg0, isg1, ...)
        isg -n                  new isg note, the next number
        isg -nf [N]             follow up N, or the last: isg<N>a, ...
        isg -l | NAME           fzf-pick an isg note | open NAME
        isg -L NAME             mark NAME last (no editor)

    rr  recent [-n N]           fzf-pick among the notes changed and the
                                shots taken last, 100 or N, and open it
                                at the shot (plc recent lists them); -x
                                TEXT or -t TAG keeps those with +TEXT or
                                @TAG
    rn  [-k KIND]               a note picked at random, any or one of
                                KIND (plc random)
        rn -p | -c              print it, opening nothing: as it is, or
                                highlighted by bat; its path is on stderr
    rb  [-k KIND]               the text of one, changed in dd's bar (plc
                                bar -e)

        pst [DD [MM [YY]] | +N | -N] [-f FORMAT]
                                bytes written (plc stat): a day lists its
                                notes, - for a whole field draws a month
                                (- MM YY) or a year (- - YY); -f grid,
                                rows, plot, list or tsv
        pst FROM .. TO          a range: each end a date or an amount
                                back (3m, 2w, 30d), either left off

   daily, weekly, shot, note, todo -n and isg pass plc's creation
   flags through: -x TEXT appends a filename postfix, -t TAG seeds a
   @TAG link. For dl, wk, ds and ws, TEXT stamps a block in the
   day's or week's note instead, unless -n.

   plc cd [DIR] cds into the vault, or DIR inside it: a zsh function,
   since a process can't move its shell. Every other plc call reaches
   the binary, which prints paths and never opens an editor: plc top,
   plc ledger (lr), plc graph, orphans, doctor [--fix], config, init;
   plc help lists them all.

3. plc-lsp in nvim (nvim/lua/plugins/lsp.lua): attached to markdown
   buffers under the vault only. gd follows the @link under the cursor
   (to a note, a #heading, or a ledger name's line in .plc/config), gr
   lists a link's uses or the note's backlinks, and typing @ or [[
   completes note and ledger names.

4. nvim palace layer (nvim/rc.d/10-keys-plugins.lua): <leader><leader>p,
   then the zsh aliases above, typed the same and run with no arguments:
   dl wk ds ws nt pt td mu ig open their note, ds and ws typing past a
   blank line at its end (nt and mu need a name, so :Plc), and rr
   picks a recent one in fzf-lua. With arguments
   they are :Plc ALIAS [ARGS], flags
   as in zsh: :Plc dl 27 09 25, :Plc ig -n; -l picks in fzf-lua, td -l
   too, and -L marks. tS / ts insert an "isg" timestamp / a bare one at
   the cursor, and a / A pick notes in fzf, newest first, and put
   @links to them after / before the cursor, as p and P paste;
   Ctrl+A there links the typed name instead, its note found or made in
   the triage as nt does (nvim/lua/palace.lua). Its tests need plc, and
   rg and fzf-lua for the links:

    > nvim --clean --headless -l nvim/tests/palace_plc.lua
    > nvim --clean --headless -l nvim/tests/palace_link.lua

   g opens `plc graph` in its own tab, the vault drawn like git log
   --graph, on the note you were in (nvim/lua/palace_graph.lua). j / k
   step between notes, p / c go to the parent / newest child (P / C pick
   one in fzf), <C-i> retraces those jumps, u hides notes without links,
   <CR> opens the note in the tab you came from, ? lists the keys. Its
   test needs plc, plc-graph and fzf-lua:

    > nvim --clean --headless -l nvim/tests/palace_graph.lua

-------------------------------------------------------------------------------
WHY IT'S SPREAD OUT
-------------------------------------------------------------------------------

Each piece lives with its own kind (zsh commands in zsh/, a Vimscript
plugin in vim/, an installer in .rc/) rather than under one palace/
directory, so it follows the rest of the repo's per-concern layout. This
file is the map between them.
