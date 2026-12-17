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
  // 100 animaux au plus : un grand troupeau serre, comme une vraie ferme
  if (n <= 30) return min(100, debut[n - 1]);
  final base = min(100, 70 + (n - 30));
  const part = [1.0, .75, .85, 1.0, 1.0];
  return (base * part[sorte]).round();
}

// ---------- fabrication d'un niveau ----------
// Le troupeau forme un ovale bien serre. On pose les animaux un par un :
// chacun a une sortie libre au moment ou on le pose. En les faisant sortir
// dans l'ordre inverse, on gagne toujours.
Niveau fabriquer(int numero) {
  final sorte = sorteDe(numero);
  final nombre = nombreDe(numero, sorte);
  final gw = max(8, sqrt(nombre * 2.2).floor() + 8), gh = gw + 8;
  final r = Hasard(numero * 7919 + 17);
  final occ = List<int>.filled(gw * gh, -1); // -1 libre, -2 foin, sinon id
  final traverse = List<int>.filled(gw * gh, 0);
  final dirc = List<int>.filled(gw * gh, -1);

  int choisir() {
    final x = r.suivant(100);
    if (numero >= 10 && x < 10) return lapin;
    if (numero >= 3 && x < 30) return poussin;
    if (numero >= 8 && x < 50) return cochon;
    return mouton;
  }

  final avecHeros = numero >= 15 && (sorte >= difficile || numero % 5 == 3);
  final rangHeros = avecHeros ? nombre * (35 + r.suivant(25)) ~/ 100 : -1;
  final chrono = avecHeros && numero >= 50 && sorte == tresDifficile;

  // la forme du troupeau : un rectangle haut aux coins arrondis, bien rempli
  // (comme le champ de l'ile)
  const remplissage = [.9, .92, .94, .95, .96];
  final aire = nombre * 1.7 / remplissage[sorte];
  final ry = sqrt(aire * 1.5 / 3.86), rx = ry / 1.5;
  double norme(int c) => pow(
      pow(((c % gw - gw / 2 + .5) / rx).abs(), 6) +
          pow(((c ~/ gw - gh / 2 + .5) / ry).abs(), 6),
      1 / 6).toDouble();
  var forme = <bool>[];
  var dedans = <int>[];
  void tracer(double k) {
    forme = [for (var c = 0; c < gw * gh; c++) norme(c) <= k];
    dedans = [
      for (var c = 0; c < gw * gh; c++)
        if (forme[c]) c
    ];
  }

  tracer(1.0);
  var agrandi = 0;
  final foin0 = <int>[];
  if (numero >= 5) {
    final nb = min(6, 1 + numero % 3 + (sorte >= difficile ? 2 : 0));
    for (var i = 0; i < nb; i++) {
      final c = dedans[r.suivant(dedans.length)];
      if (occ[c] == -1) {
        occ[c] = -2;
        foin0.add(c);
      }
    }
  }

  final betes = <Bete>[];
  final cellules = <int>[];
  const bloque = [0, 1, 2, 4, 6];
  // a chaque animal, on essaie toutes les places et on garde la meilleure
  while (betes.length < nombre && agrandi < 4) {
    final e0 = betes.length == rangHeros ? heros : choisir();
    (int, int, int, List<int>, List<int>)? meilleur;
    var score = -1000000000;
    for (final e in estPetit(e0) ? [e0] : [e0, poussin]) {
      for (final tete in dedans) {
        if (occ[tete] != -1) continue;
        // la direction qui sort tout droit du troupeau
        final ox = (tete % gw - gw / 2 + .5) / rx;
        final oy = (tete ~/ gw - gh / 2 + .5) / ry;
        final dehors = ox.abs() > oy.abs() ? (ox > 0 ? 1 : 3) : (oy > 0 ? 2 : 0);
        final dist = norme(tete);
        for (var d = 0; d < 4; d++) {
          final cases = <int>[tete];
          if (!estPetit(e)) {
            final q = voisin(tete, (d + 2) % 4, gw, gh);
            if (q == null || occ[q] != -1 || !forme[q]) continue;
            cases.add(q);
          }
          // la sortie doit etre libre
          final chemin = <int>[];
          var cur = tete;
          var libre = true;
          while (true) {
            final nx = voisin(cur, d, gw, gh);
            if (nx == null) break;
            if (occ[nx] != -1) {
              libre = false;
              break;
            }
            chemin.add(nx);
            cur = nx;
          }
          if (!libre) continue;
          // serre contre ses voisins, en travers des autres
          var voisins = 0, pareils = 0, croise = 0;
          for (final c in cases) {
            for (var dd = 0; dd < 4; dd++) {
              final n = voisin(c, dd, gw, gh);
              if (n != null && occ[n] >= 0 && !cases.contains(n)) {
                voisins++;
                if (dirc[n] == d) pareils++;
              }
            }
            croise += traverse[c];
          }
          final s = (d != dehors ? 5 : 0) +
              voisins * 6 +
              pareils +
              croise * bloque[sorte] -
              (dist * 24).floor() +
              r.suivant(6);
          if (s > score) {
            score = s;
            meilleur = (e, d, tete, cases, chemin);
          }
        }
      }
      if (meilleur != null) break;
    }
    final m = meilleur;
    if (m == null) {
      // plus de place : le troupeau s'agrandit un peu
      agrandi++;
      tracer(1 + agrandi * .08);
      continue;
    }
    final (e, d, tete, cases, chemin) = m;
    final id = betes.length;
    for (final c in cases) {
      occ[c] = id;
      dirc[c] = d;
      cellules.add(c);
    }
    for (final c in chemin) {
      traverse[c]++;
    }
    betes.add(Bete(id, e, tete, d, bombe: e == heros ? 0 : null));
  }

  // on recadre juste sur le troupeau
  final tout = [...cellules, ...foin0];
  final x0 = tout.map((c) => c % gw).reduce(min);
  final x1 = tout.map((c) => c % gw).reduce(max);
  final y0 = tout.map((c) => c ~/ gw).reduce(min);
  final y1 = tout.map((c) => c ~/ gw).reduce(max);
  final w = x1 - x0 + 1, h = y1 - y0 + 1;
  int conv(int c) => (c ~/ gw - y0) * w + (c % gw - x0);
  final finales = [
    for (final b in betes)
      Bete(b.id, b.espece, conv(b.depart), b.dir, bombe: b.bombe)
  ];
  final foin = {for (final c in foin0) conv(c)};
  // le compteur de la bombe : assez pour la solution, avec une marge
  final hi = finales.indexWhere((b) => b.espece == heros);
  if (hi >= 0) {
    final besoin = chaine(w, h, finales, foin, hi);
    const marge = [6, 5, 4, 3, 2];
    final b = finales[hi];
    final valeur = chrono ? besoin * 5 ~/ 2 + 10 : besoin + marge[sorte];
    finales[hi] =
        Bete(b.id, heros, b.depart, b.dir, bombe: valeur, chrono: chrono);
  }
  return Niveau(numero, w, h, sorte, finales, foin);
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
