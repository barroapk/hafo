// Skyhowl Aventure : le moteur du jeu (sans dessin).
// On echange deux animaux voisins pour en aligner 3 ou plus. Les alignements
// de 4 et 5 creent des animaux speciaux, et la glace retient des bebes animaux
// prisonniers. Les chiffres des niveaux sont calibres avec un joueur simule.
import 'dart:math';

// les 9 animaux de couleur (le Loup Blanc est l'animal special le plus fort)
const nomsAnimaux = [
  'cochon', 'poussin', 'grenouille', 'renard', 'pingouin', 'hibou', 'ours',
  'coccinelle', 'axolotl'
];
// la couleur de chaque animal (etincelles, rayons)
const couleursAnimaux = [
  0xFFFF8FB8, 0xFFFFD43B, 0xFF7ED957, 0xFFFF8A2B, 0xFF3D8BFF, 0xFFB06BFF,
  0xFFB5733B, 0xFFFF3B3B, 0xFF45D9F0
];

// les animaux speciaux
const aucun = 0, rayeH = 1, rayeV = 2, bombe = 3, loup = 4;
// les obstacles : un buisson (1 coup) ou une caisse (2 coups). Ils tombent
// comme les animaux, et cassent quand un alignement se fait a cote.
const obstacle = 5;
const buisson = 0, caisse = 1;

class Piece {
  final int id;
  int type, special;
  bool chaine = false; // enchaine : on ne peut pas le deplacer
  int vie = 0; // pour les obstacles
  Piece(this.id, this.type, this.special);
  Piece copie() => Piece(id, type, special)
    ..chaine = chaine
    ..vie = vie;
  bool get estSpecial => special >= rayeH && special <= loup;
  bool get estObstacle => special == obstacle;
}

// ce qui se passe pendant un effacement (pour l'animation)
class Effacement {
  final partis = <(int, Piece)>[]; // case, animal qui s'en va
  final crees = <(int, Piece)>[]; // case, animal special qui apparait
  final glaceCassee = <int>[];
  final liberes = <int>[]; // bebes liberes de la glace
  final abimes = <int>[]; // obstacles touches mais pas encore casses
  final casses = <(int, Piece)>[]; // obstacles et chaines casses
  final effets = <(int, int, List<int>)>[]; // case, special, cases visees
  int points = 0, chaine = 1;
}

// une chute : l'animal, la ligne d'ou il part (negative = il arrive du ciel)
class Chute {
  final mouvements = <(Piece, int, int)>[]; // animal, ligne de depart, case
}

class Grille {
  final int w, h;
  final List<bool> forme;
  final List<int> glace;
  final List<int> couleurs;
  final Random r;
  late final List<Piece?> p;
  int score = 0, libres = 0, combinaisons = 0, prochain = 0, cassees = 0;
  final collecte = List<int>.filled(9, 0);

  // obst : 0 rien, 1 buisson, 2 caisse, 3 animal enchaine
  Grille(this.w, this.h, this.forme, List<int> glace0, this.couleurs, int graine,
      [List<int>? obst])
      : glace = List<int>.of(glace0),
        r = Random(graine) {
    p = List<Piece?>.filled(w * h, null);
    for (var c = 0; c < w * h; c++) {
      if (!forme[c] || obst == null) continue;
      if (obst[c] == 1 || obst[c] == 2) {
        p[c] = Piece(prochain++, obst[c] - 1, obstacle)..vie = obst[c];
      }
    }
    for (var c = 0; c < w * h; c++) {
      if (!forme[c] || p[c] != null) continue;
      do {
        p[c] = nouvelle();
      } while (aligneA(c));
    }
    if (obst != null) {
      for (var c = 0; c < w * h; c++) {
        if (obst[c] == 3 && p[c] != null && !p[c]!.estObstacle) {
          p[c]!.chaine = true;
        }
      }
    }
    if (trouverCoup() == null) melanger();
  }

  // une copie complete, pour le bonus "annuler"
  Grille._copie(Grille o)
      : w = o.w,
        h = o.h,
        forme = o.forme,
        glace = List<int>.of(o.glace),
        couleurs = o.couleurs,
        r = o.r {
    p = [for (final q in o.p) q?.copie()];
    score = o.score;
    libres = o.libres;
    combinaisons = o.combinaisons;
    prochain = o.prochain;
    cassees = o.cassees;
    for (var i = 0; i < 9; i++) {
      collecte[i] = o.collecte[i];
    }
  }
  Grille copie() => Grille._copie(this);

