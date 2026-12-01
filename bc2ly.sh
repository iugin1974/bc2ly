#!/usr/bin/env bash
# bc2ly.sh - wandelt eine kompakt notierte Generalbass-Bezifferung in \figures-Code für LilyPond um.
#
# Aufruf: ./bc2ly.sh [--fb=N] [--t=N/D] [--clip] Eingabe.txt > bc.ily
#         (oder: cat Eingabe.txt | ./bc2ly.sh --t=3/4 > bc.ily)
#         --fb=N      Nummer des ersten Takts der Datei (first bar, Standard: 1)
#         --t=N/D     Taktart, Standard 4/4; z. B. --t=6/8, --t=3/4, --t=2/2
#         -c, --clip  Ausgabe zusätzlich in die Zwischenablage kopieren (nur wenn fehlerfrei)
#         -h, --help  Hilfe anzeigen
# In LilyPond:  \figures { \include "bc.ily" }
#
# Eingabenotation:
#   Zeilenende (Enter)  jede Zeile ist ein Takt und muss zur Taktart passen;
#                       das | ist optional (nur für mehrere Takte in einer Zeile)
#   Ziffern/Dauer       65/2.    ->  <6 5>2.     (jede Ziffer ist eine Bezifferung; keine Leerzeichen im Akkord)
#                       46/4     ->  <4 6>4
#                       64+2/2   ->  <6 4+ 2>2   (+ - ! \ bleiben an der davorstehenden Ziffer)
#   Durchgestrichen     6\/4     ->  <6\\>4      (\ oder \\ = durchgestrichene Ziffer; \+ und \! wie in LilyPond)
#   Wiederholung        q/4      ->  q4          (letzter Akkord)
#   Takt wiederholen    r        (Zeile nur mit r) wiederholt den vorherigen Takt
#   Dauer weggelassen   /2 6     ->  s2 <6>2     (wie in LilyPond: übernimmt die letzte Dauer,
#                                                 ohne den Multiplikator *n)
#   mehrere Ereignisse  54/4 6 _!/2  ->  <5 4>4 <6>4 <_!>2   (Leerzeichen trennen die Ereignisse)
#   Vorzeichen allein   - + !    ->  <_-> <_+> <_!>   (gilt für _; auch +6/4 -> <_+ 6>4)
#   Pause (Spacer)      /1*2     ->  s1*2
#   Pause, letzte Dauer s oder /  ->  s mit der zuletzt verwendeten Dauer (6/2 s -> <6>2 s2)
#   Kommentar           % ...    (reine Kommentarzeilen werden unverändert ausgegeben;
#                                 Kommentare am Zeilenende werden ignoriert)
#
# Ausgabe: ein Takt pro Zeile, mit der Nummer des zuletzt abgeschlossenen Takts
#          (z. B.  s1*3 | % 5   wenn die Takte 3, 4 und 5 leer sind)

set -u

