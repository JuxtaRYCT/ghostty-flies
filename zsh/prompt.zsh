# Two-line prompt in plain zsh. Git runs in the background, so the prompt
# appears instantly even in huge repos.
#
#   ~/code/project  main* ⇡1  4s
#   ❯
zmodload zsh/datetime zsh/system
autoload -Uz add-zsh-hook
setopt prompt_subst

typeset -g _prompt_git= _prompt_time= _prompt_start= _prompt_fd= _prompt_dir= _prompt_branch= _prompt_sent=
typeset -gi _prompt_pid=0
typeset -g _prompt_icon=
[[ $TERM_PROGRAM == (ghostty|tmux) ]] && _prompt_icon=$'\ue0a0 '

# Find the repo and branch by reading .git directly, without starting git.
_prompt_find_repo() {
  local dir=$PWD git head
  _prompt_branch=
  until [[ -e $dir/.git ]]; do
    [[ $dir == / || -z $dir ]] && return 1
    dir=${dir:h}
  done
  git=$dir/.git
  if [[ -f $git ]]; then   # worktrees and submodules point elsewhere
    read -r head < $git; git=${head#gitdir: }
    [[ $git == /* ]] || git=$dir/$git
  fi
  read -r head 2>/dev/null < $git/HEAD || return 1
  if [[ $head == 'ref: refs/heads/'* ]]; then _prompt_branch=${head#ref: refs/heads/}; else _prompt_branch=${head[1,7]}; fi
}

# Set the prompt's git text and send the same to the tmux ribbon.
_prompt_git_show() { # changed files, ahead, behind
  local mark=${1:+*} ahead=${2:#0} behind=${3:#0} text=
  if [[ -n $_prompt_branch ]]; then
    text="  %F{magenta}${_prompt_icon}%F{white}${_prompt_branch//\%/%%}"
    text+="${mark:+%F{yellow\}*}${ahead:+ %F{cyan\}⇡$ahead}${behind:+ %F{cyan\}⇣$behind}%f"
  fi
  _prompt_git=$text
  [[ -n $TMUX ]] || return 0
  text=${_prompt_branch//[#[:cntrl:]]/}
  (( $#text > 28 )) && text="${text[1,27]}…"
  text="${text:+git=$text$mark${ahead:+ ⇡$ahead}${behind:+ ⇣$behind}}"
  # The folder is part of the comparison because tmux redraws on every message.
  [[ "$PWD $text" == $_prompt_sent ]] && return 0
  _prompt_sent="$PWD $text"
  print -rn -- $'\e]7;'"$text"$'\a' > $TTY
}

_prompt_git_stop() {
  [[ -n $_prompt_fd ]] || return 0
  zle -F $_prompt_fd
  exec {_prompt_fd}<&-
  _prompt_fd=
  (( _prompt_pid )) && kill $_prompt_pid 2>/dev/null
  _prompt_pid=0
}

# git has answered: headers first, then one line per changed file.
_prompt_git_done() {
  local line changed= ahead=0 behind=0 before=$_prompt_git
  while IFS= read -r -u $1 line; do
    case $line in
      '# branch.ab '*) ahead=${${line#*+}%% *} behind=${line##*-} ;;
      '#'*) ;;
      *) changed=1; break ;;   # one changed file is enough to know
    esac
  done
  _prompt_git_stop
  _prompt_git_show "$changed" $ahead $behind
  [[ $_prompt_git == $before ]] || zle reset-prompt
}

_prompt_preexec() {
  _prompt_start=$EPOCHREALTIME
  # The pane's title says what runs, for bin/keep. A space in front keeps it out of the history, and out of here.
  [[ -n $TMUX && $1 != ' '* ]] && print -rn -- $'\e]2;run='"${${1//[[:cntrl:]]/ }[1,400]}"$'\a' > $TTY
  return 0
}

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

  local old=$_prompt_branch
  _prompt_git_stop
  _prompt_find_repo || { _prompt_dir=$PWD; _prompt_git_show; return 0 }
  # Show the branch right away. Keep the old marks until git answers, unless
  # the folder or branch changed.
  [[ $PWD == $_prompt_dir && $_prompt_branch == $old ]] || _prompt_git_show
  _prompt_dir=$PWD
  exec {_prompt_fd}< <(exec git --no-optional-locks status --porcelain=v2 --branch 2>/dev/null)
  _prompt_pid=${sysparams[procsubstpid]:-0}
  zle -F $_prompt_fd _prompt_git_done
}

# Update the ribbon during "cd somewhere && something slow" too.
_prompt_chpwd() { [[ -n $TMUX ]] && { _prompt_find_repo; _prompt_dir=$PWD; _prompt_git_show }; return 0 }

add-zsh-hook preexec _prompt_preexec
add-zsh-hook precmd _prompt_precmd
add-zsh-hook chpwd _prompt_chpwd

PROMPT=$'\n'
[[ -n $SSH_CONNECTION ]] && PROMPT+='%F{cyan}%n@%m%f '
PROMPT+='%B%F{blue}%~%f%b${_prompt_git}${_prompt_time}'
PROMPT+=$'\n%(?.%F{magenta}.%F{red})❯%f '
