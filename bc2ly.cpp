// bc2ly.cpp - wandelt eine kompakt notierte Generalbass-Bezifferung in \figures-Code für LilyPond um.
// Port von bc2ly.sh. Kompilieren:  g++ -std=c++17 -O2 -o bc2ly bc2ly.cpp
// Aufruf: ./bc2ly [--fb=N] [--t=N/D] [--clip] [Datei] > bc.ily

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <optional>
#include <regex>
#include <sstream>
#include <string>
#include <vector>
#ifdef _WIN32
#include <io.h>
#define ISATTY _isatty
#define FILENO _fileno
#else
#include <unistd.h>
#define ISATTY isatty
#define FILENO fileno
#endif

using namespace std;

// Unità di misura interna delle durate: una nota intera = WHOLE unità.
// Tutte le durate (e la lunghezza della battuta) sono numeri interi di queste
// unità, così le somme sono esatte, senza numeri in virgola mobile.
// Con 256 sono rappresentabili le durate da 1 (intera) a 256 (1/256).
// Un puntino aggiunge metà della durata, quindi serve WHOLE = N · 2^k per
// ammettere k puntini sulla nota più breve 1/N (256 = 1/64 con due puntini).
// Le durate che non dividono WHOLE esattamente (3, 5, ...) sono rifiutate.
static const int WHOLE = 256;  // un intero sono 256 unità

static void usage() {
    cout <<
R"(bc2ly - wandelt eine kompakt notierte Generalbass-Bezifferung in \figures für LilyPond um

AUFRUF
  bc2ly [--fb=N] [--t=N/D] [--clip] [Datei] > bc.ily
  Ohne Datei wird von stdin gelesen.

OPTIONEN
  --fb=N        Nummer des ersten Takts der Datei (Standard: 1)
  --t=N/D       Taktart, Standard 4/4
  -c, --clip    zusätzlich in die Zwischenablage kopieren (nur ohne Fehler)
  -h, --help    diese Hilfe

NOTATION: siehe bc2ly.sh (Ziffern[/Dauer], q, r, s, /, _, + - ! \, % Kommentar, | optional)
)";
}

//
// ---------- Metodi di aiuto ----------
//

//  rimuove gli spazi iniziali di una stringa
// e restituisce la parte rimanente o stringa vuota
static string trimLeft(const string& s) {
    size_t i = s.find_first_not_of(" \t\r\n");
    if (i == string::npos) {
    return "";
} else {
    return s.substr(i);
}
}

// rimuove spazi a destra e a sinitra
// restiuisce la stringa senza spazi o stringa vuota
static string trim(const string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}


// suddivide una riga in token separati da spazi
// stessa logica di splitBar
// 3 6/2 q -> {"3", "6/2", "q"}
static vector<string> splitOnWhitespaces(const string& s) {
    vector<string> v;
    string cur;
    for (char c : s) {
        if (isspace((unsigned char)c)) {
            if (!cur.empty()) { v.push_back(cur); cur.clear(); }
        } else cur += c;
    }
    if (!cur.empty()) v.push_back(cur);
    return v;
}

// crea un vettore di stringhe separate dai |
// "a b | c d | e" -> {"a b ", " c d ", " e"}
static vector<string> splitBar(const string& s) {
    vector<string> v;
    string cur;
    // scorre la riga carattere per carattere alla ricerca di |
    // cur cresce di un carattere alla volta fino a |
    for (char c : s) {
        if (c == '|') { v.push_back(cur); cur.clear(); }
        else cur += c;
    }
     // salva l'ultimo segmento, se non è vuoto
    if (!cur.empty()) v.push_back(cur);
    return v;
}