  int get obstaclesRestants =>
      p.where((q) => q != null && (q.estObstacle || q.chaine)).length;

  Piece nouvelle([int special = aucun]) =>
      Piece(prochain++, couleurs[r.nextInt(couleurs.length)], special);

  int? typ(int c) {
    final q = p[c];
    return q == null || q.special == loup || q.estObstacle ? null : q.type;
  }

  bool aligneA(int c) {
    final t = typ(c);
    if (t == null) return false;
    final x = c % w, y = c ~/ w;
    var n = 1;
    for (var i = x - 1; i >= 0 && typ(y * w + i) == t; i--) {
      n++;
    }
    for (var i = x + 1; i < w && typ(y * w + i) == t; i++) {
      n++;
    }
    if (n >= 3) return true;
    n = 1;
    for (var j = y - 1; j >= 0 && typ(j * w + x) == t; j--) {
      n++;
    }
    for (var j = y + 1; j < h && typ(j * w + x) == t; j++) {
      n++;
    }
    return n >= 3;
  }

  bool voisines(int a, int b) {
    final ax = a % w, ay = a ~/ w, bx = b % w, by = b ~/ w;
    return (ax - bx).abs() + (ay - by).abs() == 1;
  }

  void echanger(int a, int b) {
    final q = p[a];
    p[a] = p[b];
    p[b] = q;
  }

  bool estCombo(int a, int b) {
    final pa = p[a], pb = p[b];
    if (pa == null || pb == null) return false;
    return pa.special == loup ||
        pb.special == loup ||
        (pa.estSpecial && pb.estSpecial);
  }

  bool valide(int a, int b) {
    if (!forme[a] || !forme[b] || !voisines(a, b)) return false;
    final pa = p[a], pb = p[b];
    if (pa == null || pb == null) return false;
    if (pa.estObstacle || pb.estObstacle || pa.chaine || pb.chaine) return false;
    if (estCombo(a, b)) return true;
    echanger(a, b);
    final ok = aligneA(a) || aligneA(b);
    echanger(a, b);
    return ok;
  }

  (int, int)? trouverCoup() {
    for (var a = 0; a < w * h; a++) {
      if (!forme[a]) continue;
      final x = a % w, y = a ~/ w;
      if (x + 1 < w && valide(a, a + 1)) return (a, a + 1);
      if (y + 1 < h && valide(a, a + w)) return (a, a + w);
    }
    return null;
  }

  // on remue tous les animaux simples, sans alignement, avec un coup possible
  void melanger() {
    final cs = [
      for (var c = 0; c < w * h; c++)
        if (forme[c] && p[c] != null && p[c]!.special == aucun && !p[c]!.chaine) c
    ];
    for (var essai = 0; essai < 60; essai++) {
      final ts = [for (final c in cs) p[c]!.type]..shuffle(r);
      for (var i = 0; i < cs.length; i++) {
        p[cs[i]]!.type = ts[i];
      }
      if (!cs.any(aligneA) && trouverCoup() != null) return;
    }
    for (final c in cs) {
      do {
        p[c]!.type = couleurs[r.nextInt(couleurs.length)];
      } while (aligneA(c));
    }
  }