usage() {
  cat <<'EOF'
bc2ly.sh - wandelt eine kompakt notierte Generalbass-Bezifferung in \figures für LilyPond um

AUFRUF
  bc2ly.sh [--fb=N] [--t=N/D] [--clip] [Datei] > bc.ily
  Ohne Datei wird von stdin gelesen.

OPTIONEN
  --fb=N        Nummer des ersten Takts der Datei (first bar, Standard: 1)
  --t=N/D       Taktart, Standard 4/4; z. B. --t=6/8, --t=3/4, --t=2/2
  -c, --clip    Ausgabe wie üblich ausgeben und zusätzlich in die Zwischenablage
                kopieren (nur wenn es keine Fehler gibt). Benötigt pbcopy (macOS),
                wl-copy / xclip / xsel (Linux) oder clip.exe (Windows, WSL, Git Bash).
  -h, --help    diese Hilfe anzeigen

NOTATION
  Jede Zeile (Enter) ist ein Takt. Leerzeichen trennen die Ereignisse.
  Ein Ereignis ist:  Ziffern[/Dauer]

    65/2.      ->  <6 5>2.     jede Ziffer ist eine Bezifferung; keine Leerzeichen im Akkord
    64+2/4     ->  <6 4+ 2>4   + - ! \ bleiben an der davorstehenden Ziffer
    _!/2       ->  <_!>2       _ = leere Position
    - + !      ->  <_-> <_+> <_!>   ein Vorzeichen allein gilt für _ (auch +6/4 -> <_+ 6>4)
    r          ->  (Takt)      eine Zeile nur mit r wiederholt den vorherigen Takt
    6\/4      ->  <6\\>4      durchgestrichene Ziffer (\ oder \\; \+ und \! gelten wie in LilyPond)
    q/4        ->  q4          wiederholt den letzten Akkord
    /2         ->  s2          Pause (Spacer)
    s  oder /  ->  s           Pause mit der zuletzt verwendeten Dauer (z. B. 6/2 s  ->  <6>2 s2)
    /1*3       ->  s1*3        mehrere Pausentakte (die Taktnummer springt um 3 weiter)
    6          ->  <6>         ohne /Dauer: übernimmt die letzte Dauer (ohne Multiplikator *n)

  Beispiel:   54/4 6 _!/2   ->   <5 4>4 <6>4 <_!>2 | % 1

  Das | ist optional: man braucht es nur, um mehrere Takte in eine Zeile zu schreiben.
  Kommentare: % bis zum Zeilenende wird ignoriert; eine reine Kommentarzeile
  (z. B. % Seite 2) und Leerzeilen werden unverändert in die Ausgabe übernommen.

AUSGABE
  Ein Takt pro Zeile, mit | und Taktnummer:   <6 5>2. q4 | % 12
  Ergibt ein Takt nicht die gewählte Taktart, erscheint eine Fehlermeldung mit der
  Zeilennummer, und die Taktnummer zählt nicht weiter. Exit-Code 1, wenn Fehler
  aufgetreten sind (dann wird auch nichts in die Zwischenablage kopiert).
  Fehler erscheinen rot (Meldung, Quellzeile und erzeugter Takt), wenn die Ausgabe
  ein Terminal ist; in Dateien und Pipes gibt es keine Farbcodes. NO_COLOR=1 schaltet
  die Farben ab.

IN LILYPOND
  \figures { \include "bc.ily" }
EOF
}

# Kopiert eine Datei in die Zwischenablage; probiert die gängigen Programme der Reihe nach
# (macOS: pbcopy / Wayland: wl-copy / X11: xclip, xsel / Windows, WSL, Git Bash: clip.exe)
copy_to_clipboard() {
  local f=$1
  if   command -v pbcopy >/dev/null 2>&1; then pbcopy < "$f"
  elif [[ -n ${WAYLAND_DISPLAY:-} ]] && command -v wl-copy >/dev/null 2>&1; then wl-copy < "$f"
  elif command -v xclip >/dev/null 2>&1; then xclip -selection clipboard < "$f"
  elif command -v xsel >/dev/null 2>&1; then xsel --clipboard --input < "$f"
  elif command -v clip.exe >/dev/null 2>&1; then clip.exe < "$f"
  else return 1
  fi
}

start=1
timesig="4/4"
file=""
clip=0
for arg in "$@"; do
  case $arg in
    -h|--help) usage; exit 0 ;;
    -c|--clip) clip=1 ;;
    --fb=*)    start=${arg#--fb=} ;;
    --t=*)     timesig=${arg#--t=} ;;
    -*)        echo "Unbekannte Option: $arg (siehe --help)" >&2; exit 2 ;;
    *)         file=$arg ;;
  esac
done
[[ $start =~ ^[0-9]+$ ]] || { echo "--fb erwartet eine ganze Zahl (z. B. --fb=5)" >&2; exit 2; }
[[ $timesig =~ ^([0-9]+)/([0-9]+)$ ]] || { echo "--t erwartet N/D (z. B. --t=6/8)" >&2; exit 2; }
num=${BASH_REMATCH[1]}
den=${BASH_REMATCH[2]}
WHOLE=256        # eine ganze Note = 256 Einheiten
(( num > 0 && den > 0 && (WHOLE * num) % den == 0 )) || { echo "Ungültige Taktart: $timesig" >&2; exit 2; }
BAR=$(( WHOLE * num / den ))   # Länge eines Takts in der gewählten Taktart

tot=0            # bisher aufsummierte Dauer im aktuellen Takt
bars=$(( start - 1 ))   # bisher abgeschlossene Takte
out=""           # Inhalt des aktuellen Takts
lineno=0
errors=0
lastdur=""       # zuletzt verwendete Dauer (ohne *n); Ereignisse ohne Dauer übernehmen sie

# --clip: eine Kopie der Ausgabe (ohne Farbcodes) sammeln, um sie am Ende zu kopieren
clip_tmp=""
if (( clip )); then
  clip_tmp=$(mktemp) || { echo "mktemp ist fehlgeschlagen" >&2; exit 1; }
  trap 'rm -f "$clip_tmp"' EXIT
fi