// Durate in LilyPond (2. 1*2 4*3/2) -> Sottodivisioni di 1/256
// restituisce 
static optional<int> durUnits(const string& s) {
    // regex per la notazione valida
    // accetta solo cifre (0–9), punti e (facoltativo) * e /
    static const regex re(R"(^([0-9]+)(\.*)(\*([0-9]+)(/([0-9]+))?)?$)");
    smatch m;
    if (!regex_match(s, m, re)) return nullopt;
    // da qui valido
    // suddivide il token
    // esempio: 2.*4 (la parte dopo il / -> 56/2.)
    int base = stoi(m[1]);
    int mn = m[4].matched ? stoi(m[4]) : 1;
    int md = m[6].matched ? stoi(m[6]) : 1;
    if (!(base > 0 && WHOLE % base == 0 && md > 0)) return nullopt;
    int d = WHOLE / base, add = d;
    for (int i = 0; i < (int)m[2].length(); ++i) { add /= 2; d += add; }
    return d * mn / md;
}

// Scompone una stringa di cifre in "blocchi" per \figures di LilyPond.
// Esempio: "64+2" -> "6 4+ 2"
// Restituisce nullopt se la stringa non è valida.
static optional<string> expandFigs(const string& in) {
    // Elimina tutti gli spazi
    string s;
    for (char c : in) if (!isspace((unsigned char)c)) s += c;

    // Converte "\\" in "\"
    {
        string t;
        for (size_t i = 0; i < s.size(); ++i) {
            // due \ di fila: ne scrive uno e salta il secondo
            if (s[i] == '\\' && i + 1 < s.size() && s[i + 1] == '\\') { t += '\\'; ++i; }
            else t += s[i];
        }
        s = t;
    }

    // Divide la stringa in atomi (unità indivisibili).
    //    "\+" e "\!" restano simboli LilyPond (un atomo di 2 caratteri);
    //    un "\" da solo diventa "\\" (cifra barrata); ogni altro carattere è un atomo.
    vector<string> atoms;
    for (size_t i = 0; i < s.size(); ++i) {
        if (s[i] == '\\') {
            // "\" seguito da + o ! -> unico atomo di 2 caratteri
            if (i + 1 < s.size() && (s[i + 1] == '+' || s[i + 1] == '!')) {
                atoms.push_back(string("\\") + s[i + 1]);
                ++i;                                   // salta il carattere già usato
            } else atoms.push_back("\\\\");            // "\" singolo -> "\\"
        } else atoms.push_back(string(1, s[i]));       // carattere normale
    }

    // Funzione che dice se un atomo è un modificatore (alterazione o barratura)
    // è un modificatore se è - + ! \\ \! \+
    auto isMod = [](const string& a) {
        return a == "-" || a == "+" || a == "!" || a == "\\\\" || a == "\\+" || a == "\\!";
    };

    // Se la stringa inizia con un modificatore senza cifra (es. "+"),
    // aggiunge davanti "_" (nessuna cifra): l'alterazione vale per "_"
    if (!atoms.empty() && isMod(atoms[0])) atoms.insert(atoms.begin(), "_");

    // Costruisce il risultato blocco per blocco.
    //    Ogni blocco ha la forma:  [ "[" ]  cifra o "_"  [ modificatori... ]  [ "]" ]
    string out;
    size_t i = 0;
    while (i < atoms.size()) {
        string block;

        // parentesi quadra aperta opzionale
        if (atoms[i] == "[") { block += "["; ++i; }

        // dopo "[" deve per forza esserci qualcosa, altrimenti errore
        if (i >= atoms.size()) return nullopt;

        // il corpo del blocco deve essere "_" oppure una singola cifra
        const string& b = atoms[i];
        if (!(b == "_" || (b.size() == 1 && isdigit((unsigned char)b[0])))) return nullopt;
        block += b; ++i;

        // tutti i modificatori che seguono appartengono a questo blocco
        while (i < atoms.size() && isMod(atoms[i])) block += atoms[i++];

        // parentesi quadra chiusa opzionale
        if (i < atoms.size() && atoms[i] == "]") { block += "]"; ++i; }

        // i blocchi sono separati da uno spazio
        out += block + " ";
    }

    // toglie lo spazio finale in più
    if (!out.empty()) out.pop_back();
    return out;
}

//
// ---------- Clipboard ----------
//

