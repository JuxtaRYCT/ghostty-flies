# Animations for cmd+K and clear. Turn off with RICE_ANIMATE=0 in ~/.zshrc.
# They also rest while easy mode is on (bin/easy).
#
# In Ghostty the graphics card draws them (ghostty/shaders/clear.glsl): we set
# the cursor color to a code, wait, then really clear. In tmux splits and other
# terminals the shader can't be used, so a simpler text version runs instead.
zmodload zsh/zselect
: ${RICE_ANIMATE:=1}
typeset -gi _rice_wipe_time=35 _rice_glide_time=27   # hundredths of a second
typeset -ga _glow
_rice_still() { (( ! RICE_ANIMATE )) || [[ -e ~/.local/state/rice/easy.conf ]] }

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

# Can the shader draw this? Only when this pane fills a Ghostty window.
_rice_gpu() {
  [[ -n $TMUX ]] || { [[ $TERM_PROGRAM == ghostty ]]; return; }
  local info=$(tmux display-message -p -t "$TMUX_PANE" '#{client_termname} #{||:#{==:#{window_panes},1},#{window_zoomed_flag}}' 2>/dev/null)
  [[ $info == 'xterm-ghostty 1' ]]
}
_rice_signal() { printf '\e]12;#ff%02x%02x\a' $1 $2 > $TTY } # animation, cursor row

# Sets REPLY to what moves the screen up by $1 rows, with the cursor on its text.
# New lines at the very bottom do it, because every terminal then keeps the rows
# that leave at the top in its scrollback.
_rice_lift() {
  REPLY=
  (( $1 > 0 )) && REPLY=$'\e7\e['"$LINES;1H${(pl:$1::\n:)}"$'\e8\e['"$1A"
}

_rice_below() { (( $1 <= LINES )) && print -rn -- $'\e7\e['"$1;1H"$'\e[J\e8' > $TTY } # empties row $1 and below

# cmd+K: the prompt glides to the top. What was above it is still there: scroll up.
_rice_glide() {
  emulate -L zsh
  (( $+functions[_hover_stop] )) && _hover_stop
  _scr_layout || { zle clear-screen; return }
  local REPLY
  local -i dist=$(( _scr_arrow - _scr_above - 1 ))
  if _rice_still; then
    _rice_lift $dist
    print -rn -- "$REPLY" > $TTY
    _rice_below $(( _scr_below - (dist > 0 ? dist : 0) ))
    return
  fi
  if (( dist > 0 && _scr_above == 2 && _scr_row == _scr_arrow && _scr_row < 255 )) && _rice_gpu; then
    {
      _rice_signal 72 $_scr_row
      zselect -t $_rice_glide_time
    } always {
      _rice_lift $dist
      print -rn -- $'\e[?2026h'"$REPLY"$'\e]112\a\e[?2026l' > $TTY
    }
  else
    _rice_glide_text $dist
  fi
}

_rice_glide_text() { # rows to move
  emulate -L zsh
  local -i dist=$1 frames i pos=0 to step k r fade below=$_scr_below
  local -F left; local out REPLY
  (( dist < 0 )) && dist=0
  frames=$(( 9 + (dist < 32 ? dist / 4 : 8) ))
  _glow_build
  print -rn -- $'\e[?25l' > $TTY
  for (( i = 1; i <= frames; i++ )); do
    left=$(( 1.0 - 1.0 * i / frames ))
    to=$(( dist - dist * left * left * left )); (( i == frames )) && to=$dist
    step=$(( to - pos )) pos=$to
    _rice_lift $step
    out=$'\e[?2026h'"$REPLY"$'\e7'
    fade=$(( 5.0 * i * i / (frames * frames) ))
    for k in {1..4}; do
      r=$(( below - pos + k - 1 ))
      (( r <= LINES )) && out+=$'\e['"$r;1H${_glow[k + fade]}"$'\e[K'
    done
    print -rn -- "$out"$'\e8\e[?2026l' > $TTY
    zselect -t 1
  done
  _rice_below $(( below - pos ))
  print -rn -- $'\e[?25h' > $TTY
}
zle -N _rice_glide
for _rice_map in emacs viins vicmd; do
  bindkey -M $_rice_map '\e[107;9u' _rice_glide            # cmd+K, sent by Ghostty
  [[ -n $TMUX ]] && bindkey -M $_rice_map '\ek' _rice_glide # how tmux passes it on
