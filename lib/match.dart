// Skyhowl Aventure : le moteur du jeu (sans dessin).
// On echange deux animaux voisins pour en aligner 3 ou plus : ils sont
// liberes et s'envolent. Les alignements de 4, en L et de 5 font apparaitre
// des bonus sur le plateau (avion, montgolfiere, Loup Blanc). Les chiffres
// des niveaux sont calibres avec un joueur simule.
import 'dart:math';

// les 9 animaux de couleur
const nomsAnimaux = [
  'cochon', 'poussin', 'grenouille', 'renard', 'pingouin', 'hibou', 'ours',
  'coccinelle', 'axolotl'
];
const nomsPluriel = [
  'cochons', 'poussins', 'grenouilles', 'renards', 'pingouins', 'hiboux',
  'oursons', 'coccinelles', 'axolotls'
];
// la couleur de chaque animal (etincelles)
const couleursAnimaux = [
  0xFFFF8FB8, 0xFFFFD43B, 0xFF7ED957, 0xFFFF8A2B, 0xFF3D8BFF, 0xFFB06BFF,
  0xFFB5733B, 0xFFFF3B3B, 0xFF45D9F0
];

// les bonus du plateau : avion (ligne ou colonne), montgolfiere (3 x 3),
// Loup Blanc (toute une couleur). Puis les obstacles.
const aucun = 0, rayeH = 1, rayeV = 2, bombe = 3, loup = 4, obstacle = 5;
// obstacles (type) et leurs points de vie
const buisson = 0, rochers = 1, caisse = 2, rocher = 3;
const vieObstacles = [1, 1, 2, 3];
const nomsObstacles = ['o_buisson', 'o_rochers', 'o_caisse', 'o_rocher'];
// prisons autour d'un animal, et leurs points de vie
const sansPrison = 0, bulle = 1, glace = 2, chaines = 3, cage = 4;
const viePrisons = [0, 1, 1, 1, 2];
const nomsPrisons = ['', 'o_bulle', 'o_glace', 'o_chaines', 'o_cage'];

class Piece {
  final int id;
  int type, special;
  int prison = sansPrison, pv = 0; // la prison et sa solidite
  int vie = 0; // pour les obstacles
  Piece(this.id, this.type, this.special);
  Piece copie() => Piece(id, type, special)
    ..prison = prison
    ..pv = pv
    ..vie = vie;
  bool get estSpecial => special >= rayeH && special <= loup;
  bool get estObstacle => special == obstacle;
  bool get estAnimal => special == aucun;
  // un animal libre de bouger
  bool get libre => !estObstacle && prison == sansPrison;
}

// ce qui se passe pendant un effacement (pour l'animation)
class Effacement {
  final partis = <(int, Piece)>[]; // case, animal libere (ou bonus utilise)
  final crees = <(int, Piece)>[]; // case, bonus qui apparait
  final effets = <(int, int, List<int>)>[]; // case, bonus declenche, cases
  final liberes = <(int, Piece)>[]; // prisonniers liberes
  final prisonsAbimees = <int>[];
  final abimes = <int>[]; // obstacles touches mais pas encore casses
  final casses = <(int, Piece)>[]; // obstacles casses
  int points = 0, chaine = 1;
}

// une chute : l'animal, la ligne d'ou il part (negative = il arrive du ciel)
class Chute {
  final mouvements = <(Piece, int, int)>[];
}

class Grille {
  final int w, h;
  final List<bool> forme;
  final List<int> couleurs;
  final Random r;
  late final List<Piece?> p;
  int score = 0, libres = 0, combinaisons = 0, prochain = 0, cassees = 0;
  final collecte = List<int>.filled(9, 0);

