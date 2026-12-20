PS1='$(__animabot_status=$?; printf "\033]133;AnimaBotPrompt=%s:%s\007" "$(printf "%s" "$PWD" | base64 | tr -d "\n")" "$__animabot_status")'; PS2=''
