# bc2ly – Generalbass für LilyPond schnell eingeben

`bc2ly.sh` wandelt eine **kompakt notierte Generalbass-Bezifferung** in `\figures`-Code für
[LilyPond](https://lilypond.org) um. Die Eingabe ist so knapp, dass man sie bequem allein mit
dem Ziffernblock tippen kann – ideal für lange Stücke.

```
54/4 6 _!/2      →      <5 4>4 <6>4 <_!>2 | % 1
```

Jede Eingabezeile ist ein Takt. Das Skript prüft, ob der Takt zur Taktart passt, setzt das `|`,
schreibt die Taktnummer als Kommentar dahinter und beginnt eine neue Zeile.

## Voraussetzungen

- Bash (Linux, macOS; unter Windows Git Bash oder WSL)
- die üblichen Standardwerkzeuge (`mktemp`, `wc`)
- optional für `--clip`: `pbcopy` (macOS), `wl-copy`, `xclip` oder `xsel` (Linux) bzw. `clip.exe`
  (Windows, WSL, Git Bash)

Das Skript wurde unter Linux getestet. Unter macOS und Windows sollte es laufen, ist dort aber
weniger ausführlich getestet.

## Installation

```bash
chmod +x bc2ly.sh
```

Wer will, kopiert die Datei in einen Ordner im `PATH` (z. B. `~/bin`).

## Aufruf

```bash
./bc2ly.sh [--fb=N] [--t=N/D] [--clip] [Datei] > bc.ily
```

Ohne Dateiname liest das Skript von der Standardeingabe:

```bash
cat basso.txt | ./bc2ly.sh --t=3/4 > bc.ily
```

| Option | Bedeutung |
|---|---|
| `--fb=N` | Nummer des ersten Takts der Datei (*first bar*), Standard: `1` |
| `--t=N/D` | Taktart, Standard: `4/4`; z. B. `--t=6/8`, `--t=3/4`, `--t=2/2` |
| `-c`, `--clip` | Ausgabe wie üblich ausgeben und **zusätzlich in die Zwischenablage kopieren** (nur wenn es keine Fehler gibt) |
| `-h`, `--help` | Hilfe anzeigen |

## Notation

Jede Zeile (Enter) ist ein Takt. **Leerzeichen trennen die Ereignisse.** Ein Ereignis hat die Form

```
Ziffern[/Dauer]
```

Die Dauer steht nach einem `/` und wird wie in LilyPond geschrieben (`4`, `2.`, `1*3` …).

| Eingabe | Ausgabe | Bedeutung |
|---|---|---|
| `65/2.` | `<6 5>2.` | Jede Ziffer ist eine Bezifferung; im Akkord stehen keine Leerzeichen |
| `46/4` | `<4 6>4` | |
| `64+2/4` | `<6 4+ 2>4` | `+`, `-`, `!` bleiben an der davorstehenden Ziffer |
| `_!/2` | `<_!>2` | `_` ist die leere Position |
| `-` `+` `!` | `<_->` `<_+>` `<_!>` | Ein Vorzeichen allein steht für `_` (auch `+6/4` → `<_+ 6>4`) |
| `6\/4` | `<6\\>4` | Durchgestrichene Ziffer: `\` (oder `\\`); `\+` und `\!` gelten wie in LilyPond |
| `q/4` | `q4` | Letzten Akkord wiederholen |
| `r` | (Takt) | Eine Zeile, die nur `r` enthält, wiederholt den **vorherigen Takt** (`r` = *repeat*) |
| `/2` | `s2` | Pause (Spacer) |
| `s` oder `/` | `s` | Pause mit der zuletzt verwendeten Dauer (`6/2 s` → `<6>2 s2`) |
| `/1*3` | `s1*3` | Mehrere Pausentakte; die Taktnummer springt um 3 weiter |
| `6` | `<6>` | Ohne `/Dauer` wird die letzte Dauer übernommen (ohne den Multiplikator `*n`) |

Weitere Regeln:

- Das `|` ist **optional**. Man braucht es nur, wenn man mehrere Takte in eine Zeile schreiben will
  (`/2 6 | 65/2`).
- Kommentare beginnen mit `%`. Am Zeilenende werden sie ignoriert; eine Zeile, die nur aus einem
  Kommentar besteht (z. B. `% Seite 2`), sowie Leerzeilen werden unverändert in die Ausgabe
  übernommen.

## Beispiel

Eingabe (`basso.txt`):

```
% Seite 1
54/4 6 _!/2
/2 6
65/4 q q 43
6/4 - + !
+6/2 --/2
7\/4 6\+/4 /2
/1*3
```

Aufruf:

```bash
./bc2ly.sh basso.txt > bc.ily
```

Ausgabe (`bc.ily`):

```
% Seite 1
<5 4>4 <6>4 <_!>2 | % 1
s2 <6>2 | % 2
<6 5>4 q4 q4 <4 3>4 | % 3
<6>4 <_->4 <_+>4 <_!>4 | % 4
<_+ 6>2 <_-->2 | % 5
<7\\>4 <6\+>4 s2 | % 6
s1*3 | % 9
```

Einbinden in LilyPond:

```lilypond
\version "2.24.0"

\score {
  <<
    \new Staff {
      \clef bass
      % hier die Bassstimme
    }
    \figures { \include "bc.ily" }
  >>
}
```

## Fehlermeldungen

Ergibt ein Takt nicht die gewählte Taktart, oder ist ein Ereignis ungültig, gibt das Skript eine
Meldung mit Zeilennummer aus, zeigt die Quellzeile und markiert den erzeugten Takt:

```
Zeile 11: Der Takt ergibt nicht 4/4 (Summe: 64/256 einer ganzen Note)
    65/4
<6 5>4 | % 10
Fertig mit 1 Fehler(n).
```

- Fehler erscheinen **rot**, wenn die Ausgabe ein Terminal ist. In Dateien und Pipes (`> bc.ily`)
  gibt es keine Farbcodes. `NO_COLOR=1` schaltet die Farben ganz ab.
- Bei einem fehlerhaften Takt zählt die Taktnummer nicht weiter.
- Mit `--clip` wird bei Fehlern **nichts** in die Zwischenablage kopiert.

Exit-Codes: `0` = alles in Ordnung, `1` = Fehler in der Eingabe, `2` = ungültige Option,
`3` = `--clip` gewählt, aber kein Zwischenablage-Programm gefunden.

## Einschränkungen

- Pro Aufruf gilt **eine** Taktart. Bei Taktwechseln die Datei teilen und die Teile getrennt mit
  `--t` und `--fb` umwandeln.
- Jeder Takt muss vollständig sein; Auftakte (unvollständige Takte) werden als Fehler gemeldet.
- Jede Ziffer ist eine einzelne Bezifferung, zweistellige Zahlen wie `10` oder `12` sind nicht
  möglich.
- Der Schrägstrich `/` als Zeichen für den verminderten Schritt (`<5/>` in LilyPond) lässt sich
  nicht schreiben, weil `/` die Dauer abtrennt.
- Die Taktnummern am Zeilenende sind LilyPond-Kommentare und haben keinen Einfluss auf den Notensatz.
