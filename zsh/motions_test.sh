#!/usr/bin/env bash
# Types the Alt motions of rc.d/17-vimode.zsh and their Russian twins into an
# interactive zsh under zsh/zpty, and checks where each leaves the cursor.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

LC_ALL="$(locale -a | grep -i -E '^(en_US|C)\.utf-?8$' | sed -n 1p)"
export LC_ALL HOME="$tmp" ZDOTDIR="$tmp"

# The Alt keys, the text with | for the cursor, and the text wanted after it.
cat > "$tmp/cases" <<'EOF'
< a\nb|c |a\nbc
> a|b\nc ab\nc|
{ a\n\nb\nc| a\n|\nb\nc
{ a\n\n|b a\n|\nb
{ a\n\n\x20|b a\n|\n\x20b
{ a\n\n|\nb |a\n\n\nb
{{ a\n\n|b |a\n\nb
{ a\n\t\nb| a\n|\t\nb
{ | |
} a|\nb\n\nc a\nb\n|\nc
} a|\n\nb a\n|\nb
} a\n|\nb a\n\nb|
} a\n| a\n|
Б a\nb|c |a\nbc
Ю a|b\nc ab\nc|
Х a\n\nb| a\n|\nb
Ъ a|\n\nb a\n|\nb
< ab|c |abc
> a|bc abc|
< a|\nb |a\nb
> a\n|b a\nb|
< |abc oldest|
<< |abc |oldest
<> |abc abc|
Б |abc oldest|
EOF

cat > "$ZDOTDIR/.zshrc" <<EOF
source "$repo/zsh/rc.d/01-options.zsh"
source "$repo/zsh/rc.d/17-vimode.zsh"
source "$repo/zsh/rc.d/24-russian.zsh"
PS1='> '
print -s oldest
print -s newest
load-text() {
    local text="\$(<"$tmp/text")"
    LBUFFER=\${text%%'|'*} RBUFFER=\${text#*'|'}
}
dump-text() {
    print -r -- "\$LBUFFER|\$RBUFFER" > "$tmp/new"
    zle end-of-history
    BUFFER=
    mv "$tmp/new" "$tmp/got"
}
zle -N load-text
zle -N dump-text
bindkey -M viins '^T' load-text
bindkey -M viins '^G' dump-text
bindkey -M viins '^L' > "$tmp/startup"
EOF

cat > "$tmp/drive.zsh" <<'EOF'
zmodload zsh/zpty zsh/datetime
tmp=$1
zpty -b sh 'zsh -i'

wait_for() {
    local out deadline=$(( EPOCHREALTIME + 10 ))
    while (( EPOCHREALTIME < deadline )); do
        [[ -f $1 ]] && return 0
        sleep 0.02
        while zpty -rt sh out 2>/dev/null; do :; done
    done
    return 1
}

wait_for $tmp/startup
while read -r key text want; do
    rm -f $tmp/got
    print -r -- "${(g::)text}" > $tmp/text
    zpty -wn sh $'\C-t\e'${(pj:\e:)${(s::)key}}$'\C-g'
    got=nothing
    wait_for $tmp/got && got=$(<$tmp/got)
    if [[ $got == "${(g::)want}" ]]; then
        print -r -- "ok   Alt-$key in $text"
    else
        print -r -- "FAIL Alt-$key in $text: want $want, got ${(q+)got}"
    fi
done < $tmp/cases
zpty -d sh
EOF

out="$(zsh -f "$tmp/drive.zsh" "$tmp")"
case "$(cat "$tmp/startup")" in
    *clear-screen) out+=$'\nok   Ctrl-L clears the screen' ;;
    *) out+=$'\nFAIL Ctrl-L does not clear the screen' ;;
esac
echo "$out"
fails="$(grep -c '^FAIL' <<<"$out" || true)"
[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
