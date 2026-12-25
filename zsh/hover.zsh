# Mouse support for lists. After ls, ll, la, lt, gs or gb (tab.zsh adds Tab lists):
#   hover         a sheet under the prompt describes the item
#   click         puts the name after what you've typed (cd, git add, ...)
#   double-click  on a folder goes into it and lists it
# The mouse is only watched while a list is waiting at the prompt. Scrolling or
# dragging gives it straight back, so scrolling and selecting work as usual.
zmodload zsh/datetime zsh/system
zmodload -F zsh/stat b:zstat
autoload -Uz add-zle-hook-widget add-zsh-hook

typeset -ga _hov_row _hov_from _hov_to _hov_col _hov_kind _hov_path _hov_raw _hov_name _hov_lines
typeset -gA _hov_cache
typeset -gi _hov_armed=0 _hov_last=0 _hov_on=0 _hov_total=0 _hov_width=0 _hov_top=0
typeset -gi _hov_item=0 _hov_sheet=0 _hov_px=0 _hov_py=0 _hov_clicked=0 _hov_fresh=0
typeset -gi _hov_above=0   # items up to this one are in the list above the prompt, the rest in a Tab list
typeset -gF _hov_when=0
typeset -g _hov_buffer= _hov_title=
typeset -gi _hov_height=8