static bool haveCmd(const string& c) {
    return system(("command -v " + c + " >/dev/null 2>&1").c_str()) == 0;
}
static bool copyToClipboard(const string& text) {
    string cmd;
    if (haveCmd("pbcopy")) cmd = "pbcopy";
    else if (getenv("WAYLAND_DISPLAY") && haveCmd("wl-copy")) cmd = "wl-copy";
    else if (haveCmd("xclip")) cmd = "xclip -selection clipboard";
    else if (haveCmd("xsel")) cmd = "xsel --clipboard --input";
    else if (haveCmd("clip.exe")) cmd = "clip.exe";
    else return false;
#ifdef _WIN32
    FILE* p = _popen(cmd.c_str(), "w");
#else
    FILE* p = popen(cmd.c_str(), "w");
#endif
    if (!p) return false;
    fwrite(text.data(), 1, text.size(), p);
#ifdef _WIN32
    return _pclose(p) == 0;
#else
    return pclose(p) == 0;
#endif
}

//
// ---------- Converter ----------
//

class Converter {
public:
// primo numero di battuta, numeratore e denominatore del tempo
    Converter(int first_bar, int num, int den, const string& ts, bool clip)
        : bars(first_bar - 1), BAR(WHOLE * num / den), timesig(ts), clip(clip) {
        // setta i colori del terminale
        const char* nc = getenv("NO_COLOR");
        if (!nc || !*nc) {
            if (ISATTY(FILENO(stderr))) { redErr = "\033[31m"; rstErr = "\033[0m"; }
            if (ISATTY(FILENO(stdout))) { redOut = "\033[31m"; rstOut = "\033[0m"; }
        }
    }

    void processLine(const string& original_line) {
        ++line_number;
        this->original_line = original_line;
        string line = original_line.substr(0, original_line.find('%'));  // elimina i commenti

        if (trim(line).empty()) {                       // Riga vuota o commento -> la stampa così
            emit(original_line.find('%') != string::npos ? trimLeft(original_line) : "");
            return;
        }
        
        // ricevuta una vettore delle parti della riga separate da |, esegue...
        for (const string& seg : splitBar(line)) {
            vector<string> toks = splitOnWhitespaces(seg);
            // toks è adesso un vettore di singoli elementi "65/1", "/", "r", ecc..
            if (toks.size() == 1 && toks[0] == "r") {   // se 'r' ripete la battuta
                if (havePrev) { out = prevOut; tot = prevTot; closeBar(); }
                else { err("Es gibt keinen vorherigen Takt, der wiederholt werden könnte"); barErr = false; }
                continue;
            }
            for (const string& tok : toks) handleToken(tok);
            if (!toks.empty()) closeBar();
        }
    }

    // termina scrivendo eventuali errori e/o copiando nella clipboard
    int finish() {
        if (errors > 0) {
            cerr << redErr << "Fertig mit " << errors << " Fehler(n)." << rstErr << "\n";
            if (clip) cerr << redErr << "Nichts in die Zwischenablage kopiert." << rstErr << "\n";
            return 1;
        }
        if (clip) {
            if (copyToClipboard(clipText)) {
                size_t n = count(clipText.begin(), clipText.end(), '\n');
                cerr << n << " Zeilen in die Zwischenablage kopiert.\n";
            } else {
                cerr << "Kein Zwischenablage-Programm gefunden (pbcopy, wl-copy, xclip, xsel, clip.exe).\n";
                return 3;
            }
        }
        return 0;
    }

private:
    int tot = 0; // la durata accumulata per la battuta corrente in unità
    int bars, BAR, prevTot = 0, line_number = 0, lastErrLine = 0;
    int errors = 0;
    bool havePrev = false, barErr = false;
    string timesig;
    bool clip;
    string out, prevOut, lastdur, original_line, clipText;
    string redErr, rstErr, redOut, rstOut;

    // tiene conto degli errori e li scrive
    void err(const string& msg) {
        ++errors;
        barErr = true;
        cerr << redErr << "Zeile " << line_number << ": " << msg << rstErr << "\n";
        if (lastErrLine != line_number) {
            cerr << redErr << "    " << original_line << rstErr << "\n";
            lastErrLine = line_number;
        }
    }

// stampa la stringa e la mette nella clip
    void emit(const string& s, bool red = false) {
        if (red) cout << redOut << s << rstOut << "\n";
        else cout << s << "\n";
        if (clip) clipText += s + "\n";
    }

