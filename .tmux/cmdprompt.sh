#!/usr/bin/env bash
# One-line tmux command prompt. Enter runs, Esc / Ctrl-C / Ctrl-D cancel.
# Up/Down (or Ctrl-p/Ctrl-n) navigate history, persisted in ~/.tmux_cmd_history.
bind 'set keyseq-timeout 25' 2>/dev/null
bind '"\e": "\C-a\C-k\C-d"'  2>/dev/null

HISTFILE=~/.tmux_cmd_history
HISTSIZE=1000
HISTCONTROL=ignoredups
history -r "$HISTFILE" 2>/dev/null

read -e -p ": " c || exit 0
if [ -n "$c" ]; then
  # append only the typed command (history -w would also save the script's own lines)
  [ "$c" != "$(tail -n1 "$HISTFILE" 2>/dev/null)" ] && printf '%s\n' "$c" >> "$HISTFILE"
  set -- "$1" $c
  client=$1; shift
  case "$1" in
    new|new-session)
      # attaching inside the popup is useless: create detached, then switch the real client
      id=$(tmux "$@" -d -P -F '#{session_id}') && tmux switch-client -c "$client" -t "$id"
      ;;
    *) tmux "$@" ;;
  esac
fi
