import 'dart:math';

int niveauActuel = 1;

const pasX = [0, 1, 0, -1];
const pasY = [-1, 0, 1, 0];
const chevre = 3;
const cochon = 2;
// Hasard propre a HAFO : memes niveaux sur tous les telephones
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
  final int espece, poids, pos, dir;
  final List<int> chemin;
  Bete(this.espece, this.poids, this.pos, this.dir, this.chemin);
}

class Niveau {
  final int w, h;
  final List<Bete> betes;
  final Set<int> rochers;
  final Set<Bete> dormeurs;
  Niveau(this.w, this.h, this.betes, this.rochers, this.dormeurs);
}

class Etat {
  final Set<Bete> plateau, dormeurs;
  final List<Bete> abri;
  Etat(this.plateau, this.abri, this.dormeurs);
  Etat copie() => Etat(Set.of(plateau), List.of(abri), Set.of(dormeurs));
}

List<int>? trace(int pos, int d, bool coude, int w, int h) {
  var x = pos % w, y = pos ~/ w;
  final res = <int>[];
  if (coude) {
    x += pasX[d];
    y += pasY[d];
    if (x < 0 || x >= w || y < 0 || y >= h) return null;
    res.add(y * w + x);
    d = (d + 1) % 4;
  }
  x += pasX[d];
  y += pasY[d];
  while (x >= 0 && x < w && y >= 0 && y < h) {
    res.add(y * w + x);
    x += pasX[d];
    y += pasY[d];
  }
  return res;
}

bool voisins(int a, int b, int w) =>
    (a - b).abs() == w || ((a - b).abs() == 1 && a ~/ w == b ~/ w);

int occupees(List<Bete> abri) => abri.fold<int>(0, (s, a) => s + a.poids);

void ranger(List<Bete> abri, Bete b) {
  abri.add(b);
  if (abri.where((a) => a.espece == b.espece).length == 3) {
    abri.removeWhere((a) => a.espece == b.espece);
  }
}

// 1. un ordre de sortie gagnant : (groupe, poids)
List<(int, int)> ordreGagnant(
    Hasard r, int n, int k, bool beliers, int chanceBelier) {
  final c = List.filled(k, 0), p = List.filled(k, 0);
  final res = <(int, int)>[];
  for (var i = 0; i < n; i++) {
    var tot = 0, besoin = 0;
    for (var j = 0; j < k; j++) {
      tot += p[j];
      if (c[j] > 0) besoin += 3 - c[j];
    }
    final choix = <(int, int)>[];
    for (var g = 0; g < k; g++) {
      for (var poids = 1; poids <= (beliers && g == 0 ? 2 : 1); poids++) {
        final complet = c[g] == 2;
        final apres = complet ? tot - p[g] : tot + poids;
        final reste = c[g] == 0 ? besoin + 2 : besoin - 1;
        if (reste > n - i - 1 || apres > 4) continue;
        if (apres == 4) {
          var deux = false;
          for (var j = 0; j < k; j++) {
            final nb = j == g ? (complet ? 0 : c[j] + 1) : c[j];
            if (nb == 2) deux = true;
          }
          if (!deux) continue;
        }
        choix.add((g, poids));
      }
    }
    final neufs = choix.where((x) => x.$2 == 1 && c[x.$1] == 0).toList();
    final vieux = choix.where((x) => x.$2 == 1 && c[x.$1] > 0).toList();
    final liste = neufs.isNotEmpty && (vieux.isEmpty || r.suivant(10) < 7)
        ? neufs
        : vieux;
    var (g, poids) = liste[r.suivant(liste.length)];
    if (g == 0 && choix.contains((0, 2)) && r.suivant(10) < chanceBelier) {
      poids = 2;
    }
    res.add((g, poids));
    if (c[g] == 2) {
      c[g] = 0;
      p[g] = 0;
    } else {
      c[g]++;
      p[g] += poids;
    }
  }
  return res;
}

