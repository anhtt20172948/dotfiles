#!/usr/bin/env bash
cur="${1:-$(tmux display-message -p "#W")}"

printf "󰆍 Rename '%s' to: " "$cur"
# bash 3 (stock macOS) rejects a fractional read timeout.
esc_wait=0.01
((BASH_VERSINFO[0] < 4)) && esc_wait=1
input=""
while IFS= read -r -s -n 1 ch; do
    case "$ch" in
        $'\e')
            # A bare Esc cancels. An arrow or function key sends more bytes
            # (ESC [ … final, ESC O x); read up to its final byte and no
            # further, so a name typed straight after it is kept.
            IFS= read -r -s -n 1 -t "$esc_wait" next || { echo; exit 0; }
            case $next in
                '[')
                    while IFS= read -r -s -n 1 -t "$esc_wait" next; do
                        case $next in [a-zA-Z~@]) break ;; esac
                    done
                    ;;
                O) IFS= read -r -s -n 1 -t "$esc_wait" next ;;
            esac
            ;;
        $'\n'|$'\r'|'')
            echo
            break
            ;;
        $'\177'|$'\b')
            # Only emit the erase sequence when there is something to erase,
            # otherwise repeated backspace chewed through the prompt text.
            if [[ -n "$input" ]]; then
                input="${input%?}"
                printf "\b \b"
            fi
            ;;
        $'\004')
            echo
            exit 0
            ;;
        *)
            input="$input$ch"
            printf "%s" "$ch"
            ;;
    esac
done

[ -n "$input" ] && tmux rename-window -- "$input"
