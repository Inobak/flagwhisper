#!/usr/bin/env zsh
# flagwhisper test-suite.   Usage: zsh tests/run.zsh [part]    (exit code != 0 on failure)
#
#  1. parser     : man page fixtures in 6 languages  -> awk -> expected TSV
#  2. languages  : FW_LANG / $LANG selection
#  3. pty        : a real interactive zsh in a pseudo-terminal (zsh/zpty):
#                  typing, Backspace, "not found", choosing a row, background learning,
#                  and (when installed) coexistence with zsh-autosuggestions.
emulate -L zsh
setopt extended_glob
zmodload zsh/zpty zsh/datetime || { print "zsh/zpty and zsh/datetime are required"; exit 2 }

ROOT=${${(%):-%x}:A:h:h}
FIX=$ROOT/tests/fixtures
TMP=$(mktemp -d) || exit 2
trap 'zpty -d fw 2>/dev/null; rm -rf $TMP' EXIT
integer PASS=0 FAILN=0 SKIP=0

# The parts do not depend on each other: without argument they all run at the same time.
PARTS=(unit plain color typing-plain typing-color select-plain select-color background help autosuggest)
if [[ -z $1 ]]; then
  for p in $PARTS; do zsh ${(%):-%x} $p >$TMP/out.$p 2>&1 & done
  wait
  for p in $PARTS; do
    grep -v '^passed: ' $TMP/out.$p
    sum=$(grep '^passed: ' $TMP/out.$p) || { print "FAIL - part $p did not finish"; (( FAILN++ )) }
    sum=(${=sum}); (( PASS += ${sum[2]:-0}, FAILN += ${sum[4]:-0}, SKIP += ${sum[6]:-0} ))
  done
  print; print "passed: $PASS   failed: $FAILN   skipped: $SKIP"
  (( FAILN == 0 )); exit
fi
part() { [[ $PART == $1 ]] }
PART=$1

ok()   { (( PASS++ )); print -r -- "ok   - $1" }
fail() { (( FAILN++ )); print -r -- "FAIL - $1"; [[ -n $2 ]] && print -r -- "       $2" }
skip() { (( SKIP++ )); print -r -- "skip - $1 ($2)" }
eq()   { [[ $2 == $3 ]] && ok $1 || fail $1 "expected: ${(q+)3}"$'\n'"       got:      ${(q+)2}" }
has()  { [[ $2 == *${~${(b)3}}* ]] && ok $1 || fail $1 "expected to contain: ${(q+)3}"$'\n'"       got: ${(q+)2[-300,-1]}" }
hasnt(){ [[ $2 != *${~${(b)3}}* ]] && ok $1 || fail $1 "must not contain: ${(q+)3}" }

if part unit; then
# ───────────────────────── 1. parser ─────────────────────────
print "# parser"
parse() { LC_ALL=C awk -f $ROOT/flagwhisper.awk $1 | tr '\037' '|' }
eq "parser ja: NAME + CJK full stop" "$(parse $FIX/ja.man)" $'_||ディレクトリの内容を一覧表示する\na|説明|. で始まる名前のエントリも無視しない||1\n--all|説明|. で始まる名前のエントリも無視しない||1\nl|説明|詳細形式で一覧表示する||2'
eq "parser zh: NAME 名称 + fullwidth dash" "$(parse $FIX/zh.man | head -1)" '_||列出目录内容'
eq "parser ru: NAME ИМЯ"          "$(parse $FIX/ru.man | head -1)" '_||выводит содержимое каталогов'
eq "parser es: NAME NOMBRE"       "$(parse $FIX/es.man | head -1)" '_||lista el contenido de directorios'
eq "parser de: NAME BEZEICHNUNG"  "$(parse $FIX/de.man | head -1)" '_||Verzeichnisinhalte auflisten'
eq "parser fr: NAME NOM"          "$(parse $FIX/fr.man | head -1)" "_||Afficher le contenu d'un répertoire"
eq "parser fr: option -l"         "$(parse $FIX/fr.man | tail -1)" 'l|DESCRIPTION|utiliser un format de liste long||2'
JA=; repeat 200 JA+=あ
print -r -- $'NOM\n       foo - x\n\nDESCRIPTION\n       -a     '$JA >$TMP/long.man
if parse $TMP/long.man | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; then ok "parser: truncation never splits a UTF-8 character"; else fail "parser: truncation split a UTF-8 character"; fi