  // obst : 0 rien, 1 a 4 = obstacle (buisson, rochers, caisse, rocher)
  // prisons : 0 rien, 1 a 4 = prison (bulle, glace, chaines, cage)
  Grille(this.w, this.h, this.forme, this.couleurs, int graine,
      List<int> obst, List<int> prisons)
      : r = Random(graine) {
    p = List<Piece?>.filled(w * h, null);
    for (var c = 0; c < w * h; c++) {
      if (forme[c] && obst[c] > 0) {
        p[c] = Piece(prochain++, obst[c] - 1, obstacle)
          ..vie = vieObstacles[obst[c] - 1];
      }
    }
    // un plateau symetrique est rempli en miroir : c'est plus joli
    var sym = true;
    for (var c = 0; c < w * h && sym; c++) {
      if (forme[c] != forme[(c ~/ w) * w + (w - 1 - c % w)]) sym = false;
    }
    for (var c = 0; c < w * h; c++) {
      if (!forme[c] || p[c] != null) continue;
      final m = (c ~/ w) * w + (w - 1 - c % w);
      final miroir = sym && m != c && forme[m] && p[m] == null;
      var essais = 0;
      while (true) {
        final q = nouvelle();
        p[c] = q;
        if (miroir) p[m] = Piece(prochain++, q.type, aucun);
        final mauvais = aligneA(c) || (miroir && aligneA(m));
        if (!mauvais || ++essais > 30) break;
        if (miroir) p[m] = null;
      }
    }
    if ([for (var c = 0; c < w * h; c++) c].any(aligneA)) melanger();
    for (var c = 0; c < w * h; c++) {
      final q = p[c];
      if (prisons[c] > 0 && q != null && q.estAnimal) {
        q.prison = prisons[c];
        q.pv = viePrisons[prisons[c]];
      }
    }
    if (trouverCoup() == null) melanger();
  }

  // une copie complete, pour le bonus "annuler"
  Grille._copie(Grille o)
      : w = o.w,
        h = o.h,
        forme = o.forme,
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

  int get obstaclesRestants => p.where((q) => q != null && q.estObstacle).length;
  int get prisonniersRestants =>
      p.where((q) => q != null && q.prison != sansPrison).length;

  Piece nouvelle([int special = aucun]) =>
      Piece(prochain++, couleurs[r.nextInt(couleurs.length)], special);