# Wandelt eine LilyPond-Dauer (z. B. 2. 1*2 4*3/2) in Einheiten von 1/256 einer ganzen Note um
dur_units() {
  local s=$1 base dots mn=1 md=1 d add i
  local re='^([0-9]+)(\.*)(\*([0-9]+)(/([0-9]+))?)?$'
  [[ $s =~ $re ]] || return 1
  base=${BASH_REMATCH[1]}
  dots=${BASH_REMATCH[2]}
  [[ -n ${BASH_REMATCH[4]} ]] && mn=${BASH_REMATCH[4]}
  [[ -n ${BASH_REMATCH[6]} ]] && md=${BASH_REMATCH[6]}
  (( base > 0 && WHOLE % base == 0 && md > 0 )) || return 1
  d=$(( WHOLE / base ))
  add=$d
  for (( i = 0; i < ${#dots}; i++ )); do
    add=$(( add / 2 ))
    d=$(( d + add ))
  done
  echo $(( d * mn / md ))
}

# Trennt die Ziffern: "65" -> "6 5", "64+2" -> "6 4+ 2", "_+6" -> "_+ 6".
# Jede Ziffer (oder _) ist eine Bezifferung; die Zeichen + - ! \ bleiben an der davorstehenden
# Ziffer. Ein einzelnes \ (oder \\) wird zu \\ (durchgestrichene Ziffer); \+ und \! bleiben
# die LilyPond-Zeichen. Die Klammern [ ] dürfen an Anfang/Ende einer Bezifferung stehen.
expand_figs() {
  local s=${1//[[:space:]]/} out="" bs='\' p1=$'\001' p2=$'\002'
  s=${s//"$bs$bs"/"$bs"}               # \\ wird wie \ behandelt
  s=${s//"$bs+"/"$p1"}                 # \+ und \! bleiben eigene LilyPond-Zeichen (Platzhalter)
  s=${s//"$bs!"/"$p2"}
  s=${s//"$bs"/"$bs$bs"}               # übrig gebliebenes \ -> \\ (durchgestrichene Ziffer)
  [[ ${s:0:1} == [-+!"$bs""$p1""$p2"] ]] && s="_$s"   # Vorzeichen ohne Ziffer gilt für _ : "-" -> "_-"
  local re='^(\[?([0-9]|_)([-+!]|\\\\|['"$p1$p2"'])*\]?)(.*)$'
  while [[ -n $s ]]; do
    [[ $s =~ $re ]] || return 1
    out+="${BASH_REMATCH[1]} "
    s=${BASH_REMATCH[4]}
  done
  out=${out//"$p1"/"$bs+"}
  out=${out//"$p2"/"$bs!"}
  echo "${out% }"
}

# Farben: rot für Fehler, nur wenn die Ausgabe ein Terminal ist (so enthält ein
# "> bc.ily" nie Farbcodes). NO_COLOR=1 schaltet sie ab.
RED_ERR=""; RST_ERR=""; RED_OUT=""; RST_OUT=""
if [[ -z ${NO_COLOR:-} ]]; then
  [[ -t 2 ]] && { RED_ERR=$'\033[31m'; RST_ERR=$'\033[0m'; }
  [[ -t 1 ]] && { RED_OUT=$'\033[31m'; RST_OUT=$'\033[0m'; }
fi
have_prev=0      # 1, sobald ein Takt abgeschlossen wurde (für r = Takt wiederholen)
prev_out=""      # Inhalt des letzten Takts
prev_tot=0       # Dauer des letzten Takts
bar_err=0        # 1, wenn der Takt in Arbeit einen Fehler enthält
last_err_line=0  # damit die Quellzeile nur einmal angezeigt wird

err() {
  errors=$(( errors + 1 ))
  bar_err=1
  printf '%s\n' "${RED_ERR}Zeile $lineno: $*${RST_ERR}" >&2
  if (( last_err_line != lineno )); then
    printf '%s\n' "${RED_ERR}    ${orig:-}${RST_ERR}" >&2
    last_err_line=$lineno
  fi
}

# Gibt eine Ausgabezeile aus (rot, wenn $2 = 1) und merkt sie für die Zwischenablage (ohne Farbe)
emit() {
  if [[ ${2:-0} == 1 ]]; then
    echo "${RED_OUT}$1${RST_OUT}"
  else
    echo "$1"
  fi
  if [[ -n $clip_tmp ]]; then
    printf '%s\n' "$1" >> "$clip_tmp"
  fi
}

# Schließt den aktuellen Takt ab: Dauer prüfen, Zähler erhöhen, Zeile ausgeben
close_bar() {
  if (( tot % BAR != 0 )); then
    err "Der Takt ergibt nicht $timesig (Summe: $tot/$WHOLE einer ganzen Note)"
  fi
  bars=$(( bars + tot / BAR ))
  emit "${out}| % $bars" "$bar_err"                   # Takt mit Fehler: rot
  prev_out=$out
  prev_tot=$tot
  have_prev=1
  out=""
  tot=0
  bar_err=0
}

# Fügt dem aktuellen Takt ein Ereignis (Ziffern + Dauer) hinzu
add_event() {
  local figs=$1 dur=$2 u exp
  figs=${figs#"${figs%%[![:space:]]*}"}               # führende Leerzeichen entfernen
  figs=${figs%"${figs##*[![:space:]]}"}               # nachfolgende Leerzeichen entfernen
  if [[ -z $dur ]]; then
    err "Dauer fehlt, und es gibt keine vorherige Dauer (Ziffern: '$figs')"
    return
  fi
  if u=$(dur_units "$dur"); then
    tot=$(( tot + u ))
  else
    err "Ungültige Dauer: '$dur'"
  fi
  if [[ -z $figs || $figs == s ]]; then
    out+="s$dur "
  elif [[ $figs == q ]]; then
    out+="q$dur "
  elif exp=$(expand_figs "$figs"); then
    out+="<$exp>$dur "
  else
    err "Ungültige Ziffern: '$figs'"
    out+="<$figs>$dur "
  fi
  lastdur=${dur%%\**}                                 # der Multiplikator *n wird nicht übernommen
}

# Ein Ereignis = ein durch Leerzeichen getrenntes Token:  Ziffern[/Dauer]
#   65/2.   6   q   _!/2   /1*3      (ohne /Dauer: übernimmt die letzte)
tok_re='^([^/]*)(/([0-9]+\.*(\*[0-9]+(/[0-9]+)?)?))?$'

while IFS= read -r line || [[ -n $line ]]; do
  lineno=$(( lineno + 1 ))
  orig=$line
  line=${line%%\%*}                                   # Kommentare entfernen

  if [[ -z ${line//[[:space:]]/} ]]; then             # Leerzeile oder nur Kommentar
    if [[ $orig == *%* ]]; then
      emit "${orig#"${orig%%[![:space:]]*}"}"         # Kommentar unverändert ausgeben
    else
      emit ""
    fi
    continue
  fi

  IFS='|' read -ra segs <<< "$line"
  nsegs=${#segs[@]}

  for (( k = 0; k < nsegs; k++ )); do
    read -ra toks <<< "${segs[k]}"
    # "r" allein = den vorherigen Takt wiederholen
    if (( ${#toks[@]} == 1 )) && [[ ${toks[0]} == r ]]; then
      if (( have_prev )); then
        out=$prev_out
        tot=$prev_tot
        close_bar
      else
        err "Es gibt keinen vorherigen Takt, der wiederholt werden könnte"
        bar_err=0
      fi
      continue
    fi
    for tok in ${toks[@]+"${toks[@]}"}; do
      if [[ $tok == r ]]; then
        err "r (Takt wiederholen) muss allein in der Zeile stehen"
      elif [[ $tok == / ]]; then
        add_event "" "$lastdur"                       # "/" allein = Pause mit der letzten Dauer
      elif [[ $tok =~ $tok_re ]]; then
        figs=${BASH_REMATCH[1]}
        dur=${BASH_REMATCH[3]}
        add_event "$figs" "${dur:-$lastdur}"
      else
        err "Nicht interpretierbares Ereignis: '$tok'"
      fi
    done
    # jedes nicht leere Segment (also jede Zeile bzw. jeder durch | getrennte Teil) ist ein Takt
    (( ${#toks[@]} > 0 )) && close_bar
  done
done < "${file:-/dev/stdin}"

if (( errors > 0 )); then
  echo "${RED_ERR}Fertig mit $errors Fehler(n).${RST_ERR}" >&2
  (( clip )) && echo "${RED_ERR}Nichts in die Zwischenablage kopiert.${RST_ERR}" >&2
  exit 1
fi

if (( clip )); then
  if copy_to_clipboard "$clip_tmp"; then
    n=$(wc -l < "$clip_tmp"); n=${n//[[:space:]]/}
    echo "$n Zeilen in die Zwischenablage kopiert." >&2
  else
    echo "Kein Zwischenablage-Programm gefunden (pbcopy, wl-copy, xclip, xsel, clip.exe)." >&2
    exit 3
  fi
fi
