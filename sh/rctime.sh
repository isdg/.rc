#!/usr/bin/env bash
# rctime [runs]: how long a new login shell takes to start, as the banner
# counts it: the median of 15 runs, then where the time goes by file and the
# slowest steps. Tracing slows a shell down, so compare the parts with each
# other and only the median with another day's.
set -euo pipefail

runs="${1:-15}"
if [[ $# -gt 1 || ! "$runs" =~ ^[1-9][0-9]*$ ]]; then
    echo "usage: rctime [runs]" >&2
    exit 2
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for ((i = 0; i < runs; i++)); do
    zsh -lic 'print -r -- "rctime $_banner_ms"' < /dev/null 2>/dev/null |
        sed -n 's/^rctime \([0-9][0-9]*\)$/\1/p'
done | sort -n > "$tmp/times"
if [ ! -s "$tmp/times" ]; then
    echo "rctime: the shell reports no startup time" >&2
    exit 1
fi
awk '{ t[NR] = $1 }
    END { printf "%d ms  median of %d, %d to %d\n",
        t[int((NR + 1) / 2)], NR, t[1], t[NR] }' "$tmp/times"

# zsh stamps a command once its arguments are expanded, so the time up to the
# next stamp is the command plus the next one's expansion: both are shown.
trace() {
    zsh -fc 'zmodload zsh/datetime; print -r -- "$EPOCHREALTIME"'
    PS4='+%D{%s.%6.}|%x|%I|' zsh -lixc ': rctime-end' \
        2>&1 > /dev/null < /dev/null
}

parts() {
    LC_ALL=C awk -F'|' -v home="$HOME/" '
        NR == 1 { last = $1; file = "(zsh itself)"; next }
        done || !/^\++[0-9]+\.[0-9]+\|[^|]*\|[0-9]+\|/ { next }
        {
            now = $1; sub(/^\++/, "", now)
            # x=$(f) prints after the lines of f, with an older stamp
            if (now < last) now = last
            ms = (now - last) * 1000
            total += ms; files[file] += ms
            prev = line; last = now; file = $2
            if (index(file, home) == 1)
                file = "~/" substr(file, length(home) + 1)
            cmd = $0; sub(/^[^|]*\|[^|]*\|[^|]*\|/, "", cmd)
            gsub(/[^ -{}~]/, "?", cmd)
            line = file ":" $3 "  " substr(cmd, 1, 40)
            if ($4 == ": rctime-end") { done = 1; line = "the end" }
            if (prev != "") printf "line %.1f %s|%s\n", ms, prev, line
        }
        END {
            for (file in files) printf "file %.1f %s\n", files[file], file
            printf "total %.1f\n", total
        }'
}

# The median of five traces, whole, so its parts add up to its total.
for i in 1 2 3 4 5; do
    trace | parts > "$tmp/trace.$i"
    echo "$(sed -n 's/^total //p' "$tmp/trace.$i") $tmp/trace.$i"
done | sort -n > "$tmp/totals"
read -r total median < <(sed -n 3p "$tmp/totals")

# top <kind> <count>
top() {
    sed -n "s/^$1 //p" "$median" | LC_ALL=C sort -rn | sed -n "1,$2p" |
        LC_ALL=C awk '{
            ms = $1; sub(/^[^ ]* /, "")
            sub(/\|/, "\n         then ")
            printf "%7.1f  %s\n", ms, $0
        }'
}
printf '\nby file, of %s ms traced\n' "$total"
top file 10
printf '\nslowest steps, each with the line it ran up to\n'
top line 10