    void closeBar() {
        if (tot % BAR != 0)
            err("Der Takt ergibt nicht " + timesig + " (Summe: " + to_string(tot) + "/" +
                to_string(WHOLE) + " einer ganzen Note)");
        bars += tot / BAR;
        emit(out + "| % " + to_string(bars), barErr);
        prevOut = out; prevTot = tot; havePrev = true;
        out.clear(); tot = 0; barErr = false;
    }

    void addEvent(string figs, const string& dur) {
        figs = trim(figs);
        if (dur.empty()) {
            err("Dauer fehlt, und es gibt keine vorherige Dauer (Ziffern: '" + figs + "')");
            return;
        }
        if (auto u = durUnits(dur)) tot += *u;
        else err("Ungültige Dauer: '" + dur + "'");

        if (figs.empty() || figs == "s") out += "s" + dur + " ";
        else if (figs == "q") out += "q" + dur + " ";
        else if (auto e = expandFigs(figs)) out += "<" + *e + ">" + dur + " ";
        else {
            err("Ungültige Ziffern: '" + figs + "'");
            out += "<" + figs + ">" + dur + " ";
        }
        lastdur = dur.substr(0, dur.find('*'));        // Multiplikator *n wird nicht übernommen
    }

    void handleToken(const string& tok) {
        static const regex tokRe(R"(^([^/]*)(/([0-9]+\.*(\*[0-9]+(/[0-9]+)?)?))?$)");
        smatch m;
        if (tok == "r") err("r (Takt wiederholen) muss allein in der Zeile stehen");
        else if (tok == "/") addEvent("", lastdur);
        else if (regex_match(tok, m, tokRe)) {
            string dur = m[3].matched ? m[3].str() : "";
            addEvent(m[1], dur.empty() ? lastdur : dur);
        } else err("Nicht interpretierbares Ereignis: '" + tok + "'");
    }
};

//
// ------- Fine Converter
//

int main(int argc, char** argv) {
    int first_bar = 1;
    string timesig = "4/4", file;
    bool clip = false;

// controlla i parametri passati come argomento
    for (int i = 1; i < argc; ++i) {
        string a = argv[i];
        if (a == "-h" || a == "--help") { usage(); return 0; }
        else if (a == "-c" || a == "--clip") clip = true;
        else if (a.rfind("--fb=", 0) == 0) {
            string v = a.substr(5);
            if (v.empty() || v.find_first_not_of("0123456789") != string::npos) {
                cerr << "--fb erwartet eine ganze Zahl (z. B. --fb=5)\n"; return 2;
            }
            first_bar = stoi(v);
        }
        else if (a.rfind("--t=", 0) == 0) timesig = a.substr(4);
        else if (a.size() > 1 && a[0] == '-') { cerr << "Unbekannte Option: " << a << " (siehe --help)\n"; return 2; }
        else file = a;
    }

	// il regex per il controllo dell'argomento di --t -> es: 9/8
    static const regex tsRe(R"(^([0-9]+)/([0-9]+)$)");
    smatch m;
    if (!regex_match(timesig, m, tsRe)) { cerr << "--t erwartet N/D (z. B. --t=6/8)\n"; return 2; }
    int num = stoi(m[1]), den = stoi(m[2]);
    if (!(num > 0 && den > 0 && (WHOLE * num) % den == 0)) { cerr << "Ungültige Taktart: " << timesig << "\n"; return 2; }

	// cerca che il file estista e sia valido
    ifstream fin;
    istream* in = &cin;
    if (!file.empty()) {
        fin.open(file);
        if (!fin) { cerr << "Datei nicht lesbar: " << file << "\n"; return 2; }
        in = &fin;
    }

// crea il converter e processa il file riga per riga
    Converter conv(first_bar, num, den, timesig, clip);
    string line;
    while (getline(*in, line)) conv.processLine(line);
    return conv.finish();
}