  // la couleur d'un animal qui peut s'aligner (null pour un bonus, un obstacle)
  int? typ(int c) {
    final q = p[c];
    return q == null || !q.estAnimal ? null : q.type;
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

  // deux bonus echanges ensemble
  bool estCombo(int a, int b) {
    final pa = p[a], pb = p[b];
    return pa != null && pb != null && pa.estSpecial && pb.estSpecial;
  }

  bool valide(int a, int b) {
    if (!forme[a] || !forme[b] || !voisines(a, b)) return false;
    final pa = p[a], pb = p[b];
    if (pa == null || pb == null || !pa.libre || !pb.libre) return false;
    // un bonus deplace se declenche toujours
    if (pa.estSpecial || pb.estSpecial) return true;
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

  // on remue les animaux libres, sans alignement, avec un coup possible
  void melanger() {
    final cs = [
      for (var c = 0; c < w * h; c++)
        if (p[c] != null && p[c]!.estAnimal && p[c]!.libre) c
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
    // toujours bloque (trop d'obstacles) : un avion apparait
    if (trouverCoup() == null && cs.isNotEmpty) {
      p[cs[r.nextInt(cs.length)]]!.special = rayeH;
    }
  }

  // la couleur la plus nombreuse (le Loup Blanc la choisit)
  int? couleurCommune() {
    final n = <int, int>{};
    for (final q in p) {
      if (q != null && q.estAnimal) n[q.type] = (n[q.type] ?? 0) + 1;
    }
    int? meilleur;
    var m = 0;
    n.forEach((t, k) {
      if (k > m) {
        m = k;
        meilleur = t;
      }
    });
    return meilleur;
  }

  // ---------- les alignements ----------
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

  // les cases touchees par un bonus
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
        final t = cible ?? couleurCommune();
        if (t == null) return [];
        return [
          for (var d = 0; d < w * h; d++)
            if (p[d] != null && p[d]!.estAnimal && p[d]!.type == t) d
        ];
    }
    return [];
  }

  // libere des cases ; les bonus touches se declenchent en chaine.
  // Les prisons et les obstacles s'abiment au lieu de partir d'un coup.
  Effacement effacer(Iterable<int> depart, Map<int, Piece> crees, int chaine,
      {Effacement? e, int? cibleLoup}) {
    final res = e ?? Effacement();
    res.chaine = chaine;
    final file = List<int>.of(depart);
    final vus = <int>{};
    final touches = <int>{};
    final frappes = <int>{};
    var n = 0;
    var cible = cibleLoup;
    while (file.isNotEmpty) {
      final c = file.removeLast();
      if (c < 0 || c >= w * h || !forme[c] || !vus.add(c)) continue;
      final q = p[c];
      if (q == null) continue;
      if (q.estObstacle) {
        touches.add(c);
        continue;
      }
      if (q.prison != sansPrison) {
        // la prison prend le coup, l'animal reste
        if (frappes.add(c)) frapperPrison(c, q, res);
        continue;
      }
      n++;
      if (q.estAnimal) collecte[q.type]++;
      p[c] = null;
      res.partis.add((c, q));
      final x = c % w, y = c ~/ w;
      if (x > 0) touches.add(c - 1);
      if (x + 1 < w) touches.add(c + 1);
      if (y > 0) touches.add(c - w);
      if (y + 1 < h) touches.add(c + w);
      if (q.estSpecial) {
        final cases = effet(c, q, q.special == loup ? cible : null);
        if (q.special == loup) cible = null;
        res.effets.add((c, q.special, cases));
        file.addAll(cases);
      }
    }
    // a cote d'un alignement : les obstacles et les bulles s'abiment
    for (final d in touches) {
      final q = p[d];
      if (q == null) continue;
      if (q.estObstacle) {
        q.vie--;
        if (q.vie <= 0) {
          p[d] = null;
          cassees++;
          res.points += 100;
          res.casses.add((d, q));
        } else {
          res.abimes.add(d);
        }
      } else if (q.prison == bulle && frappes.add(d)) {
        frapperPrison(d, q, res);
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

  void frapperPrison(int c, Piece q, Effacement res) {
    q.pv--;
    if (q.pv <= 0) {
      final ancienne = q.copie();
      q.prison = sansPrison;
      libres++;
      res.points += 100;
      res.liberes.add((c, ancienne));
    } else {
      res.prisonsAbimees.add(c);
    }
  }

  // une etape : tous les alignements du moment sont liberes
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
          if (cases.contains(c) && p[c]?.prison == sansPrison) pos = c;
        }
      }
      if (pos == null) {
        var longue = g.first.$3;
        for (final l in g) {
          if (l.$3.length > longue.length) longue = l.$3;
        }
        // jamais sur un prisonnier : il reste a sa place
        for (final c in [longue[longue.length ~/ 2], ...longue]) {
          if (p[c]?.prison == sansPrison) {
            pos = c;
            break;
          }
        }
      }
      if (pos != null) crees[pos] = Piece(prochain++, t, sp);
    }
    return effacer(depart, crees, chaine);
  }

  // un bonus deplace (ou touche) se declenche ; le Loup vise la couleur
  // de l'animal avec lequel il a ete echange
  Effacement activer(int c, [int? couleur]) =>
      effacer([c], const {}, 1, cibleLoup: couleur);

