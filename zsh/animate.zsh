# Animations for cmd+K and clear. Turn off with RICE_ANIMATE=0 in ~/.zshrc.
zmodload zsh/zselect
: ${RICE_ANIMATE:=1}
typeset -ga _glow

# Build a pink-to-blue line in four strengths, bright to faint.
_glow_build() {
  local -i seg=48 i k w at next r g b
  local -a strength=(100 50 22 8) pink=(255 111 181) violet=(176 132 240) blue=(110 168 255) base=(11 16 32)
  local -F t; local line
  _glow=()
  for k in {1..4}; do
    line= at=0
    for (( i = 0; i < seg; i++ )); do
      next=$(( COLUMNS * (i + 1) / seg )); w=$(( next - at )); at=$next
      (( w )) || continue
      t=$(( 2.0 * i / (seg - 1) ))
      if (( t < 1 )); then
        r=$(( pink[1] + (violet[1] - pink[1]) * t )) g=$(( pink[2] + (violet[2] - pink[2]) * t )) b=$(( pink[3] + (violet[3] - pink[3]) * t ))
      else
        r=$(( violet[1] + (blue[1] - violet[1]) * (t - 1) )) g=$(( violet[2] + (blue[2] - violet[2]) * (t - 1) )) b=$(( violet[3] + (blue[3] - violet[3]) * (t - 1) ))
      fi
      r=$(( base[1] + (r - base[1]) * strength[k] / 100 )) g=$(( base[2] + (g - base[2]) * strength[k] / 100 )) b=$(( base[3] + (b - base[3]) * strength[k] / 100 ))
      line+=$'\e['"38;2;$r;$g;${b}m${(l:$w::▀:)}"
    done
    _glow+=("$line"$'\e[0m')
  done
}

# cmd+K: the prompt glides to the top with a glowing tail, then history clears.
_rice_glide() {
  emulate -L zsh
  (( $+functions[_hover_stop] )) && _hover_stop
  if (( ! RICE_ANIMATE )) || ! _scr_layout; then
    print -rn -- $'\e[3J' > $TTY; zle clear-screen; return
  fi
  local -i dist=$(( _scr_arrow - _scr_above - 1 )) frames i pos=0 to step k r fade below=$_scr_below
  local -F left; local out
  (( dist < 0 )) && dist=0
  frames=$(( 9 + (dist < 32 ? dist / 4 : 8) ))
  _glow_build
  print -rn -- $'\e[?25l' > $TTY
  for (( i = 1; i <= frames; i++ )); do
    left=$(( 1.0 - 1.0 * i / frames ))
    to=$(( dist - dist * left * left * left )); (( i == frames )) && to=$dist
    step=$(( to - pos )) pos=$to
    out=$'\e[?2026h'
    (( step > 0 )) && out+=$'\e['"${step}S"$'\e['"${step}A"
    out+=$'\e7'
    fade=$(( 5.0 * i * i / (frames * frames) ))
    for k in {1..4}; do
      r=$(( below - pos + k - 1 ))
      (( r <= LINES )) && out+=$'\e['"$r;1H${_glow[k + fade]}"$'\e[K'
    done
    print -rn -- "$out"$'\e8\e[?2026l' > $TTY
    zselect -t 1
  done
  r=$(( below - pos ))
  out=; (( r <= LINES )) && out=$'\e7\e['"$r;1H"$'\e[J\e8'
  print -rn -- "$out"$'\e[3J\e[?25h' > $TTY
}
zle -N _rice_glide
for _rice_map in emacs viins vicmd; do
  bindkey -M $_rice_map '\e[107;9u' _rice_glide            # cmd+K, sent by Ghostty
  [[ -n $TMUX ]] && bindkey -M $_rice_map '\ek' _rice_glide # how tmux passes it on
done
unset _rice_map

# clear: a wave of light rises from the bottom and wipes the screen.
_rice_wave() {
  emulate -L zsh
  local -i frames=16 i k y r; local -F p; local out
  _glow_build
  print -rn -- $'\e[?25l'
  for (( i = 1; i <= frames; i++ )); do
    p=$(( 1.0 * i / frames )); p=$(( p * p * (3 - 2 * p) ))
    y=$(( LINES + 1 - (LINES + 4) * p ))
    out=$'\e[?2026h'
    for k in {1..4}; do
      r=$(( y + k - 1 ))
      (( r >= 1 && r <= LINES )) && out+=$'\e['"$r;1H${_glow[k]}"$'\e[K'
    done
    r=$(( y + 4 )); (( r < 1 )) && r=1
    (( r <= LINES )) && out+=$'\e['"$r;1H"$'\e[J'
    print -rn -- "$out"$'\e[?2026l'
    zselect -t 1
  done
  print -rn -- $'\e[?25h'
}
function clear {
  [[ -t 1 && $# -eq 0 && $RICE_ANIMATE -ne 0 ]] && _rice_wave
  command clear "$@"
}