# ---- Reading a list ----
_hover_run() { # style, command...
  local style=$1 out code arg whole= tree=; local -a bases files; shift
  # Which folders is this a list of? _hover_place needs to know.
  [[ -n ${(M)@:#(--tree|-T*|-[^-]*T*)} ]] && tree=1
  [[ -n ${(M)@:#(--list-dirs|--directory|-d*|-[^-]*d*)} ]] && whole=1
  for arg in "${(@)@[2,-1]:#-*}"; do
    if [[ -d $arg && -z $whole ]]; then bases+=("${arg:a}"); elif [[ -e $arg || -L $arg ]]; then files+=("${arg%/}"); fi
  done
  (( $#bases + $#files )) || bases=("$PWD")
  out=$(COLUMNS=$COLUMNS "$@"; print -n "x$?")
  code=${out##*x} out=${out%x*}
  print -rn -- "$out"
  [[ -t 0 && -t 1 ]] && _hover_parse $style "$out"
  return $code
}

# eza's links point at what a symlink leads to. Clicking must give the symlink
# itself, so work out the path from the name and the folder being listed.
_hover_place() { # name on screen, linked path, column; sets REPLY, empty when unsure
  local name=$1 b i; local -a found
  case $name in \'*\'|\"*\") name=${name[2,-2]} ;; esac
  REPLY=
  if [[ -n $tree ]]; then
    for (( i = $#_hov_path; i > 0; i-- )); do
      (( tree_col[i] < $3 )) && { REPLY=$_hov_path[i]/$name; break; }
    done
    tree_col+=($3)
    (( i )) || REPLY=$2
  elif (( ${files[(Ie)$name]} )); then REPLY=${name:a}
  else
    for b in "${(@)bases}"; do [[ -e $b/$name || -L $b/$name ]] && found+=("${b%/}/$name"); done
    REPLY=$found[1]
    if (( $#found > 1 )); then
      for b in "${(@)found}"; do [[ ${b:A} == "${2:A}" ]] && { REPLY=$b; break; }; done
    fi
  fi
  [[ -e $REPLY || -L $REPLY ]] && return
  # Names with unusual characters are shown escaped, so use the link for those.
  REPLY=; [[ $name == *\\* || $name == "${2:t}" ]] && REPLY=$2
  return 0
}

_hover_add() { # row, column (from 0), width, style, kind, path, raw, name
  local -i r=$(( $1 + $2 / COLUMNS )) c=$(( $2 % COLUMNS + 1 ))
  _hov_row+=($r) _hov_col+=($c) _hov_kind+=("$5") _hov_path+=("$6") _hov_raw+=("$7"$'\e[0m') _hov_name+=("$8")
  if [[ $4 == grid ]]; then
    _hov_from+=($(( c > 2 ? c - 2 : 1 ))) _hov_to+=($(( c + $3 )))
  else
    _hov_from+=(1) _hov_to+=($COLUMNS)
  fi
}

_hover_parse() { # style, text, and "add" to keep the items already there
  emulate -L zsh; setopt extended_glob
  local style=$1 line part text sgr raw url name plain link=']8;;' color=$'\e''\[[0-9;]#m'
  local REPLY; local -a lines parts match mbegin mend tree_col
  local -i row=0 col start
  [[ -n $3 ]] || _hov_row=() _hov_from=() _hov_to=() _hov_col=() _hov_kind=() _hov_path=() _hov_raw=() _hov_name=() _hov_cache=()
  lines=("${(@f)2}")
  [[ -z $lines[-1] ]] && lines[-1]=()
  (( $#lines > LINES )) && lines=("${(@)lines[-LINES,-1]}")

  for line in "${(@)lines}"; do
    (( ++row )); col=0
    case $style in
      grid|rows)
        parts=("${(@ps:\e:)line}") sgr= url=
        col=${(m)#parts[1]}
        for part in "${(@)parts[2,-1]}"; do
          case $part in
            ']8;;'?*) url=${part#"$link"} start=$col raw=$sgr name=''; continue ;;
            ']8;;')
              if [[ $url == file://* ]]; then
                url=/${${url#file://}#*/}
                url=${${url//\\/\\\\}//(#b)\%([0-9A-Fa-f][0-9A-Fa-f])/\\x$match[1]}
                _hover_place "$name" "${(g::)url}" $start
                [[ -n $REPLY ]] && _hover_add $row $start $(( col - start )) $style file "$REPLY" "$raw" "$name"
              fi
              url=''; continue ;;
            '['*)
              text=${part#*m}
              if [[ ${part%%m*} == (\[|\[0) ]]; then sgr=; else sgr+=$'\e'"${part%%m*}m"; fi
              [[ -n $url ]] && raw+=$'\e'$part ;;
            *) text=${part#\\}; [[ -n $url ]] && raw+=$text ;;
          esac
          (( col += ${(m)#text} ))
          [[ -n $url ]] && name+=$text
        done ;;
      git)
        plain=${line//$'\e'\[[0-9;]#m/}
        [[ $line == (#b)[^$'\e']#(${~color})* ]] && sgr=$match[1] || sgr=
        if [[ $plain == $'\t'* ]]; then
          plain=${plain#$'\t'} name=$plain
          [[ $plain == (#b)((new file|modified|deleted|renamed|copied|typechange|both modified|both added|both deleted|added by us|added by them|deleted by us|deleted by them):[[:space:]]##)(*) ]] && name=$match[3]
          name=${name##* -> }
          start=$(( 8 + ${(m)#plain} - ${(m)#name} ))
          [[ -e $name || -L $name ]] || name=${name% \(*\)}
          _hover_add $row $start ${(m)#name} rows git "${name:a}" "$sgr$name" "$name"
          col=$(( start + ${(m)#name} ))
        else
          col=${(m)#plain}
        fi ;;
      branches)
        plain=${line//$'\e'\[[0-9;]#m/}
        [[ $line == (#b)[^$'\e']#(${~color})* ]] && sgr=$match[1] || sgr=
        [[ $plain == (#b)[*+\ ]' '([^\ \(]##)* ]] && _hover_add $row 2 ${(m)#match[1]} rows branch "${match[1]#remotes/}" "$sgr$match[1]" "$match[1]"
        col=${(m)#plain} ;;
    esac
    [[ -z $3 ]] && (( col > COLUMNS )) && (( row += (col - 1) / COLUMNS ))
  done
  [[ -n $3 ]] && return 0
  _hov_total=$row _hov_above=$#_hov_path
  (( _hov_armed = $#_hov_path > 0 ))
}

# ---- Describing an item ----
_hover_ago() {
  local -i s=$(( EPOCHSECONDS - $1 ))
  if (( s < 60 )); then REPLY="just now"
  elif (( s < 3600 )); then REPLY="$(( s / 60 )) min ago"
  elif (( s < 86400 )); then REPLY="$(( s / 3600 )) h ago"
  elif (( s < 86400 * 60 )); then REPLY="$(( s / 86400 )) days ago"
  else strftime -s REPLY '%d %b %Y' $1; fi
}
_hover_size() {
  local -F n=$1; local u
  for u in B KB MB GB TB; do (( n < 1000 )) && break; (( n /= 1000 )); done
  if [[ $u == B || $n -ge 100 ]]; then REPLY="${$(( n ))%.*} $u"; else printf -v REPLY '%.1f %s' $n $u; fi
}

_hover_folder() {
  emulate -L zsh; setopt extended_glob
  local d=$1 f e REPLY out kind=
  local -a dirs files hidden newest sizes top names; local -A count st
  local -i total=0 n i w used=0 shown=0
  local -a hue=(35 34 36 33 32 90)
  [[ -r $d && -x $d ]] || { _hov_lines=($'\e[33mNo permission to look inside.'); return }
  dirs=($d/*(DN-/)) files=($d/*(DN^-/)) hidden=($d/.*(DN)) newest=($d/*(DNom[1]))
  if (( $#dirs + $#files == 0 )); then _hov_lines=($'\e[90mEmpty folder.'); return; fi

  local s1=s s2=s; (( $#dirs == 1 )) && s1=; (( $#files == 1 )) && s2=
  out=$'\e[1;37m'"$#dirs"$'\e[0;37m '"folder$s1"$'   \e[1;37m'"$#files"$'\e[0;37m '"file$s2"
  (( $#hidden )) && out+=$'\e[90m   '"$#hidden hidden"
  if (( $#files && $#files <= 3000 )) && zstat -L -A sizes +size -- $files 2>/dev/null; then
    for n in $sizes; do (( total += n )); done
    _hover_size $total; out+=$'\e[90m   '"$REPLY in files"
  fi
  _hov_lines=("$out")

  for f in $files[1,3000]; do
    e=${(L)${f:t}:e}
    [[ $e == [a-z0-9_+-]## && $#e -le 10 ]] || e=other
    count[$e]=$(( ${count[$e]:-0} + 1 ))
  done
  if (( $#count )); then
    for e in ${(k)count}; do top+=("$count[$e] $e"); done
    top=(${(nO)top}); n=$(( ${#files} > 3000 ? 3000 : ${#files} ))
    local bar= legend=
    for (( i = 1; i <= 5 && i <= $#top; i++ )); do
      w=$(( 44 * ${top[i]%% *} / n )); (( w )) || w=1
      bar+=$'\e['"$hue[i]m${(l:$w::━:)}"
      legend+=$'\e['"$hue[i]m● "$'\e[37m'"$top[i]   "
      (( used += w, shown += ${top[i]%% *} ))
    done
    (( n > shown )) && { bar+=$'\e[90m━━'; legend+=$'\e[90m'"+$(( n - shown )) more"; }
    _hov_lines+=("$bar" "$legend")
  fi

  names=("${(@)^dirs:t}/" "${(@)files:t}"); (( $#dirs )) || names=("${(@)files:t}")
  _hov_lines+=($'\e[90minside  \e[37m'"${(j:  :)${(@V)names[1,12]}}")

  zstat -L -H st -- $newest[1] 2>/dev/null && { _hover_ago $st[mtime]; out=$'\e[90mnewest  \e[37m'"${(V)newest[1]:t}"$'\e[90m  '"$REPLY"; } || out=
  [[ -e $d/package.json ]] && kind="Node project"
  [[ -e $d/pyproject.toml || -e $d/requirements.txt ]] && kind="Python project"
  [[ -e $d/Cargo.toml ]] && kind="Rust project"
  [[ -e $d/go.mod ]] && kind="Go project"
  [[ -e $d/build.gradle || -e $d/build.gradle.kts || -e $d/settings.gradle.kts ]] && kind="Android / Gradle project"
  [[ -n $d/*.xcodeproj(#qNY1) || -e $d/Package.swift ]] && kind="Xcode / Swift project"
  [[ -n $kind ]] && out+=$'   \e[35m'"$kind"
  if [[ -f $d/.git/HEAD ]] && read -r e < $d/.git/HEAD; then out+=$'   \e[36m'"git ${(V)${e#ref: refs/heads/}[1,30]}"; fi
  _hov_lines+=("$out")
}

_hover_file() {
  emulate -L zsh; setopt extended_glob
  local f=$1 REPLY head= info line; local -A st; local -a lines
  if ! zstat -H st -- $f 2>/dev/null; then
    [[ -L $f ]] && _hov_lines=($'\e[33mBroken link.') || _hov_lines=($'\e[33mDeleted or moved.'); return
  fi
  _hover_size $st[size]; info=$'\e[1;37m'"$REPLY"
  _hover_ago $st[mtime]; info+=$'\e[0;90m   changed '"$REPLY"
  [[ -x $f ]] && info+=$'   \e[32mcan be run'
  if [[ ! -f $f ]]; then _hov_lines=("$info" $'\e[90mSpecial file.'); return; fi
  if [[ ! -r $f ]]; then _hov_lines=("$info" $'\e[33mNo permission to read it.'); return; fi
  if (( st[size] && ! st[blocks] )); then _hov_lines=("$info" $'\e[90mIn the cloud, not downloaded.'); return; fi
  case ${(L)f:t} in
    .env*|*.pem|*.key|*.p12|*.keystore|*.jks|id_rsa*|id_ed25519*|id_ecdsa*|.netrc|.npmrc|*credential*|*secret*)
      _hov_lines=("$info" $'\e[33mMay hold secrets, so its contents stay hidden.'); return ;;
    *.(png|jpg|jpeg|gif|webp|heic|tiff|bmp|icns|psd))
      line=$(sips -g pixelWidth -g pixelHeight -- $f 2>/dev/null | awk '/pixel/ {printf "%s%s", s, $2; s = " × "}')
      _hov_lines=("$info" $'\e[35mImage\e[37m  '"$line"); return ;;
  esac
  sysread -s 4096 head < $f 2>/dev/null
  if [[ -z $head ]]; then _hov_lines=($'\e[90mEmpty file.'); return; fi
  if [[ $head == *$'\0'* ]]; then
    line=$(file -b -- $f 2>/dev/null); _hov_lines=("$info" $'\e[37m'"${(V)line}"); return
  fi
  (( st[size] < 2000000 )) && { line=${$(wc -l < $f)// /}; info+=$'\e[90m   '"$line line${${line:#1}:+s}"; line=; }
  lines=("${(@f)head}"); lines=("${(@)lines[1,5]}")
  if [[ ${(F)lines} == *[^[:print:][:space:]]* ]]; then
    lines=("${(@V)lines}")
  else
    lines=("${(@f)$(print -rl -- "${(@)lines}" | bat --color=always --style=plain --paging=never --tabs=2 --theme=ansi --file-name="${f:t}" 2>/dev/null)}")
  fi
  _hov_lines=("$info" "${(@)lines[1,5]}")
}

_hover_change() { # what changed in a file, or the file itself when it's new
  emulate -L zsh
  local f=$1 line; local -a diff
  [[ -d $f ]] && { _hover_folder $f; return }
  diff=("${(@f)$(git diff HEAD --no-ext-diff --no-color -U0 -- $f 2>/dev/null | command sed -n '/^[+-]/{/^+++/d;/^---/d;p;}')}")
  [[ -n $diff[1] ]] || { _hover_file $f; return }
  local -a added=(${(M)diff:#+*}) removed=(${(M)diff:#-*})
  _hov_lines=($'\e[32m+'"$#added"$'  \e[31m-'"$#removed"$'\e[90m  lines')
  for line in "${(@)diff[1,5]}"; do
    [[ $line == +* ]] && _hov_lines+=($'\e[32m'"${(V)line}") || _hov_lines+=($'\e[31m'"${(V)line}")
  done
}

_hover_branch() {
  local line; _hov_lines=()
  for line in "${(@f)$(git log -5 --no-color --format='%h%x09%s%x09%cr' $1 -- 2>/dev/null)}"; do
    local -a p=("${(@ps:\t:)line}")
    _hov_lines+=($'\e[33m'"$p[1]"$'  \e[37m'"${(V)p[2]}"$'\e[90m  '"$p[3]")
  done
}

_hover_describe() { # fills _hov_title and _hov_lines, remembering earlier answers
  local -i i=$1; local p=$_hov_path[i] icon=$'\uf15b'
  if [[ $_hov_kind[i] == branch ]]; then icon=$'\ue0a0'; elif [[ -d $p ]]; then icon=$'\U000f024b'; fi
  local name=$_hov_name[i]; [[ $_hov_kind[i] == file ]] && name=${p:t}
  _hov_title="$icon  ${(V)name}"
  [[ -L $p ]] && _hov_title+="  →  ${(V)$(readlink -- $p)}"
  if (( ! ${+_hov_cache[$i]} )); then
    case $_hov_kind[i] in
      branch) _hover_branch $p ;;
      git) _hover_change $p ;;
      *) if [[ -d $p ]]; then _hover_folder $p; else _hover_file $p; fi ;;
    esac
    _hov_cache[$i]=${(pj:\0:)_hov_lines}
  fi
  _hov_lines=("${(@ps:\0:)_hov_cache[$i]}")
}

# ---- Drawing ----
_hover_paint() { # item, on or off
  local -i r=$(( ($1 > _hov_above ? _scr_below - 1 : _hov_top) + _hov_row[$1] ))
  (( $1 && r >= 1 && r <= LINES )) || return 0
  local text=$_hov_raw[$1]
  [[ $2 == on ]] && text=$'\e[0;1;30;45m'"${(V)_hov_name[$1]}"$'\e[0m'
  print -rn -- $'\e7\e[?7l\e['"$r;$_hov_col[$1]H$text"$'\e[?7h\e8' > $TTY
}

_hover_hide() {
  (( _hov_sheet )) || return 0
  print -rn -- $'\e7\e['"$_hov_sheet;1H"$'\e[J\e8' > $TTY
  _hov_sheet=0
}

_hover_show() {
  local -i i=$1 width=$(( COLUMNS > 104 ? 100 : COLUMNS - 4 )) r k fill
  local out line
  _hover_describe $i
  r=$(( _scr_below + _tab_rows )); fill=$(( width - ${(m)#_hov_title} - 5 )); (( fill < 0 )) && fill=0
  out=$'\e[?2026h\e7\e[?25l\e[?7l\e['"$r;1H"$'\e[J  \e[90m╭─ \e[1;35m'"$_hov_title "$'\e[0;90m'"${(l:$fill::─:)}"$'\e['"$(( width + 2 ))G╮"$'\e[K'
  for line in "${(@)_hov_lines[1,6]}"; do
    out+=$'\e['"$(( ++r ));1H"$'  \e[90m│\e[0m '"$line"$'\e[0;90m\e['"$(( width + 2 ))G│"$'\e[K'
  done
  out+=$'\e['"$(( ++r ));1H  ╰${(l:$(( width - 2 ))::─:)}╯"$'\e[0m\e[?7h\e8\e[?25h\e[?2026l'
  print -rn -- "$out" > $TTY
  _hov_sheet=$(( _scr_below + _tab_rows )) _hov_buffer=$BUFFER
}

_hover_scroll() { # move everything up to free rows under the prompt
  print -rn -- $'\e['"$LINES;1H${(pl:$1::\n:)}"$'\e['"$(( _scr_row - $1 ));${_scr_col}H" > $TTY
}

_hover_at() { # column, row, and "again" after making room
  local -i x=$1 y=$2 i hit=0 need
  _scr_layout || return
  _hov_top=$(( _scr_arrow - _scr_above - 1 - _hov_total ))
  for (( i = 1; i <= $#_hov_row; i++ )); do
    (( (i > _hov_above ? _scr_below - 1 : _hov_top) + _hov_row[i] == y && x >= _hov_from[i] && x <= _hov_to[i] )) && { hit=$i; break; }
  done
  if (( ! hit )); then
    # Between two names the sheet stays. Outside the list it goes away.
    if (( _hov_item && (y <= _hov_top || y > _hov_top + _hov_total) && (y < _scr_below || y >= _scr_below + _tab_rows) )); then
      _hover_paint $_hov_item off; _hover_hide; _hov_item=0
    fi
    return
  fi
  (( hit == _hov_item && _hov_sheet )) && return

  if (( LINES >= 18 )); then
    need=$(( _scr_below + _tab_rows + _hov_height - 1 - LINES ))
    if (( need > 0 )) && [[ -z $3 ]]; then
      # Not enough room below: scroll once, then look again under the pointer.
      _hover_paint $_hov_item off; _hov_item=0
      _hover_scroll $need
      _hover_at $x $y again
      return
    fi
  fi
  _hover_paint $_hov_item off
  _hov_item=$hit
  _hover_paint $hit on
  (( LINES >= 18 )) && _hover_show $hit
}

# ---- Clicking ----
_hover_click() {
  emulate -L zsh; setopt extended_glob
  local -i i=$_hov_item; (( i )) || return
  (( i > _hov_above )) && { _tab_click $i; return; }
  (( _tab_on )) && _tab_close
  local p=$_hov_path[i] kind=$_hov_kind[i] rel word
  if [[ $kind == branch ]]; then rel=$p
  elif [[ $p == $PWD ]]; then rel=.
  elif [[ $PWD != / && $p == $PWD/* ]]; then rel=${p#$PWD/}
  else rel=$p; fi
  [[ $rel == -* ]] && rel=./$rel
  word=${(q-)rel}

  if (( i == _hov_clicked && _hov_fresh && EPOCHREALTIME - _hov_when < 0.45 )) && [[ $kind != branch && -d $p ]]; then
    BUFFER="cd $word && ls" CURSOR=$#BUFFER POSTDISPLAY=
    zle accept-line
    return
  fi
  _hov_when=$EPOCHREALTIME _hov_clicked=$i _hov_fresh=0
  _hover_hide

  if [[ -z ${BUFFER// /} ]]; then
    _hov_fresh=1
    if [[ $kind == branch ]]; then BUFFER="git checkout $word" CURSOR=$#BUFFER
    elif [[ -d $p ]]; then BUFFER="cd $word" CURSOR=$#BUFFER
    else BUFFER=" $word" CURSOR=0; fi     # cursor in front, ready for a command
  elif [[ $BUFFER == [[:space:]]#(cd|z)([[:space:]]*|) ]]; then
    [[ -d $p ]] && BUFFER="cd $word" CURSOR=$#BUFFER       # cd takes one folder, so swap it
  elif [[ $kind == branch && $BUFFER == (#b)(git (checkout|switch|merge|rebase))([[:space:]]*|) ]]; then
    BUFFER="$match[1] $word" CURSOR=$#BUFFER
  else
    [[ $LBUFFER == *[[:space:]=/:] ]] || LBUFFER+=' '
    LBUFFER+=$word
  fi
  POSTDISPLAY= _hov_buffer=$BUFFER
  (( $+functions[_zsh_highlight] )) && _zsh_highlight
  zle -R
}

# ---- Mouse events and switching on and off ----
_hover_mouse() {
  local k seq=; local -a e; local -i b
  while read -t 0.2 -k 1 k; do seq+=$k; [[ $k == [Mm] ]] && break; done
  (( _hov_on )) || return 0
  (( COLUMNS == _hov_width )) || { _hover_stop; return 0; }
  e=("${(@s:;:)seq%[Mm]}")
  [[ $#e -eq 3 && $e[1]$e[2]$e[3] == <-> ]] || return 0
  b=$(( e[1] & ~28 ))   # ignore shift, option and control
  case $b$k in
    35M) (( PENDING )) || _hover_at $e[2] $e[3] ;;   # moving: only the latest matters
    0M) _hov_px=$e[2] _hov_py=$e[3]; _hover_at $e[2] $e[3] ;;
    0m) (( e[2] == _hov_px && e[3] == _hov_py )) && _hover_click ;;
    32M|64M|65M) _hover_stop ;;                       # dragging or scrolling
  esac
  return 0
}
_hover_legacy() { local k; read -t 0.2 -k 3 k; } # swallow old-style mouse reports

_hover_stop() {
  (( _tab_on )) && _tab_close
  (( _hov_on )) || return 0
  _hover_paint $_hov_item off; _hover_hide
  _hov_on=0 _hov_item=0
  print -rn -- $'\e[?1003l\e[?1006l' > $TTY
}

_hover_init() {
  (( _hov_armed && _hov_last )) || { _hov_armed=0; return 0; }
  _hov_armed=0 _hov_on=1 _hov_item=0 _hov_sheet=0 _hov_clicked=0 _hov_width=$COLUMNS
  # Make room for the sheet now, so the list doesn't jump under the pointer
  # later. Skipped when that would push part of the list off the screen.
  if (( LINES >= 18 && _hov_total + 3 + _hov_height <= LINES )) && _scr_layout; then
    local -i need=$(( _scr_below + _hov_height - 1 - LINES ))
    (( need > 0 )) && _hover_scroll $need
  fi
  print -rn -- $'\e[?1003h\e[?1006h' > $TTY
}
_hover_finish() {
  (( _hov_on )) || return 0
  _hover_stop
  _scr_where   # wait until the terminal has stopped sending mouse reports
  return 0
}
_hover_redraw() { # typing hides the sheet and the Tab list
  (( _hov_sheet || _tab_on )) && [[ $BUFFER != "$_hov_buffer" ]] || return 0
  if (( _tab_on )); then _tab_close; else _hover_hide; fi
}
_hover_preexec() { # only trust positions when the list is the last thing printed
  local -a last=(${=1##*[;|&$'\n']})
  _hov_armed=0 _hov_last=0
  [[ $last[1] == (ls|ll|la|lt|gs|gb) ]] && _hov_last=1
  return 0
}
_hover_precmd() { # ctrl+C skips the normal ending, so tidy up here
  (( _hov_on )) || return 0
  print -rn -- $'\e[?1003l\e[?1006l\e[J' > $TTY
  (( _tab_keys )) && KEYTIMEOUT=$_tab_timeout
  _hov_on=0 _hov_sheet=0 _hov_item=0 _tab_on=0 _tab_rows=0 _tab_keys=0
}
_hover_exit() { (( _hov_on )) && print -rn -- $'\e[?1003l\e[?1006l' > $TTY; return 0 }

# fzf uses the mouse itself, so hand it over while fzf is open.
function fzf {
  (( _hov_on )) && print -rn -- $'\e[?1003l\e[?1006l' > /dev/tty
  command fzf "$@"; local code=$?
  (( _hov_on )) && print -rn -- $'\e[?1003h\e[?1006h' > /dev/tty
  return $code
}

zle -N _hover_mouse; zle -N _hover_legacy
for _hov_map in emacs viins vicmd; do
  bindkey -M $_hov_map '\e[<' _hover_mouse
  bindkey -M $_hov_map '\e[M' _hover_legacy
done
unset _hov_map
add-zle-hook-widget line-init _hover_init
add-zle-hook-widget line-finish _hover_finish
add-zle-hook-widget line-pre-redraw _hover_redraw
add-zsh-hook preexec _hover_preexec
add-zsh-hook precmd _hover_precmd
add-zsh-hook zshexit _hover_exit