  // l'echange de deux bonus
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
      final t = couleurCommune();
      final cases = <int>[
        for (var d = 0; d < w * h; d++)
          if (t != null && p[d] != null && p[d]!.estAnimal && p[d]!.libre &&
              p[d]!.type == t)
            d
      ];
      e.effets.add((l, loup, cases));
      e.partis.add((l, p[l]!));
      p[l] = null;
      // tous les animaux de cette couleur deviennent des bonus et partent
      for (final c in cases) {
        p[c]!.special =
            po.special == bombe ? bombe : (r.nextBool() ? rayeH : rayeV);
      }
      depart = [...cases, o];
    } else {
      final x = b % w, y = b ~/ w;
      final sa = pa.special, sb = pb.special;
      final avion = sa == rayeH || sa == rayeV || sb == rayeH || sb == rayeV;
      if ((sa == bombe || sb == bombe) && avion) {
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
      final ballon = sa == bombe || sb == bombe;
      e.effets.add((b, ballon ? bombe : rayeH, depart));
      if (!ballon) e.effets.add((b, rayeV, const []));
      pa.special = aucun;
      pb.special = aucun;
      depart = [...depart, a, b];
    }
    return effacer(depart, const {}, 1, e: e);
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
enum Objectif { animaux, prisonniers, obstacles }

class NiveauA {
  final int numero, sorte, coups, w, h, quantite, bonusCoup;
  final List<int> couleurs, cibles, etoiles, obst, prisons;
  final List<bool> forme;
  final Objectif objectif;
  const NiveauA(this.numero, this.sorte, this.coups, this.w, this.h,
      this.couleurs, this.forme, this.obst, this.prisons, this.objectif,
      this.cibles, this.quantite, this.etoiles, this.bonusCoup);
}

// 0 tres facile, 1 facile, 2 normal, 3 difficile, 4 tres difficile
int sorteA(int n) {
  const debut = [
    0, 0, 0, 0, 1, 1, 2, 1, 1, 3, 1, 2, 1, 2, 3, 1, 2, 1, 2, 4 //
  ];
  if (n <= 20) return debut[n - 1];
  const motif = [1, 2, 1, 3, 1, 2, 2, 1, 3, 4];
  return motif[(n - 1) % 10];
}

// les formes du plateau (9 colonnes, 10 lignes), avec ou sans trous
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
      case 8: // anneau : un trou au milieu
        return !(dx <= 1 && dy <= 1);
      case 9: // deux fenetres
        return !((x == 2 || x == 6) && (y == 3 || y == 6));
      case 10: // deux iles, separees par un ruisseau
        return !(x == 4 && y >= 2 && y <= h - 3);
      case 11: // escalier
        return y >= (x < 4 ? 3 - x : 0) && y <= h - 1 - (x > 4 ? x - 5 : 0);
      case 12: // sablier
        return dx <= 4 - min(3.0, (4.5 - dy) * .9).floor() || dy >= 3.5;
      case 13: // papillon
        return !(dx <= .5 && (y <= 1 || y >= h - 2)) && !(dx >= 3.5 && dy <= .5);
    }
    return true;
  }

  return [for (var c = 0; c < w * h; c++) dedans(c % w, c ~/ w)];
}

// des motifs symetriques pour placer obstacles et prisons
List<int> placer(Random r, List<bool> forme, int w, int h, int voulu,
    {int lignesMax = 99}) {
  final motif = r.nextInt(8);
  bool bon(int x, int y) {
    final dx = (x - 4).abs(), dy = (y - 4.5).abs();
    return switch (motif) {
      0 => y >= 1 && y <= 3, // une bande
      1 => x == 0 || x == w - 1 || y == 0 || y == h - 1, // le cadre
      2 => x == 4 || y == 4 || y == 5, // une croix
      3 => (x - y).abs() <= 0 || (x + y - 8).abs() <= 0, // un X
      4 => (x + y).isEven && y <= 5, // un damier
      5 => dx >= 3 && dy >= 2.5, // les coins
      6 => dx <= 1.5 && dy <= 2, // le centre
      _ => x == 1 || x == 4 || x == 7, // des colonnes
    };
  }

  final gauche = [
    for (var c = 0; c < w * h; c++)
      if (forme[c] && c % w <= w ~/ 2 && c ~/ w < lignesMax && bon(c % w, c ~/ w)) c
  ]..shuffle(r);
  final res = <int>[];
  for (final c in gauche) {
    if (res.length >= voulu) break;
    res.add(c);
    final miroir = (c ~/ w) * w + (w - 1 - c % w);
    if (miroir != c && forme[miroir] && res.length < voulu) res.add(miroir);
  }
  return res;
}