# ───────────────────────── 2. languages ─────────────────────────
print "# languages"
langof() { env -u LC_ALL -u LC_MESSAGES -u FW_LANG "$@" zsh -fc "source $ROOT/flagwhisper.plugin.zsh; print -r -- \$FW_T_NOTFOUND" }
eq "lang default (C) = English"       "$(langof LANG=C)"           '%s: not found in the %s man page'
eq "lang from \$LANG=fr_FR.UTF-8"     "$(langof LANG=fr_FR.UTF-8)" '%s : introuvable dans le man de %s'
eq "lang FW_LANG beats \$LANG"        "$(langof LANG=fr_FR.UTF-8 FW_LANG=de)" '%s: nicht in der man-Seite von %s gefunden'
eq "lang unknown falls back to en"    "$(langof LANG=xx_XX)"       '%s: not found in the %s man page'
for f in $ROOT/lang/*.zsh; do
  zsh -n $f && [[ $(zsh -fc "source $f; print \$FW_T_NOTFOUND\$FW_T_NOTAPPLY") == *%s* ]] \
    && ok "lang file ${f:t} is valid" || fail "lang file ${f:t} is broken"
done

# universal flags absent from a man page must not be reported as errors
dbg() { local b=$1; shift; env -u LC_ALL FW_LANG=en MANPATH=$FIX/man PATH=$FIX/bin:/usr/bin:/bin FW_CACHE=$TMP/cache-dbg "$@" zsh -fc "source $ROOT/flagwhisper.plugin.zsh; flagwhisper-debug '$b' ${#b}" | tr '\n' '\r' | sed -n 's/.*result : \[\([^]]*\)\].*/\1/p' | tr '\r' '|' }
has "--help missing from the man page -> neutral hint, not an error" "$(dbg 'fwdemo --help')"    '--help → standard flag'
has "--version missing from the man page -> neutral hint"           "$(dbg 'fwdemo --version')" '--version → standard flag'
has "a really unknown long option is still an error"                "$(dbg 'fwdemo --nope')"    '✗ --nope'

# suggestions, candidates, unknown command, missing documentation
print "# suggestions"
eq  "suggest: sub-commands right after the command"     "$(dbg 'fwdemo ')"          '› sub-commands|sub            sub-command of fwdemo|sub-way        hyphenated sub-command|› options|-a, --all      Show all entries. Includes hidden ones|-b, --brief    Print a brief summary|-c, --color    Colorize the output|-d, --debug    Enable debugging|-e, --extra    Show extra information|-v, --verbose  Be verbose'
eq  "suggest: options of a sub-command page"            "$(dbg 'fwdemo sub ')"      '› sub-commands|deep            second level command|› options|-s, --sub-only  Only act on the sub-command'
has "suggest: lone - lists every option"                "$(dbg 'fwdemo -')"         '-a, --all      Show all entries'
has "suggest: lone -- lists long options"               "$(dbg 'fwdemo --')"        '--brief    Print a brief summary'
eq  "suggest: partial long option -> candidates"        "$(dbg 'fwdemo --ver')"     '› matches|--verbose  Be verbose'
has "not installed: names the providing package"          "$(dbg 'fwtool ')"          'extra/fwtool (A tool that is not installed) → pacman -S fwtool'
eq  "suggest: unknown command -> not found"             "$(dbg 'nosuchcmd-xyz ')"   '✗ nosuchcmd-xyz: command not found'
eq  "suggest: unknown command, cursor on its arguments" "$(dbg 'nosuchcmd-xyz -x')" '✗ nosuchcmd-xyz: command not found'
eq  "suggest: no false 'not found' under sudo/env"      "$(dbg 'sudo -u someone ls')" ''
eq  "no documentation -> says so"                       "$(dbg 'fw-nohelp -q')"     'ℹ no man page for fw-nohelp (FW_HELP=1 reads --help)'
eq  "no documentation -> FW_QUIET=1 keeps quiet"        "$(dbg 'fw-nohelp -q' FW_QUIET=1)" ''
has "no documentation -> hint dropped when FW_HELP=1"   "$(dbg 'fw-nohelp ' FW_HELP=1)" '|build          Build or rebuild services|'

