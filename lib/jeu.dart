import 'dart:math';

// Skyhowl : le moteur du jeu (sans dessin)

int niveauActuel = 1;

const pasX = [0, 1, 0, -1];
const pasY = [-1, 0, 1, 0];

// les especes
const mouton = 0, poussin = 1, cochon = 2, lapin = 3, heros = 4;
// le poussin, le lapin peureux et le heros n'occupent qu'une case
bool estPetit(int e) => e == poussin || e == lapin || e == heros;

// les sortes de niveaux
const apprentissage = 0, facile = 1, moyen = 2, difficile = 3, tresDifficile = 4;

// Hasard propre au jeu : memes niveaux sur tous les telephones
class Hasard {
  int s;
  Hasard(int graine) : s = (graine * 2654435761 + 12345) & 0xFFFFFFFF {
    if (s == 0) s = 1;
    for (var i = 0; i < 5; i++) {
      suivant(2);
    }
  }
  int suivant(int n) {
    s ^= (s << 13) & 0xFFFFFFFF;
    s ^= s >> 17;
    s ^= (s << 5) & 0xFFFFFFFF;
    return s % n;
  }
}

class Bete {
  final int id, espece, depart, dir;
  final int? bombe; // heros : coups permis (ou secondes si chrono)
  final bool chrono;
  Bete(this.id, this.espece, this.depart, this.dir,
      {this.bombe, this.chrono = false});
  int get longueur => estPetit(espece) ? 1 : 2;
}

class Niveau {
  final int numero, w, h, sorte;
  final List<Bete> betes;
  final Set<int> foin; // bottes de foin : ne bougent jamais
  Niveau(this.numero, this.w, this.h, this.sorte, this.betes, this.foin);
}

class Etat {
  final List<int?> pos; // la tete de chaque animal ; null = sorti
  int coups;
  Etat(this.pos, this.coups);
  Etat copie() => Etat(List.of(pos), coups);
  bool get gagne => pos.every((p) => p == null);
}

enum Sorte { refus, avance, sortie, peur }

class Coup {
  final Sorte sorte;
  final int de, a; // tete au depart, derniere case atteinte
  final int pas;
  Coup(this.sorte, this.de, this.a, this.pas);
}

int? voisin(int c, int d, int w, int h) {
  final x = c % w + pasX[d], y = c ~/ w + pasY[d];
  if (x < 0 || x >= w || y < 0 || y >= h) return null;
  return y * w + x;
}

// les cases d'un animal : sa tete, puis la case derriere
List<int> casesDe(Bete b, int tete, int w) => b.longueur == 1
    ? [tete]
    : [tete, tete - pasX[b.dir] - pasY[b.dir] * w];

Set<int> prises(Niveau n, Etat e, [int? sauf]) {
  final res = Set<int>.of(n.foin);
  for (final b in n.betes) {
    final p = e.pos[b.id];
    if (p == null || b.id == sauf) continue;
    res.addAll(casesDe(b, p, n.w));
  }
  return res;
}

// ce qui se passe si on touche cet animal
Coup essayer(Niveau n, Etat e, Bete b, [Set<int>? pris]) {
  final tete = e.pos[b.id]!;
  pris ??= prises(n, e, b.id);
  var cur = tete, pas = 0;
  while (true) {
    final nx = voisin(cur, b.dir, n.w, n.h);
    if (nx == null) return Coup(Sorte.sortie, tete, cur, pas);
    if (pris.contains(nx)) break;
    cur = nx;
    pas++;
  }
  if (pas == 0) return Coup(Sorte.refus, tete, tete, 0);
  // le lapin peureux prend peur et revient a sa place
  if (b.espece == lapin) return Coup(Sorte.peur, tete, cur, pas);
  return Coup(Sorte.avance, tete, cur, pas);
}

void appliquer(Etat e, Bete b, Coup c) {
  if (c.sorte == Sorte.refus) return;
  e.coups++;
  if (c.sorte == Sorte.sortie) e.pos[b.id] = null;
  if (c.sorte == Sorte.avance) e.pos[b.id] = c.a;
}

// plus aucun animal ne peut bouger
bool coince(Niveau n, Etat e) {
  for (final b in n.betes) {
    if (e.pos[b.id] == null) continue;
    final s = essayer(n, e, b).sorte;
    if (s == Sorte.sortie || s == Sorte.avance) return false;
  }
  return true;
}

Bete? herosDe(Niveau n) {
  for (final b in n.betes) {
    if (b.espece == heros) return b;
  }
  return null;
}

// la bombe a coups est-elle a zero ?
bool bombeEclate(Niveau n, Etat e) {
  final h = herosDe(n);
  if (h == null || h.chrono || e.pos[h.id] == null) return false;
  return e.coups >= h.bombe!;
}

// ---------- le rythme facile / difficile ----------
int sorteDe(int n) {
  const debut = [
    0, 0, 0, 1, 1, 1, 3, 1, 1, 3, 2, 2, 2, 3, 1, //
    1, 3, 2, 2, 4, 1, 1, 2, 2, 3, 2, 2, 2, 2, 4
  ];
  if (n <= 30) return debut[n - 1];
  const motif = [2, 1, 1, 3, 1, 2, 3, 1, 2, 4];
  return motif[(n - 1) % 10];
}