// des plateaux dessines a la main, symetriques (comme les grands jeux).
// '#' pas de case, '.' case ; obstacles : b buisson, r rochers, c caisse,
// R gros rocher ; prisons : o bulle, g glace, h chaines, k cage.
// Les deux nombres : coups qu'il faut a un joueur moyen (mesures en
// simulation) pour les obstacles et pour les prisonniers (0 = aucun).
const modeles = <(String, List<String>, int, int)>[
  ('jardin', [
    '###...###',
    '#.......#',
    '#.......#',
    '#hbhbhbh#',
    '#b.....b#',
    '#h.....h#',
    '#b.....b#',
    '#hbhbhbh#',
    '#.......#',
    '###...###',
  ], 16, 26),
  ('croix_cages', [
    '##.....##',
    '##.....##',
    '.........',
    '...kgk...',
    '...g.g...',
    '...kgk...',
    '.........',
    '##.....##',
    '##.....##',
    '##.....##',
  ], 0, 21),
  ('bulles_v', [
    '.........',
    'o.......o',
    '.o.....o.',
    '..o...o..',
    '...o.o...',
    '....o....',
    '.........',
    '.........',
    '#.......#',
    '##.....##',
  ], 0, 10),
  ('damier_chaines', [
    '#.......#',
    '#.h.h.h.#',
    '#h.h.h.h#',
    '#.......#',
    '#.......#',
    '#.......#',
    '#h.h.h.h#',
    '#.h.h.h.#',
    '#.......#',
    '#.......#',
  ], 0, 26),
  ('anneau_glace', [
    '.........',
    '.ggggggg.',
    '.g.....g.',
    '.g.#.#.g.',
    '.g.....g.',
    '.g.#.#.g.',
    '.g.....g.',
    '.ggggggg.',
    '.........',
    '.........',
  ], 0, 28),
  ('papillon_bulles', [
    '..#...#..',
    '.ooo.ooo.',
    '.o.o.o.o.',
    '.ooo.ooo.',
    '....#....',
    '....#....',
    '.........',
    '.........',
    '#.......#',
    '##.....##',
  ], 0, 19),
  ('chateau', [
    '#.#.#.#.#',
    '.........',
    '.r.....r.',
    '.rr...rr.',
    '..ccccc..',
    '..c...c..',
    '.........',
    '.........',
    '.........',
    '.........',
  ], 9, 0),
  ('fleurs', [
    '###...###',
    '##.....##',
    '#..b.b..#',
    '#.b...b.#',
    '#..b.b..#',
    '#.......#',
    '#.......#',
    '#.b...b.#',
    '#..b.b..#',
    '#.......#',
  ], 5, 0),
  ('mine', [
    '.........',
    'RR.....RR',
    'Rr.....rR',
    'r.......r',
    '.........',
    '.........',
    '....#....',
    '...###...',
    '..#####..',
    '.........',
  ], 21, 0),
  ('diagonales', [
    '.........',
    'c.......c',
    '.c.....c.',
    '..c...c..',
    '...b.b...',
    '...b.b...',
    '..c...c..',
    '.c.....c.',
    'c.......c',
    '.........',
  ], 14, 0),
  ('escalier', [
    '####.....',
    '###......',
    '##.......',
    '#..rrr...',
    '...r.r...',
    '...rrr..#',
    '.......##',
    '......###',
    '.....####',
    '.........',
  ], 6, 0),
  ('serres', [
    '#.......#',
    '#.......#',
    '#..bbb..#',
    '#..bkb..#',
    '#..bbb..#',
    '#.......#',
    '#r.....r#',
    '#.......#',
    '##.....##',
    '###...###',
  ], 6, 0),
  ('prison_mixte', [
    '.........',
    '.k.....k.',
    '..g...g..',
    '...h.h...',
    '....o....',
    '...h.h...',
    '..g...g..',
    '.k.....k.',
    '.........',
    '.........',
  ], 0, 19),
  ('champs', [
    '##.....##',
    '#.......#',
    '.b.b.b.b.',
    'b.b.b.b.b',
    '.........',
    '.........',
    'b.b.b.b.b',
    '.b.b.b.b.',
    '#.......#',
    '##.....##',
  ], 7, 0),
];

// toutes les cases du plateau se touchent-elles ?
bool connexe(List<bool> f, int w, int h) {
  final cs = [for (var c = 0; c < w * h; c++) if (f[c]) c];
  if (cs.isEmpty) return false;
  final vu = {cs.first};
  final pile = [cs.first];
  while (pile.isNotEmpty) {
    final c = pile.removeLast();
    final x = c % w, y = c ~/ w;
    for (final d in [
      if (y > 0) c - w,
      if (y < h - 1) c + w,
      if (x > 0) c - 1,
      if (x < w - 1) c + 1
    ]) {
      if (f[d] && vu.add(d)) pile.add(d);
    }
  }
  return vu.length == cs.length;
}