done
unset _rice_map

# clear: the cursor grows into a line and wipes the screen from left to right.
_rice_row() { # sets REPLY to the cursor's row; the terminal must be in raw mode
  emulate -L zsh; setopt extended_glob
  local k buf=; local -a match mbegin mend
  REPLY=0
  print -rn -- $'\e[6n' > $TTY
  while read -s -t 0.3 -k 1 k; do
    buf+=$k
    if [[ $k == R && $buf == (#b)(*)$'\e['([0-9]##)';'[0-9]##R ]]; then
      [[ -n $match[1] ]] && print -rz -- "$match[1]"   # give back keys typed early
      REPLY=$match[2]
      return 0
    fi
  done
  return 1
}

_rice_wipe_text() {
  emulate -L zsh
  local -i frames=18 tail=14 i k x last=1 r from
  local -F p; local out bar; local -a fade
  for (( k = 1; k <= tail; k++ )); do   # background colors, faint to pink
    fade+=($'\e['"48;2;$(( 11 + 130 * k * k / (tail * tail) ));$(( 16 + 55 * k * k / (tail * tail) ));$(( 32 + 85 * k * k / (tail * tail) ))m ")
  done
  print -rn -- $'\e[?25l\e[?7l' > $TTY
  for (( i = 1; i <= frames; i++ )); do
    p=$(( 1.0 * i / frames )); p=$(( p * p * (3 - 2 * p) ))
    x=$(( 1 + (COLUMNS + tail) * p )); from=$(( x - tail ))
    bar=$'\e[0m'
    if (( from > last )); then bar+="${(l:$(( from - last )):: :)}"; else from=$last; fi
    bar+="${(j::)fade[tail - (x - from) + 1,tail]}"$'\e[0;1;35m┃\e[0m'
    out=$'\e[?2026h'
    for (( r = 1; r <= LINES; r++ )); do out+=$'\e['"$r;${last}H$bar"; done
    print -rn -- "$out"$'\e[?2026l' > $TTY
    last=$(( x - tail > 1 ? x - tail : 1 ))
    zselect -t 1
  done
  print -rn -- $'\e[?7h\e[?25h' > $TTY
}

_rice_wipe() {
  emulate -L zsh
  local saved rows= blank= REPLY=0; local -i i
  saved=$(stty -g < $TTY 2>/dev/null) || { command clear; return; }
  {
    if _rice_gpu; then
      stty -echo -icanon min 1 time 0 < $TTY; _rice_row
    fi
    # Back to normal input right away, only without echo. Keys typed during the
    # animation then wait quietly for the next prompt.
    stty $saved -echo < $TTY
    if (( REPLY > 0 && REPLY < 255 )); then
      _rice_signal 64 $REPLY
      zselect -t $_rice_wipe_time
    else
      # This version paints over the text, so put it back for the history before clearing.
      # Row by row, because tmux would keep the painted screen too if it was emptied at once.
      [[ -n $TMUX ]] && rows=$(tmux capture-pane -p -e -t "$TMUX_PANE" 2>/dev/null)
      for (( i = LINES; i && $#rows; i-- )); do blank+=$'\e['"$i;1H"$'\e[2K'; done
      _rice_wipe_text
    fi
  } always {
    print -rn -- $'\e[?2026h\e[0m'"$blank"$'\e[H'"$rows"$'\e[0m'"$(command clear)"$'\e]112\a\e[?2026l' > $TTY
    stty $saved < $TTY
  }
}
function clear {
  if [[ -t 0 && -t 1 && $# -eq 0 ]] && ! _rice_still; then _rice_wipe; else command clear "$@"; fi
}