int nombreDe(int n, int sorte) {
  const debut = [
    4, 6, 8, 10, 12, 15, 20, 15, 15, 28, 25, 27, 30, 38, 30, //
    30, 45, 40, 40, 60, 45, 48, 52, 55, 70, 60, 63, 66, 70, 90
  ];
  if (n <= 30) return debut[n - 1];
  final base = min(150, 90 + (n - 30) * 2);
  const part = [1.0, .75, .85, 1.0, 1.0];
  return (base * part[sorte]).round();
}

// ---------- fabrication d'un niveau ----------
// On pose les animaux un par un : chacun a une sortie libre au moment ou on
// le pose. En les faisant sortir dans l'ordre inverse, on gagne toujours.
Niveau fabriquer(int numero) {
  final sorte = sorteDe(numero);
  final nombre = nombreDe(numero, sorte);
  const densite = [.35, .45, .5, .58, .62];
  final cellules = nombre * 1.7 / densite[sorte];
  final w = max(5, min(18, sqrt(cellules / 1.35).round()));
  final h = max(7, min(25, (w * 1.35).round()));
  final r = Hasard(numero * 7919 + 17);
  final occ = List<int>.filled(w * h, -1); // -1 libre, -2 foin, sinon id
  final traverse = List<int>.filled(w * h, 0); // chemins de sortie qui passent la
  final foin = <int>{};
  if (numero >= 5) {
    final nb = min(6, 1 + numero % 3 + (sorte >= difficile ? 2 : 0));
    for (var i = 0; i < nb * 4 && foin.length < nb; i++) {
      final c = r.suivant(w * h);
      final x = c % w, y = c ~/ w;
      if (x == 0 || y == 0 || x == w - 1 || y == h - 1) continue;
      foin.add(c);
      occ[c] = -2;
    }
  }

  int choisir() {
    final x = r.suivant(100);
    if (numero >= 10 && x < 10) return lapin;
    if (numero >= 3 && x < 30) return poussin;
    if (numero >= 8 && x < 50) return cochon;
    return mouton;
  }

  // le heros a la bombe
  final avecHeros = numero >= 15 && (sorte >= difficile || numero % 5 == 3);
  final rangHeros = avecHeros ? nombre * (35 + r.suivant(25)) ~/ 100 : -1;
  final chrono = avecHeros && numero >= 50 && sorte == tresDifficile;

  final betes = <Bete>[];
  final choix = sorte >= difficile ? 8 : (sorte == moyen ? 3 : 1);
  var essais = 0;
  while (betes.length < nombre && essais < nombre * 30) {
    essais++;
    (int, int, int, List<int>, List<int>)? meilleur;
    var score = -1;
    for (var k = 0; k < choix; k++) {
      final e = betes.length == rangHeros ? heros : choisir();
      final d = r.suivant(4);
      final tete = r.suivant(w * h);
      if (occ[tete] != -1) continue;
      final cases = <int>[tete];
      if (!estPetit(e)) {
        final q = voisin(tete, (d + 2) % 4, w, h);
        if (q == null || occ[q] != -1) continue;
        cases.add(q);
      }
      // la sortie doit etre libre
      final chemin = <int>[];
      var cur = tete;
      var libre = true;
      while (true) {
        final nx = voisin(cur, d, w, h);
        if (nx == null) break;
        if (occ[nx] != -1) {
          libre = false;
          break;
        }
        chemin.add(nx);
        cur = nx;
      }
      if (!libre) continue;
      // un animal pose sur le chemin d'un autre le bloquera au depart
      var s = 0;
      for (final c in cases) {
        s += traverse[c];
      }
      if (s > score) {
        score = s;
        meilleur = (e, d, tete, cases, chemin);
      }
    }
    final m = meilleur;
    if (m == null) continue;
    final (e, d, tete, cases, chemin) = m;
    final id = betes.length;
    for (final c in cases) {
      occ[c] = id;
    }
    for (final c in chemin) {
      traverse[c]++;
    }
    if (e == heros) {
      betes.add(Bete(id, e, tete, d, bombe: 0, chrono: chrono));
    } else {
      betes.add(Bete(id, e, tete, d));
    }
  }
  // le compteur de la bombe : assez pour la solution, avec une marge
  final hi = betes.indexWhere((b) => b.espece == heros);
  if (hi >= 0) {
    final besoin = chaine(w, h, betes, foin, hi);
    const marge = [6, 5, 4, 3, 2];
    final b = betes[hi];
    final valeur = chrono ? besoin * 5 ~/ 2 + 10 : besoin + marge[sorte];
    betes[hi] = Bete(b.id, heros, b.depart, b.dir, bombe: valeur, chrono: chrono);
  }
  return Niveau(numero, w, h, sorte, betes, foin);
}

// combien de coups le heros demande au minimum : lui-meme, plus les animaux
// qui bouchent sa sortie, plus ceux qui bouchent la leur, etc.
int chaine(int w, int h, List<Bete> betes, Set<int> foin, int hi) {
  final occ = <int, int>{};
  for (final b in betes) {
    for (final c in casesDe(b, b.depart, w)) {
      occ[c] = b.id;
    }
  }
  final vus = <int>{};
  final pile = [hi];
  while (pile.isNotEmpty) {
    final b = betes[pile.removeLast()];
    var cur = b.depart;
    while (true) {
      final nx = voisin(cur, b.dir, w, h);
      if (nx == null) break;
      final j = occ[nx];
      if (j != null && j != b.id && vus.add(j)) pile.add(j);
      cur = nx;
    }
  }
  return vus.length + 1;
}

Etat depart(Niveau n) => Etat([for (final b in n.betes) b.depart], 0);
