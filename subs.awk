# Find the sub-commands of a program among the man page sources "cmd-xxx.N" next to its own.
# Run with LC_ALL=C and -v cmd="docker container". Input: for each file, a line
# "\034xxx" (what follows "cmd-" in the file name), then the beginning of its roff source.
# Output: name <US> description, for real sub-commands of that level only. The SYNOPSIS decides:
#   docker-container-attach  "docker container attach"  -> level 2, not a sub-command of docker
#   git-commit-graph         "git commit-graph"         -> sub-command of git
#   ssh-keygen               "ssh-keygen"               -> a separate program
function finish(   t, p, c, q, d) {
  if (name == "") return
  t = syn
  while (match(t, /\[[^][]*\]/)) t = substr(t, 1, RSTART - 1) " " substr(t, RSTART + RLENGTH)
  gsub(/[ \t]+/, " ", t); t = " " t " "
  q = " " cmd " " name
  p = index(t, q); c = substr(t, p + length(q), 1)
  if ((p > 0 && c !~ /[A-Za-z0-9_-]/) || (nam != "" && name !~ /-/ && !index(syn, substr(cmd, 1, index(cmd " ", " ") - 1)))) {
    d = nam
    if (match(d, / (-|\342\200\223|\342\200\224) /)) d = substr(d, RSTART + RLENGTH); else d = nd
    gsub(/[ \t]+/, " ", d); sub(/^ /, "", d); sub(/[ .]+$/, "", d)
    if (length(d) > 140) {
      p = 140
      while (p > 0 && substr(d, p + 1, 1) ~ /[\200-\277]/) p--
      d = substr(d, 1, p) "..."
    }
    print name US d
  }
}
BEGIN { US = "\037"; name = "" }
/^\034/ { finish(); name = substr($0, 2); syn = ""; nam = ""; nd = ""; nsec = 0; next }
/^[.'][ \t]*\\"/ { next }
{
  l = $0
  gsub(/\\f(\[[^]]*\]|\(..|.)/, "", l); gsub(/\\s[-+]?[0-9]+/, "", l); gsub(/\\m\[[^]]*\]/, "", l)
  gsub(/\\(-|\(hy|\(mi)/, "-", l); gsub(/\\\((en|em)/, "-", l)
  gsub(/\\(\(aq|\*\(Aq)/, "'", l); gsub(/\\[ ~0]/, " ", l); gsub(/\\[&%|^c\/,]/, "", l)
  if (l ~ /^\.[ ]*S[Hh]/) { nsec++; next }      # 1st section = NAME, 2nd = SYNOPSIS, any language
  if (nsec == 1 && l ~ /^\.[ ]*SS/) { nsec++; next }
  if (l ~ /^\.Nd /) { nd = substr(l, 5); next }
  if (l ~ /^[.']/) {
    if (l !~ /^\.[ ]*(B|I|BR|RB|IR|RI|BI|IB|SY|Nm|Cm|Ic|Ar|Op|OP|Fl|Li) /) next
    if (l ~ /^\.[ ]*(BR|RB|IR|RI|BI|IB) /) { sub(/^\.[ ]*[A-Z]+ /, "", l); gsub(/" *"/, "", l) }
    else sub(/^\.[ ]*[A-Za-z]+ /, "", l)
    gsub(/"/, "", l)
  }
  if (nsec == 1) { if (nam == "" || l !~ / (-|\342\200\223|\342\200\224) /) nam = nam " " l }
  else if (nsec == 2) syn = syn " " l
}
END { finish() }
