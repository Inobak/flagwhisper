# Extract the options of a man page (or of a --help) read on stdin.
# Run with LC_ALL=C (bytes): everything is handled as bytes, UTF-8 included.
# -v help=1: the input is a --help, where commands may sit under any heading.
# Output (US = \037):  _ <US><US> description of the program
#                      key <US> section <US> description <US> flags <US> group
#   key    letter, --long, -word, or cmd:name for a sub-command
#   flags  v = takes a value, o = optional value glued to the letter, r = may be repeated
#   group  number shared by all the spellings of one entry (-a, --all)
# First sentence: cut at ". " (after 25 bytes) or at the CJK full stop U+3002 / U+FF0E
function cut(d,   p, off, q, r) {
  off = 0
  while ((p = index(substr(d, off + 1), ". ")) > 0) {
    off += p
    if (off >= 25 && substr(d, 1, off) !~ /(i\.e|e\.g|etc|vs|cf|resp)\.$/) { d = substr(d, 1, off - 1); break }
  }
  q = index(d, "\343\200\202"); r = index(d, "\357\274\216")
  if (r > 0 && (q == 0 || r < q)) q = r
  if (q > 1) d = substr(d, 1, q - 1)
  sub(/\.$/, "", d)
  return d
}
# truncate to n bytes without splitting a UTF-8 character
function trunc(d, n,   k) {
  if (length(d) <= n) return d
  k = n
  while (k > 0 && substr(d, k + 1, 1) ~ /[\200-\277]/) k--
  return substr(d, 1, k) "..."
}
# Does the documentation say that giving the option several times is meaningful?
function repeats(t,   i) {
  if (t ~ /no (extra|additional|further) effect/) return 0
  if (t ~ REPRE) return 1
  for (i = 1; i <= nkeys; i++)
    if (length(keys[i]) == 1 && index(t " ", "-" keys[i] keys[i])) return 1
  return 0
}
function flush(   i, d, f, rep) {
  if (nkeys > 0) {
    d = desc
    gsub(/[ \t]+/, " ", d); sub(/^ /, "", d); sub(/ $/, "", d)
    d = trunc(cut(d), 140)
    if (d != "") {
      gid++
      rep = (kind == "opt" && repeats(full)) ? "r" : ""
      for (i = 1; i <= nkeys; i++) {
        f = isval ? "v" : kopt[i]
        print keys[i] US (kind == "cmd" ? "Commands" : sec) US d US f rep US gid
      }
    }
  }
  nkeys = 0; desc = ""; full = ""; capdone = 0; kind = ""; isval = 0
}
BEGIN {
  US = "\037"; sec = ""; nkeys = 0; desc = ""; insec_name = 0; nameDone = 0; gid = 0; cmdind = -1; syn = ""
  REPRE = "[Mm]ultiple -|multiple times|several times|more than once|(be|is|are) repeated|[Rr]epeat (this|the) (option|flag)|[Tt]wo (or more )?-"
  REPRE = REPRE "|(option|flag|flags|times|specified|specify|specifying|given|giving|used|using|passed|passing|it|this) twice"
  REPRE = REPRE "|plusieurs fois|deux fois|varias veces|dos veces|mehrfach|mehrmals|zweimal|più volte|due volte|várias vezes|duas vezes"
  REPRE = REPRE "|несколько раз|дважды|複数回|多次|两次|兩次"
  CMDWORD = "([Cc]ommand|COMMAND|[Vv]erb|VERB|[Aa]ction|ACTION)"
  # headings of a --help that never introduce commands
  NOCMDRE = "([Oo]p[tcz][a-z]*|[Oo]pç|OPTION|[Ff]lags?|FLAGS?|[Uu]sage|USAGE|[Uu]tilisation|[Aa]rgument|ARGUMENT|[Ee]xampl|EXAMPL|[Ee]xempl|[Ee]nviron|ENVIRON|[Pp]aram|[Tt]opic|TOPIC|LEARN|[Vv]ariable|[Vv]alue|Параметр|オプション|选项|選項)"
  # NAME section titles, by man page language
  NAMERE = "^(NAME|NAMES|NOM|NOMBRE|NOME|NAAM|NAMN|NAVN|NIMI|NAZWA|JM\303\211NO|N\303\201ZEV|BEZEICHNUNG|"
  NAMERE = NAMERE "\320\230\320\234\320\257|\320\235\320\220\320\227\320\222\320\220\320\235\320\230\320\225|\320\235\320\220\320\230\320\234\320\225\320\235\320\236\320\222\320\220\320\235\320\230\320\225|"   # ИМЯ НАЗВАНИЕ НАИМЕНОВАНИЕ
  NAMERE = NAMERE "\345\220\215\345\211\215|\345\220\215\347\247\260|\345\220\215\345\255\227|\345\220\215\347\250\261|"          # 名前 名称 名字 名稱
  NAMERE = NAMERE "\354\235\264\353\246\204|\304\260S\304\260M|\330\247\331\204\330\247\330\263\331\205)$"                 # 이름 İSİM الاسم
  # "cmd - description" separator: - ‐ – — − － (ASCII, U+2010, U+2013, U+2014, U+2212, U+FF0D)
  DASHRE = " (-|\342\200\220|\342\200\223|\342\200\224|\342\210\222|\357\274\215) "
}
{
  line = $0
  sub(/\r$/, "", line)
  gsub(/\t/, "        ", line)
  if (line ~ /^ *$/) { if (desc != "") capdone = 1; blank = 1; next }
  wasblank = blank; blank = 0
  ind = match(line, /[^ ]/) - 1
  txt = substr(line, ind + 1)

  # --- option line? ---
  isopt = 0
  if (txt ~ /^-[-A-Za-z0-9?]/) {
    optpart = txt; inl = ""
    if (match(txt, /  +/)) { optpart = substr(txt, 1, RSTART - 1); inl = substr(txt, RSTART + RLENGTH) }
    accept = (nkeys == 0 || kind == "cmd" || ind <= optind || (inl != "" && ind <= optind + 6))
    gsub(/[,|]/, " ", optpart)
    n = split(optpart, w, " ")
    m = 0; nv = 0; eq = 0
    for (i = 1; i <= n; i++) {
      if (w[i] !~ /^-/) {
        if (w[i] !~ /^(or|and|ou|et|oder|und|y|o|e|\/|\[.*\]|\.\.\.)$/) nv++
        continue
      }
      neg = sub(/^--\[no-\]/, "--", w[i])
      op1 = (w[i] ~ /^-[A-Za-z0-9?]\[/) ? "o" : ""
      if (w[i] ~ /^[^\[]*[=<]/) eq = 1
      sub(/[=\[<].*/, "", w[i])
      if (w[i] ~ /^-[A-Za-z0-9?]$/) { tk[++m] = substr(w[i], 2); to[m] = op1 }
      else if (w[i] ~ /^--?[A-Za-z0-9][A-Za-z0-9_-]+$/) {
        tk[++m] = w[i]; to[m] = ""
        if (neg) { tk[++m] = "--no-" substr(w[i], 3); to[m] = "" }
      }
    }
    if (m > 0 && accept) isopt = 1
    if (nv > 8) nv = 0        # a sentence, not a value name
  }
  if (isopt) {
    # "-a" and "--all" on two lines, with one description below: same option
    if (!(kind == "opt" && desc == "" && ind == optind && !wasblank)) flush()
    for (i = 1; i <= m; i++) { keys[++nkeys] = tk[i]; kopt[nkeys] = to[i] }
    kind = "opt"; if (eq || nv) isval = 1
    optind = ind; desc = inl; full = inl
    insec_name = 0
    next
  }

  # --- sub-commands ---
  # a) "  name, alias [ARG]   description", in a "Commands" section or (--help) anywhere else
  #    (in a man page: only after a blank line, justified text also has double spaces)
  gated = (help || (wasblank && ind > 4 && syn ~ CMDWORD))
  incmd = (sec ~ /([Cc]ommand|COMMAND)/ && sec !~ /(INTERACTIVE|BUILTIN|SHELL|[Ii]nteractive|[Bb]uiltin|SYNOPSIS)/)
  if (ind >= 1 && gated && (incmd || (help && sec != "" && sec !~ NOCMDRE)) && (cmdind < 0 || ind == cmdind) \
      && match(txt, /^\[?[a-z0-9]([A-Za-z0-9_.-]*[A-Za-z0-9_-])?[*:]?(, [a-z0-9][A-Za-z0-9_-]*[*:]?)*( [\[<A-Z(][^ ]*)*  +[^ ]/)) {
    cd = txt; match(cd, /  +/)
    cw1 = substr(cd, 1, RSTART - 1); cd = substr(cd, RSTART + RLENGTH)
    flush()
    kind = "cmd"; cmdind = ind; desc = cd
    sub(/^\[/, "", cw1); sub(/ [\[<A-Z(].*/, "", cw1); gsub(/,/, " ", cw1)
    n = split(cw1, w, " ")
    for (i = 1; i <= n; i++) { sub(/[*:]$/, "", w[i]); keys[++nkeys] = "cmd:" w[i]; kopt[nkeys] = "" }
    insec_name = 0
    next
  }
  # b) man page: "name [ARG...]" alone on its line, described below. Only when the synopsis
  #    says that the program takes a command (otherwise they are commands typed inside it)
  if (!help && incmd && ind > 4 && wasblank && (cmdind < 0 || ind == cmdind) \
      && txt ~ /^[a-z][a-z0-9_-]+( [\[<{(A-Z|.].*)?$/) {
    cw1 = txt; sub(/ .*/, "", cw1)
    if (syn ~ CMDWORD || index(syn " ", " " cw1 " ")) {
      flush()
      kind = "cmd"; cmdind = ind
      nkeys = 1; keys[1] = "cmd:" cw1; kopt[1] = ""
      next
    }
  }
  if (kind == "cmd" && ind <= cmdind) flush()

  # --- section / sub-section title? ---
  if (ind <= 4) {
    flush()
    sec = txt; cmdind = -1; blank = 1
    insec_name = (txt ~ NAMERE) ? 1 : 0
    next
  }

  # --- NAME section: "cmd - description" ---
  if (insec_name) {
    if (!nameDone) {
      d = txt
      if (match(d, DASHRE)) { d = substr(d, RSTART + RLENGTH); print "_" US US d; nameDone = 1 }
    }
    next
  }

  if (sec ~ /^(SYNOPSIS|ÜBERSICHT|SINOPSIS|SINOSSI|СИНТАКСИС|書式|概要)/ && length(syn) < 2000) syn = syn " " txt

  # --- description continuation ---
  if (nkeys > 0) { full = full " " txt; if (!capdone) desc = desc " " txt }
}
END { flush() }
