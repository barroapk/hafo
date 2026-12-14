import 'dart:math';

int niveauActuel = 1;

const pasX = [0, 1, 0, -1];
const pasY = [-1, 0, 1, 0];
const chevre = 3;
const cochon = 2;
const poule = 1; // le poussin n'occupe qu'une case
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

// un animal : il occupe sa tete (pos) et, sauf le poussin, la case derriere
class Bete {
  final int espece, poids, pos, dir;
  final List<int> cases, chemin;
  Bete(this.espece, this.poids, this.pos, this.dir, this.cases, this.chemin);
}

class Niveau {
  final int w, h;
  final List<Bete> betes;
  final Set<int> rochers; // toutes les cases bloquees
  final Set<Bete> dormeurs;
  final Set<int> pierres;
  final int? elephant, barriere;
  Niveau(this.w, this.h, this.betes, this.rochers, this.dormeurs, this.pierres,
      this.elephant, this.barriere);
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

bool touche(Bete a, Bete b, int w) =>
    a.cases.any((x) => b.cases.any((y) => voisins(x, y, w)));

int occupees(List<Bete> abri) => abri.fold<int>(0, (s, a) => s + a.poids);

void ranger(List<Bete> abri, Bete b) {
  abri.add(b);
  if (abri.where((a) => a.espece == b.espece).length == 3) {
    abri.removeWhere((a) => a.espece == b.espece);
  }
}

// 1. un ordre de sortie gagnant : (espece, poids). La 1re espece (mouton) domine.
List<(int, int)> ordreGagnant(
    Hasard r, int n, List<int> especes, bool beliers, int chanceBelier) {
  final c = List.filled(5, 0), p = List.filled(5, 0);
  final res = <(int, int)>[];
  for (var i = 0; i < n; i++) {
    var tot = 0, besoin = 0;
    for (var j = 0; j < 5; j++) {
      tot += p[j];
      if (c[j] > 0) besoin += 3 - c[j];
    }
    // restera-t-il une paire dans l'abri apres avoir ajoute e ?
    bool paire(int e) => especes.any((f) {
          final nb = f == e ? (c[e] == 2 ? 0 : c[e] + 1) : c[f];
          return nb == 2;
        });
    final choix = <(int, int)>[];
    var total = 0;
    for (var j = 0; j < especes.length; j++) {
      final e = especes[j];
      final reste = c[e] == 0 ? besoin + 2 : besoin - 1;
      final apres = c[e] == 2 ? tot - p[e] : tot + 1;
      if (reste > n - i - 1 || apres > 4 || (apres == 4 && !paire(e))) continue;
      final chance = (j == 0 ? 8 : 2) * (c[e] == 0 ? 3 : 2);
      choix.add((e, chance));
      total += chance;
    }
    var tirage = r.suivant(total);
    var e = choix.last.$1;
    for (final (f, chance) in choix) {
      if (tirage < chance) {
        e = f;
        break;
      }
      tirage -= chance;
    }
    var poids = 1;
    if (beliers && e == 0 && r.suivant(10) < chanceBelier) {
      final apres = c[0] == 2 ? tot - p[0] : tot + 2;
      // le belier a toujours besoin de 2 places libres, meme pour un trio
      if (tot <= 3 && apres <= 4 && (apres < 4 || paire(0))) poids = 2;
    }
    res.add((e, poids));
    if (c[e] == 2) {
      c[e] = 0;
      p[e] = 0;
    } else {
      c[e]++;
      p[e] += poids;
    }
  }
  return res;
}

// une position possible sur un plateau vide
class Cand {
  final int pos, dir, profondeur;
  final List<int> cases, chemin;
  Cand(this.pos, this.dir, this.cases, this.chemin, this.profondeur);
}

final _candidats = <int, List<Cand>>{};

List<Cand> candidats(int w, int h, bool long, bool coude) =>
    _candidats.putIfAbsent(w * 1000 + h * 10 + (long ? 2 : 0) + (coude ? 1 : 0),
        () {
      final res = <Cand>[];
      for (var pos = 0; pos < w * h; pos++) {
        for (var d = 0; d < 4; d++) {
          final ch = trace(pos, d, coude, w, h);
          if (ch == null) continue;
          final cases = [pos];
          if (long) {
            final a = pos % w - pasX[d], b = pos ~/ w - pasY[d];
            if (a < 0 || a >= w || b < 0 || b >= h) continue;
            cases.add(b * w + a);
          }
          var prof = 99;
          for (final c in cases) {
            final x = c % w, y = c ~/ w;
            prof = min(prof, min(min(x, w - 1 - x), min(y, h - 1 - y)));
          }
          res.add(Cand(pos, d, cases, ch, prof));
        }
      }
      return res;
    });

List<int> voisines(int c, int w, int h) {
  final x = c % w, y = c ~/ w;
  return [
    if (x > 0) c - 1,
    if (x < w - 1) c + 1,
    if (y > 0) c - w,
    if (y < h - 1) c + w,
  ];
}

// 2. on place les animaux en partant du dernier sorti, bien serres
List<Bete>? placer(
    Hasard r, List<(int, int)> ordre, int w, int h, Set<int> bloque) {
  final occ = List.filled(w * h, false);
  for (final c in bloque) {
    occ[c] = true;
  }
  // colle : nombre de bords ou voisins occupes autour de chaque case
  final colle = List.filled(w * h, 0);
  for (var c = 0; c < w * h; c++) {
    final v = voisines(c, w, h);
    colle[c] = 4 - v.length + v.where((x) => occ[x]).length;
  }
  var croise = List.filled(w * h, 0);
  final places = <Bete>[];
  for (var i = ordre.length - 1; i >= 0; i--) {
    final (e, poids) = ordre[i];
    Cand? choisi;
    var score = -1;
    for (final k in candidats(w, h, e != poule, e == chevre)) {
      if (occ[k.cases.first] || occ[k.cases.last]) continue;
      var libre = true;
      for (final q in k.chemin) {
        if (occ[q]) {
          libre = false;
          break;
        }
      }
      if (!libre) continue;
      // d'abord le centre, puis contre les autres
      final s = k.profondeur * 6 +
          (colle[k.cases.first] + colle[k.cases.last]) * 4 +
          (croise[k.cases.first] + croise[k.cases.last]) * 2 +
          r.suivant(12);
      if (s > score) {
        score = s;
        choisi = k;
      }
    }
    if (choisi == null) return null;
    places.add(
        Bete(e, poids, choisi.pos, choisi.dir, choisi.cases, choisi.chemin));
    for (final c in choisi.cases) {
      occ[c] = true;
      for (final v in voisines(c, w, h)) {
        colle[v]++;
      }
    }
    croise = List.filled(w * h, 0);
    for (final a in places) {
      if (a.chemin.any((q) => occ[q])) continue;
      for (final q in a.chemin) {
        croise[q]++;
      }
    }
  }
  return places.reversed.toList();
}

// 3. on rejoue la solution pour verifier le niveau
bool verifier(Niveau n) {
  final reste = <int>{};
  for (final b in n.betes) {
    for (final c in b.cases) {
      if (n.rochers.contains(c) || !reste.add(c)) return false;
    }
  }
  final dort = Set.of(n.dormeurs);
  final abri = <Bete>[];
  for (final b in n.betes) {
    if (dort.contains(b)) return false;
    if (b.chemin.any((c) => n.rochers.contains(c) || reste.contains(c))) {
      return false;
    }
    b.cases.forEach(reste.remove);
    dort.removeWhere((a) => touche(a, b, n.w));
    if (occupees(abri) + b.poids > 5) return false;
    ranger(abri, b);
    if (occupees(abri) >= 5) return false;
  }
  return abri.isEmpty;
}

Niveau fabriquer(int numero) {
  final intro = numero == 8 || numero == 15 || numero == 30 || numero == 45;
  var w = 10, h = 16, n = 81;
  if (numero < 3) {
    w = 8;
    h = 12;
    n = 48;
  } else if (numero < 5 || intro) {
    w = 9;
    h = 14;
    n = 60;
  }
  final k = numero < 3 ? 2 : (numero < 5 || intro || numero % 5 != 0 ? 3 : 4);
  final List<int> sortes;
  if (numero == 15) {
    sortes = [0, chevre, poule, 4];
  } else if (numero >= 30) {
    sortes = numero.isOdd
        ? [0, cochon, chevre, poule]
        : [0, cochon, poule, 4];
  } else if (numero > 15) {
    sortes = [0, poule, chevre, 4];
  } else {
    sortes = [0, poule, cochon, 4];
  }
  final especes = sortes.sublist(0, k);
  for (var essai = 0;; essai++) {
    // securite : si c'est trop serre, on enleve 3 animaux
    if (essai > 0 && essai % 12 == 0) n -= 3;
    final r = Hasard(numero * 1000 + essai);
    final bloque = <int>{};
    int? elephant, barriere;
    if (numero % 5 == 3) {
      // l'elephant : 2 cases sur 3
      final c = (2 + r.suivant(h - 7)) * w + 1 + r.suivant(w - 3);
      elephant = c;
      for (var j = 0; j < 3; j++) {
        bloque.addAll([c + j * w, c + j * w + 1]);
      }
    }
    if (numero >= 2) {
      // la barriere : 4 cases
      for (var t = 0; t < 20; t++) {
        final x = r.suivant(w - 3);
        final c = (3 + r.suivant(h - 6)) * w + x;
        final cases = [c, c + 1, c + 2, c + 3];
        if (cases.any(bloque.contains)) continue;
        barriere = c;
        bloque.addAll(cases);
        break;
      }
    }
    final pierres = <int>{};
    final nbPierres = numero < 8 ? 0 : 1 + numero % 3;
    while (pierres.length < nbPierres) {
      final c = r.suivant(w * h);
      if (bloque.add(c)) pierres.add(c);
    }
    final ordre =
        ordreGagnant(r, n, especes, numero >= 45, intro ? 6 : 2);
    if (numero == 45 && !ordre.any((x) => x.$2 == 2)) continue;
    final betes = placer(r, ordre, w, h, bloque);
    if (betes == null) continue;
    final dormeurs = <Bete>{};
    if (numero >= 30) {
      final chance = numero == 30
          ? 10
          : intro
              ? 0
              : 4;
      for (var i = 0; i < betes.length; i++) {
        final b = betes[i];
        if (b.espece == cochon &&
            betes.take(i).any((a) => touche(a, b, w)) &&
            r.suivant(10) < chance) {
          dormeurs.add(b);
        }
      }
    }
    if (numero == 30 && dormeurs.isEmpty) continue;
    final niveau = Niveau(
        w, h, betes, bloque, dormeurs, pierres, elephant, barriere);
    if (verifier(niveau)) return niveau;
  }
}
