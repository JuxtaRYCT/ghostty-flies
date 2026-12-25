# Tab lists with previews. When a command wants a file, folder, branch or changed
# file, Tab shows the choices under the prompt:
#   hover, click     a sheet describes the item, a click puts it in the command
#   double-click     cd goes into the folder, other commands list what's inside
#   tab, shift+tab   step through the list (arrows work too once you've started)
#   /  enter  esc    look inside the folder, keep the choice, go back
# Everything else (options, commands, variables) still uses zsh's own completion.
typeset -gi _tab_on=0 _tab_rows=0 _tab_sel=0 _tab_height=1 _tab_keys=0 _tab_timeout=40
typeset -g _tab_before= _tab_after= _tab_lead= _tab_dir= _tab_typed= _tab_what= _tab_cmd= _tab_sub= _tab_orig= _tab_keymap=main
typeset -ga _tab_names _tab_marks _tab_text
typeset -g _tab_native=expand-or-complete
(( $+functions[fzf-completion] )) && _tab_native=fzf-completion

# What each command takes. "second" means its first argument isn't a file.
typeset -gA _tab_kinds
() {
  local c
  for c in cd z pushd rmdir mkdir; do _tab_kinds[$c]=folders; done
  for c in ls ll la lt eza tree du cat bat less more head tail wc file stat open code cursor subl \
    vim nvim vi nano micro cp mv rm ln touch source . diff cmp sort uniq cut tar zip unzip gzip gunzip \
    python python3 node bun deno ruby perl bash sh zsh swift rsync scp sips ffmpeg ffprobe shasum md5 trash
  do _tab_kinds[$c]=files; done
  for c in grep rg sed awk jq chmod chown; do _tab_kinds[$c]=second; done
}