// 2. on place les animaux en partant du dernier sorti
List<Bete>? placer(Hasard r, List<(int, int)> ordre, List<int> especes, int w,
    int h, Set<int> rochers, int essais) {
  final occ = <int>{...rochers};
  final places = <Bete>[];
  for (var i = ordre.length - 1; i >= 0; i--) {
    final (g, poids) = ordre[i];
    final e = especes[g];
    final possibles = <Bete>[];
    for (var pos = 0; pos < w * h; pos++) {
      if (occ.contains(pos)) continue;
      for (var d = 0; d < 4; d++) {
        final ch = trace(pos, d, e == chevre, w, h);
        if (ch == null || ch.any(occ.contains)) continue;
        possibles.add(Bete(e, poids, pos, d, ch));
      }
    }
    if (possibles.isEmpty) return null;
    var choisi = possibles[r.suivant(possibles.length)];
    var score = -1;
    for (var t = 0; t < essais; t++) {
      final c = possibles[r.suivant(possibles.length)];
      final s = places
          .where((a) => a.chemin.contains(c.pos) && !a.chemin.any(occ.contains))
          .length;
      if (s > score) {
        score = s;
        choisi = c;
      }
    }
    places.add(choisi);
    occ.add(choisi.pos);
  }
  return places.reversed.toList();
}

// 3. on rejoue la solution pour verifier le niveau
bool verifier(Niveau n) {
  final reste = n.betes.toSet();
  final dort = Set.of(n.dormeurs);
  final abri = <Bete>[];
  for (final b in n.betes) {
    if (dort.contains(b)) return false;
    if (b.chemin
        .any((c) => n.rochers.contains(c) || reste.any((a) => a.pos == c))) {
      return false;
    }
    reste.remove(b);
    dort.removeWhere((a) => voisins(a.pos, b.pos, n.w));
    ranger(abri, b);
    if (occupees(abri) >= 5) return false;
  }
  return abri.isEmpty;
}

Niveau fabriquer(int numero) {
  var w = 7, h = 9, n = 33, k = 3;
  if (numero < 5) {
    w = 5;
    h = 6;
    n = [9, 12, 15, 15][numero - 1];
    k = 2;
  } else if (numero < 15) {
    w = 5;
    h = 6;
    n = 18;
  } else if (numero < 30) {
    w = 6;
    h = 7;
    n = 24;
  } else if (numero < 45) {
    w = 6;
    h = 8;
    n = 30;
  }
  final intro = numero == 8 || numero == 15 || numero == 30 || numero == 45;
  var essais = numero < 15
      ? 2
      : numero < 45
          ? 5
          : 8;
  if (intro) {
    w = 5;
    h = 6;
    n = 12;
    k = 3;
    essais = 2;
  } else if (numero > 4) {
    if (numero % 50 == 0) {
      n += 3;
      k = 5;
      essais = 12;
    } else if (numero % 10 == 0) {
      n += 3;
      k = 4;
      essais = 12;
    } else if (numero % 5 == 0) {
      k = 4;
      essais = 10;
    } else if (numero > 50 && numero % 50 == 1) {
      n -= 6;
    } else if (numero > 100 && numero % 3 == 0) {
      k = 4;
    }
  }
  n = min(n, 36);
  final nbRochers = numero == 8
      ? 3
      : numero < 8 || intro
          ? 0
          : 2 + numero % 3;
  final especes = numero >= 30
      ? [0, chevre, cochon, 1, 4]
      : numero >= 15
          ? [0, chevre, 1, cochon, 4]
          : [0, 1, cochon, 4];
  for (var essai = 0;; essai++) {
    final r = Hasard(numero * 1000 + essai);
    final rochers = <int>{};
    while (rochers.length < nbRochers) {
      rochers.add(r.suivant(w * h));
    }
    final ordre = ordreGagnant(r, n, k, numero >= 45, intro ? 6 : 3);
    if (numero == 45 && !ordre.any((x) => x.$2 == 2)) continue;
    final betes = placer(r, ordre, especes, w, h, rochers, essais);
    if (betes == null) continue;
    final dormeurs = <Bete>{};
    if (numero >= 30) {
      final chance = numero == 30
          ? 10
          : intro
              ? 0
              : 5;
      for (var i = 0; i < betes.length; i++) {
        final b = betes[i];
        if (b.espece == cochon &&
            betes.take(i).any((a) => voisins(a.pos, b.pos, w)) &&
            r.suivant(10) < chance) {
          dormeurs.add(b);
        }
      }
    }
    if (numero == 30 && dormeurs.isEmpty) continue;
    final niveau = Niveau(w, h, betes, rochers, dormeurs);
    if (verifier(niveau)) return niveau;
  }
}