// des formes sans fin : on taille le rectangle, toujours symetriquement
// (coins en marches, encoches, flancs creuses, trous, creneaux, ruisseau)
List<bool> formeLibre(Random r, int n, int w, int h, {bool murs = false}) {
  for (var essai = 0; essai < 50; essai++) {
    final f = List<bool>.filled(w * h, true);
    void ote(int x, int y) {
      if (x < 0 || y < 0 || x >= w || y >= h) return;
      f[y * w + x] = false;
      f[y * w + w - 1 - x] = false;
    }

    // les premiers niveaux : un petit plateau
    if (n <= 3) {
      for (var c = 0; c < w * h; c++) {
        if (c % w == 0 || c % w == w - 1 || c ~/ w == 0 || c ~/ w == h - 1) {
          f[c] = false;
        }
      }
    }
    final ops = 1 + r.nextInt(n <= 3 ? 1 : (n <= 10 ? 2 : 3));
    for (var o = 0; o < ops; o++) {
      var k = r.nextInt(8);
      // avec des murs d'obstacles, pas de trous sous les murs
      if (murs && (k == 4 || k == 5 || k == 7)) k = const [0, 2, 6, 1][r.nextInt(4)];
      switch (k) {
        case 0 || 1: // les coins (haut ou bas), en marches ou en bloc
          final a = 1 + r.nextInt(3), b = 1 + r.nextInt(3);
          final marches = r.nextBool();
          for (var y = 0; y < b; y++) {
            for (var x = 0; x < a; x++) {
              if (!marches || x + y < max(a, b)) ote(x, k == 0 ? y : h - 1 - y);
            }
          }
        case 2 || 3: // une encoche au milieu (haut ou bas)
          final cc = r.nextInt(2), d = 1 + r.nextInt(2);
          for (var y = 0; y < d; y++) {
            for (var x = 4 - cc; x <= 4; x++) {
              ote(x, k == 2 ? y : h - 1 - y);
            }
          }
        case 4: // les flancs creuses
          final kk = 1 + r.nextInt(2), y0 = 1 + r.nextInt(4);
          final y1 = y0 + 1 + r.nextInt(4);
          for (var y = y0; y <= min(h - 2, y1); y++) {
            for (var x = 0; x < kk; x++) {
              ote(x, y);
            }
          }
        case 5: // des trous symetriques
          for (var i = 0, nb = 1 + r.nextInt(2); i < nb; i++) {
            ote(1 + r.nextInt(3), 2 + r.nextInt(6));
          }
        case 6: // des creneaux, comme un chateau
          for (var x = 0; x < w; x += 2) {
            ote(x, 0);
          }
        default: // un ruisseau au milieu
          final y0 = 1 + r.nextInt(4), y1 = y0 + 1 + r.nextInt(4);
          for (var y = y0; y <= min(h - 2, y1); y++) {
            ote(4, y);
          }
      }
    }
    final nb = f.where((b) => b).length;
    if (nb >= (n <= 3 ? 36 : 52) && connexe(f, w, h)) return f;
  }
  return List<bool>.filled(w * h, true);
}