# ---- Working out what to list ----
_tab_look() { # reads the command line; fails when zsh's own completion should run
  emulate -L zsh; setopt extended_glob
  local word= bare plain base= dir; local -a words rest; local -i i
  [[ $RBUFFER == (|[[:space:]]*) && $LBUFFER == *[^[:space:]]* && $LBUFFER != *$'\n'* ]] || return 1
  words=("${(@z)LBUFFER}")
  if [[ $LBUFFER != *[[:space:]] || $words[-1] == *[[:space:]] ]]; then word=$words[-1]; words[-1]=(); fi

  # Leave variables, patterns, options and unfinished quotes to zsh.
  bare=${word//\\?/}; bare=${bare//\'[^\']#\'/}; bare=${bare//\"[^\"\$\`]#\"/}
  [[ $bare == *[\$\`\*\?\[\]\{\}\(\)\<\>\|\;\&\"\'\=\\]* || $word == -* ]] && return 1
  [[ $word == \~* && $word != \~/* ]] && return 1

  # Keep only the last command on the line, without sudo and such.
  i=${words[(I)(\||\|\||\&\&|\;|\&|\|\&|\(|\{|!|do|then|else|time|sudo|command|noglob)]}
  words=("${(@)words[i+1,-1]}")
  while [[ $words[1] == [A-Za-z_][A-Za-z0-9_]#=* ]]; do shift words; done
  (( $#words )) || return 1
  [[ -n $aliases[$words[1]] ]] && words=(${(z)aliases[$words[1]]} "${(@)words[2,-1]}")
  case $words[1] in   # shortcuts that are functions (see rice.zsh)
    gb) words=(git branch "${(@)words[2,-1]}") ;;
    gs) words=(git status "${(@)words[2,-1]}") ;;
  esac
  _tab_cmd=$words[1] _tab_sub=
  rest=("${(@)words[2,-1]:#-*}")

  if [[ $words[-1] == [0-9\&]#(\<|\>|\>\>) ]]; then _tab_what=files
  elif [[ $_tab_cmd == git ]]; then
    _tab_sub=$rest[1]
    case $_tab_sub in
      add|stage|restore|diff|status) _tab_what=changes ;;
      checkout|switch|merge|rebase|branch)
        (( ${words[(I)(-b|-B|-c|-C)]} )) && return 1
        _tab_what=branches; (( ${words[(I)--]} )) && _tab_what=changes ;;
      rm|mv) _tab_what=files ;;
      *) return 1 ;;
    esac
    [[ $_tab_what == changes && " $words " == *' '(--staged|--cached)' '* ]] && _tab_sub=staged
  else
    _tab_what=$_tab_kinds[$_tab_cmd]
    [[ $_tab_what == second ]] && { (( $#rest )) && _tab_what=files || return 1; }
    [[ -n $_tab_what ]] || return 1
  fi

  _tab_before=${LBUFFER%"$word"} _tab_after=$RBUFFER _tab_lead= _tab_dir=
  plain=${(Q)word}
  if [[ $_tab_what == (files|folders) ]]; then
    [[ $word == \~/* ]] && { _tab_lead='~/' base=$HOME/ plain=${plain#\~/}; }
    _tab_typed=${plain##*/}; dir=${plain%"$_tab_typed"}
    _tab_dir=$base$dir; [[ -n $dir ]] && _tab_lead+=${(q)dir}
  else
    _tab_typed=$plain
  fi
  return 0
}

_tab_find() { # fills _tab_names; small letters also match capitals
  emulate -L zsh; setopt extended_glob
  local pat="(#l)${(b)_tab_typed}*" line name; local -A seen
  _tab_names=() _tab_marks=()
  case $_tab_what in
    folders) _tab_names=("$_tab_dir"${~pat}(N-/)); _tab_names=("${(@)_tab_names:t}") ;;
    files) _tab_names=("$_tab_dir"${~pat}(N)); _tab_names=("${(@)_tab_names:t}") ;;
    changes)
      local -a list=(ls-files -z -t -d -m)
      [[ $_tab_sub == (add|stage|status) ]] && list+=(-o --exclude-standard)
      [[ $_tab_sub == staged ]] && list=(diff --cached --name-only --relative -z --line-prefix='C ')
      for line in "${(@0)$(git $list 2>/dev/null)}"; do
        name=${line#? }
        [[ -n $name && -z $seen[x$name] && $name == ${~pat} ]] || continue
        seen[x$name]=1 _tab_names+=("$name") _tab_marks+=("${line[1]}")
      done ;;
    branches)
      for line in "${(@f)$(git for-each-ref --sort=-committerdate --format='%(refname)' refs/heads refs/remotes 2>/dev/null)}"; do
        case $line in
          refs/heads/*) name=${line#refs/heads/} line=$name ;;
          */HEAD|'') continue ;;
          *) line=${line#refs/remotes/} name=$line
             [[ $_tab_sub == branch ]] && continue
             [[ $_tab_sub == (checkout|switch) ]] && name=${line#*/} ;;
        esac
        [[ -z $seen[x$name] && $name == ${~pat} ]] || continue
        seen[x$name]=1 _tab_names+=("$name") _tab_marks+=("$line")
      done ;;
  esac
  (( $#_tab_names ))
}

# ---- Drawing the list ----
_tab_build() { # most rows allowed; fills _tab_text and adds the items for hovering
  emulate -L zsh; setopt extended_glob
  local -i max=$1 i shown total=$#_tab_names keep_total=$_hov_total
  local name color sign
  _tab_text=()
  if [[ $_tab_what == (files|folders) ]]; then
    _tab_text=("${(@f)$(builtin cd -q -- "${_tab_dir:-.}" && COLUMNS=$COLUMNS command eza -d --grid --across --hyperlink \
      --color=always --icons=always --no-quotes --group-directories-first -- "${(@)_tab_names[1,1000]}" 2>/dev/null)}")
    [[ -n $_tab_text[1] ]] || return 1
    (( $#_tab_text > max )) && _tab_text=("${(@)_tab_text[1,max-1]}")
    local tree=; local -a files bases=("${${_tab_dir:-.}:a}")
    _hover_parse grid "${(F)_tab_text}" add
    _hov_total=$keep_total
  else
    for (( i = 1; i <= total && i <= (total > max ? max - 1 : max); i++ )); do
      name=$_tab_names[i]
      if [[ $_tab_what == branches ]]; then
        color=$'\e[35m' sign=$'\ue0a0'
        _hover_add $i 4 ${(m)#name} rows branch "$_tab_marks[i]" "$color${(V)name}" "$name"
      else
        case $_tab_marks[i] in
          \?) color=$'\e[32m' sign=+ ;;
          R) color=$'\e[31m' sign=- ;;
          *) color=$'\e[33m' sign='~' ;;
        esac
        _hover_add $i 4 ${(m)#name} rows git "$PWD/$name" "$color${(V)name}" "$name"
      fi
      _tab_text+=("  $color$sign ${(V)name}"$'\e[0m')
    done
  fi
  shown=$(( $#_hov_path - _hov_above ))
  (( shown )) || return 1
  (( total > shown )) && _tab_text+=($'\e[90m  '"+$(( total - shown )) more, keep typing to narrow it down"$'\e[0m')
  _tab_rows=$#_tab_text
}

_tab_draw() { # makes room, then prints the list under the command line
  local -i need sheet=$(( LINES >= 18 ? _hov_height : 0 )) r
  local line out
  need=$(( _scr_below + _tab_rows + sheet - 1 - LINES ))
  if (( need > 0 )); then
    _hover_scroll $need
    (( _scr_row -= need, _scr_arrow -= need, _scr_below -= need ))
  fi
  r=$_scr_below out=$'\e[?2026h\e7\e[?7l\e['"$r;1H"$'\e[J'
  for line in "${(@)_tab_text}"; do out+=$'\e['"$r;1H$line"$'\e[0m'; (( r++ )); done
  print -rn -- "$out"$'\e[?7h\e8\e[?2026l' > $TTY
  _hov_sheet=0
}

_tab_open() {
  local REPLY; local -i max
  if (( _hov_on )); then
    _hover_paint $_hov_item off; _hover_hide
  else
    _hov_row=() _hov_from=() _hov_to=() _hov_col=() _hov_kind=() _hov_path=() _hov_raw=() _hov_name=() _hov_cache=()
    _hov_above=0 _hov_total=0
  fi
  _hov_item=0
  _scr_layout || return 1
  _tab_height=$(( _scr_below - _scr_arrow ))
  max=$(( LINES - _scr_above - _tab_height - (LINES >= 18 ? _hov_height : 0) ))
  (( LINES >= 18 && max > LINES / 2 )) && max=$(( LINES / 2 ))
  (( max >= 2 )) && _tab_build $max || { _tab_forget; return 1; }
  _tab_on=1 _tab_sel=0 _hov_clicked=0 _hov_buffer=$BUFFER _hov_width=$COLUMNS
  _tab_draw
  (( _hov_on )) || { _hov_on=1; print -rn -- $'\e[?1003h\e[?1006h' > $TTY; }
}

_tab_forget() { # drop the list's items, keeping those of an ls above
  local -i i n=$_hov_above
  for (( i = n + 1; i <= $#_hov_path; i++ )); do unset "_hov_cache[$i]"; done
  _hov_row=("${(@)_hov_row[1,n]}") _hov_from=("${(@)_hov_from[1,n]}") _hov_to=("${(@)_hov_to[1,n]}")
  _hov_col=("${(@)_hov_col[1,n]}") _hov_kind=("${(@)_hov_kind[1,n]}") _hov_path=("${(@)_hov_path[1,n]}")
  _hov_raw=("${(@)_hov_raw[1,n]}") _hov_name=("${(@)_hov_name[1,n]}")
  _tab_rows=0
}

_tab_close() {
  (( _tab_on )) || return 0
  (( _hov_item && _hov_item <= _hov_above )) && _hover_paint $_hov_item off
  print -rn -- $'\e7\e['"$_scr_below;1H"$'\e[J\e8' > $TTY
  _tab_on=0 _tab_sel=0 _hov_item=0 _hov_sheet=0
  _tab_forget
  (( _tab_keys )) && { zle -K $_tab_keymap; _tab_keys=0 KEYTIMEOUT=$_tab_timeout; }
  (( _hov_above )) || { _hov_on=0; print -rn -- $'\e[?1003l\e[?1006l' > $TTY; }
  return 0
}

# ---- Putting a choice in the command ----
_tab_write() { # text for the current word
  BUFFER=$_tab_before$1$_tab_after CURSOR=$(( $#_tab_before + $#1 )) POSTDISPLAY=
  (( $+functions[_zsh_highlight] )) && _zsh_highlight
  _hov_buffer=$BUFFER
}
_tab_word() { # name, folder or not; sets REPLY
  REPLY=$_tab_lead${(q)1}
  [[ -z $_tab_lead && $1 == -* ]] && REPLY=./$REPLY
  [[ -n $2 ]] && REPLY+=/
  return 0
}
_tab_put() { # item
  local REPLY name=$_hov_name[$1] folder=
  if [[ $_tab_what == (files|folders) ]]; then
    name=${_hov_path[$1]:t}
    [[ -d $_hov_path[$1] ]] && folder=1
  fi
  _tab_word "$name" $folder
  _tab_write "$REPLY"
  _scr_rows "xx$BUFFER"
  if (( REPLY + 1 != _tab_height )); then   # the command now wraps differently
    print -rn -- $'\e7\e['"$_scr_below;1H"$'\e[J\e8' > $TTY
    zle -R
    _scr_layout && { _tab_height=$(( _scr_below - _scr_arrow )); _tab_draw; }
  else
    zle -R
  fi
}

# ---- Keys ----
_tab() {
  if (( _tab_on )); then _tab_select $(( _tab_sel ? _tab_sel + 1 : _hov_above + 1 )); return; fi
  if (( ! $+commands[eza] )) || ! _tab_look || ! _tab_find; then zle $_tab_native; return; fi
  local REPLY common=$_tab_names[1] name
  _tab_orig=$LBUFFER
  if (( $#_tab_names == 1 )); then
    if [[ $_tab_what == (files|folders) && -d $_tab_dir$common ]]; then
      _tab_word "$common" 1
    else
      _tab_word "$common"; [[ -n $RBUFFER ]] || REPLY+=' '
    fi
    _tab_write "$REPLY"
    return
  fi
  # Fill in as much as all choices share.
  for name in "${(@)_tab_names[2,-1]}"; do
    while [[ $name != "$common"* ]]; do common=${common[1,-2]}; done
    (( $#common > $#_tab_typed )) || break
  done
  if (( $#common > $#_tab_typed )); then _tab_word "$common"; _tab_write "$REPLY"; else POSTDISPLAY=; fi
  zle -R
  _tab_open || zle $_tab_native
}
_tab_back() {
  if (( _tab_on )); then _tab_select $(( _tab_sel ? _tab_sel - 1 : $#_hov_path )); else zle reverse-menu-complete; fi
}
_tab_select() { # item
  local -i i=$1
  (( i > $#_hov_path )) && i=$(( _hov_above + 1 ))
  (( i <= _hov_above )) && i=$#_hov_path
  _hover_paint $_hov_item off
  _tab_sel=$i _hov_item=$i
  _tab_put $i
  _hover_paint $i on
  (( LINES >= 18 )) && _hover_show $i
  (( _tab_keys )) && return
  if [[ -z $_tab_ready ]]; then   # made on first use, so it includes everyone's keys
    typeset -g _tab_ready=1
    bindkey -N _rice_tab $KEYMAP
    bindkey -M _rice_tab '^M' _tab_keep '^J' _tab_keep '\e' _tab_undo '^G' _tab_undo '/' _tab_into \
      '\e[A' _tab_up '\eOA' _tab_up '\e[B' _tab_down '\eOB' _tab_down \
      '\e[C' _tab '\eOC' _tab '\e[D' _tab_back '\eOD' _tab_back
  fi
  # A short timeout makes the escape key respond at once.
  _tab_keymap=$KEYMAP _tab_keys=1 _tab_timeout=${KEYTIMEOUT:-40} KEYTIMEOUT=5
  zle -K _rice_tab
}
_tab_vertical() { # -1 or 1: the nearest item in the next row
  local -i i best=0 gap least=9999 row=$(( _hov_row[_tab_sel] + $1 ))
  for (( i = _hov_above + 1; i <= $#_hov_row; i++ )); do
    (( _hov_row[i] == row )) || continue
    gap=$(( _hov_col[i] - _hov_col[_tab_sel] )); (( gap < 0 )) && gap=$(( -gap ))
    (( gap < least )) && best=$i least=$gap
  done
  (( best )) && _tab_select $best
  return 0
}
_tab_up() { _tab_vertical -1 }
_tab_down() { _tab_vertical 1 }
_tab_keep() { _tab_close }
_tab_undo() { _tab_close; BUFFER=$_tab_orig$_tab_after CURSOR=$#_tab_orig }
_tab_into() { # list what's inside the chosen folder
  if [[ $LBUFFER == */ ]]; then _tab_close; _tab; else zle self-insert; fi
}

_tab_click() { # item
  local -i i=$1 again=0
  (( i == _hov_clicked && EPOCHREALTIME - _hov_when < 0.45 )) && again=1
  _hov_when=$EPOCHREALTIME _hov_clicked=$i
  if (( again )) && [[ $_tab_what == (files|folders) && -d $_hov_path[i] ]]; then
    if [[ $_tab_cmd == (cd|z|pushd) ]]; then
      _tab_close; BUFFER+=' && ls' CURSOR=$#BUFFER; zle accept-line
    else
      _tab_into
    fi
    return
  fi
  _hover_hide
  _tab_sel=$i
  _tab_put $i
}

() {
  local w m
  for w in _tab _tab_back _tab_up _tab_down _tab_keep _tab_undo _tab_into; do zle -N $w; done
  for m in emacs viins; do bindkey -M $m '^I' _tab '\e[Z' _tab_back; done
}
