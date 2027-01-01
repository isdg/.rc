#!/usr/bin/env bash
# Runs palace.zsh's short commands on a throwaway vault with plc, an editor
# stub recording what it opens: -i writes without opening, -o opens, and
# -o alone opens the note at the last one, with -i at its end; a new one
# is typed in past a blank line by nvim.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/vault" "$tmp/home"
cat > "$tmp/editor" <<EOF
#!/bin/sh
printf '%s\\n' "\$@" > "$tmp/opened"
EOF
chmod +x "$tmp/editor"
export PALACE_DIR="$tmp/vault" PLC_HOME="$tmp/home" EDITOR="$tmp/editor"
echo "sign = isg" > "$PLC_HOME/.plcrc"
# Kinds of note that are in a plc before 0.2.0.
for kind in "${PLC_KINDS_DIR:-$HOME/plc-isg/kinds}"/*.kind; do
    plc plugin enable "$kind" >/dev/null 2>&1 || true
done
plc init >/dev/null

# $@: a palace command. Prints what it printed, then what the editor opened.
run() {
    rm -f "$tmp/opened"
    local out
    out=$(zsh -f -c 'source "$1/zsh/palace.zsh"; shift; "$@"' _ "$repo" "$@")
    echo "$out|$(tail -n 1 "$tmp/opened" 2>/dev/null)"
}

# The +CMD the editor ran in the note it opened last, if any.
cmd() { sed '$d' "$tmp/opened"; }

fail=0
check() {
    if [[ $2 == "$3" ]]; then
        echo "ok   $1"
    else
        echo "FAIL $1: got '$2', want '$3'"
        fail=1
    fi
}

got=$(run shot -i one -x a)
inline=${got%|}
check "-i writes, prints, opens nothing" "$got" "$inline|"
check "-i writes the text" "$(tail -n 1 "$inline")" "one"

got=$(run shot -i two -x b -o)
opened=${got#|}
check "-i -o opens what it wrote" "$(tail -n 1 "$opened")" "two"
check "-i -o opens at its end" "$(cmd)" "+"

check "-o alone opens the shot taken last" "$(run shot -o)" "|$opened"
at=$(cmd)
check "-o alone opens at the shot" \
    "$(sed -n "${at#+},\$p" "$opened" | cut -c 1-4 | tr '\n' '|')" "b 20||two|"

for bundle in -oi -io -Hoi; do
    got=$(run shot "$bundle" "text ${bundle#-}" -x "${bundle#-}")
    opened=${got#|}
    check "$bundle opens what it wrote" "$(tail -n 1 "$opened")" \
        "text ${bundle#-}"
done
check "-Hoi writes no stamp" "$(cat "$opened")" "text Hoi"

today=$(plc daily)
got=$(run shot)
check "plain shot opens today's note" "$got" "|$today"
check "plain shot leaves a block" "$(tail -n 3 "$today" | cut -c 1-4)" "isg "
nvim --clean --headless --cmd "set rtp^=$repo/nvim" "$(cmd)" \
    '+call setline(".", "typed")' '+silent wq' "$today"
check "a block is typed in past a blank line" \
    "$(tail -n 3 "$today" | cut -c 1-5 | tr '\n' '|')" "isg 2||typed|"
got=$(run shot -n -x c)
check "shot -n opens a new one" "${got:0:1}${got: -5}" "|+c.md"
append="+lua require('palace').append()"
check "a new shot is typed in" "$(cmd)" "$append"
shot=${got#|}
lines=$(grep -c '' "$shot")
nvim --clean --headless --cmd "set rtp^=$repo/nvim" "$append" '+silent wq' \
    "$shot"
check "nvim types past a blank line" "$(grep -c '' "$shot")" "$((lines + 2))"

got=$(run daily)
check "dl opens today's note" "$got" "|$(plc daily)"
check "dl opens it as it is" "$(cmd)" ""

got=$(run ws -i three)
check "ws -i writes into the weekly note" "$got" "$(plc weekly)|"
check "ws -i writes the text" "$(tail -n 1 "${got%|}")" "three"
run shot -i four >/dev/null
check "ws -o opens the last weekly shot's note" "$(run ws -o)" "|${got%|}"
got=$(run ws -n -i five)
check "ws -n writes beside the weekly notes" "${got%/*}" \
    "$(plc config weekly)"

# A plc-voice that takes down its arguments and leaves a shot.
cat > "$tmp/plc-voice" <<EOF
#!/bin/sh
printf '<%s>' "\$@" > "$tmp/voice"
plc shot -i said -x voice
EOF
chmod +x "$tmp/plc-voice"
plc plugin enable "$tmp/plc-voice" >/dev/null
said() { cat "$tmp/voice"; }

# A plc-bar that takes down its arguments, as it needs a terminal.
cat > "$tmp/plc-bar" <<EOF
#!/bin/sh
printf '<%s>' "bar" "\$@"
EOF
chmod +x "$tmp/plc-bar"
plc plugin enable "$tmp/plc-bar" >/dev/null
check "dd types a shot into the day" "$(run dd -x "a b")" "<bar><-x><a b>|"
check "ww types one into the week" "$(run ww -t pr)" "<bar><-w><-t><pr>|"
check "nn types one into a note" "$(run nn "my idea" -x a)" \
    "<bar><-n><my idea><-x><a>|"
check "nn asks for a name" "$(run nn -x a)" "<bar><-n><-x><a>|"
check "ii opens no bar with no isg note" "$(run ii 2>/dev/null || true)" "|"
isg=$(plc isg -n)
check "ii changes the last isg note" "$(run ii)" "<bar><-e><$isg>|"
todo=$(plc todo -n)
check "dt changes the last todo note" "$(run dt)" "<bar><-e><$todo>|"

# A plc-random that always picks the same note, and none of another kind.
cat > "$tmp/plc-random" <<EOF
#!/bin/sh
case "\$*" in
    ''|'-k isg') echo "$isg" ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$tmp/plc-random"
plc plugin enable "$tmp/plc-random" >/dev/null
check "rn opens a random note" "$(run rn)" "|$isg"
check "rn takes a kind" "$(run rn -k isg)" "|$isg"
for flag in -p --print -c --color; do
    check "rn $flag prints the note, opens nothing" \
        "$(run rn $flag -k isg 2>/dev/null)" "$(cat "$isg")|"
done
check "rn -p says which on stderr" "$(run rn -p 2>&1 >/dev/null)" "$isg"
check "rn -p prints nothing with none to pick" \
    "$(run rn -p -k todo 2>&1 || true)" "|"
check "rb changes a random note" "$(run rb)" "<bar><-e><$isg>|"
check "rb takes a kind" "$(run rb -k isg)" "<bar><-e><$isg>|"
check "rn opens nothing with none to pick" \
    "$(run rn -k todo 2>/dev/null || true)" "|"
check "rb opens no bar with none to pick" \
    "$(run rb -k todo 2>/dev/null || true)" "|"
check "mm asks for a name" "$(run mm)" "<bar><-k><murmur>|"
check "mm takes a name" "$(run mm "on air")" "<bar><-k><murmur><on air>|"

got=$(run vv)
check "vv records, prints, opens nothing" "$got$(said)" "$today|<>"
got=$(run vv -o -x "a b" -t pr)
check "vv -o opens the note" "$got$(said)" \
    "|$today<-x><a b><-t><pr>"
check "vv -o opens it at its end" "$(cmd)" "+"
got=$(run vv -wo -f "my memo.m4a")
check "vv -f transcribes a file" "$got$(said)" \
    "|$today<-w><-f><my memo.m4a>"
got=$(run vv "my idea")
check "vv NAME takes a note" "$got$(said)" "$today|<my idea>"
got=$(run vv -won)
check "vv bundles -o with -w and -n" "$got$(said)" "|$today<-wn>"
got=$(run vv -oo)
check "vv -oo is -o, no name" "$got$(said)" "|$today<>"
while read -r given want; do
    got=$(run vv $given)
    check "vv $given" "$got$(said)" "$want"
done <<EOF
-oooo |$today<>
-wono |$today<-wn>
EOF
for flag in x t f; do
    run vv "-w$flag" -o a >/dev/null
    check "vv -w$flag takes the next word" "$(said)" "<-w$flag><-o><a>"
    got=$(run vv "-o$flag" "a b")
    check "vv -o$flag opens it too" "$got$(said)" "|$today<-$flag><a b>"
done
for flags in "-io" "-o --inbox" "-o -ixa" "-oix a"; do
    got=$(run vv $flags)
    check "vv $flags opens nothing" "$got" "$today|"
done
check "vv -i bundles" "$(said)" "<-ix><a>"
got=$(run vv -oxio -tio)
check "vv leaves an attached value" "$got$(said)" "|$today<-xio><-tio>"
run vv --file -o -xo >/dev/null
check "vv leaves a value in one word" "$(said)" "<--file><-o><-xo>"
run vv -t >/dev/null
check "vv adds no value" "$(said)" "<-t>"
got=$(run vv -o -x a -- -o)
check "vv -- ends the flags" "$got$(said)" "|$today<-x><a><--><-o>"
run vv -x -o >/dev/null
check "vv -x takes the next word" "$(said)" "<-x><-o>"

# An fzf that takes down its rows and picks the first matching $PICK.
mkdir "$tmp/bin"
cat > "$tmp/bin/fzf" <<EOF
#!/bin/sh
cat > "$tmp/rows"
grep -m 1 -e "\$PICK" "$tmp/rows"
EOF
chmod +x "$tmp/bin/fzf"
pick() { PATH="$tmp/bin:$PATH" PICK="$1" run "${@:2}"; }

run shot -i "find me" >/dev/null
check "rr opens the note of the shot picked" "$(pick "find me" rr)" "|$today"
at=$(cmd)
check "rr opens at the shot" \
    "$(sed -n "${at#+},\$p" "$today" | cut -c 1-7 | tr '\n' '|')" \
    "isg 202||find me|"
run murmur "on it" >/dev/null
check "rr opens a note" "$(pick "on_it" rr)" "|$(plc murmur "on it")"
check "rr opens a note as it is" "$(cmd)" ""
for list in -l --list; do
    check "mu $list opens the pick" "$(pick "on_it" mu "$list")" \
        "|$(plc murmur "on it")"
    check "mm $list changes the pick in the bar" \
        "$(pick "on_it" mm "$list")" "<bar><-k><murmur><on_it.md>|"
    for alias in mu mm; do
        check "$alias $list opens nothing when nothing is picked" \
            "$(pick "no such" "$alias" "$list" || true)" "|"
    done
done
isg=$(plc isg -n)
plc isg -n >/dev/null
week=$(plc config todo)/todo-2020-W01.md
echo old > "$week"
for list in -l --list; do
    plc isg -L isg0 >/dev/null
    check "ig $list opens the pick" "$(pick isg1 ig "$list")" "|$isg"
    plc isg -L isg0 >/dev/null
    check "ii $list changes the pick in the bar" \
        "$(pick isg1 ii "$list")" "<bar><-e><$isg>|"
    check "td $list opens the pick" "$(pick 2020 td "$list")" "|$week"
    plc todo -n >/dev/null
    check "dt $list changes the pick in the bar" \
        "$(pick 2020 dt "$list")" "<bar><-e><$week>|"
    for alias in ig ii td dt; do
        check "$alias $list opens nothing when nothing is picked" \
            "$(pick "no such" "$alias" "$list" || true)" "|"
    done
done
old=$(plc config daily)/2020/03/2020-03-05.md
week=$(plc config weekly)/2020-W10.md
mkdir -p "${old%/*}"
echo old | tee "$old" > "$week"
run ws -i "plan it" >/dev/null
plc add "an idea" >/dev/null
idea=$(plc add --last)
for list in -l --list; do
    check "dl $list opens the pick" "$(pick 2020 dl "$list")" "|$old"
    check "wk $list opens the pick" "$(pick 2020 wk "$list")" "|$week"
    check "nt $list opens the pick" "$(pick idea nt "$list")" "|$idea"
    check "dd $list changes the pick in the bar" \
        "$(pick 2020 dd "$list")" "<bar><-e><$old>|"
    check "ww $list changes the pick in the bar" \
        "$(pick 2020 ww "$list")" "<bar><-e><$week>|"
    check "nn $list changes the pick in the bar" \
        "$(pick idea nn "$list")" "<bar><-e><$idea>|"
    check "ds $list opens the note of the pick" \
        "$(pick "find me" ds "$list")" "|$today"
    check "ds $list opens at the shot" "$([[ $(cmd) == +[0-9]* ]]; echo $?)" 0
    check "ds $list lists only shots" "$(cut -f 2 "$tmp/rows" | sort -u)" ds
    check "ws $list opens the note of the pick" \
        "$(pick "plan it" ws "$list")" "|$(plc weekly)"
    for alias in dl wk nt dd ww nn ds ws; do
        check "$alias $list opens nothing when nothing is picked" \
            "$(pick "no such" "$alias" "$list" || true)" "|"
    done
done
check "dl --last opens the last daily note" "$(run dl --last)" "|$today"
check "wk --last opens the last weekly note" "$(run wk --last)" \
    "|$(plc weekly)"
check "nt --last opens the last note" "$(run nt --last)" "|$idea"
check "mu --last opens the last murmur note" "$(run mu --last)" \
    "|$(plc murmur --last)"
check "ds --last is ds -o" "$(run ds --last)$(cmd)" "$(run ds -o)$(cmd)"
check "ws --last is ws -o" "$(run ws --last)$(cmd)" "$(run ws -o)$(cmd)"
check "dd --last changes the last daily note" "$(run dd --last)" \
    "<bar><-e><$today>|"
check "ww --last changes the last weekly note" "$(run ww --last)" \
    "<bar><-e><$(plc weekly)>|"
check "nn --last changes the last note" "$(run nn --last)" \
    "<bar><-e><$idea>|"
check "mm --last changes the last murmur note" "$(run mm --last)" \
    "<bar><-e><$(plc murmur --last)>|"
check "ii --last is ii" "$(run ii --last)" "$(run ii)"
check "dt --last is dt" "$(run dt --last)" "$(run dt)"
pick 2020 td -l >/dev/null
check "td -l lists bare names" "$(grep -c '^todo-' "$tmp/rows")" \
    "$(grep -c '' "$tmp/rows")"
pick . rr -n 1 >/dev/null
check "rr -n lists as many" "$(grep -c '' "$tmp/rows")" "1"
for i in $(seq 12); do plc add "many $i" -x many >/dev/null; done
pick . rr -x many >/dev/null
check "rr -x lists over plc's own 10" "$(grep -c '' "$tmp/rows")" "12"
pick . rr -x many --number=2 >/dev/null
check "rr -x takes a number too" "$(grep -c '' "$tmp/rows")" "2"
check "rr opens nothing when nothing is picked" \
    "$(pick "no such" rr || true)" "|"

got=$(run daily --fold)
check "dl --fold lists the notes, opens nothing" "${got: -1}" "|"
check "dl --fold folds into today's note" "${got%|}" \
    "$(plc daily --check | cut -f2)"
check "dl --fold again has nothing to list" "$(run daily --fold)" "|"
got=$(run weekly --fold)
check "wk --fold lists the notes, opens nothing" "${got: -1}" "|"
check "wk --fold again has nothing to list" "$(run weekly --fold)" "|"

where() { run eval "$1 && pwd -P"; }
mkdir -p "$tmp/vault/sub dir"
check "pc goes to the vault" "$(where pc)" "$tmp/vault|"
check "pc goes to a directory in it" "$(where "pc 'sub dir'")" \
    "$tmp/vault/sub dir|"
plc plugin enable "$(command -v plc-ledger)" --as lr >/dev/null
check "lr passes its arguments to the ledger" "$(run lr -h)" \
    "$(plc lr -h)|"

exit "$fail"
