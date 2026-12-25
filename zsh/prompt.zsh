# Two-line prompt in plain zsh. Git runs in the background, so the prompt
# appears instantly even in huge repos.
#
#   ~/code/project  main* ⇡1  4s
#   ❯
zmodload zsh/datetime
autoload -Uz add-zsh-hook
setopt prompt_subst

typeset -g _prompt_git= _prompt_time= _prompt_start= _prompt_fd= _prompt_dir=
typeset -g _prompt_icon=
[[ $TERM_PROGRAM == (ghostty|tmux) ]] && _prompt_icon=$'\ue0a0 '

# Runs in a background process and prints one line of prompt text.
_prompt_git_query() {
  local line branch oid dirty ahead behind
  command git --no-optional-locks status --porcelain=v2 --branch 2>/dev/null |
    while IFS= read -r line; do
      case $line in
        '# branch.oid '*) oid=${line#'# branch.oid '} ;;
        '# branch.head '*) branch=${line#'# branch.head '} ;;
        '# branch.ab '*) ahead=${${line#*+}%% *} behind=${line##*-} ;;
        '#'*) ;;
        *) dirty=1; break ;;
      esac
    done
  if [[ -n $branch ]]; then
    [[ $branch == '(detached)' ]] && branch=${oid[1,7]}
    line="  %F{magenta}${_prompt_icon}%F{white}${branch//\%/%%}"
    [[ -n $dirty ]] && line+='%F{yellow}*'
    (( ahead )) && line+=" %F{cyan}⇡$ahead"
    (( behind )) && line+=" %F{cyan}⇣$behind"
    print -r -- "$line%f"
  fi
}

_prompt_git_stop() {
  [[ -n $_prompt_fd ]] || return
  zle -F $_prompt_fd
  exec {_prompt_fd}<&-
  _prompt_fd=
}

_prompt_git_done() {
  local info
  IFS= read -r -u $1 info
  _prompt_git_stop
  if [[ $info != $_prompt_git ]]; then
    _prompt_git=$info
    zle reset-prompt
  fi
}

_prompt_preexec() { _prompt_start=$EPOCHREALTIME }

_prompt_precmd() {
  _prompt_time=
  if [[ -n $_prompt_start ]]; then
    local -i s=$(( EPOCHREALTIME - _prompt_start ))
    if (( s >= 3600 )); then _prompt_time="  %F{8}$((s / 3600))h $((s % 3600 / 60))m%f"
    elif (( s >= 60 )); then _prompt_time="  %F{8}$((s / 60))m $((s % 60))s%f"
    elif (( s >= 2 )); then _prompt_time="  %F{8}${s}s%f"
    fi
    _prompt_start=
  fi

  # Keep the old git text until the new one arrives, unless the folder changed.
  [[ $PWD == $_prompt_dir ]] || _prompt_git=
  _prompt_dir=$PWD
  _prompt_git_stop
  exec {_prompt_fd}< <(_prompt_git_query)
  zle -F $_prompt_fd _prompt_git_done
}

add-zsh-hook preexec _prompt_preexec
add-zsh-hook precmd _prompt_precmd

PROMPT=$'\n'
[[ -n $SSH_CONNECTION ]] && PROMPT+='%F{cyan}%n@%m%f '
PROMPT+='%B%F{blue}%~%f%b${_prompt_git}${_prompt_time}'
PROMPT+=$'\n%(?.%F{magenta}.%F{red})❯%f '
