# Helpers that tell the hover and animation code where things are on screen.
typeset -gi _scr_row=0 _scr_col=0 _scr_arrow=0 _scr_above=0 _scr_below=0

# Ask the terminal for the cursor position. Keys typed meanwhile are put back.
_scr_where() {
  emulate -L zsh; setopt extended_glob
  local k buf= early=
  local -a match mbegin mend
  _scr_row=0
  print -rn -- $'\e[6n' > $TTY
  while read -t 0.3 -k 1 k; do
    buf+=$k
    if [[ $k == R && $buf == (#b)(*)$'\e['([0-9]##)';'([0-9]##)R ]]; then
      early=$match[1] _scr_row=$match[2] _scr_col=$match[3]
      break
    fi
  done
  early=${early//$'\e[<'[0-9;]##[Mm]/}   # drop mouse reports, keep real keys
  [[ -n $early ]] && zle -U -- "$early"
  (( _scr_row > 0 ))
}

# Rows a piece of text takes before its last column, counting wrapped lines.
_scr_rows() {
  local -a parts=("${(@f)1}"); local part; REPLY=0
  for part in "${(@)parts[1,-2]}"; do (( REPLY += ${(m)#part} ? (${(m)#part} - 1) / COLUMNS + 1 : 1 )); done
  (( REPLY += ${(m)#parts[-1]} / COLUMNS )) || true
}

# Sets _scr_arrow (row of the ❯), _scr_above (prompt rows over it) and
# _scr_below (first free row under what you're typing).
_scr_layout() {
  emulate -L zsh; setopt extended_glob prompt_subst
  local REPLY p
  _scr_where || return 1
  _scr_rows "xx$LBUFFER"; _scr_arrow=$(( _scr_row - REPLY ))
  _scr_rows "xx$BUFFER"; _scr_below=$(( _scr_arrow + REPLY + 1 ))
  p=${(%%)${(e)PROMPT}}
  _scr_rows "${p//$'\e'\[[0-9;:]#m/}"; _scr_above=$REPLY
}
