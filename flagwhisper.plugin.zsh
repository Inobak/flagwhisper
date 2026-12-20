# flagwhisper — live, in-line description of the option or command under the cursor,
# read from the local man pages. Pure zsh, no dependency, no network.
# Inspired by Shellock (https://github.com/ibehnam/shellock, MIT).
#
#   source /path/to/flagwhisper/flagwhisper.plugin.zsh
#
# Settings (set them before sourcing):
#   FW_STYLE=color|plain   color: colored, below the line (default) | plain: zle message line
#   FW_LANG=xx             interface language (default: from $LANG, else en)
#   FW_HELP=1              no man page? parse `cmd --help` (RUNS the command; off by default)
#   FW_DEBUG=1             log to $FW_CACHE/debug.log
#   FW_QUIET=1            never say "no man page" (errors and suggestions stay)
#   FW_MAXLIST=n           at most n suggestions (default: as many as the screen can show)
#   FW_KEYS=0              leave Tab and Down alone (no selection in the list)
#   FW_SYNC=1              build caches synchronously (no background learning)
#   FW_CACHE=dir           cache directory (default ~/.cache/flagwhisper)
#   FW_C_FLAG FW_C_CMD FW_C_ARROW FW_C_DESC FW_C_WARN FW_C_ERR FW_C_SEL FW_C_MATCH   colors (color style)
#   FW_ICON_ERR FW_ICON_WARN FW_ICON_SEL FW_ARROW                  symbols / emoji
# Commands: flagwhisper-clear · flagwhisper-lang xx · flagwhisper-debug "cmd -x" <index>