print "# sub-commands"
eq  "filter: words starting like the one being typed"   "$(dbg 'fwopts sta')"        '› matches|start   Start the units|status  Show the status, i.e. what runs'
eq  "filter: complete word -> description + longer names" "$(dbg 'fwdemo sub')"      'sub → sub-command of fwdemo|sub-way  hyphenated sub-command'
eq  "filter: nothing for a word that is no sub-command" "$(dbg 'fwdemo file')"       ''
hasnt "man: a separate program is not a sub-command"    "$(dbg 'fwdemo ')"           'tool'
has "help completes the man page (plug*)"               "$(dbg 'fwmix ' FW_HELP=1)"  'plug    A plugin'
has "help completes the man page (auth:)"               "$(dbg 'fwmix ' FW_HELP=1)"  'auth    Log in'
has "the man page wins over the help"                   "$(dbg 'fwmix ' FW_HELP=1)"  'native  from the man page'
hasnt "without FW_HELP the program is not executed"     "$(dbg 'fwmix ' FW_CACHE=$TMP/nohelp)" 'plug'
eq  "level 2 from --help"                               "$(dbg 'fwmix plug ' FW_HELP=1)" '› sub-commands|down        Stop it all|up          Start it all|› options|-f, --file  Configuration'
eq  "level 3 from --help, its own options only"         "$(dbg 'fwmix plug up -' FW_HELP=1)" '› options|-d, --detach  Run in the background|--build       Build first|--bare        Bare mode'
eq  "level 3: what is written is not suggested again"   "$(dbg 'fwmix plug up -d --b' FW_HELP=1)" '› matches|--build  Build first|--bare   Bare mode'
hasnt "general help printed for a sub-command"          "$(dbg 'fwmix auth ' FW_HELP=1)" 'sub-commands'
eq  "value of an option is not a sub-command"          "$(dbg 'fwmix plug -f up ' FW_HELP=1)" '› sub-commands|down        Stop it all|up          Start it all|› options|-f, --file  Configuration'
has "FW_MAXLIST caps the list and says what is left"    "$(dbg 'fwdemo -' FW_MAXLIST=3)" '|-b, --brief  Print a brief summary|… +4'
eq  "a new command starts after a pipe"                 "$(dbg 'fwdemo -a | fwopts -q')" "$(dbg 'fwopts -q')"

print "# search in the descriptions"
eq  "nothing by that name: error, then what mentions it" "$(dbg 'fwopts --direct')" '✗ --direct: not found in the fwopts man page|› in the descriptions|--recursive  Walk the directories'
eq  "names first, descriptions below"     "$(dbg 'fwdemo --inc')" '✗ --inc: not found in the fwdemo man page|› in the descriptions|--all  Show all entries. Includes hidden ones'
eq  "names first (--ver), then the others" "$(dbg 'fwopts --ver')" '› matches|--verbose  Be verbose. May be given multiple times'
eq  "an option without a long name keeps its letter" "$(dbg 'fwopts --noth')" '✗ --noth: not found in the fwopts man page|› in the descriptions|-q  Print nothing'
hasnt "only the beginning of words"       "$(dbg 'fwopts --rectories')" 'Walk'
hasnt "not before 3 letters"              "$(dbg 'fwopts --di')" 'Walk'
hasnt "an option already written is out"  "$(dbg 'fwopts -r --direct')" 'Walk'
eq  "sub-commands too"                    "$(dbg 'fwopts units')" '› in the descriptions|start  Start the units'
has "the word found stays visible"        "$(dbg 'fwdemo --hidden' COLUMNS=40)" 'ncludes hidden'

print "# options that only work with some operations"
eq  "--clean: names the operation, lists what goes with it" "$(dbg 'fwpac --clean ')" 'ℹ --clean: use it with -S|-S, --sync     Fetch|-v, --verbose  Say more|--print        Only show|-i, --info     About a remote package'
eq  "--print: two operations"             "$(dbg 'fwpac --print -')" 'ℹ --print: use it with -S, -R|-R, --remove   Take away|-S, --sync     Fetch|-v, --verbose  Say more|-c, --clean    Empty the store|-i, --info     About a remote package'
eq  "two options narrow it further"       "$(dbg 'fwpac --print --info --')" 'ℹ --print, --info: use it with -S|--sync     Fetch|--verbose  Say more|--clean    Empty the store'
eq  "the operation is written: as before" "$(dbg 'fwpac --clean -S ')" '› options|-v, --verbose  Say more|--print        Only show|-i, --info     About a remote package'
eq  "--sync counts as -S"                 "$(dbg 'fwpac --sync ')" '› options|-v, --verbose  Say more|--print        Only show|-c, --clean    Empty the store|-i, --info     About a remote package'
eq  "wrong operation afterwards"          "$(dbg 'fwpac --clean -Q')" '--clean → ⚠ does not apply to -Q (SYNC OPTIONS (APPLY TO -S))'
has "option of another operation"         "$(dbg 'fwpac --clean --changelog')" '⚠ does not apply to -S (QUERY OPTIONS'
hasnt "right operation: no warning"       "$(dbg 'fwpac --clean -S')" '⚠'