// un grand mur d'obstacles qui dessine une forme (le bas, les flancs,
// une pyramide, un U, une colonne, un damier, un V, un bas avec couloir).
// Dehors des buissons ou des rochers, dedans des caisses plus solides.
// Renvoie les obstacles et le motif.
(List<int>, int) mursDe(Random r, List<bool> f, int w, int h, int sorte) {
  var z = List<bool>.filled(w * h, false);
  var motif = 0;
  final cases = f.where((b) => b).length;
  for (var essai = 0; essai < 30; essai++) {
    motif = r.nextInt(8);
    final a = r.nextInt(3);
    bool dans(int x, int y) {
      final dx = (x - 4).abs();
      return switch (motif) {
        0 => y >= h - 3 - a,
        1 => dx >= 3 - min(a, 1) && y >= 2 + a,
        2 => y >= h - 5 + dx * .5 + a * .5 && y >= 4,
        3 => y >= h - 2 - a || dx >= 4,
        4 => dx <= 1 + a ~/ 2 && y >= 4,
        5 => y >= 4 && (x + y).isEven && y >= h - 4 - a,
        6 => y >= 3 + dx && y >= 4 + a ~/ 2 && y >= h - 6,
        _ => y >= h - 3 - a && dx != a,
      };
    }

    z = [for (var c = 0; c < w * h; c++) f[c] && dans(c % w, c ~/ w)];
    final nz = z.where((b) => b).length;
    if (nz >= 10 && nz <= min(48, cases ~/ 2) && cases - nz >= 36) break;
  }
  final theme = r.nextInt(2); // buissons ou rochers
  final obst = List<int>.filled(w * h, 0);
  for (var c = 0; c < w * h; c++) {
    if (!z[c]) continue;
    final x = c % w, y = c ~/ w;
    final bord = [
      if (y > 0) c - w,
      if (y < h - 1) c + w,
      if (x > 0) c - 1,
      if (x < w - 1) c + 1
    ].any((d) => f[d] && !z[d]);
    obst[c] = (sorte >= 2 && !bord ? caisse : theme) + 1;
  }
  return (obst, motif);
}