typeset -gA FWS FWPKG FWK FWE FWL FWC FWN FWOK FWPEND FWFD _FW_U
typeset -ga _FW_RK _FW_RD _FW_RI
typeset -gA _FW_ORIG
typeset -g _FW_TIMEOUT _FW_KW _FW_KEY _FW_HAS _FW_TAIL _FW_PENDING _FW_NODOC _FW_PL _FW_FIT
typeset -g _FW_FL _FW_G _FW_NA _FW_WANT _FW_IN _FW_MAX=20 _FW_RT=0
typeset -g _FW_PAGE _FW_WS=1 _FW_APPEND _FW_ONE _FW_SEL=0 _FW_TOP=1 _FW_SELLN=0 _FW_MSG _FW_DELEG=0 _FW_HIST _FW_FIND _FW_AT=0 _FW_OK _FW_BY
: ${FW_CACHE:=${XDG_CACHE_HOME:-$HOME/.cache}/flagwhisper}
: ${FW_HELP:=0}
: ${FW_DEBUG:=0}
: ${FW_QUIET:=0}   # 1: never say "no man page" (errors and suggestions stay)
: ${FW_STYLE:=color}   # color | plain
: ${FW_KEYS:=1}    # 0: no selection with Tab / Down
# directory of this file (works when sourced by oh-my-zsh, zinit, antidote or by hand)
0=${${ZERO:-${0:#$ZSH_ARGZERO}}:-${(%):-%N}}
_FW_DIR=${${(%):-%x}:A:h}
[[ -r $_FW_DIR/flagwhisper.awk ]] || _FW_DIR=${0:A:h}

flagwhisper-clear() { rm -rf -- $FW_CACHE; FWPKG=(); FWS=(); FWK=(); FWE=(); FWL=(); FWC=(); FWN=(); FWOK=(); }

# `timeout` is GNU coreutils (gtimeout on macOS+brew); without either, run without a limit
if (( $+commands[timeout] )); then _FW_TIMEOUT='timeout 2'
elif (( $+commands[gtimeout] )); then _FW_TIMEOUT='gtimeout 2'
else _FW_TIMEOUT=; fi

# A "page" is a command and its sub-commands, separated by spaces: "git commit",
# "docker compose up". Its cache file uses "+" ("docker+compose+up.tsv"), so that
# `docker compose` never gets mixed up with the program `docker-compose`.
_fw_file() { REPLY=$FW_CACHE/v2/${1// /+}.tsv }

# Beginning of a man page source, whatever its compression
_fw_source() {
  case $1 in
    (*.gz)  gzip -dc -- $1 ;;  (*.zst) zstd -dcq -- $1 ;;
    (*.xz)  xz -dc -- $1 ;;    (*.bz2) bzip2 -dc -- $1 ;;
    (*)     cat -- $1 ;;
  esac 2>/dev/null | head -n 80
}

# Sub-commands documented by the man pages that sit next to the one of $1 -> "cmd:" lines
_fw_build_subs() {
  emulate -L zsh; setopt extended_glob
  local page=$1 m=${1// /-} f n
  f=$(man -w $m 2>/dev/null); f=${f%%$'\n'*}
  [[ $f == /* ]] || return
  local -a files; files=(${f:h}/$m-*.[0-9]*(N))
  (( ${#files} )) || return
  for f in $files; do
    n=${${f:t}%%.[0-9]*}
    print -r -- $'\x1c'${n#$m-}
    _fw_source $f
  done | LC_ALL=C awk -v cmd=$page -f $_FW_DIR/subs.awk \
    | LC_ALL=C awk -F $'\x1f' '{ print "cmd:" $1 FS "Commands" FS $2 FS FS "s" NR }'
}

# Build the cache of one page. Atomic write. Sources, the first ones win:
#   1. its man page   2. the man pages of its sub-commands
#   3. `cmd --help` if FW_HELP=1: when there is no man page, or to complete the list of
#      sub-commands of a program known to have some (docker plugins have no man page)
_fw_build() {
  emulate -L zsh
  local page=$1 m=${1// /-} f t h how own=-
  _fw_file $page; f=$REPLY; t=$f.$$; h=$f.h$$
  mkdir -p -- $FW_CACHE/v2
  MANPAGER=cat PAGER=cat MANWIDTH=150 man $m 2>/dev/null \
    | sed $'s/.\x08//g' | LC_ALL=C awk -f $_FW_DIR/flagwhisper.awk >| $t
  _fw_build_subs $page >> $t
  # what could --help add? everything / the list of sub-commands / nothing
  if [[ ! -s $t ]]; then how='.'
  elif ! grep -qv -e '^_' -e '^cmd:' $t; then how='.'
  elif grep -q '^cmd:' $t; then how='^cmd:'; fi
  if [[ -n $how && $FW_HELP == 1 ]] && (( $+commands[${page%% *}] )); then
    ${=_FW_TIMEOUT} ${=page} --help </dev/null 2>&1 | head -n 400 \
      | LC_ALL=C awk -v help=1 -f $_FW_DIR/flagwhisper.awk \
      | grep -e $how | sed 's/[0-9]*$/h&/' >| $h
    # `systemctl status --help` prints the help of systemctl itself: a page that lists itself
    # among its sub-commands is the one of its parent, and none of them can follow this word
    [[ $page == *' '* ]] && own=cmd:${page##* }
    LC_ALL=C awk -F $'\x1f' -v own="$own" 'NR == FNR { if ($1 == own) p = 1; next } !(p && /^cmd:/)' $h $h >> $t
command rm -f -- $h
  fi
  mv -f -- $t $f
  # built without --help although it would have been useful: redo it once FW_HELP=1 is set
  if [[ -n $how && $FW_HELP != 1 ]]; then : >| $f.nohelp; else command rm -f -- $f.nohelp; fi
}

# Background learning: a detached process builds the cache, zle -F tells us when it is
# ready and we refresh the line. Typing is never blocked.
_fw_spawn() {
  emulate -L zsh
  local fd
  exec {fd}< <(_fw_build $1; print done)
  FWPEND[$1]=$fd; FWFD[$fd]=$1
  zle -F $fd _fw_bg_done
}

_fw_bg_done() {
  emulate -L zsh
  local fd=$1 line page=${FWFD[$1]}
  [[ $FW_DEBUG == 1 ]] && print -r -- "BGDONE fd=$fd page=$page arg2=$2" >>$FW_CACHE/debug.log
  read -r -u $fd line 2>/dev/null
  zle -F $fd
  exec {fd}<&-
  FWFD[$fd]=; FWPEND[$page]=; FWOK[$page]=
  _FW_KEY=
  # a zle -F handler has no BUFFER/CURSOR: go through the widget to get them
  zle _fw_widget && zle -R
}

# Load a page. Returns 0 when data is available. In memory:
#   FWK[page:key]  numbers of the entries that define a key (-a, --all, cmd:name)
#   FWE[page:n]    entry: section RS description RS flags RS all its keys
#   FWL[page]      numbers of the options, in the order of the documentation
#   FWC[page]      names of the sub-commands, sorted       FWN[page]  number of options
# Inside ZLE (WIDGET set) a missing cache is built in the background; outside ZLE
# (flagwhisper-debug, tests) or with FW_SYNC=1 it is built right away.
_fw_load() {
  emulate -L zsh; setopt extended_glob
  local page=$1 f
  if [[ -n ${FWOK[$page]} ]]; then [[ ${FWOK[$page]} == 1 ]]; return; fi
  [[ $page == [A-Za-z0-9_.+-]##( [A-Za-z0-9_.+-]##)# ]] || { FWOK[$page]=0; return 1 }
  [[ -n ${FWPEND[$page]} ]] && { _FW_PENDING=1; return 1 }
  _fw_file $page; f=$REPLY; REPLY=
  # missing, a negative result older than 24 h, or --help now allowed -> (re)build
  if [[ ! -e $f || ( ! -s $f && -n $f(#qNmh+24) ) || ( $FW_HELP == 1 && -e $f.nohelp ) ]]; then
    if [[ -n $WIDGET && $FW_SYNC != 1 ]]; then _fw_spawn $page; _FW_PENDING=1; return 1; fi
    _fw_build $page
  fi
  if [[ ! -s $f ]]; then FWOK[$page]=0; return 1; fi
  local tok sec desc fl g
  local -a list cmds
  while IFS=$'\x1f' read -r tok sec desc fl g; do
    [[ $tok == _ ]] && { FWE[$page:_]=$desc; continue }
    if [[ $tok == cmd:* ]]; then
      [[ -n ${FWK[$page:$tok]} ]] && continue
      cmds+=(${tok#cmd:})
    elif [[ ${list[-1]} != $g ]]; then list+=($g); fi
    FWK[$page:$tok]+="$g "
    if [[ -z ${FWE[$page:$g]} ]]; then FWE[$page:$g]="$sec"$'\x1e'"$desc"$'\x1e'"$fl"$'\x1e'"$tok"
    else FWE[$page:$g]+=" $tok"; fi
  done <$f
  FWL[$page]="$list"; FWC[$page]=${(j: :)${(o)cmds}}; FWN[$page]=${#list}
  FWOK[$page]=1
}

# $1=page $2=key $3=operation (uppercase) -> REPLY=description, _FW_FL=flags, _FW_G=entry.
# An option defined for other operations only (pacman -R + y...) sets _FW_NA to their section.
_fw_lookup() {
  emulate -L zsh
  local g first anyops=1
  local -a e
  REPLY=; _FW_FL=; _FW_G=; _FW_NA=
  for g in ${=FWK[$1:$2]}; do
    e=("${(@ps:\x1e:)FWE[$1:$g]}")
    [[ ${e[1]} == *-[A-Z]* ]] || anyops=0
    if [[ -z $first || ( -n $3 && ${e[1]} == *"-$3"* ) ]]; then
      REPLY=${e[2]}; _FW_FL=${e[3]}; _FW_G=$g
      [[ -n $first ]] && return 0
      first=${e[1]:-?}
      [[ -n $3 && $first == *"-$3"* ]] && return 0
    fi
  done
  [[ -z $first ]] && return 1
  [[ -n $3 && $anyops == 1 ]] && _FW_NA=$first
  return 0
}

# Not installed? Ask the system's own package tooling which package provides the command.
# Prints "package<US>description<US>install command" or "-". Local databases only, first
# provider that answers wins. Runs in the background inside ZLE.
_fw_pkgfind() {
  emulate -L zsh
  local c=$1 p d i
  if (( $+commands[pacman] )); then                     # Arch, CachyOS, Manjaro...
    p=$(pacman -Fq -- usr/bin/$c 2>/dev/null | head -n1)
    [[ -z $p ]] && p=$(pacman -Ssq -- "^${c}\$" 2>/dev/null | head -n1)
    [[ -n $p ]] && { d=$(LC_ALL=C pacman -Si -- $p 2>/dev/null | sed -n 's/^Description *: //p' | head -n1); i="pacman -S ${p#*/}" }
  elif (( $+commands[apt-file] )); then                 # Debian, Ubuntu (apt-file update)
    p=$(apt-file -x search "/(usr/)?s?bin/${c}\$" 2>/dev/null | head -n1); p=${p%%:*}
    [[ -n $p ]] && { d=$(LC_ALL=C apt-cache show $p 2>/dev/null | sed -n 's/^Description[^:]*: //p' | head -n1); i="apt install $p" }
  elif [[ -x /usr/lib/cnf-update-db || -x /usr/lib/command-not-found ]]; then
    p=$(/usr/lib/command-not-found --no-failure-msg -- $c 2>&1 | sed -n 's/.*apt install \([^ ]*\).*/\1/p' | head -n1)
    [[ -n $p ]] && { d=$(LC_ALL=C apt-cache show $p 2>/dev/null | sed -n 's/^Description[^:]*: //p' | head -n1); i="apt install $p" }
  elif (( $+commands[dnf] )); then                      # Fedora, RHEL (cached metadata only)
    p=$(dnf -Cq provides "*/bin/$c" 2>/dev/null | sed -n '1s/-[0-9].*//p')
    [[ -z $p ]] && dnf -Cq info $c &>/dev/null && p=$c      # file lists not cached: try the same name
    [[ -n $p ]] && { d=$(dnf -Cq info $p 2>/dev/null | sed -n 's/^Summary *: //p' | head -n1); i="dnf install $p" }
  elif (( $+commands[zypper] )) && (( $+commands[cnf] )); then   # openSUSE
    p=$(cnf $c 2>&1 | sed -n 's/^ *\(.*\) *\[ *package.*/\1/p;s/.*zypper install \(.*\)/\1/p' | head -n1)
    [[ -n $p ]] && { d=$(LC_ALL=C zypper -n info $p 2>/dev/null | sed -n 's/^Summary *: //p' | head -n1); i="zypper install $p" }
  elif (( $+commands[apk] )); then                      # Alpine
    p=$(apk search -x -q -- "cmd:$c" 2>/dev/null | head -n1)
    [[ -n $p ]] && { d=$(apk info -d -- $p 2>/dev/null | sed -n '2p'); i="apk add $p" }
  elif (( $+commands[xlocate] )); then                  # Void
    p=$(xlocate "/usr/bin/$c" 2>/dev/null | head -n1 | sed 's/-[0-9][^ ]* .*//'); [[ -n $p ]] && i="xbps-install $p"
  elif (( $+commands[brew] )); then                     # macOS / Linuxbrew (no auto-update)
    p=$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 brew search --formula "/^${c}\$/" 2>/dev/null | head -n1)
    [[ -n $p ]] && { d=$(HOMEBREW_NO_AUTO_UPDATE=1 brew desc --formula $p 2>/dev/null | sed 's/^[^:]*: //' | head -n1); i="brew install $p" }
  elif (( $+commands[pkg] )); then                      # FreeBSD (pkg provides needs `pkg update`)
    p=$(pkg provides -l "/bin/${c}\$" 2>/dev/null | head -n1); [[ -n $p ]] && i="pkg install $p"
  fi
  if [[ -z $p ]]; then print -r -- -; return; fi
  print -r -- "$p"$'\x1f'"$d"$'\x1f'"$i"
}

_fw_pkg_done() {
  emulate -L zsh
  local fd=$1 line c=${FWFD[$1]#pkg:}
  read -r -u $fd line 2>/dev/null
  zle -F $fd; exec {fd}<&-
  FWFD[$fd]=; FWPEND[pkg:$c]=
  FWPKG[$c]=${line:--}
  _FW_KEY=
  zle _fw_widget && zle -R
}

# $1=cmd -> REPLY set when a providing package is known; 1 when none / still looking
_fw_pkg() {
  emulate -L zsh
  local c=$1 fd
  if [[ -z ${FWPKG[$c]+x} ]]; then
    if [[ -n $WIDGET && $FW_SYNC != 1 ]]; then
      [[ -n ${FWPEND[pkg:$c]} ]] || {
        exec {fd}< <(_fw_pkgfind $c)
        FWPEND[pkg:$c]=$fd; FWFD[$fd]=pkg:$c
        zle -F $fd _fw_pkg_done
      }
      _FW_PENDING=1; return 1
    fi
    FWPKG[$c]=$(_fw_pkgfind $c)
  fi
  [[ ${FWPKG[$c]} == - ]] && return 1
  local -a f; f=("${(@ps:\x1f:)FWPKG[$c]}")
  printf -v REPLY "%s $FW_T_INPKG" "$FW_ICON_ERR" "$c" "${f[1]}" "${f[2]:-?}" "${f[3]:-${f[1]}}"
}

# Is this word something the shell can run? (also searches $PATH: the hash may be stale)
_fw_known() {
  (( $+commands[$1] + $+functions[$1] + $+aliases[$1] + $+builtins[$1] + $+reswords[$1] )) \
    || whence -p -- $1 &>/dev/null
}

# Operations a section is about: "SYNC OPTIONS (APPLY TO -S AND -U)" -> REPLY=SU.
# Language-neutral: -X counts if the page also describes -X in another section.
_fw_sec_ops() {
  emulate -L zsh
  local id="$1:$2" w g
  if [[ -z ${FWS[$id]} ]]; then
    FWS[$id]=.
    if [[ $2 == *-[A-Z]* ]]; then
      for w in ${=2//[^A-Z-]/ }; do
        [[ $w == -[A-Z] && -n ${FWK[$1:${w[2]}]} ]] || continue
        g=${${=FWK[$1:${w[2]}]}[1]}
        [[ ${FWE[$1:$g]%%$'\x1e'*} != $2 ]] && FWS[$id]+=${w[2]}
      done
    fi
  fi
  REPLY=${FWS[$id]#.}
}

# Option $2 written before any operation: keep in _FW_OK the operations it works with
# (pacman --clean -> S), in _FW_BY the options that say so. No restriction: nothing changes.
_fw_narrow() {
  emulate -L zsh
  local page=$1 key=$2 g l all= ok=
  for g in ${=FWK[$page:$key]}; do
    _fw_sec_ops $page "${FWE[$page:$g]%%$'\x1e'*}"
    [[ -n $REPLY ]] || return 0
    all+=$REPLY
  done
  [[ -n $all ]] || return 0
  for l in ${(us::)all}; do [[ -z $_FW_OK || $_FW_OK == *$l* ]] && ok+=$l; done
  [[ -n $ok ]] || return 0                       # they exclude each other: the first one wins
  (( ${#key} == 1 )) && key=-$key
  _FW_OK=$ok; _FW_BY+=${_FW_BY:+, }$key
  # the same key may be described once per operation: all of them are used now
  for g in ${=FWK[$page:$2]}; do : ${_FW_U[$g]:=$key}; done
}

# Record the options of one word into _FW_U (entry -> how it was written).
# $1=page $2=word $3=operation $4=stop after that many characters (optional)
# Sets _FW_WANT to the option whose value is expected next ("" = none), and _FW_IN to the
# option whose value is glued to it in this word (-ofile).
_fw_use() {
  emulate -L zsh
  local page=$1 w=$2 op=$3 n=${4:-${#2}} i c
  _FW_WANT=; _FW_IN=
  if [[ $w == --* || -n ${FWK[$page:${w%%=*}]} ]]; then      # --long, or -name (find)
    (( n < ${#w} )) && return
    _fw_lookup $page ${w%%=*} $op || return
    : ${_FW_U[$_FW_G]:=${w%%=*}}
    c=$_FW_FL; [[ -z $op ]] && _fw_narrow $page ${w%%=*}; _FW_FL=$c
    [[ $_FW_FL == *v* && $w != *=* ]] && _FW_WANT=${w%%=*}
    return
  fi
  for (( i = 2; i <= n; i++ )); do
    c=${w[i]}
    _fw_lookup $page $c $op || continue
    : ${_FW_U[$_FW_G]:=-$c}
    [[ -z $op ]] && _fw_narrow $page $c
    if [[ $_FW_FL == *[vo]* ]]; then
      if (( i < ${#w} )); then _FW_IN=$c; elif [[ $_FW_FL == *v* ]]; then _FW_WANT=$c; fi
      return
    fi
  done
}

# ── list of suggestions: rows are collected in _FW_RK (keys), _FW_RD (descriptions) and
# _FW_RI (what choosing the row writes: "c name", "- -a", "v- -o" (takes a value), "o- --color" (optional one); "" = title)
_fw_rows() { _FW_RK=(); _FW_RD=(); _FW_RI=(); _FW_RT=0; _FW_APPEND=; _FW_ONE=; _FW_FIND= }

# Where does a word starting with $2 begin in $1? -> _FW_AT (0 = nowhere), any case
_fw_at() {
  emulate -L zsh; setopt extended_glob
  local t=" $1"
  _FW_AT=${t[(i)(#i)[^[:alnum:]]${(b)2}]}
  (( _FW_AT > ${#1} )) && _FW_AT=0
}

# Sub-commands of page $1 starting with $2, except $2 itself
# With $3: the ones that do not start with $2 but mention $3 (name or description)
_fw_add_cmds() {
  emulate -L zsh
  local page=$1 n
  local -a names e
  if [[ -n $3 ]]; then
    for n in ${${=FWC[$page]}:#${(b)2}*}; do
      e=("${(@ps:\x1e:)FWE[$page:${FWK[${page}:cmd:${n}]% }]}")
      _fw_at "$n ${e[2]}" $3; (( _FW_AT )) || continue
      (( _FW_RT++ ))
      (( ${#_FW_RK} < _FW_MAX )) && { _FW_RK+=($n); _FW_RD+=("${e[2]}"); _FW_RI+=("c $n") }
    done
    return
  fi
  names=(${(M)${=FWC[$page]}:#${(b)2}*}); [[ -n $2 ]] && names=(${names:#${(b)2}})
  (( _FW_RT += ${#names} ))
  for n in ${names[1,_FW_MAX-${#_FW_RK}]}; do
    e=("${(@ps:\x1e:)FWE[$page:${FWK[${page}:cmd:${n}]% }]}")
    _FW_RK+=($n); _FW_RD+=("${e[2]}"); _FW_RI+=("c $n")
  done
}

# Options of page $1 not written yet (nor excluded by the operation $3).
# $2: "" = all, "--" = long ones, "--ab" or "-na" = those starting with it
# $4: the ones that do not start with $2 but mention $4 (name or description)
_fw_add_opts() {
  emulate -L zsh
  local page=$1 pfx=$2 op=$3 find=$4 g k label
  local -a e
  local -A seen
  # an operation is chosen (pacman -S): the other operations are out, i.e. the options of its
  # own section, if the page has sections of options for that operation
  local opsec=
  if [[ -n $op ]] && _fw_lookup $page $op; then
    for g in ${=FWL[$page]}; do
      if [[ ${FWE[$page:$g]%%$'\x1e'*} == *"-$op"* ]]; then opsec=${FWE[$page:$_FW_G]%%$'\x1e'*}; break; fi
    done
  elif [[ -z $op && -n $_FW_OK ]]; then
    # no operation yet, but the options written only work with some of them
    g=${${=FWK[$page:${_FW_OK[1]}]}[1]}; opsec=${FWE[$page:$g]%%$'\x1e'*}
  fi
  for g in ${=FWL[$page]}; do
    e=("${(@ps:\x1e:)FWE[$page:$g]}")
    [[ -n ${_FW_U[$g]} && ${e[3]} != *[vr]* ]] && continue
    [[ -n $op && ${e[1]} == *-[A-Z]* && ${e[1]} != *"-$op"* ]] && continue
    if [[ -z $op && -n $_FW_OK ]]; then
      if [[ ${e[1]} == $opsec ]]; then [[ " ${e[4]} " == *" "[$_FW_OK]" "* ]] || continue
      else _fw_sec_ops $page "${e[1]}"; [[ -z $REPLY || $REPLY == *[$_FW_OK]* ]] || continue; fi
    else
      [[ -n $opsec && ${e[1]} == $opsec ]] && continue
    fi
    if [[ -n $find ]]; then
      [[ " ${e[4]}" == *" "${(b)pfx}* ]] && continue
      _fw_at "${e[4]} ${e[2]}" $find; (( _FW_AT )) || continue
      [[ " ${e[4]}" == *" --"* ]] && pfx=-- || pfx=
    fi
    label=
    for k in ${=e[4]}; do
      (( ${#k} == 1 )) && k=-$k
      [[ ( -n $pfx && ( $k != ${(b)pfx}* || $k == $pfx ) ) || -n ${seen[$k]} ]] && continue
      seen[$k]=1; label+=", $k"
    done
    [[ -z $label ]] && continue
    (( _FW_RT++ ))
    (( ${#_FW_RK} < _FW_MAX )) && {
      _FW_RK+=(${label#, }); _FW_RD+=("${e[2]}"); label=${label#, }
      _FW_RI+=("${${(M)e[3]:#*v*}:+v}${${(M)e[3]:#*o*}:+o}- ${label%%, *}")
    }
    [[ -n $find ]] && pfx=$2
  done
}

# Below the names that match: what mentions the word being typed in its description.
# $1=page $2=word $3=operation $4=1 for sub-commands. From 3 letters on.
_fw_find() {
  emulate -L zsh; setopt extended_glob
  local term=${2##-#} n=${#_FW_RK} t=$_FW_RT
  (( ${#term} >= 3 )) || return 0
  _FW_FIND=$term
  _fw_title "$FW_T_INDESC"
  (( n < _FW_MAX )) && { _FW_RK+=("$REPLY"); _FW_RD+=(""); _FW_RI+=("") }
  if [[ $4 == 1 ]]; then _fw_add_cmds $1 "$2" "$term"; else _fw_add_opts $1 "$2" "$3" "$term"; fi
  if (( _FW_RT == t )); then
    _FW_RK=("${(@)_FW_RK[1,n]}"); _FW_RD=("${(@)_FW_RD[1,n]}"); _FW_RI=("${(@)_FW_RI[1,n]}")
  elif (( n < _FW_MAX )); then (( _FW_RT++ )); fi
  return 0
}

# Show the rows, with the title of the first ones as first line
_fw_flush_title() {
  emulate -L zsh
  REPLY=${_FW_RK[1]}
  _FW_RK=("${(@)_FW_RK[2,-1]}"); _FW_RD=("${(@)_FW_RD[2,-1]}"); _FW_RI=("${(@)_FW_RI[2,-1]}"); (( _FW_RT-- ))
  _fw_flush "$REPLY"
}

# Title above the rows that follow. $1=format
_fw_title() {
  emulate -L zsh; setopt extended_glob
  printf -v REPLY "%s $1" "$FW_ICON_HINT" ""
  REPLY=${REPLY%% #}; REPLY=${REPLY%[:：]}; REPLY=${REPLY%% #}
}

# First line above the options: their title, or the operation that is still missing
_fw_title_opts() {
  emulate -L zsh
  if [[ -z $1 && -n $_FW_OK ]]; then
    printf -v REPLY "%s $FW_T_NEEDS" "$FW_ICON_INFO" "$_FW_BY" "-${(j:, -:)${(s::)_FW_OK}}"
  else _fw_title "$FW_T_OPTS"; fi
}

# REPLY = $1 (first line) + the collected rows. Returns 1 when there are none.
_fw_flush() {
  emulate -L zsh
  REPLY=$1
  (( ${#_FW_RK} )) || return 1
  # one line is needed to say how many are missing
  if (( _FW_RT > ${#_FW_RK} && ${#_FW_RK} >= _FW_MAX && ${#_FW_RK} > 1 )); then
    _FW_RK[-1]=(); _FW_RD=("${(@)_FW_RD[1,${#_FW_RK}]}")
  fi
  # no title without anything below it
  [[ ${_FW_RK[-1]} == "$FW_ICON_HINT "* ]] && { _FW_RK[-1]=(); (( _FW_RT-- )) }
  _FW_KW=0; _fw_width 1 ${#_FW_RK}
  _fw_format 1 ${#_FW_RK}
  (( _FW_RT > ${#_FW_RK} )) && REPLY+=$'\n'"… +$(( _FW_RT - ${#_FW_RK} ))"
  return 0
}

# Widen the key column (_FW_KW) to fit rows $1 to $2
_fw_width() {
  emulate -L zsh
  local k w=$_FW_KW cols=${COLUMNS:-80}
  (( cols < 20 )) && cols=80
  for k in "${(@)_FW_RK[$1,$2]}"; do [[ $k != "$FW_ICON_HINT "* ]] && (( ${#k} > w )) && w=${#k}; done
  (( w > 32 )) && w=32
  (( w > cols / 2 )) && w=$(( cols / 2 ))
  _FW_KW=$w
}

# Append rows $1 to $2 to REPLY, key column _FW_KW wide
_fw_format() {
  emulate -L zsh
  local i k d n w=$_FW_KW cols=${COLUMNS:-80}
  (( cols < 20 )) && cols=80
  for (( i = $1; i <= $2; i++ )); do
    k=${_FW_RK[i]}; d=${_FW_RD[i]}
    if [[ $k == "$FW_ICON_HINT "* ]]; then REPLY+=$'\n'$k; continue; fi
    (( ${#k} > w )) && k="${k[1,w-1]}…"
    if [[ -n $_FW_FIND && ${#d} -gt $(( cols - 6 - w )) ]]; then
      # the word found would be cut off: start the text later, as late as the line stays full
      _fw_at "$d" $_FW_FIND
      if (( _FW_AT + ${#_FW_FIND} > cols - 7 - w )); then
        n=$(( ${#d} - cols + 8 + w ))
        d="…${d[_FW_AT-12 < n ? _FW_AT-12 : n,-1]}"
      fi
    fi
    _fw_fit "$d" $(( cols - 6 - w ))
    if [[ -n $_FW_FIT ]]; then REPLY+=$'\n'"${(r:w:)k}  $_FW_FIT"; else REPLY+=$'\n'$k; fi
  done
}

# Cut $1 to $2 terminal cells (CJK characters take two) -> _FW_FIT
_fw_fit() {
  emulate -L zsh
  _FW_FIT=$1
  (( ${(m)#_FW_FIT} <= $2 )) && return
  _FW_FIT=${_FW_FIT[1,$2-1]}
  while (( ${(m)#_FW_FIT} > $2 - 1 )); do _FW_FIT=${_FW_FIT[1,-2]}; done
  _FW_FIT+=…
}

# $1=buffer $2=index (1-based) -> REPLY
_fw_describe_core() {
  emulate -L zsh; setopt extended_glob
  local buf=$1 idx=$2 s e word w cmd wrapper op ch key page parent skip pos=0 ended=0 at_end=0 msg
  local -a pre args post
  REPLY=; _FW_PENDING=; _FW_NODOC=; _FW_WANT=; _FW_IN=; _FW_U=(); _FW_OK=; _FW_BY=; _fw_rows
  (( idx < 1 || idx > ${#buf} )) && return
  (( idx == ${#buf} )) && at_end=1
  if [[ ${buf[idx]} == ' ' ]]; then
    # right after a space at the end of the line, nothing typed yet: suggest
    (( at_end )) || return
    s=$(( idx + 1 )); e=$idx; word=
    pre=(${(z)buf})
  else
    s=$idx; e=$idx
    while (( s > 1 )) && [[ ${buf[s-1]} != ' ' ]]; do (( s-- )); done
    while (( e < ${#buf} )) && [[ ${buf[e+1]} != ' ' ]]; do (( e++ )); done
    word=${buf[s,e]}
    pre=(${(z)${buf[1,s-1]}})
    post=(${(z)${buf[e+1,-1]}})
  fi
  _FW_WS=$s

  # real command: skip sudo/doas/env..., their options and VAR=val; start again after | && ;
  for w in $pre; do
    if [[ $w == (\||\|\||\&\&|\&|\|\&|\;|\(|\{|\!|then|do|else) ]]; then cmd=; wrapper=; args=(); continue; fi
    if [[ -z $cmd ]]; then
      [[ $w == (sudo|doas|env|command|nohup|time|exec|nice) ]] && { wrapper=$w; continue }
      [[ -n $wrapper && $w == -* ]] && continue
      [[ $w == [A-Za-z_]*=* ]] && continue
      cmd=$w
    else
      args+=("$w")
    fi
  done
  [[ -z $cmd && $word == -* && -n $wrapper ]] && cmd=$wrapper

  # cursor on the command itself
  if [[ -z $cmd ]]; then
    [[ $word == [A-Za-z0-9_.+-]## ]] || return
    if (( $+commands[$word] )); then
      if _fw_load $word; then [[ -n ${FWE[$word:_]} ]] && REPLY="$word $FW_ARROW ${FWE[$word:_]}"
      elif [[ -z $_FW_PENDING ]]; then _FW_NODOC=$word; fi
    elif [[ ${buf[e+1]} == ' ' ]] && ! _fw_known $word; then
      # the word is finished (a space follows) and nothing by that name exists
      _fw_pkg $word || { [[ -z $_FW_PENDING ]] && printf -v REPLY "%s $FW_T_NOCMD" "$FW_ICON_ERR" "$word" }
    fi
    return
  fi
  if ! (( $+commands[$cmd] )); then
    # (not with sudo/env...: their option values would be mistaken for the command)
    [[ -z $wrapper && $cmd == [A-Za-z0-9_.+-]## ]] && ! _fw_known $cmd \
      && { _fw_pkg $cmd || { [[ -z $_FW_PENDING ]] && printf -v REPLY "%s $FW_T_NOCMD" "$FW_ICON_ERR" "$cmd" } }
    return
  fi

  # walk the words before the cursor: go down into sub-commands, note the options used
  page=$cmd
  _fw_load $page
  for w in $args; do
    if [[ -n $skip ]]; then skip=; [[ $w != -* ]] && { _FW_WANT=; continue }; fi
    if [[ $w == -- ]]; then ended=1; _FW_WANT=; break; fi
    if [[ $w == -?* ]]; then
      _fw_op "$w" "$op" "$page" && op=$REPLY
      _fw_use "$page" "$w" "$op"; skip=$_FW_WANT
    elif (( pos == 0 )) && [[ -n ${FWK[${page}:cmd:${w}]} ]]; then
      parent=$page; page="$page $w"; op=; _FW_U=(); _FW_OK=; _FW_BY=; _FW_WANT=
      _fw_load $page
    else (( pos++ )); _FW_WANT=; fi
  done
  REPLY=
  [[ -n $_FW_PENDING ]] && return
  (( ended )) && return

  _FW_PAGE=$page

  # value expected by the previous option: keep its description in sight
  if [[ -n $_FW_WANT && $word != -* ]]; then
    key=$_FW_WANT; _fw_lookup $page $key $op; REPLY="$key $FW_ARROW $REPLY"; return
  fi

  # nothing typed yet: sub-commands, then options
  if [[ -z $word ]]; then
    (( pos == 0 )) && _fw_add_cmds $page ""
    if (( ${#_FW_RK} )); then
      _fw_title "$FW_T_SUBCMDS"; msg=$REPLY
      if (( ${#_FW_RK} < _FW_MAX - 1 && ${FWN[$page]:-0} )); then
        _fw_title "$FW_T_OPTS"; w=${#_FW_RK}
        _FW_RK+=("$REPLY"); _FW_RD+=(""); _FW_RI+=(""); (( _FW_RT++ ))
        _fw_add_opts $page "" "$op"
        (( ${#_FW_RK} == w + 1 )) && { _FW_RK[-1]=(); _FW_RD=("${(@)_FW_RD[1,w]}"); _FW_RI=("${(@)_FW_RI[1,w]}"); (( _FW_RT-- )) }
      else (( _FW_RT += ${FWN[$page]:-0} ))         # no room for them: only counted
      fi
    else
      _fw_title_opts "$op"; msg=$REPLY
      _fw_add_opts $page "" "$op"
    fi
    _fw_flush "$msg" || { REPLY=; [[ ${FWOK[$page]} != 1 && ${FWOK[$cmd]} != 1 ]] && _FW_NODOC=$cmd }
    return
  fi

  # a word: sub-command, complete or being typed
  if [[ $word != -* ]]; then
    (( pos == 0 )) || return
    key=${FWK[${page}:cmd:${word}]% }
    if [[ -n $key ]]; then
      w=${${(@ps:\x1e:)FWE[$page:$key]}[2]}; msg="$word${w:+ $FW_ARROW $w}"
    else _fw_title "$FW_T_MATCHES"; msg=$REPLY; fi
    if (( at_end )); then
      _fw_add_cmds $page "$word"
      if [[ -z $key ]]; then
        _FW_ONE=${#_FW_RK}
        _fw_find $page "$word" "" 1
        (( _FW_ONE == 0 && ${#_FW_RK} )) && { _fw_flush_title; return }
      fi
    fi
    _fw_flush "$msg" || { [[ -n $key ]] || REPLY= }
    return
  fi

  # options written after the cursor must not be suggested either
  w=$op; _fw_op "$word" "$op" "$page" && op=$REPLY
  REPLY=
  # the operation being written does not go with what was written before it
  if [[ -z $w && -n $op && -n $_FW_OK && $_FW_OK != *$op* && -n ${FWK[$page:$op]} ]]; then
    key=${${_FW_BY%%, *}}; (( ${#key} == 2 )) && w=${key[2]} || w=$key
    w=${${=FWK[$page:$w]}[1]}
    printf -v REPLY "$key $FW_ARROW %s $FW_T_NOTAPPLY" "$FW_ICON_WARN" "$op" "${FWE[$page:$w]%%$'\x1e'*}"
    return
  fi
  if [[ $word == (-|--) ]]; then
    (( at_end )) || return
    _fw_title_opts "$op"; msg=$REPLY
    _fw_add_opts $page ${word:#-} "$op"
    _fw_flush "$msg" || { REPLY=; [[ ${FWOK[$page]} != 1 ]] && _FW_NODOC=$cmd }
    return
  fi
  [[ ${FWOK[$page]} == 1 || ${FWOK[$cmd]} == 1 ]] || _FW_NODOC=$cmd

  # which option is under the cursor?
  if [[ $word == --* || -n ${FWK[$page:${word%%=*}]}${parent:+${FWK[$parent:${word%%=*}]}} ]]; then
    key=${word%%=*}; ch=$key                                  # --long, or -name (find)
  else
    w=$(( idx - s + 1 )); (( w < 2 )) && w=2
    key=${word[w]}
    [[ -z $key ]] && return
    _fw_use "$page" "$word" "$op" $(( w - 1 ))                # letters before it
    [[ -n $_FW_IN ]] && key=$_FW_IN                           # we are inside its value
    ch=$key
  fi

  # -na: a -word being typed (find -name) rather than a group of letters
  if (( at_end && ${#word} > 2 )) && [[ $word != --* && $key != -* ]]; then
    _fw_add_opts $page "$word" "$op"
    if (( ${#_FW_RK} )); then _FW_ONE=${#_FW_RK}; _fw_title "$FW_T_MATCHES"; _fw_flush "$REPLY"; return; fi
  fi

  local dup= fl= glued=$_FW_IN eff=$op
  [[ -z $op && ${#_FW_OK} == 1 ]] && eff=$_FW_OK
  if _fw_lookup $page $key $eff; then
    msg=$REPLY; fl=$_FW_FL; dup=${_FW_U[$_FW_G]}
    if [[ -n $_FW_NA ]]; then printf -v msg "%s $FW_T_NOTAPPLY" "$FW_ICON_WARN" "$eff" "$_FW_NA"; dup=
    elif [[ -n $glued || $fl == *[vor]* ]]; then dup=; fi
    if [[ -n $dup ]]; then
      if [[ ${dup#-} == $key || $dup == $key ]]; then printf -v w "%s $FW_T_DUP" "$FW_ICON_WARN" "$ch"
      else printf -v w "%s $FW_T_DUPAS" "$FW_ICON_WARN" "$ch" "$dup"; fi
      msg="$w — $msg"
    else msg="$ch $FW_ARROW $msg"; fi
    if (( at_end )) && [[ -z $glued ]]; then
      if [[ $word == --* ]]; then _fw_add_opts $page "$word" "$op"
      elif [[ $key == -* ]]; then _fw_add_opts $page "$word" "$op"
      elif [[ $fl != *v* ]]; then 
        _fw_use "$page" "$word" "$op"
        (( ${#word} == 2 )) && _fw_add_opts $page "$word" "$op"      # -n: -name, -newer... (find)
        (( ${#_FW_RK} )) || { _FW_APPEND=1; _fw_add_opts $page "" "$op" }
      fi
    fi
    _fw_flush "$msg"
    return
  fi
  # not complete yet: what it could become (--ver..., or -na... for find, java)
  if (( at_end )) && [[ $word != *=* ]]; then
    _fw_add_opts $page "$word" "$op"
    _FW_ONE=${#_FW_RK}
    [[ $word == --* ]] && _fw_find $page "$word" "$op"
    if (( _FW_ONE )); then _fw_title "$FW_T_MATCHES"; _fw_flush "$REPLY"; return; fi
  fi
  if [[ -n $parent ]] && _fw_lookup $parent $key; then REPLY="$ch $FW_ARROW $REPLY"
  elif [[ $key == --help && ${FWOK[$page]} == 1 ]]; then REPLY="$key $FW_ARROW $FW_T_STDHELP"
  elif [[ $key == --version && ${FWOK[$page]} == 1 ]]; then REPLY="$key $FW_ARROW $FW_T_STDVERSION"
  elif [[ $key != [0-9?] && ${FWN[$page]:-0} -ge 5 ]]; then
    printf -v REPLY "%s $FW_T_NOTFOUND" "$FW_ICON_ERR" "$ch" "$page"
    (( ${#_FW_RK} )) && _fw_flush "$REPLY"
  elif (( ${#_FW_RK} )); then _fw_flush_title
  else REPLY=; fi
}

# Operation of a word = its first capital (pacman -Syu, tar -A), or the one its long name
# stands for (--sync) if the page $3 has options for it. Keeps the one already known.
_fw_op() {
  emulate -L zsh
  local g k o
  if [[ -z $2 && $1 == --* ]]; then
    g=${${=FWK[$3:$1]}[1]}
    [[ -n $g ]] && for k in ${=FWE[$3:$g]##*$'\x1e'}; do
      [[ $k == [A-Z] ]] || continue
      for o in ${=FWL[$3]}; do
        _fw_sec_ops $3 "${FWE[$3:$o]%%$'\x1e'*}"
        [[ $REPLY == *$k* ]] && { REPLY=$k; return }
      done
    done
  fi
  REPLY=$2
  [[ -n $2 || $1 != -[^-]* ]] && return
  REPLY=${${(s::)1[2,-1]}[(r)[A-Z]]}
}

# How many rows fit under the command line. FW_MAXLIST lowers it.
_fw_room() {
  emulate -L zsh
  local lines=${LINES:-0} cols=${COLUMNS:-80}
  (( lines < 5 )) && lines=24
  (( cols < 20 )) && cols=80
  # prompt, command line (it may wrap), title, and one spare line
  _FW_MAX=$(( lines - ${_FW_PL:-1} - ( ${#1} + 40 ) / cols - ${#${1//[^$'\n']}} - 2 ))
  (( ${FW_MAXLIST:-0} > 0 && FW_MAXLIST < _FW_MAX )) && _FW_MAX=$FW_MAXLIST
  (( _FW_MAX < 1 )) && _FW_MAX=1
  return 0
}

# Public entry: describe, then — when there is nothing to say because no documentation
# exists at all — say so (unless FW_QUIET=1) instead of staying mute.
_fw_describe() {
  _fw_describe_core "$@"
  if [[ -z $REPLY && -n $_FW_NODOC && -z $_FW_PENDING && $FW_QUIET != 1 ]]; then
    printf -v REPLY "%s $FW_T_NODOC" "$FW_ICON_INFO" "$_FW_NODOC"
    [[ $FW_HELP == 1 ]] || REPLY+=$FW_T_NODOC_HELP
  fi
}

# UI language: FW_LANG=fr|en|es|de|it|pt|ja|zh|ru, else derived from LC_ALL /
# LC_MESSAGES / LANG; English by default. One lang/xx.zsh file per language.
flagwhisper-lang() {
  emulate -L zsh
  local l=${1:-${FW_LANG:-${LC_ALL:-${LC_MESSAGES:-$LANG}}}}
  l=${${(L)l}[1,2]}
  source $_FW_DIR/lang/en.zsh
  [[ $l != en && -r $_FW_DIR/lang/$l.zsh ]] && source $_FW_DIR/lang/$l.zsh
  return 0
}
flagwhisper-lang

# Colors (override before sourcing)
: ${FW_C_FLAG:=fg=blue,bold}     # option / letter
: ${FW_C_CMD:=fg=cyan,bold}      # command or sub-command
: ${FW_C_ARROW:=fg=8}            # arrow
: ${FW_C_DESC:=fg=8}             # description
: ${FW_C_WARN:=fg=208}           # warning: option of another operation
: ${FW_C_HINT:=fg=8}              # suggestions and notices
: ${FW_C_ERR:=fg=red,bold}       # error: option not found
: ${FW_C_MATCH:=fg=yellow,bold}  # word found in a name or a description
: ${FW_C_SEL:=standout}          # selected row
# Icons (emoji work: FW_ICON_ERR=❌ FW_ICON_WARN=⚠️ FW_ARROW=➜)
: ${FW_ICON_ERR:=✗}
: ${FW_ICON_HINT:=›}
: ${FW_ICON_INFO:=ℹ}
: ${FW_ICON_WARN:=⚠}
: ${FW_ICON_SEL:=❯}
: ${FW_ARROW:=→}

_fw_widget() {
  if (( _FW_SEL )); then _fw_sel_draw; return; fi
  local idx base state="$CURSOR:$LINES:$COLUMNS:$BUFFER:"
  if [[ $FW_STYLE == color && $_FW_KEY == "$state${POSTDISPLAY%"$_FW_TAIL"}" \
        && ( -z $_FW_HAS || $POSTDISPLAY == *"$_FW_TAIL" ) ]]; then return; fi
  # number of lines of the prompt, once per command line (expanded like zsh does)
  if [[ -z $_FW_PL ]]; then
    _FW_PL=${(%%)PROMPT}; _FW_PL=$(( 1 + ${#_FW_PL//[^$'\n']} ))
  fi
  emulate -L zsh
  # accepting an autosuggestion (right arrow, End, Alt-f) may have swallowed all or part
  # of our message into the buffer: remove it (suffix == start of our last message)
  local i
  if [[ $FW_STYLE == color && -n $_FW_TAIL ]]; then
    for (( i = ${#_FW_TAIL} < ${#BUFFER} ? ${#_FW_TAIL} : ${#BUFFER}; i >= 4; i-- )); do
      if [[ ${BUFFER[-i,-1]} == "${_FW_TAIL[1,i]}" ]]; then BUFFER=${BUFFER[1,-i-1]}; CURSOR=${#BUFFER}; break; fi
    done
  fi
  if (( CURSOR < ${#BUFFER} )) && [[ ${BUFFER[CURSOR+1]} != ' ' ]]; then
    idx=$(( CURSOR + 1 ))      # under the cursor
  else
    idx=$CURSOR                # end of line: last typed letter
  fi
  if [[ $FW_STYLE == color ]]; then
    base=${POSTDISPLAY%"$_FW_TAIL"}
  fi
  _fw_room "$BUFFER$base"
  _fw_describe "$BUFFER" $idx
  if [[ $FW_DEBUG == 1 ]]; then   # log: $FW_CACHE/debug.log
    print -r -- "BUF=[$BUFFER] CURSOR=$CURSOR idx=$idx LAST=$LASTWIDGET REPLY=[${REPLY[1,40]}]" >>$FW_CACHE/debug.log
  fi
  _fw_draw "$base"
}

# Show REPLY (message, then rows) after the ghost text $1. _FW_SELLN = selected line, if any
_fw_draw() {
  emulate -L zsh
  local base=$1 ln j=0 off pre mark="  "
  (( _FW_SELLN )) && mark="$FW_ICON_SEL "
  if [[ $FW_STYLE != color ]]; then
    # leading space: otherwise zle -M takes "-h -> ..." for an option
    if [[ -n $REPLY ]]; then
      _fw_fit "${REPLY%%$'\n'*}" $(( COLUMNS - 2 ))
      if (( _FW_SELLN )); then
        for ln in "${(@)${(@f)REPLY}[2,-1]}"; do
          (( ++j == _FW_SELLN - 1 )) && pre=$mark || pre="  "
          _FW_FIT+=$'\n'$pre$ln
        done
      elif [[ $REPLY == *$'\n'* ]]; then _FW_FIT+=$'\n'${REPLY#*$'\n'}; fi
      zle -M " ${_FW_FIT//$'\n'/$'\n' }"
    else zle -M ""; fi
    return
  fi
  region_highlight=( ${region_highlight:#*memo=flagwhisper} )
  _FW_HAS=; _FW_TAIL=; _FW_KEY="$CURSOR:$LINES:$COLUMNS:$BUFFER:$base"
  if [[ -z $REPLY ]]; then POSTDISPLAY=$base; return; fi
  _FW_HAS=1

  # first line = message, then the rows "key  description" (key column = _FW_KW wide)
  off=$(( ${#BUFFER} + ${#base} + 1 ))     # suggestion + "\n"
  for ln in "${(@f)REPLY}"; do
    (( ++j == _FW_SELLN )) && pre=$mark || pre="  "
    (( off += ${#pre} ))
    if (( j == 1 )); then _fw_fit "$ln" $(( COLUMNS - 4 )); ln=$_FW_FIT; _fw_paint "$ln" $off
    elif (( j == _FW_SELLN )); then _fw_hl $(( off - ${#pre} )) $(( ${#ln} + ${#pre} )) $FW_C_SEL
    elif [[ $ln == "… "* || $ln == "$FW_ICON_HINT "* ]]; then _fw_hl $off ${#ln} $FW_C_HINT
    else
      _fw_hl $off $_FW_KW $FW_C_FLAG
      _fw_hl $(( off + _FW_KW )) $(( ${#ln} - _FW_KW )) $FW_C_DESC
      if [[ -n $_FW_FIND ]]; then
        _fw_at "${ln[1,_FW_KW]}" $_FW_FIND
        (( _FW_AT )) && _fw_hl $(( off + _FW_AT - 1 )) ${#_FW_FIND} $FW_C_MATCH
        _fw_at "${ln[_FW_KW+1,-1]}" $_FW_FIND
        (( _FW_AT )) && _fw_hl $(( off + _FW_KW + _FW_AT - 1 )) ${#_FW_FIND} $FW_C_MATCH
      fi
    fi
    _FW_TAIL+=$'\n'"$pre$ln"
    (( off += ${#ln} + 1 ))
  done
  POSTDISPLAY="$base$_FW_TAIL"
}

# highlight: $1=offset $2=length $3=style
_fw_hl() { (( $2 > 0 )) && region_highlight+=("$1 $(( $1 + $2 )) $3,memo=flagwhisper") }

# colors of the first line: $1=text $2=offset
_fw_paint() {
  emulate -L zsh
  local msg=$1 off=$2 n=${#1} key desc c kl al
  if [[ $msg == "$FW_ICON_ERR "* ]]; then _fw_hl $off $n $FW_C_ERR
  elif [[ $msg == "$FW_ICON_HINT "* || $msg == "$FW_ICON_INFO "* ]]; then _fw_hl $off $n $FW_C_HINT
  elif [[ $msg == "$FW_ICON_WARN "* ]]; then
    key=${msg%% — *}; kl=${#key}
    _fw_hl $off $kl $FW_C_WARN; _fw_hl $(( off + kl )) $(( n - kl )) $FW_C_DESC
  elif [[ $msg == *" $FW_ARROW "* ]]; then
    key=${msg%% $FW_ARROW *}; desc=${msg#* $FW_ARROW }
    kl=${#key}; al=$(( ${#FW_ARROW} + 2 ))
    if [[ $key == -* || $kl -le 1 ]]; then c=$FW_C_FLAG; else c=$FW_C_CMD; fi
    _fw_hl $off $kl $c
    _fw_hl $(( off + kl )) $al $FW_C_ARROW
    if [[ $desc == "$FW_ICON_WARN"* ]]; then c=$FW_C_WARN; else c=$FW_C_DESC; fi
    _fw_hl $(( off + kl + al )) $(( n - kl - al )) $c
  else _fw_hl $off $n $FW_C_CMD; fi
}

# ── choosing a row with the keyboard
# Tab and Down are wrapped, not replaced: without a list, or when they have their own job
# (files to complete, history being browsed), the widget they were bound to runs as usual.
# Inside the list we read the keys ourselves; any key that is not ours is given back to zle.

# Draw the visible part of the list around the selected row
_fw_sel_draw() {
  emulate -L zsh
  local base= n=${#_FW_RK} vis last ln t i
  [[ $FW_STYLE == color ]] && base=${POSTDISPLAY%"$_FW_TAIL"}
  _fw_room "$BUFFER$base"
  vis=$_FW_MAX
  (( n > vis )) && (( vis = vis > 1 ? vis - 1 : 1 ))     # one line for "… 12/60"
  (( _FW_SEL < _FW_TOP )) && _FW_TOP=$_FW_SEL
  (( _FW_SEL >= _FW_TOP + vis )) && _FW_TOP=$(( _FW_SEL - vis + 1 ))
  (( _FW_TOP > n - vis + 1 )) && _FW_TOP=$(( n - vis + 1 ))
  (( _FW_TOP < 1 )) && _FW_TOP=1
  last=$(( _FW_TOP + vis - 1 )); (( last > n )) && last=$n
  REPLY=$_FW_MSG
  _fw_width $_FW_TOP $last
  _fw_format $_FW_TOP $last
  if (( n > vis && _FW_MAX > 1 )); then
    t=${(M)#_FW_RI:#?*}; i=${(M)#_FW_RI[1,_FW_SEL]:#?*}
    REPLY+=$'\n'"… $i/$t"
  fi
  _FW_SELLN=$(( _FW_SEL - _FW_TOP + 2 ))
  _fw_draw "$base"
}

# Compute the whole list for the current line. 1 = there is nothing to choose.
_fw_sel_list() {
  emulate -L zsh
  (( CURSOR == ${#BUFFER} && CURSOR )) || return 1
  local max=$_FW_MAX FW_MAXLIST=0
  _FW_MAX=100000
  _fw_describe "$BUFFER" $CURSOR
  _FW_MAX=$max
  _FW_MSG=${REPLY%%$'\n'*}
  (( ${#_FW_RK} ))
}

# Write row $1 into the command line
_fw_sel_accept() {
  emulate -L zsh
  local kind=${_FW_RI[$1]%% *} key=${_FW_RI[$1]#* } word=${BUFFER[_FW_WS,-1]} left end=
  left=${BUFFER[1,_FW_WS-1]}
  case $kind in
    (c|v*) end=' ' ;;
    (o*)   ;;                                        # --color, or --color=always
    (*)    [[ $key == -?? || $key == -??* ]] && end=' ' ;;
  esac
  if [[ -n $_FW_APPEND ]]; then
    # -a is complete: join the letter (-av), unless this program has -words (find, ffmpeg)
    if [[ $key == -[^-] && -z ${FWK[(i)${(b)_FW_PAGE}:-[^-]?*]} ]]; then key=$word${key[2]}
    else key="$word ${(q-)key}"; fi
  else key=${(q-)key}; fi
  BUFFER=$left$key$end; CURSOR=${#BUFFER}
  # the ghost text was about the previous line
  if [[ $FW_STYLE == color ]]; then POSTDISPLAY=; _FW_TAIL=; fi
  (( ${+widgets[autosuggest-fetch]} )) && { POSTDISPLAY=; zle autosuggest-fetch }
  return 0
}

# Move the selection by $1 (1 / -1), over the titles. 1 = went above the first row.
_fw_sel_move() {
  emulate -L zsh
  local i=$_FW_SEL n=${#_FW_RK}
  while :; do
    (( i += $1 ))
    (( i < 1 )) && return 1
    (( i > n )) && i=1
    [[ -n ${_FW_RI[i]} ]] && break
  done
  _FW_SEL=$i
}

_fw_select() {
  emulate -L zsh
  local key chosen=0 broken=0 esc="$(bindkey -M main '^[')"
  _FW_TOP=1; _FW_SEL=0; _FW_KW=0
  _fw_sel_move 1
  # zle waits forever after a lone Esc when that key is bound to nothing
  [[ $esc == *undefined-key ]] && bindkey -M main '^[' _fw_noop || esc=
  {
    while :; do
      _fw_sel_draw
      if [[ $FW_STYLE == color ]]; then zle -R; fi
      zle read-command || { broken=1; break }      # Ctrl-C
      key=$KEYS
      case $key in
        ($'\t'|$'\e[B'|$'\eOB'|$'\x0e')   _fw_sel_move 1 ;;
        ($'\e[Z'|$'\e[A'|$'\eOA'|$'\x10') _fw_sel_move -1 || break ;;
        ($'\r'|$'\n')  chosen=$_FW_SEL; break ;;
        ($'\e')        break ;;
        # Esc and a key typed right after it, not Alt-key
        ($'\e'[^O\[]*) zle -U -- "${key[2,-1]}"; break ;;
        (*)            zle -U -- "$key"; break ;;
      esac
    done
  } always {
    [[ -n $esc ]] && bindkey -M main -r '^['
    _FW_SEL=0; _FW_SELLN=0; _FW_KEY=
  }
  if (( broken )); then      # leave a clean line behind, like Ctrl-C does everywhere
    if [[ $FW_STYLE == color ]]; then POSTDISPLAY=; _FW_TAIL=; else zle -M ""; fi
    zle -R; zle .send-break; return
  fi
  (( chosen )) && _fw_sel_accept $chosen
  return 0
}
_fw_noop() { : }

# Run what the key was bound to before us
_fw_orig_key() {
  local w=${_FW_ORIG[$1]:-$2}
  # a plugin loaded after us may call us back: do not loop
  (( _FW_DELEG )) && w=$2
  (( _FW_DELEG++ ))
  { zle $w } always { (( _FW_DELEG-- )) }
}

_fw_tab() {
  if (( ! _FW_DELEG )) && _fw_sel_list \
     && [[ ${BUFFER[_FW_WS]} == - || ( ${_FW_RI[1]} == 'c '* && $_FW_ONE != 0 ) ]]; then
    if [[ $_FW_ONE == 1 ]]; then _FW_KEY=; _fw_sel_accept 1; else _fw_select; fi
    return
  fi
  _FW_KEY=
  _fw_orig_key tab expand-or-complete
}

_fw_down() {
  local before="$HISTNO:$CURSOR:$BUFFER"
  # history being browsed, or a line below the cursor: the key keeps its own job
  if [[ $HISTNO != $HISTCMD || $RBUFFER == *$'\n'* \
        || $LASTWIDGET == *(history|up-line|down-line|beginning-search)* \
        || ( $LASTWIDGET == _fw_down && -n $_FW_HIST ) ]] || (( _FW_DELEG )) || ! _fw_sel_list; then
    _FW_HIST=1; _FW_KEY=
    _fw_orig_key down down-line-or-history
    # end of the history: nothing below but our list
    [[ $before == "$HISTNO:$CURSOR:$BUFFER" ]] && (( ! _FW_DELEG )) && _fw_sel_list || return 0
  fi
  _FW_HIST=
  _fw_select
}

# Wrap the keys once everything is loaded, and again if something took them back
_fw_bind_keys() {
  emulate -L zsh
  [[ $FW_KEYS == 1 ]] || return 0
  local l k w i=0
  local -a seqs=('^I' '^[[B' '^[OB')
  for l in "${(@f)$(for k in $seqs; do bindkey -M main $k; done)}"; do
    k=${seqs[++i]}; w=${l##* }
    [[ $w == (_fw_tab|_fw_down) ]] && continue
    [[ $w == undefined-key ]] && w=
    if (( i == 1 )); then _FW_ORIG[tab]=$w; bindkey -M main $k _fw_tab
    else _FW_ORIG[down]=$w; bindkey -M main $k _fw_down; fi
  done
}

# drop the message when the line is accepted
_fw_finish() {
  [[ -n $_FW_TAIL && $POSTDISPLAY == *"$_FW_TAIL" ]] && POSTDISPLAY=${POSTDISPLAY%"$_FW_TAIL"}
  _FW_TAIL=; _FW_PL=; _FW_SEL=0; _FW_SELLN=0
  region_highlight=( ${region_highlight:#*memo=flagwhisper} )
}

autoload -Uz add-zle-hook-widget add-zsh-hook
zle -N _fw_widget
zle -N _fw_finish
zle -N _fw_tab
zle -N _fw_down
zle -N _fw_noop
add-zle-hook-widget line-pre-redraw _fw_widget
add-zle-hook-widget line-finish _fw_finish

# zsh-autosuggestions compatibility (any installation): each of its widgets ends with
# `zle -R` (immediate refresh). A POSTDISPLAY changed afterwards by our line-pre-redraw
# hook is then never drawn. So we draw our message right before that `zle -R`, by
# extending _zsh_autosuggest_highlight_apply (called by all its widgets). If it does not
# exist (autosuggestions absent) the hook alone is enough.
_fw_autosuggest_compat() {
  emulate -L zsh
  (( ${+functions[_zsh_autosuggest_highlight_apply]} )) || return 0
  (( ${+functions[_fw_orig_highlight_apply]} )) && return 0
  functions[_fw_orig_highlight_apply]=$functions[_zsh_autosuggest_highlight_apply]
  _zsh_autosuggest_highlight_apply() { _fw_orig_highlight_apply "$@"; _fw_widget }
}
add-zsh-hook precmd _fw_autosuggest_compat
add-zsh-hook precmd _fw_bind_keys
_fw_autosuggest_compat

# flagwhisper-debug "pacman -Syu" 10   -> shows what the plugin sees for that character
flagwhisper-debug() {
  emulate -L zsh
  local buf=${1:-$BUFFER} idx=${2:-${#1}} cmd
  local -a words; words=(${(z)buf}); cmd=${words[1]}
  _fw_room "$buf"
  FW_SYNC=1 _fw_describe "$buf" $idx
  print -r -- "buffer : $buf"
  print -r -- "index  : $idx (${buf[idx]})"
  print -r -- "cache  : $FW_CACHE  ($(command ls $FW_CACHE/v2 2>/dev/null | wc -l) files)"
  print -r -- "result : [$REPLY]"
  print -r -- "style=$FW_STYLE lang=${FW_LANG:-auto} commands[$cmd] = ${commands[$cmd]:-none}  |  man -w $cmd = $(man -w $cmd 2>&1)"
}