print "# options already used"
W="$(dbg 'fwopts -ar')";      has "first use: no warning"            $W 'r → Walk the directories|'
hasnt "used options leave the list"                                  $W '--all'
has "same group (-ara)"       "$(dbg 'fwopts -ara')"      '⚠ a: already used in this command — Show everything'
has "every time (-arar)"      "$(dbg 'fwopts -arar')"     '⚠ r: already used in this command'
has "separate words"          "$(dbg 'fwopts -a x -a')"   '⚠ a: already used in this command'
has "long after short"        "$(dbg 'fwopts -a --all')"  '⚠ --all: already used (-a)'
has "short after long"        "$(dbg 'fwopts --all -a')"  '⚠ a: already used (--all)'
has "synonym (-rR)"           "$(dbg 'fwopts -rR')"       '⚠ R: already used (-r)'
hasnt "repeatable option (-vv)"          "$(dbg 'fwopts -vv')"          '⚠'
hasnt "option with a value (-o x -o)"    "$(dbg 'fwopts -o x -o')"      '⚠'
eq  "letters glued to -o are its value"  "$(dbg 'fwopts -ofara')"       'o → Write to FILE'
eq  "letters glued to -i are its value"  "$(dbg 'fwopts -iaa')"         'i → Edit in place'
eq  "value expected: description stays"  "$(dbg 'fwopts -o ')"          'o → Write to FILE'
eq  "nothing after --"                   "$(dbg 'fwopts -a -- -a')"     ''
hasnt "other command on the line"        "$(dbg 'fwopts -a ; fwopts -a')" '⚠'