  // ---------- les alignements ----------
  // des lignes de 3 ou plus, reunies quand elles se touchent (L, T, croix)
  List<List<(int, bool, List<int>)>> groupes() {
    final lignes = <(int, bool, List<int>)>[];
    for (var y = 0; y < h; y++) {
      var x = 0;
      while (x < w) {
        final t = typ(y * w + x);
        var e = x + 1;
        while (t != null && e < w && typ(y * w + e) == t) {
          e++;
        }
        if (t != null && e - x >= 3) {
          lignes.add((t, true, [for (var i = x; i < e; i++) y * w + i]));
        }
        x = e;
      }
    }
    for (var x = 0; x < w; x++) {
      var y = 0;
      while (y < h) {
        final t = typ(y * w + x);
        var e = y + 1;
        while (t != null && e < h && typ(e * w + x) == t) {
          e++;
        }
        if (t != null && e - y >= 3) {
          lignes.add((t, false, [for (var j = y; j < e; j++) j * w + x]));
        }
        y = e;
      }
    }
    final parent = List<int>.generate(lignes.length, (i) => i);
    int chef(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (var i = 0; i < lignes.length; i++) {
      for (var j = i + 1; j < lignes.length; j++) {
        if (lignes[i].$3.any(lignes[j].$3.contains)) parent[chef(i)] = chef(j);
      }
    }
    final res = <int, List<(int, bool, List<int>)>>{};
    for (var i = 0; i < lignes.length; i++) {
      res.putIfAbsent(chef(i), () => []).add(lignes[i]);
    }
    return res.values.toList();
  }

  // les cases touchees par un animal special
  List<int> effet(int c, Piece q, [int? cible]) {
    final x = c % w, y = c ~/ w;
    switch (q.special) {
      case rayeH:
        return [for (var i = 0; i < w; i++) y * w + i];
      case rayeV:
        return [for (var j = 0; j < h; j++) j * w + x];
      case bombe:
        return [
          for (var j = max(0, y - 1); j < min(h, y + 2); j++)
            for (var i = max(0, x - 1); i < min(w, x + 2); i++) j * w + i
        ];
      case loup:
        var t = cible;
        if (t == null) {
          final ts = [
            for (final e in p)
              if (e != null && e.special != loup && !e.estObstacle) e.type
          ];
          if (ts.isEmpty) return [];
          t = ts[r.nextInt(ts.length)];
        }
        return [
          for (var d = 0; d < w * h; d++)
            if (p[d] != null &&
                p[d]!.special != loup &&
                !p[d]!.estObstacle &&
                p[d]!.type == t)
              d
        ];
    }
    return [];
  }

  // efface des cases ; les speciaux touches se declenchent en chaine
  Effacement effacer(Iterable<int> depart, Map<int, Piece> crees, int chaine,
      [Effacement? e]) {
    final res = e ?? Effacement();
    res.chaine = chaine;
    final file = List<int>.of(depart);
    final vus = <int>{};
    final touches = <int>{};
    var n = 0;
    while (file.isNotEmpty) {
      final c = file.removeLast();
      if (c < 0 || c >= w * h || !forme[c] || !vus.add(c)) continue;
      final q = p[c];
      if (q != null && q.estObstacle) {
        // un obstacle n'est jamais efface d'un coup : il est touche
        touches.add(c);
        continue;
      }
      if (q != null) {
        n++;
        if (q.chaine) {
          cassees++;
          res.casses.add((c, q));
        }
        if (q.special != loup) collecte[q.type]++;
        p[c] = null;
        res.partis.add((c, q));
        final x = c % w, y = c ~/ w;
        if (x > 0) touches.add(c - 1);
        if (x + 1 < w) touches.add(c + 1);
        if (y > 0) touches.add(c - w);
        if (y + 1 < h) touches.add(c + w);
        if (q.estSpecial) {
          final cibles = effet(c, q);
          res.effets.add((c, q.special, cibles));
          file.addAll(cibles);
        }
      }
      if (glace[c] > 0) {
        glace[c]--;
        res.points += 40;
        res.glaceCassee.add(c);
        if (glace[c] == 0) {
          libres++;
          res.liberes.add(c);
        }
      }
    }
    // les obstacles touches s'abiment, une fois par etape
    for (final d in touches) {
      final q = p[d];
      if (q == null || !q.estObstacle) continue;
      q.vie--;
      if (q.vie <= 0) {
        p[d] = null;
        cassees++;
        res.points += 100;
        res.casses.add((d, q));
      } else {
        res.abimes.add(d);
      }
    }
    res.points += n * 20 * chaine;
    crees.forEach((c, q) {
      p[c] = q;
      res.crees.add((c, q));
      res.points += const [0, 60, 60, 120, 200][q.special];
      combinaisons++;
    });
    if (chaine >= 3) combinaisons++;
    score += res.points;
    return res;
  }

  // une etape : tous les alignements du moment disparaissent
  Effacement? etape(int chaine, [List<int>? echange]) {
    final gs = groupes();
    if (gs.isEmpty) return null;
    final depart = <int>{};
    final crees = <int, Piece>{};
    for (final g in gs) {
      final t = g.first.$1;
      final cases = <int>{for (final l in g) ...l.$3};
      depart.addAll(cases);
      var mh = 0, mv = 0;
      for (final l in g) {
        if (l.$2) {
          mh = max(mh, l.$3.length);
        } else {
          mv = max(mv, l.$3.length);
        }
      }
      var sp = aucun;
      if (mh >= 5 || mv >= 5) {
        sp = loup;
      } else if (mh >= 3 && mv >= 3) {
        sp = bombe;
      } else if (mh == 4) {
        sp = rayeV;
      } else if (mv == 4) {
        sp = rayeH;
      }
      if (sp == aucun) continue;
      int? pos;
      if (echange != null) {
        for (final c in echange) {
          if (cases.contains(c)) pos = c;
        }
      }
      if (pos == null) {
        var longue = g.first.$3;
        for (final l in g) {
          if (l.$3.length > longue.length) longue = l.$3;
        }
        pos = longue[longue.length ~/ 2];
      }
      crees[pos] = Piece(prochain++, t, sp);
    }
    return effacer(depart, crees, chaine);
  }

  // l'echange de deux speciaux (ou du Loup Blanc avec un animal)
  Effacement combo(int a, int b) {
    final pa = p[a]!, pb = p[b]!;
    final e = Effacement();
    combinaisons += 2;
    List<int> depart;
    if (pa.special == loup && pb.special == loup) {
      // deux loups : tout le plateau
      depart = [for (var c = 0; c < w * h; c++) if (p[c] != null) c];
    } else if (pa.special == loup || pb.special == loup) {
      final l = pa.special == loup ? a : b, o = pa.special == loup ? b : a;
      final po = p[o]!;
      final cases = effet(l, p[l]!, po.type);
      e.effets.add((l, loup, cases));
      // le loup part tout seul : il ne vise que la couleur choisie
      e.partis.add((l, p[l]!));
      p[l] = null;
      if (po.special == aucun) {
        depart = cases;
      } else {
        // tous les animaux de cette couleur deviennent speciaux et explosent
        for (final c in cases) {
          p[c]!.special = po.special == bombe
              ? bombe
              : (r.nextBool() ? rayeH : rayeV);
        }
        depart = cases;
      }
    } else {
      final x = b % w, y = b ~/ w;
      final sa = pa.special, sb = pb.special;
      final raye = sa == rayeH || sa == rayeV || sb == rayeH || sb == rayeV;
      if ((sa == bombe || sb == bombe) && raye) {
        // une grande croix de 3 lignes et 3 colonnes
        depart = [
          for (var j = 0; j < h; j++)
            for (var i = 0; i < w; i++)
              if ((i - x).abs() <= 1 || (j - y).abs() <= 1) j * w + i
        ];
      } else if (sa == bombe && sb == bombe) {
        depart = [
          for (var j = max(0, y - 2); j < min(h, y + 3); j++)
            for (var i = max(0, x - 2); i < min(w, x + 3); i++) j * w + i
        ];
      } else {
        depart = [
          for (var i = 0; i < w; i++) y * w + i,
          for (var j = 0; j < h; j++) j * w + x
        ];
      }
      e.effets.add((b, sa == bombe || sb == bombe ? bombe : rayeH, depart));
      pa.special = aucun;
      pb.special = aucun;
      depart = [...depart, a, b];
    }
    return effacer(depart, const {}, 1, e);
  }

  // les animaux tombent, et de nouveaux arrivent du ciel
  Chute tomber() {
    final ch = Chute();
    for (var x = 0; x < w; x++) {
      final cases = [
        for (var y = 0; y < h; y++)
          if (forme[y * w + x]) y * w + x
      ];
      if (cases.isEmpty) continue;
      final restes = [
        for (final c in cases)
          if (p[c] != null) (p[c]!, c ~/ w)
      ];
      final vides = cases.length - restes.length;
      final haut = cases.first ~/ w;
      var k = 0;
      for (var i = 0; i < vides; i++) {
        final q = nouvelle();
        final c = cases[k++];
        p[c] = q;
        ch.mouvements.add((q, haut - vides + i, c));
      }
      for (final (q, ligne) in restes) {
        final c = cases[k++];
        p[c] = q;
        if (ligne != c ~/ w) ch.mouvements.add((q, ligne, c));
      }
    }
    return ch;
  }
}

// ---------- les niveaux ----------
enum Objectif { score, collecte, glace, obstacles }

class NiveauA {
  final int numero, sorte, coups, w, h, quantite;
  final List<int> couleurs, cibles, glace, etoiles, obst;
  final List<bool> forme;
  final Objectif objectif;
  final int bonusCoup; // points par coup restant a la fin
  const NiveauA(this.numero, this.sorte, this.coups, this.w, this.h,
      this.couleurs, this.forme, this.glace, this.objectif, this.cibles,
      this.quantite, this.etoiles, this.bonusCoup, this.obst);
}

// 0 tres facile, 1 facile, 2 normal, 3 difficile, 4 tres difficile
int sorteA(int n) {
  const debut = [
    0, 0, 0, 1, 0, 1, 2, 1, 1, 3, 1, 2, 1, 2, 3, 1, 2, 1, 2, 4 //
  ];
  if (n <= 20) return debut[n - 1];
  const motif = [1, 2, 1, 3, 1, 2, 2, 1, 3, 4];
  return motif[(n - 1) % 10];
}

// les formes du plateau (9 colonnes, 10 lignes) : chaque colonne est d'un
// seul morceau, pour que les animaux tombent bien
List<bool> formeDe(int k, int w, int h) {
  bool dedans(int x, int y) {
    final dx = (x - (w - 1) / 2).abs(), dy = (y - (h - 1) / 2).abs();
    switch (k) {
      case 1: // coins arrondis
        return !((x == 0 || x == w - 1) && (y == 0 || y == h - 1));
      case 2: // losange
        return dx / 5.2 + dy / 6.2 <= 1;
      case 3: // hexagone
        return y >= dx ~/ 2 && y <= h - 1 - dx ~/ 2;
      case 4: // croix
        return dx <= 2 || (y >= 2 && y <= h - 3);
      case 5: // coeur
        final top = x == 4 ? 1 : (x == 0 || x == 8 ? 1 : 0);
        final bas = h - 1 - (dx >= 3 ? (dx.toInt() - 2) * 2 : 0);
        return y >= top && y <= bas;
      case 6: // vague
        final top = (1 + sin(x * .9) * 1.2).round().clamp(0, 2);
        final bas = h - 1 - (1 + sin(x * .9 + 2) * 1.2).round().clamp(0, 2);
        return y >= top && y <= bas;
      case 7: // tonneau
        return dx <= 2.6 || (y >= 1 && y <= h - 2);
    }
    return true;
  }

  return [
    for (var c = 0; c < w * h; c++) dedans(c % w, c ~/ w)
  ];
}

NiveauA fabriquerA(int n) {
  const w = 9, h = 10;
  final r = Random(n * 7919 + 31);
  final sorte = sorteA(n);
  // nombre de couleurs : 5 = cascades faciles, 7 = tres dur
  var nc = n <= 6
      ? 5
      : sorte <= 1
          ? (n <= 15 ? 5 : 6)
          : sorte == 4 && n >= 30
              ? 7
              : 6;
  // 7 familles de couleurs bien differentes
  final familles = [
    [0], [1], [2], [4, 8], [5], [7], [3, 6] //
  ]..shuffle(r);
  final couleurs = [
    for (final f in familles.take(nc)) f[r.nextInt(f.length)]
  ];
  final forme = formeDe(n <= 5 ? 0 : r.nextInt(8), w, h);
  final cases = forme.where((b) => b).length;
  final part = cases / 90;
  final objectif = n == 1
      ? Objectif.score
      : n == 2
          ? Objectif.collecte
          : n == 3
              ? Objectif.glace
              : n == 4
                  ? Objectif.obstacles
                  : Objectif.values[(n + r.nextInt(2)) % 4];
  // avec 7 couleurs, les obstacles bloqueraient trop le plateau
  if (objectif == Objectif.obstacles && nc > 6) {
    couleurs.removeLast();
    nc = 6;
  }
  // vitesse d'un joueur moyen (mesuree en simulation) : points et animaux
  // d'une couleur ramasses par coup
  final ppc = const {5: 2569, 6: 1277, 7: 771}[nc]! * part;
  final apc = const {5: 12.3, 6: 5.9, 7: 3.5}[nc]! * part;
  // la part de cette vitesse qu'il faut atteindre
  const exigence = [.5, .6, .7, .78, .85];
  final k = exigence[sorte];
  final glace = List<int>.filled(w * h, 0);
  final obst = List<int>.filled(w * h, 0);
  var coups = 20, quantite = 0;
  var cibles = <int>[];
  var etoiles = <int>[0, 0, 0];
  switch (objectif) {
    case Objectif.score:
      coups = 20 + r.nextInt(6);
      quantite = max(1000, (ppc * coups * k / 100).round() * 100);
      etoiles = [quantite, (quantite * 1.3).round(), (quantite * 1.6).round()];
    case Objectif.collecte:
      coups = 18 + r.nextInt(8);
      final copie = List<int>.of(couleurs)..shuffle(r);
      cibles = copie.take(n < 10 || sorte <= 1 ? 1 : 2).toList();
      quantite = (apc * coups * k).round().clamp(10, 150);
      final base = ppc * coups;
      etoiles = [0, (base * .6).round(), (base * .85).round()];
    case Objectif.glace:
      // ou est la glace : centre, anneau, bas, damier ou au hasard
      final motif = n == 3 ? 0 : r.nextInt(5);
      const nombre = [12, 18, 24, 30, 38];
      final voulu = nombre[sorte] + r.nextInt(5);
      final epaisse = sorte >= 2 ? .3 + sorte * .15 : 0.0;
      final candidates = <int>[];
      for (var c = 0; c < w * h; c++) {
        if (!forme[c]) continue;
        final x = c % w, y = c ~/ w;
        final dx = (x - 4).abs(), dy = (y - 4.5).abs();
        final bon = switch (motif) {
          0 => dx <= 2 && dy <= 2.5,
          1 => dx >= 3 || dy >= 3.5,
          2 => y >= h - 4,
          3 => (x + y).isEven,
          _ => true,
        };
        if (bon) candidates.add(c);
      }
      candidates.shuffle(r);
      for (final c in candidates.take(voulu)) {
        glace[c] = r.nextDouble() < epaisse ? 2 : 1;
      }
      final couches = glace.fold<int>(0, (a, b) => a + b);
      // coups necessaires pour un joueur moyen (mesures en simulation)
      final besoin = const {5: 5.0, 6: 6.5, 7: 15.0}[nc]! +
          const {5: .08, 6: .19, 7: .23}[nc]! * couches;
      coups = (besoin / k).ceil().clamp(10, 45);
      quantite = couches;
      final base = ppc * coups;
      etoiles = [0, (base * .6).round(), (base * .85).round()];
    case Objectif.obstacles:
      // buissons, caisses et animaux enchaines, plutot en haut du plateau
      const nombre = [6, 9, 12, 15, 18];
      final voulu = nombre[sorte] + r.nextInt(3);
      final places = [
        for (var c = 0; c < w * h; c++)
          if (forme[c] && c ~/ w < h - 3) c
      ]..shuffle(r);
      for (final c in places.take(voulu)) {
        obst[c] = sorte >= 2
            ? const [1, 1, 2, 3][r.nextInt(4)]
            : const [1, 3][r.nextInt(2)];
      }
      final total = obst.where((x) => x > 0).length;
      // coups necessaires pour un joueur moyen (mesures en simulation)
      final besoin = nc <= 5 ? 1 + .4 * total : 1 + .85 * total;
      const exigenceObst = [.5, .6, .75, .88, 1.05];
      coups = (besoin / exigenceObst[sorte]).ceil().clamp(10, 40);
      quantite = total;
      final base = ppc * coups;
      etoiles = [0, (base * .6).round(), (base * .85).round()];
  }
  final bonusCoup = max(100, (ppc * .5 / 10).round() * 10);
  return NiveauA(n, sorte, coups, w, h, couleurs, forme, glace, objectif,
      cibles, quantite, etoiles, bonusCoup, obst);
}