NiveauA fabriquerA(int n) {
  const w = 9, h = 10;
  final r = Random(n * 7919 + 31);
  final sorte = sorteA(n);
  final objectif = n <= 2
      ? Objectif.animaux
      : n == 3
          ? Objectif.prisonniers
          : n == 4
              ? Objectif.obstacles
              : Objectif.values[(n + r.nextInt(3)) % 3];
  // nombre de couleurs : 5 = facile, 7 = dur
  final nc = n <= 4
      ? 5
      : objectif == Objectif.animaux
          ? (sorte >= 2 && n >= 10 ? 7 : 6)
          : (n <= 8 ? 5 : 6);
  // 7 familles de couleurs bien differentes
  final familles = [
    [0], [1], [2], [4, 8], [5], [7], [3, 6] //
  ]..shuffle(r);
  final couleurs = [
    for (final f in familles.take(nc)) f[r.nextInt(f.length)]
  ];
  // un plateau dessine (une fois sur deux a partir du niveau 9)
  (String, List<String>, int, int)? modele;
  if (n >= 9 && objectif != Objectif.animaux && r.nextInt(4) == 0) {
    final ok = [
      for (final m in modeles)
        if ((objectif == Objectif.obstacles ? m.$3 : m.$4) > 0) m
    ];
    modele = ok[r.nextInt(ok.length)];
  } else if (n >= 9 && r.nextInt(6) == 0) {
    // seulement sa forme, pour liberer des animaux
    final m = modeles[r.nextInt(modeles.length)];
    modele = (m.$1, m.$2, 0, 0);
  }
  final lignes = modele?.$2;
  final forme = lignes != null
      ? [for (final l in lignes) for (var i = 0; i < w; i++) l[i] != '#']
      : r.nextInt(5) == 0 && n > 3
          ? formeDe(r.nextInt(14), w, h)
          : formeLibre(r, n, w, h,
              murs: objectif == Objectif.obstacles);
  final part = forme.where((b) => b).length / 90;
  // vitesse d'un joueur moyen (mesuree en simulation)
  final ppc = const {5: 1971, 6: 1284, 7: 898}[nc]! * part; // points / coup
  final apc = const {5: 9.15, 6: 5.25, 7: 3.4}[nc]! * part; // d'une couleur
  // la part de cette vitesse qu'il faut atteindre
  const exigence = [.5, .6, .62, .7, .85];
  const exigenceDur = [.5, .6, .65, .75, .95];
  final k = exigence[sorte], kd = exigenceDur[sorte];
  final obst = List<int>.filled(w * h, 0);
  final prisons = List<int>.filled(w * h, 0);
  var coups = 20, quantite = 0;
  var cibles = <int>[];
  final m = modele;
  if (m != null && (m.$3 > 0 || m.$4 > 0)) {
    // le plateau dessine : ses obstacles, ses prisonniers, ses coups mesures
    const lettresObst = 'brcR', lettresPris = 'oghk';
    for (var c = 0; c < w * h; c++) {
      final ch = m.$2[c ~/ w][c % w];
      obst[c] = lettresObst.indexOf(ch) + 1;
      prisons[c] = lettresPris.indexOf(ch) + 1;
    }
    const kt = [.55, .65, .75, .85, .95];
    final besoin = objectif == Objectif.obstacles ? m.$3 : m.$4;
    coups = (besoin / kt[sorte]).ceil().clamp(10, 45);
    quantite = (objectif == Objectif.obstacles ? obst : prisons)
        .where((x) => x > 0)
        .length;
  } else {
  switch (objectif) {
    case Objectif.animaux:
      // liberer tant d'animaux de telle couleur
      final copie = List<int>.of(couleurs)..shuffle(r);
      cibles = copie.take(n < 8 || sorte <= 1 ? 1 : (sorte <= 3 ? 2 : 3)).toList();
      // plusieurs couleurs a la fois : un peu plus de temps
      final ka = k * const [1.0, .85, .8][cibles.length - 1];
      final essai = 14 + r.nextInt(7);
      quantite = ((apc * essai * ka / 5).round() * 5).clamp(10, 45);
      coups = (quantite / (apc * ka)).ceil().clamp(8, 30);
      // quelques obstacles pour decorer, plus tard dans l'aventure
      if (n >= 12) {
        for (final c in placer(r, forme, w, h, 2 + sorte)) {
          obst[c] = 1 + r.nextInt(2);
        }
      }
    case Objectif.prisonniers:
      const nombre = [6, 9, 12, 15, 18];
      final voulu = nombre[sorte] + r.nextInt(3);
      final sortes = sorte <= 1 ? const [bulle, glace] : const [bulle, glace, chaines, cage];
      for (final c in placer(r, forme, w, h, voulu)) {
        prisons[c] = sortes[r.nextInt(sortes.length)];
      }
      final pv = prisons.fold<int>(0, (a, b) => a + viePrisons[b]);
      final besoin = (nc <= 5 ? 7 + .3 * pv : 8 + .6 * pv) * 1.3;
      coups = (besoin / kd).ceil().clamp(10, 40);
      quantite = prisons.where((x) => x > 0).length;
    case Objectif.obstacles when r.nextInt(4) != 0:
      // un grand mur a casser (mesure : 4 coups + 1/2 coup par couche)
      final (o, motif) = mursDe(r, forme, w, h, sorte);
      obst.setAll(0, o);
      final pv = obst.fold<int>(0, (a, b) => a + (b > 0 ? vieObstacles[b - 1] : 0));
      final besoin =
          (4 + .5 * pv) * (motif == 6 ? 1.15 : 1) * (nc <= 5 ? .75 : 1);
      coups = (besoin / kd).ceil().clamp(12, 45);
      quantite = obst.where((x) => x > 0).length;
    case Objectif.obstacles:
      const nombre = [6, 9, 12, 15, 18];
      final voulu = nombre[sorte] + r.nextInt(3);
      final sortes = sorte <= 1
          ? const [1, 2]
          : sorte == 2
              ? const [1, 2, 3]
              : const [1, 2, 3, 4];
      for (final c in placer(r, forme, w, h, voulu, lignesMax: h - 2)) {
        obst[c] = sortes[r.nextInt(sortes.length)];
      }
      final pv = obst.fold<int>(0, (a, b) => a + (b > 0 ? vieObstacles[b - 1] : 0));
      final besoin = nc <= 5 ? 4 + .14 * pv : 4 + .3 * pv;
      coups = (besoin / kd).ceil().clamp(10, 40);
      quantite = obst.where((x) => x > 0).length;
  }
  }
  final base = ppc * coups;
  final etoiles = [0, (base * .55).round(), (base * .8).round()];
  final bonusCoup = max(100, (ppc * .5 / 10).round() * 10);
  return NiveauA(n, sorte, coups, w, h, couleurs, forme, obst, prisons,
      objectif, cibles, quantite, etoiles, bonusCoup);
}
