#!/bin/zsh
# One at a time with the box. `busy.sh take NAME` waits (up to 30 minutes) until it is free and takes it, `busy.sh free NAME` gives it back, `busy.sh` says who has it.
L="${0:A:h}/.busy"; N=${2:-someone}
case "$1" in
take) for i in {1..900}; do mkdir "$L" 2>/dev/null && { echo "$N $(date '+%F %T')" > "$L/who"; exit 0; }; [ "$(cut -d' ' -f1 "$L/who" 2>/dev/null)" = "$N" ] && exit 0; perl -e 'select(undef,undef,undef,2)'; done; echo "still taken by $(cat "$L/who")"; exit 1 ;;
free) [ "$(cut -d' ' -f1 "$L/who" 2>/dev/null)" = "$N" ] && rm -rf "$L"; exit 0 ;;
*) [ -d "$L" ] && cat "$L/who" || echo free ;;
esac