fi
# ───────────────────────── 3. pty ─────────────────────────
strip() { REPLY=${1//$'\e'\[[0-9;?]#[A-Za-z]/}; REPLY=${REPLY//$'\e'\][^$'\a']#$'\a'/}; print -rn -- ${REPLY//$'\r'/} }

# rd <seconds> : read everything the shell prints for <seconds> into $OUT
rd() {
  local c end=$(( EPOCHREALTIME + $1 )); OUT=
  while (( EPOCHREALTIME < end )); do
    if zpty -r -t fw c 2>/dev/null; then OUT+=$c; else sleep 0.03; fi
  done
  OUT=$(strip $OUT)
}
send() { zpty -w -n fw "$1" }

# start <style> [extra setup...] : fresh interactive zsh with the plugin sourced
start() {
  local style=$1; shift
  zpty -d fw 2>/dev/null
  rm -rf $TMP/cache; mkdir -p $TMP/home
  zpty fw env -i HOME=$TMP/home PATH=$FIX/bin:/usr/bin:/bin MANPATH=$FIX/man TERM=xterm \
       LANG=C.UTF-8 LC_ALL=C.UTF-8 COLUMNS=100 LINES=30 FW_CACHE=$TMP/cache FW_STYLE=$style \
       zsh -f -i
  rd 1
  send "PS1='%% '; stty cols 100 rows 30; ${(j:; :)@}; source $ROOT/flagwhisper.plugin.zsh; clear"$'\r'
  rd 1.5
}
stop() { send $'\x15'; zpty -d fw 2>/dev/null }

# zsh redraws only the cells that changed, so in the raw pty stream a message that
# differs from the previous one by its first letter arrives as a diff. For the color
# style we therefore assert on the description text (unique per option).
for style in plain color; do
  part $style || continue
  print "# pty / FW_STYLE=$style"
  start $style
  if [[ $style == color ]]; then A='Show all entries' B='Print a brief summary' V='Be verbose' S='Only act on the sub-command'
  else A='a → Show all entries' B='b → Print a brief summary' V='--verbose → Be verbose' S='s → Only act on the sub-command'; fi
  send "fwdemo -a"; rd 1.2
  has "[$style] typing shows the option description"  "$OUT" $A
  send "b"; rd 1
  has "[$style] typing -b shows its description"      "$OUT" $B
  send $'\x7f'; rd 1
  has "[$style] Backspace brings the message back (-ab -> -a)" "$OUT" $A
  send $'\x7f'; send "z"; rd 1
  has "[$style] unknown option -> ✗ message"          "$OUT" '✗ z: not found in the fwdemo man page'
  send $'\x15'; send "fwdemo --verbose"; rd 1
  has "[$style] long option --verbose"                "$OUT" $V
  send $'\x15'; send "fwdemo sub -s"; rd 1.2
  has "[$style] sub-command page (fwdemo-sub)"        "$OUT" $S
  stop
done

# letter by letter in a real terminal, then everything erased
for style in plain color; do
  part typing-$style || continue
  start $style "FW_HELP=1"
  send "fwmix "; rd 1.5
  send "plug "; rd 1.5
  has "[$style/typing] sub-commands of level 2"     "$OUT" 'Stop it all'
  for c in u p ' ' -; do send $c; rd .4; done
  rd .5; send d; rd .5
  has "[$style/typing] option of level 3"           "$OUT" 'Run in the background'
  send d; rd .6
  has "[$style/typing] duplicate -> warning"        "$OUT" '⚠ d: already used in this command'
  send $'\x7f'; rd .6
  hasnt "[$style/typing] Backspace removes the warning" "$OUT" '⚠'
  for i in {1..14}; do send $'\x7f'; done; rd .6
  send $'\x15'"echo O''K"$'\r'; rd .6
  has "[$style/typing] line still usable after erasing" "$OUT" 'OK'
  stop
done

# choosing a row: what ends up in the command line is checked by running it (ARGS:...)
D=$'\e[B' U=$'\e[A' E=$'\r'
for style in plain color; do
  part select-$style || continue
  print "# pty / choosing in the list, FW_STYLE=$style"
  # try <name> <expected ARGS> keys... : press the keys one by one, then run the line
  try() {
    local name=$1 want=$2 k; shift 2
    send $'\x15'; rd .2
    for k in "$@"; do send "$k"; rd .35; done
    hasnt "[sel/$style] $name: nothing was run yet" "$OUT" 'ARGS:'
    send $'\r'; rd .6
    has "[sel/$style] $name" "$OUT" "ARGS:$want"$'\n'
  }
  start $style "cd $TMP/home" "touch some-file" "print -s 'fwdemo old1'" "print -s 'fwdemo old2'"
  send "fwdemo sub "; rd 1.2                       # learn both pages first
  try "Down, Down, Enter writes the 2nd option"     "-b"        "fwdemo -" $D $D $E
  try "Tab picks a sub-command"                     "sub"       "fwdemo su" $'\t' $E
  try "only one match: Tab writes it at once"       "--verbose" "fwdemo --ver" $'\t'
  try "a letter joins the group"                    "-ab"       "fwdemo -a" $'\t' $E
  try "Up goes back"                                "-b"        "fwdemo -" $'\t' $'\t' $'\t' $U $E
  try "from the last row to the first"              "-a"        "fwdemo -" $D $D $D $D $D $D $D $E
  try "Esc leaves, the line is untouched"           "-c"        "fwdemo -" $'\t' $'\e' c
  try "Up on the first row leaves"                  "-d"        "fwdemo -" $D $U d
  try "Down, Enter picks a row found by its description" "--brief" "fwdemo --summ" $D $E
  try "any other key is typed"                      "-e"        "fwdemo -" $D e
  try "Tab still completes files"                   "some-file" "fwdemo some-f" $'\t'
  send $'\x15'$'\x10'; rd .3; send $U; rd .3; send $D; rd .4; send $'\x15'; rd .3
  send "fwdemo -"; rd .5; send $D; rd .4; send $'\x03'; rd .5; send "echo O''K"$'\r'; rd .6
  has "[sel/$style] Ctrl-C drops the line" "$OUT" $'\nOK'
  stop
  start $style "print -s 'fwdemo old1'" "print -s 'fwdemo old2'" "FW_MAXLIST=3"
  send "fwdemo "; rd 1.2
  try "the list scrolls"                            "-e"        "fwdemo -" $D $D $D $D $D $E
  # after the line just run (-e) and the two above
  try "Up, Up, Down stays in the history"           "-e"        $U $U $D
  stop
  start $style "FW_KEYS=0"
  send "bindkey '^I'; bindkey '^[[B'"$'\r'; rd .6
  hasnt "[sel/$style] FW_KEYS=0 leaves the keys alone" "$OUT" '_fw_'
  stop
done

# background learning: nothing cached yet and rendering a page takes 1 s (man shim),
# so typing must never wait for it; the message shows up by itself afterwards.
if part background; then
print "# pty / background learning"
start plain "export FWT_SLOW=1"
send "fwdemo -b"
rd 0.4
has  "[bg] keystrokes are echoed without waiting for man" "$OUT" 'fwdemo -b'
hasnt "[bg] no message yet while the cache is being built" "$OUT" 'Print a brief summary'
send "q"; rd 0.3
has  "[bg] still typing while learning"                "$OUT" 'fwdemo -bq'
send $'\x7f'; rd 3.5
has  "[bg] message appears by itself once the cache is ready" "$OUT" 'b → Print a brief summary'
[[ -s $TMP/cache/v2/fwdemo.tsv ]] && ok "[bg] cache file written (atomic)" || fail "[bg] cache file missing"
[[ -z $(print -l $TMP/cache/v2/*.tsv.*~*.nohelp(N)) ]] && ok "[bg] no temporary files left" || fail "[bg] temporary files left behind"
stop

fi

# --help fallback (opt-in): a hyphenated command without any man page
if part help; then
print "# pty / --help fallback"
start color "FW_HELP=1"
send "fw-nohelp --quiet"; rd 2.5
has "[help] FW_HELP=1 parses --help of a hyphenated command" "$OUT" 'Print nothing'
send $'\x15'; send "fw-nohelp build"; rd 1.5
has "[help] sub-command word described from the 'Commands:' list" "$OUT" 'Build or rebuild services'
send $'\x15'; send "fw-nohelp run -d"; rd 3
has "[help] sub-command options come from 'cmd sub --help'" "$OUT" 'Run in the background'
send $'\x15'; send "fw-nohelp -f x.yml build"; rd 1.5
has "[help] sub-command position skips a flag's value" "$OUT" 'Build or rebuild services'
stop
start color
send "fw-nohelp --quiet"; rd 2.5
hasnt "[help] without FW_HELP the command is never executed" "$OUT" 'Print nothing'
stop

fi

# zsh-autosuggestions (any installation): the message must show, and accepting a
# suggestion must never paste the message into the command line.
if part autosuggest; then
AS=
for f in /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh \
         /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
         /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
         ${ZSH_AUTOSUGGEST_FILE:-/nonexistent}; do [[ -r $f ]] && { AS=$f; break }; done
print "# pty / zsh-autosuggestions"
if [[ -z $AS ]]; then
  skip "autosuggestions tests" "zsh-autosuggestions not found (set ZSH_AUTOSUGGEST_FILE)"
else
  for style in plain color; do
    start $style "print -s 'fwdemo -ab --color /tmp'" "source $AS"
    send "fwdemo -a"; rd 1.2
    has "[as/$style] message shown next to a suggestion" "$OUT" 'a → Show all entries'
    send $'\x1b[C'; rd .6        # → accepts the suggestion
    send $'\r'; rd 1
    has "[as/$style] accepted suggestion executed verbatim" "$OUT" 'ARGS:-ab --color /tmp'
    hasnt "[as/$style] message never leaks into the command" "$OUT" 'ARGS:-ab --color /tmp'$'\n''  '
    stop
  done
  start color "print -s 'fwdemo -ab --color /tmp'" "source $AS"
  send "fwdemo -"; rd 1.2; send $'\t'; rd .4; send $'\e[B'; rd .4; send $'\r'; rd .6
  hasnt "[as/color] Enter in the list does not run the line" "$OUT" 'ARGS:'
  send $'\r'; rd .6
  has "[as/color] the chosen option is written, not the ghost text" "$OUT" 'ARGS:-b'$'\n'
  stop
  # reverse load order: plugin first, autosuggestions afterwards
  start color "print -s 'fwdemo -ab --color /tmp'"
  send "source $AS"$'\r'; rd 1.5
  send "fwdemo -a"; rd 1.2
  has "[as/color, loaded after] message shown next to a suggestion" "$OUT" 'Show all entries'
  stop
fi
fi

print "passed: $PASS   failed: $FAILN   skipped: $SKIP"
(( FAILN == 0 ))
