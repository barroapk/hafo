// Skyhowl Aventure : l'ecran de jeu (plateau, animations, objectifs, bonus).
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart' show niveauActuel, difficile, tresDifficile;
import 'match.dart';

final imagesAventure = [
  'b_loup',
  for (final n in nomsAnimaux) 'b_$n',
  'f_ferme', 'f_verger', 'f_soir', 'o_glace', 'o_bulle', 'o_chaines', 'o_cage',
  'o_buisson', 'o_rochers', 'o_caisse', 'o_rocher', 's_avion',
  's_montgolfiere', 's_parachute', 'u_coeur', 'u_etoile', 'u_piece',
  'm_joie', 'm_pense', 'm_triste', 'm_surpris',
];

String imageAnimal(Piece q) {
  if (q.estObstacle) return nomsObstacles[q.type];
  return q.special == loup ? 'b_loup' : 'b_${nomsAnimaux[q.type]}';
}

// les bonus, payes en pattes d'or
enum Bonus { annuler, parachute, avion, arcenciel }

const prixBonus = [1, 1, 2, 3];
const imagesBonus = ['u_annuler', 'u_parachute', 'u_avion', 'u_arcenciel'];
const nomsBonus = ['Annuler', 'Parachute', 'Avion', 'Arc-en-ciel'];
const aideBonus = [
  'Annule ton dernier coup.',
  'Touche un animal ou un obstacle : le parachute vient le chercher.',
  'Touche une ligne : l\'avion emporte tous ses animaux.',
  'Touche un animal : toute sa couleur s\'envole.',
];
// combien de combinaisons pour gagner une patte d'or
const combinaisonsParPatte = 15;

// un mouvement d'animal, en cases (x, y)
class Glisse {
  final Offset de, a;
  final double debut, duree;
  final bool chute;
  Glisse(this.de, this.a, this.debut, this.duree, this.chute);
}

// un animal libere qui s'envole (vers l'objectif s'il est recherche),
// ou un obstacle qui se brise
class Partant {
  final Piece q;
  final Offset o;
  final double debut;
  final Offset? but;
  final double derive;
  Partant(this.q, this.o, this.debut, this.but, this.derive);
}

// le parachute vient chercher un animal
class Parachutage {
  final Offset o;
  final Piece q;
  final double debut;
  Parachutage(this.o, this.q, this.debut);
}

class Etincelle {
  Offset p, v;
  double vie, angle;
  final double duree, taille;
  final Color c;
  final int forme; // 0 rond, 1 etoile, 2 eclat (bois, feuille, maillon)
  Etincelle(this.p, this.v, this.duree, this.taille, this.c, this.forme)
      : vie = duree,
        angle = 0;
}

class Bulle {
  final Offset p;
  final String texte;
  final double debut, taille;
  final Color c;
  Bulle(this.p, this.texte, this.debut, this.taille, this.c);
}

class Rayon {
  final int sorte;
  final Offset o;
  final List<Offset> cibles;
  final double debut;
  final Color c;
  Rayon(this.sorte, this.o, this.cibles, this.debut, this.c);
}

class Libere {
  final int type;
  final Offset de;
  final double debut;
  Libere(this.type, this.de, this.debut);
}

class Aventure extends StatefulWidget {
  const Aventure({super.key});
  @override
  State<Aventure> createState() => _AventureState();
}

class _AventureState extends State<Aventure>
    with SingleTickerProviderStateMixin {
  late NiveauA niv;
  late Grille g;
  late int coups;
  Grille? avant;
  int coupsAvant = 0;
  var pret = false, occupe = false, fini = false, secours = false;
  var alerteCoups = false;
  int? choisi, depart;
  Offset? debutDoigt;
  Bonus? bonusActif;
  double t = 0, dernierCoup = 0, tSecousse = 0;
  (int, int)? indice;
  int manche = 0, pattesVues = 0;
  // la mascotte : image, phrase, moment
  (String, String, double)? reaction;
  final mouv = <int, Glisse>{};
  final apparus = <int, double>{};
  final atterris = <int, double>{};
  final abimes = <int, double>{};
  final sauts = <int, double>{}; // un animal qui saute de joie
  final joies = <int, double>{}; // un voisin content qui sautille
  final anneaux = <(Offset, double, Color)>[]; // le "pop" d'un depart
  var tire = Offset.zero; // l'animal suit le doigt avant l'echange
  final partants = <Partant>[];
  final parachutes = <Parachutage>[];
  final etincelles = <Etincelle>[];
  final bulles = <Bulle>[];
  final rayons = <Rayon>[];
  final liberes = <Libere>[];
  final hasard = Random();
  final vue = ValueNotifier<int>(0);
  late final Ticker horloge;
  // le plateau a l'ecran
  double ox = 0, oy = 0, c = 40;
  // les bords du plateau dessine (en cases)
  int bx0 = 0, by0 = 0, bx1 = 8, by1 = 9;
  Size ecran = Size.zero;

  @override
  void initState() {
    super.initState();
    charger();
    horloge = createTicker(tic)..start();
    chargerArt(imagesAventure).then((_) {
      if (!mounted) return;
      setState(() => pret = true);
      presenter();
    });
  }

  @override
  void dispose() {
    horloge.dispose();
    vue.dispose();
    super.dispose();
  }

  void charger() {
    manche++;
    niv = fabriquerA(niveauActuel);
    g = Grille(niv.w, niv.h, niv.forme, niv.couleurs,
        niveauActuel * 131 + manche * 7, niv.obst, niv.prisons);
    coups = niv.coups;
    avant = null;
    pattesVues = 0;
    occupe = false;
    fini = false;
    secours = false;
    alerteCoups = false;
    choisi = null;
    bonusActif = null;
    indice = null;
    reaction = null;
    for (final l in [mouv, apparus, atterris, abimes, sauts, joies]) {
      l.clear();
    }
    anneaux.clear();
    tire = Offset.zero;
    depart = null;
    partants.clear();
    parachutes.clear();
    etincelles.clear();
    bulles.clear();
    rayons.clear();
    liberes.clear();
    dernierCoup = t;
    // tout le plateau tombe du ciel au debut
    for (var i = 0; i < niv.w * niv.h; i++) {
      final q = g.p[i];
      if (q == null) continue;
      final x = (i % niv.w).toDouble(), y = (i ~/ niv.w).toDouble();
      mouv[q.id] = Glisse(Offset(x, y - niv.h - 1), Offset(x, y),
          t + x * .03 + (niv.h - y) * .02, .45, true);
    }
  }

  // ---------- le temps ----------
  void tic(Duration d) {
    final maintenant = d.inMicroseconds / 1e6;
    final dt = min(.05, maintenant - t);
    t = maintenant;
    for (final e in etincelles) {
      e.vie -= dt;
      e.p += e.v * dt;
      e.angle += dt * 9;
      e.v = e.v * (1 - 1.8 * dt) +
          Offset(0, e.forme == 0 ? 60 * dt : (e.forme == 3 ? -140 * dt : 380 * dt));
    }
    etincelles.removeWhere((e) => e.vie <= 0);
    partants.removeWhere((p) => t - p.debut > (p.q.estObstacle ? .35 : .9));
    parachutes.removeWhere((p) => t - p.debut > 1.3);
    bulles.removeWhere((b) => t - b.debut > 1.1);
    rayons.removeWhere((r) => t - r.debut > .5);
    liberes.removeWhere((l) => t - l.debut > 1.0);
    anneaux.removeWhere((a) => t - a.$2 > .35);
    joies.removeWhere((_, v) => t - v > .6);
    mouv.removeWhere((_, m) => t >= m.debut + m.duree);
    tSecousse = max(0.0, tSecousse - dt);
    // une idee si le joueur hesite
    if (pret && !occupe && !fini && t - dernierCoup > 6 && indice == null) {
      indice = g.trouverCoup();
      if (indice != null) reagir('m_pense', 'Essaie ici !');
    }
    vue.value++;
  }

  Future<void> pause(double s) =>
      Future.delayed(Duration(milliseconds: (s * 1000).round()));

  void reagir(String image, String texte) => reaction = (image, texte, t);

  // ---------- reperes ----------
  Offset caseG(int i) =>
      Offset((i % niv.w).toDouble(), (i ~/ niv.w).toDouble());
  Offset versEcran(Offset p) =>
      Offset(ox + (p.dx + .5) * c, oy + (p.dy + .5) * c);
  Offset centre(int i) => versEcran(caseG(i));
  int? caseSous(Offset o) {
    final x = ((o.dx - ox) / c).floor(), y = ((o.dy - oy) / c).floor();
    if (x < 0 || y < 0 || x >= niv.w || y >= niv.h) return null;
    final i = y * niv.w + x;
    return niv.forme[i] ? i : null;
  }

  void glisser(Piece q, Offset de, Offset a, double duree,
      {bool chute = false}) {
    mouv[q.id] = Glisse(de, a, t, duree, chute);
  }

  // ---------- un coup ----------
  Future<void> jouer(int a, int b, [Offset elan = Offset.zero]) async {
    if (occupe || fini) return;
    final qa = g.p[a], qb = g.p[b];
    if (qa == null || qb == null) return;
    occupe = true;
    choisi = null;
    indice = null;
    dernierCoup = t;
    if (!g.valide(a, b)) {
      // aller-retour : ca ne marche pas (ou il est enchaine)
      HapticFeedback.selectionClick();
      if (!qa.libre) {
        abimes[qa.id] = t;
      } else {
        glisser(qa, caseG(a) + elan, caseG(b), .13);
        glisser(qb, caseG(b), caseG(a), .13);
        await pause(.14);
        glisser(qa, caseG(b), caseG(a), .16);
        glisser(qb, caseG(a), caseG(b), .16);
      }
      await pause(.17);
      occupe = false;
      return;
    }
    HapticFeedback.lightImpact();
    avant = g.copie();
    coupsAvant = coups;
    setState(() => coups--);
    glisser(qa, caseG(a) + elan, caseG(b), .16);
    glisser(qb, caseG(b), caseG(a), .16);
    await pause(.17);
    final combo = g.estCombo(a, b);
    g.echanger(a, b);
    Effacement? e;
    if (combo) {
      e = g.combo(a, b);
      tSecousse = .25;
      reagir('m_surpris', 'Quel combo !');
    } else if (qa.estSpecial || qb.estSpecial) {
      // le bonus deplace part ; le Loup choisit la couleur de son voisin
      final ici = qa.estSpecial ? b : a, autre = qa.estSpecial ? qb : qa;
      e = g.activer(ici, autre.estAnimal ? autre.type : null);
    } else {
      e = g.etape(1, [a, b]);
    }
    await cascade(e);
    occupe = false;
    dernierCoup = t;
    if (!fini && coups == 5 && !alerteCoups) {
      alerteCoups = true;
      reagir('m_pense', 'Plus que 5 coups !');
    }
    verifierFin();
  }

  // les effacements en chaine, puis le melange s'il n'y a plus de coup
  // toucher un bonus du plateau le fait partir (cela coute un coup)
  Future<void> activer(int i) async {
    if (occupe || fini) return;
    occupe = true;
    choisi = null;
    indice = null;
    HapticFeedback.mediumImpact();
    avant = g.copie();
    coupsAvant = coups;
    setState(() => coups--);
    await cascade(g.activer(i));
    occupe = false;
    dernierCoup = t;
    verifierFin();
  }

  Future<void> cascade(Effacement? e) async {
    var chaine = 1;
    try {
      while (e != null) {
        await montrer(e);
        final ch = g.tomber();
        await faireTomber(ch);
        chaine++;
        e = g.etape(chaine);
      }
    } catch (err) {
      debugPrint('cascade : $err');
      try {
        await faireTomber(g.tomber());
      } catch (_) {}
    }
    if (chaine >= 3) feliciter(chaine);
    if (!fini && g.trouverCoup() == null) {
      bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c / 2),
          'Mélange !', t, 34, const Color(0xFF7FD6FF)));
      await pause(.4);
      g.melanger();
      for (var i = 0; i < niv.w * niv.h; i++) {
        final q = g.p[i];
        if (q != null) apparus[q.id] = t;
      }
      await pause(.3);
    }
    if (mounted) setState(() {});
  }

  void feliciter(int chaine) {
    const mots = [
      'Bien !', 'Super !', 'Génial !', 'Incroyable !', 'Hurlement !!'
    ];
    final mot = mots[min(chaine - 3, mots.length - 1)];
    bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c * .45), mot, t,
        44, const Color(0xFFFFE14A)));
    if (chaine >= 4) reagir('m_joie', mot);
    HapticFeedback.mediumImpact();
  }

  Color couleurDe(Piece q) {
    if (q.estObstacle) {
      return const [
        Color(0xFF6BD13A), Color(0xFFA9AFBD), Color(0xFFC98A3E), Color(0xFF8E95A6)
      ][q.type];
    }
    return q.special == loup ? Colors.white : Color(couleursAnimaux[q.type]);
  }

  void eclats(Offset o, int n, Color col, int forme, double force) {
    for (var k = 0; k < n; k++) {
      final a = hasard.nextDouble() * pi * 2;
      final v = force * (.5 + hasard.nextDouble());
      etincelles.add(Etincelle(o, Offset(cos(a), sin(a) - .6) * v,
          .45 + hasard.nextDouble() * .35,
          c * (.07 + hasard.nextDouble() * .08), col, forme));
    }
  }

  Future<void> montrer(Effacement e) async {
    var somme = Offset.zero;
    for (final (i, q) in e.partis) {
      final o = centre(i);
      somme += o;
      // un animal recherche vole vers l'objectif, les autres vers le ciel
      final vise = niv.objectif == Objectif.animaux &&
          q.estAnimal &&
          niv.cibles.contains(q.type);
      partants.add(Partant(q, o, t + hasard.nextDouble() * .08,
          vise ? Offset(ecran.width * .46, 60) : null,
          (hasard.nextDouble() - .5) * 2));
      anneaux.add((o, t, couleurDe(q)));
      eclats(o, 3, couleurDe(q), 0, 150);
      if (hasard.nextDouble() < .3) eclats(o, 1, Colors.white, 1, 110);
      if (hasard.nextDouble() < .25) eclats(o, 1, Colors.white, 3, 90);
    }
    // les voisins sont contents pour leurs amis : ils sautillent
    final vides = {for (final (i, _) in e.partis) i};
    for (final i in vides) {
      final x = i % niv.w;
      for (final d in [
        i - niv.w,
        i + niv.w,
        if (x > 0) i - 1,
        if (x < niv.w - 1) i + 1
      ]) {
        if (d < 0 || d >= niv.w * niv.h || vides.contains(d)) continue;
        final q = g.p[d];
        if (q != null && q.estAnimal && q.libre) {
          joies[q.id] = t + hasard.nextDouble() * .12;
        }
      }
    }
    for (final (i, sp, cibles) in e.effets) {
      final col = sp == loup ? Colors.white : const Color(0xFFFFF4C2);
      rayons.add(Rayon(
          sp, centre(i), [for (final d in cibles) centre(d)], t, col));
      if (sp == bombe || sp == loup) tSecousse = .2;
    }
    for (final (_, q) in e.crees) {
      apparus[q.id] = t;
    }
    for (final i in e.prisonsAbimees) {
      final q = g.p[i];
      if (q != null) abimes[q.id] = t;
      eclats(centre(i), 4, const Color(0xFFC98A3E), 2, 150);
    }
    for (final (i, ancienne) in e.liberes) {
      // la prison se brise, l'animal saute de joie
      final o = centre(i);
      final col = switch (ancienne.prison) {
        bulle => const Color(0xFFE6F6FF),
        glace => const Color(0xFFCFF3FF),
        chaines => const Color(0xFFFFC21A),
        _ => const Color(0xFFC98A3E),
      };
      eclats(o, 9, col, 2, 200);
      eclats(o, 2, Colors.pinkAccent, 3, 120);
      final q = g.p[i];
      if (q != null) sauts[q.id] = t;
    }
    for (final i in e.abimes) {
      final q = g.p[i];
      if (q != null) abimes[q.id] = t;
      eclats(centre(i), 4, const Color(0xFFC98A3E), 2, 150);
    }
    for (final (i, q) in e.casses) {
      final o = centre(i);
      if (q.estObstacle) {
        partants.add(Partant(q, o, t, null, 0));
        eclats(o, 9, couleurDe(q), 2, 200);
      } else {
        // la chaine se brise
        eclats(o, 8, const Color(0xFFFFC21A), 2, 190);
      }
    }
    if (e.liberes.isNotEmpty && niv.objectif == Objectif.prisonniers) {
      reagir('m_joie', e.liberes.length > 1 ? 'Ils sont libres !' : 'Libéré !');
    }
    if (e.partis.isNotEmpty && e.points > 0) {
      bulles.add(Bulle(somme / e.partis.length.toDouble(), '+${e.points}', t,
          20 + min(14, e.chaine * 3).toDouble(), Colors.white));
    }
    if (e.crees.any((x) => x.$2.special == loup)) {
      bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c * .3),
          'Loup Blanc !', t, 40, Colors.white));
      reagir('m_surpris', 'Waouh, un Loup Blanc !');
    }
    // la jauge des combinaisons donne des pattes d'or
    final gagnees = g.combinaisons ~/ combinaisonsParPatte;
    if (gagnees > pattesVues) {
      pattes += gagnees - pattesVues;
      pattesVues = gagnees;
      sauver();
      bulles.add(Bulle(Offset(ecran.width - 60, ecran.height - 120),
          '+1 patte d\'or', t, 24, const Color(0xFFFFD54A)));
      HapticFeedback.mediumImpact();
    }
    if (mounted) setState(() {});
    await pause(.27);
  }

  Future<void> faireTomber(Chute ch) async {
    var fin = 0.0;
    for (final (q, ligne, i) in ch.mouvements) {
      final a = caseG(i);
      final de = Offset(a.dx, ligne.toDouble());
      final d = (a.dy - de.dy).abs();
      final retard = (niv.h - 1 - a.dy) * .012;
      final duree = .1 + .1 * sqrt(d);
      mouv[q.id] = Glisse(de, a, t + retard, duree, true);
      atterris[q.id] = t + retard + duree;
      fin = max(fin, retard + duree);
    }
    await pause(fin + .02);
  }

  // ---------- les bonus ----------
  void choisirBonus(Bonus b) {
    if (occupe || fini) return;
    final prix = prixBonus[b.index];
    if (pattes < prix) {
      montrerPattes();
      return;
    }
    HapticFeedback.selectionClick();
    if (b == Bonus.annuler) {
      final av = avant;
      if (av == null) {
        reagir('m_pense', 'Rien à annuler !');
        return;
      }
      setState(() {
        pattes -= prix;
        g = av;
        coups = coupsAvant;
        avant = null;
        mouv.clear();
        for (final q in g.p) {
          if (q != null) apparus[q.id] = t;
        }
      });
      sauver();
      reagir('m_joie', 'On recommence ce coup !');
      return;
    }
    setState(() => bonusActif = bonusActif == b ? null : b);
  }

  Future<void> utiliserBonus(Bonus b, int i) async {
    final q = g.p[i];
    if (q == null || occupe || fini) return;
    final prix = prixBonus[b.index];
    if (pattes < prix) return;
    occupe = true;
    avant = null;
    setState(() {
      pattes -= prix;
      bonusActif = null;
    });
    sauver();
    HapticFeedback.heavyImpact();
    tSecousse = .22;
    final y = i ~/ niv.w;
    switch (b) {
      case Bonus.parachute:
        // le parachute descend, attrape et remonte
        parachutes.add(Parachutage(centre(i), q, t));
        await pause(.45);
        if (q.estObstacle) q.vie = 1;
        if (q.prison != sansPrison) {
          // le prisonnier est emporte avec sa prison
          q.prison = sansPrison;
          q.pv = 0;
          g.libres++;
        }
        final e = g.effacer([i], const {}, 1);
        // il est parti avec le parachute, pas en s'envolant
        e.partis.removeWhere((x) => x.$2.id == q.id);
        e.casses.removeWhere((x) => x.$2.id == q.id);
        await cascade(e);
      case Bonus.avion:
        rayons.add(Rayon(rayeH, centre(i), const [], t, Colors.white));
        await cascade(g.effacer(
            [for (var k = 0; k < niv.w; k++) y * niv.w + k], const {}, 1));
      case Bonus.arcenciel:
        if (!q.estAnimal) {
          await cascade(g.effacer([i], const {}, 1));
        } else {
          final cibles = [
            for (var k = 0; k < niv.w * niv.h; k++)
              if (g.typ(k) == q.type) k
          ];
          rayons.add(Rayon(loup, centre(i),
              [for (final d in cibles) centre(d)], t, Colors.white));
          await cascade(g.effacer(cibles, const {}, 1));
        }
      case Bonus.annuler:
        break;
    }
    occupe = false;
    dernierCoup = t;
    verifierFin();
  }

  // ---------- objectifs et fin ----------
  bool objectifAtteint() => switch (niv.objectif) {
        Objectif.animaux =>
          niv.cibles.every((k) => g.collecte[k] >= niv.quantite),
        Objectif.prisonniers => g.prisonniersRestants == 0,
        Objectif.obstacles => g.obstaclesRestants == 0,
      };

  int etoilesGagnees() {
    if (g.score >= niv.etoiles[2]) return 3;
    if (g.score >= niv.etoiles[1]) return 2;
    return 1;
  }

  void verifierFin() {
    if (fini) return;
    if (objectifAtteint()) {
      victoire();
    } else if (coups <= 0) {
      defaite();
    }
  }

  Future<void> victoire() async {
    fini = true;
    final m = manche;
    HapticFeedback.mediumImpact();
    bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c * .4), 'Bravo !',
        t, 52, const Color(0xFFFFE14A)));
    reagir('m_joie', 'On a réussi !');
    await pause(1.0);
    // la fete finale : chaque coup restant devient un avion qui decolle
    var n = 0;
    while (coups > 0 && mounted && m == manche) {
      setState(() => coups--);
      if (n < 12) {
        final libres = [
          for (var i = 0; i < niv.w * niv.h; i++)
            if (g.p[i] != null && g.p[i]!.estAnimal && g.p[i]!.libre) i
        ];
        if (libres.isNotEmpty) {
          final i = libres[hasard.nextInt(libres.length)];
          g.p[i]!.special = hasard.nextBool() ? rayeH : rayeV;
          apparus[g.p[i]!.id] = t;
          await pause(.15);
          await cascade(g.activer(i));
        }
      } else {
        await pause(.05);
      }
      g.score += niv.bonusCoup;
      n++;
    }
    if (!mounted || m != manche) return;
    final etoiles = etoilesGagnees();
    // la recompense : des pattes d'or la premiere fois, selon les etoiles
    final dejaFait = etoilesDe(niveauActuel) > 0;
    final cadeau = dejaFait ? 0 : etoiles;
    pattes += cadeau;
    noterEtoiles(niveauActuel, etoiles);
    await pause(.4);
    if (!mounted) return;
    await fenetre(
      'Niveau réussi !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var k = 0; k < 3; k++)
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 500 + k * 350),
                curve: Curves.elasticOut,
                builder: (_, v, enfant) =>
                    Transform.scale(scale: k < etoiles ? v : 1, child: enfant),
                child: Opacity(
                  opacity: k < etoiles ? 1 : .25,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: k == 1 ? 14 : 0),
                    child: Image.asset('${dossier}u_etoile.webp',
                        width: k == 1 ? 72 : 56),
                  ),
                ),
              ),
          ],
        ),
        Text('${g.score} points', style: styleBrun(24)),
        if (g.libres > 0)
          Text('${g.libres} prisonniers libérés', style: styleBrun(14)),
        if (cadeau > 0) ...[
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('${dossier}u_coffre_ouvert.webp', height: 64),
            const SizedBox(width: 6),
            Text('+$cadeau', style: styleBrun(26)),
            Image.asset('${dossier}u_piece.webp', height: 30),
          ]),
        ],
      ]),
      [('u_btn_vert', 'Niveau suivant', null)],
    );
    if (!mounted) return;
    setState(() {
      niveauActuel++;
      sauver();
      charger();
    });
    presenter();
  }

  Future<void> defaite() async {
    fini = true;
    final m = manche;
    reagir('m_triste', 'Oh non…');
    await pause(1.0);
    if (!mounted || m != manche) return;
    final choix = await fenetre(
      'Plus de coups !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('${dossier}m_triste.webp', height: 110),
        const SizedBox(height: 4),
        Text(texteObjectif(),
            textAlign: TextAlign.center, style: styleBrun(15)),
      ]),
      [
        if (!secours && pattes >= 3) ('u_btn_vert', '+5 coups (3)', 'u_piece'),
        ('u_btn_orange', 'Réessayer', null),
      ],
    );
    if (!mounted || m != manche) return;
    final plus = !secours && pattes >= 3 && choix == 0;
    setState(() {
      if (plus) {
        pattes -= 3;
        sauver();
        secours = true;
        coups += 5;
        fini = false;
      } else {
        charger();
      }
    });
    if (plus) {
      reagir('m_joie', 'Encore 5 coups !');
    } else {
      presenter();
    }
  }

  String texteObjectif() => switch (niv.objectif) {
        Objectif.animaux =>
          'Libère ${niv.quantite} ${niv.cibles.map((k) => nomsPluriel[k]).join(', ')} en ${niv.coups} coups.',
        Objectif.prisonniers =>
          'Libère les ${niv.quantite} animaux prisonniers (bulles, glace, chaînes, cages) en ${niv.coups} coups.',
        Objectif.obstacles =>
          'Dégage les ${niv.quantite} obstacles en ${niv.coups} coups : aligne des animaux juste à côté.',
      };

  Future<void> presenter() async {
    if (!mounted) return;
    final m = manche;
    await pause(.7);
    if (!mounted || m != manche) return;
    final images = switch (niv.objectif) {
      Objectif.animaux => [for (final k in niv.cibles) 'b_${nomsAnimaux[k]}'],
      Objectif.prisonniers => {
          for (var c = 0; c < niv.w * niv.h; c++)
            if (niv.prisons[c] > 0) nomsPrisons[niv.prisons[c]]
        }.toList(),
      Objectif.obstacles => {
          for (var c = 0; c < niv.w * niv.h; c++)
            if (niv.obst[c] > 0) nomsObstacles[niv.obst[c] - 1]
        }.toList(),
    };
    await fenetre(
      'Niveau $niveauActuel',
      Column(mainAxisSize: MainAxisSize.min, children: [
        if (niv.sorte >= difficile)
          Text(niv.sorte == tresDifficile ? 'TRÈS DIFFICILE' : 'DIFFICILE',
              style: const TextStyle(
                  color: Color(0xFFE53935),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5)),
        const SizedBox(height: 4),
        Wrap(spacing: 8, children: [
          for (final im in images) Image.asset('$dossier$im.webp', height: 64),
        ]),
        const SizedBox(height: 8),
        Text(texteObjectif(),
            textAlign: TextAlign.center, style: styleBrun(16)),
      ]),
      [('u_btn_vert', 'Jouer !', null)],
    );
    dernierCoup = t;
    reagir('m_joie', 'À toi de jouer !');
  }

  void montrerPattes() {
    fenetre(
      'Pattes d\'or',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('${dossier}u_coffre.webp', height: 90),
        const SizedBox(height: 6),
        Text('Tu as $pattes pattes d\'or.', style: styleBrun(18)),
        const SizedBox(height: 6),
        Text(
            'Chaque combinaison (avion, montgolfière, Loup Blanc, combo, cascade) remplit la jauge. '
            '$combinaisonsParPatte combinaisons = 1 patte d\'or. '
            'Chaque niveau réussi pour la première fois en donne aussi.',
            textAlign: TextAlign.center,
            style: styleBrun(14)),
        const SizedBox(height: 8),
        for (final b in Bonus.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Image.asset('$dossier${imagesBonus[b.index]}.webp', width: 34),
              const SizedBox(width: 6),
              Expanded(
                  child: Text('${aideBonus[b.index]} (${prixBonus[b.index]})',
                      style: styleBrun(12))),
            ]),
          ),
      ]),
      [('u_btn_vert', 'Compris', null)],
    );
  }

  // ---------- les fenetres en bois et parchemin ----------
  TextStyle styleBrun(double taille) => TextStyle(
      fontSize: taille,
      fontWeight: FontWeight.w900,
      color: const Color(0xFF6B3410));

  Widget texteContour(String texte, double taille,
          {Color couleur = Colors.white}) =>
      Stack(children: [
        Text(texte,
            style: TextStyle(
                fontSize: taille,
                fontWeight: FontWeight.w900,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = taille * .18
                  ..strokeJoin = StrokeJoin.round
                  ..color = const Color(0xFF5A2A0C))),
        Text(texte,
            style: TextStyle(
                fontSize: taille,
                fontWeight: FontWeight.w900,
                color: couleur)),
      ]);

  Widget boutonPilule(String image, String texte, String? icone, VoidCallback action) =>
      GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          action();
        },
        child: SizedBox(
          width: 210,
          height: 66,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
                child: Image.asset('$dossier$image.webp', fit: BoxFit.fill)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              texteContour(texte, 21),
              if (icone != null) ...[
                const SizedBox(width: 4),
                Image.asset('$dossier$icone.webp', height: 26),
              ],
            ]),
          ]),
        ),
      );

  // une fenetre : parchemin, ruban rouge pour le titre, gros boutons.
  // Renvoie le numero du bouton touche.
  Future<int?> fenetre(String titre, Widget corps,
      List<(String, String, String?)> boutons) {
    return showGeneralDialog<int>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0x99101A40),
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (ctx, _, __) => Center(
        child: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: min(MediaQuery.of(ctx).size.width - 24, 380),
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                  top: 30,
                  child: Image.asset('${dossier}u_parchemin.webp',
                      fit: BoxFit.fill)),
              Padding(
                padding: const EdgeInsets.fromLTRB(34, 96, 34, 40),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  corps,
                  const SizedBox(height: 14),
                  for (var k = 0; k < boutons.length; k++)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: boutonPilule(boutons[k].$1, boutons[k].$2,
                          boutons[k].$3, () => Navigator.pop(ctx, k)),
                    ),
                ]),
              ),
              Positioned(
                top: 0,
                left: 6,
                right: 6,
                height: 100,
                child: Stack(alignment: const Alignment(0, -.25), children: [
                  Positioned.fill(
                      child: Image.asset('${dossier}u_ruban.webp',
                          fit: BoxFit.contain)),
                  FittedBox(child: texteContour(titre, 24)),
                ]),
              ),
            ]),
          ),
        ),
      ),
      transitionBuilder: (ctx, a, _, enfant) => Transform.scale(
          scale: Curves.easeOutBack.transform(a.value), child: enfant),
    );
  }

  // ---------- le doigt ----------
  void toucher(Offset o) {
    if (occupe || fini) return;
    final i = caseSous(o);
    if (i == null) {
      setState(() => choisi = null);
      return;
    }
    final b = bonusActif;
    if (b != null) {
      utiliserBonus(b, i);
      return;
    }
    final ch = choisi;
    final q = g.p[i];
    if (ch != null && g.voisines(ch, i)) {
      jouer(ch, i);
    } else if (q != null && q.estSpecial && q.libre) {
      activer(i);
    } else {
      setState(() => choisi = ch == i ? null : i);
      HapticFeedback.selectionClick();
    }
  }

  void glisserDoigt(Offset o) {
    final d = depart, o0 = debutDoigt;
    if (d == null || o0 == null || occupe || fini || bonusActif != null) {
      return;
    }
    final v = o - o0;
    if (v.distance < c * .35) {
      // l'animal suit un peu le doigt
      final q = g.p[d];
      if (q != null && q.libre) {
        tire = v.dx.abs() > v.dy.abs() ? Offset(v.dx, 0) : Offset(0, v.dy);
      }
      return;
    }
    final x = d % niv.w, y = d ~/ niv.w;
    int? b;
    if (v.dx.abs() > v.dy.abs()) {
      if (v.dx > 0 && x + 1 < niv.w) b = d + 1;
      if (v.dx < 0 && x > 0) b = d - 1;
    } else {
      if (v.dy > 0 && y + 1 < niv.h) b = d + niv.w;
      if (v.dy < 0 && y > 0) b = d - niv.w;
    }
    depart = null;
    final elan = tire / c;
    tire = Offset.zero;
    if (b != null && niv.forme[b]) jouer(d, b, elan);
  }

  // ---------- dessin ----------
  void ecrire(Canvas cv, String texte, Offset p, double taille, Color couleur,
      {double alpha = 1}) {
    final a = alpha.clamp(0.0, 1.0);
    final bord = TextPainter(
        text: TextSpan(
            text: texte,
            style: TextStyle(
                fontSize: taille,
                fontWeight: FontWeight.w900,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = taille * .18
                  ..strokeJoin = StrokeJoin.round
                  ..color = Color.fromRGBO(90, 42, 12, a))),
        textDirection: TextDirection.ltr)
      ..layout();
    bord.paint(cv, p - Offset(bord.width / 2, bord.height / 2));
    final tp = TextPainter(
        text: TextSpan(
            text: texte,
            style: TextStyle(
                fontSize: taille,
                fontWeight: FontWeight.w900,
                color: couleur.withOpacity(a))),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(cv, p - Offset(tp.width / 2, tp.height / 2));
  }

  // le decor de la ferme ; le plateau, lui, reste sombre
  String get fond => const ['f_ferme', 'f_verger', 'f_soir'][(niveauActuel - 1) ~/ 15 % 3];

  void peindre(Canvas cv, Size taille) {
    if (!pret) return;
    final n = cv.getSaveCount();
    try {
      _peindre(cv, taille);
    } catch (e) {
      debugPrint('dessin : $e');
    }
    while (cv.getSaveCount() > n) {
      cv.restore();
    }
  }

  void _peindre(Canvas cv, Size taille) {
    final im = art[fond]!;
    final k = max(taille.width / im.width, taille.height / im.height);
    poserImage(
        cv,
        fond,
        Rect.fromCenter(
            center: taille.center(Offset.zero),
            width: im.width * k,
            height: im.height * k));
    // des papillons qui volent sur la ferme
    const ailes = [
      Color(0xFFFF8FC8), Color(0xFFFFD84A), Color(0xFF7FD6FF), Color(0xFFFFFFFF),
      Color(0xFFFFA54A), Color(0xFFC59BFF)
    ];
    for (var n = 0; n < 6; n++) {
      final s = t * (.06 + n * .012) + n * 1.3;
      final p = Offset(
          taille.width * (.5 + .46 * sin(s * 1.3 + n)),
          taille.height *
              ((n.isEven ? .1 : .72) + .1 * sin(s * 2.1 + n * 2)) +
              sin(t * 5 + n) * 4);
      final bat = .25 + .75 * sin(t * 15 + n * 2).abs();
      final l = 10.0 + n % 3 * 2;
      cv.save();
      cv.translate(p.dx, p.dy);
      cv.rotate(cos(s * 1.3 + n) * .35);
      final aile = Paint()..color = ailes[n].withOpacity(.92);
      for (final cote in const [-1.0, 1.0]) {
        cv.drawOval(
            Rect.fromCenter(
                center: Offset(cote * l * .45 * bat, -l * .2),
                width: l * bat + 1,
                height: l * .9),
            aile);
        cv.drawOval(
            Rect.fromCenter(
                center: Offset(cote * l * .35 * bat, l * .35),
                width: l * .7 * bat + 1,
                height: l * .6),
            aile);
      }
      cv.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: 2.5, height: l),
              const Radius.circular(2)),
          Paint()..color = const Color(0xFF5A3A20));
      cv.restore();
    }
    if (tSecousse > 0) {
      final f = tSecousse * 18;
      cv.translate(
          (hasard.nextDouble() - .5) * f, (hasard.nextDouble() - .5) * f);
    }
    dessinerPlateau(cv);
    dessinerAnimaux(cv);
    dessinerEffets(cv);
    dessinerMascotte(cv);
  }

  // les couleurs du plateau suivent le decor : sable clair a la ferme,
  // peche au verger, miel au coucher de soleil
  List<Color> get palette => switch (fond) {
        'f_verger' => const [
            Color(0xFFDDF1FF), Color(0xFFC9E5FA), Color(0xFFB8733A), Color(0xFF7A4520)
          ],
        'f_soir' => const [
            Color(0xFFE6E2FF), Color(0xFFD3CDF7), Color(0xFFA9652E), Color(0xFF6E3A18)
          ],
        _ => const [
            Color(0xFFDCEFFC), Color(0xFFC6E2F7), Color(0xFFB27A42), Color(0xFF74471F)
          ],
      };

  void dessinerPlateau(Canvas cv) {
    final w = niv.w;
    final pal = palette;
    final cadre = Path();
    for (var i = 0; i < w * niv.h; i++) {
      if (!niv.forme[i]) continue;
      cadre.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: centre(i), width: c * 1.16, height: c * 1.16),
          Radius.circular(c * .3)));
    }
    // l'ombre du plateau sur l'herbe
    cv.drawPath(
        cadre.shift(Offset(0, c * .14)),
        Paint()
          ..color = const Color(0x55203010)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .22));
    // un cadre en bois clair, comme les barrieres de la ferme
    cv.drawPath(cadre, Paint()..color = pal[2]);
    cv.drawPath(
        cadre,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c * .06
          ..color = pal[3]);
    cv.drawPath(
        cadre.shift(Offset(0, -c * .03)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c * .03
          ..color = const Color(0x55FFFFFF));
    // les cases : un sable doux en damier, legerement bombe
    for (var i = 0; i < w * niv.h; i++) {
      if (!niv.forme[i]) continue;
      final r = Rect.fromCenter(center: centre(i), width: c * .96, height: c * .96);
      final base = ((i % w) + (i ~/ w)).isEven ? pal[0] : pal[1];
      cv.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(c * .18)),
          Paint()
            ..shader = ui.Gradient.linear(r.topCenter, r.bottomCenter, [
              Color.lerp(base, Colors.white, .25)!,
              base,
              Color.lerp(base, const Color(0xFF8A5A2B), .12)!,
            ], const [
              0,
              .45,
              1
            ]));
    }
  }

  Offset positionDe(Piece q, int i) {
    final m = mouv[q.id];
    if (m == null) return caseG(i);
    if (t < m.debut) return m.de;
    final k = ((t - m.debut) / m.duree).clamp(0.0, 1.0);
    final u = m.chute
        ? Curves.easeInQuad.transform(k)
        : Curves.easeOutBack.transform(k);
    return Offset.lerp(m.de, m.a, u)!;
  }

  // la vie d'un animal au repos : il respire, et chacun a ses habitudes
  // (un saut, deux petits sauts, la tete penchee, un tortillement de joie).
  // Renvoie la hauteur (en cases), l'angle et l'etirement.
  (double, double, double, double) humeur(Piece q) {
    if (!q.estAnimal || q.prison != sansPrison) return (0.0, 0.0, 1.0, 1.0);
    final ph = q.id * 1.7;
    var haut = 0.0, angle = 0.0;
    var sy = 1.0 + .035 * sin(t * 2.6 + ph), sx = 1.0 - .02 * sin(t * 2.6 + ph);
    final periode = 5.0 + q.id % 4;
    final cycle = (t + q.id * .83) / periode;
    final v = (cycle - cycle.floor()) * periode;
    switch ((cycle.floor() + q.id) % 4) {
      case 0:
        if (v < .45) {
          final k = sin(v / .45 * pi);
          haut = k * .16;
          sy += k * .08;
          sx -= k * .05;
        }
      case 1:
        if (v < .6) {
          final k = sin(v / .3 * pi).abs();
          haut = k * .09;
          sy += k * .05;
        }
      case 2:
        if (v < 1.3) angle = sin(v / 1.3 * pi) * .18 * (q.id.isEven ? 1 : -1);
      default:
        if (v < .8) {
          final k = sin(v / .8 * pi);
          angle = sin(v * 26) * .1 * k;
          sx += .06 * k;
          sy -= .04 * k;
        }
    }
    return (haut, angle, sx, sy);
  }

  // la hauteur d'un saut de joie (en cases) : libere, ou voisin content
  double envol(Piece q) {
    var h = 0.0;
    final sj = sauts[q.id];
    if (sj != null && t - sj < .6) h = sin((t - sj) / .6 * pi) * .45;
    final jo = joies[q.id];
    if (jo != null && t > jo && t - jo < .38) {
      h = max(h, sin((t - jo) / .38 * pi) * .2);
    }
    return h;
  }

  void dessinerAnimal(Canvas cv, int i, Piece q, (int, int)? ind) {
    var o = versEcran(positionDe(q, i));
    var (haut, angle, sx, sy) = humeur(q);
    if (q.estSpecial) o -= Offset(0, sin(t * 3 + q.id * 1.7) * c * .05);
    // l'animal suit un peu le doigt avant l'echange
    if (i == depart && !occupe) o += tire;
    // il saute de joie (libere de sa prison, ou content pour ses voisins)
    o -= Offset(0, (haut + envol(q)) * c);
    final sj = sauts[q.id];
    if (sj != null && t - sj < .6) {
      angle += sin((t - sj) * 18) * .15 * sin((t - sj) / .6 * pi);
    }
    // il s'ecrase en touchant le sol, puis rebondit un peu
    final at = atterris[q.id];
    if (at != null && t >= at && t < at + .3) {
      final u = (t - at) / .3;
      if (u < .35) {
        final k = sin(u / .35 * pi);
        sy -= .2 * k;
        sx += .15 * k;
      } else {
        final k = sin((u - .35) / .65 * pi);
        o -= Offset(0, k * c * .07);
        sy += .05 * k;
      }
    }
    // pendant l'echange il grossit, comme souleve
    var gros = 1.0;
    final m = mouv[q.id];
    if (m != null && !m.chute && t >= m.debut) {
      gros *= 1 + .14 * sin(((t - m.debut) / m.duree).clamp(0.0, 1.0) * pi);
    }
    // un obstacle ou une prison touche tremble
    final ab = abimes[q.id];
    if (ab != null && t - ab < .35) {
      angle = sin((t - ab) * 40) * .12 * (1 - (t - ab) / .35);
    }
    // il apparait en grossissant
    final ap = apparus[q.id];
    if (ap != null && t - ap < .4) {
      gros *= Curves.elasticOut.transform(((t - ap) / .4).clamp(0.0, 1.0));
    }
    final conseil = ind != null && (ind.$1 == i || ind.$2 == i);
    if (choisi == i || conseil) {
      // une lueur douce sous l'animal choisi ou conseille
      cv.drawCircle(
          o,
          c * .55,
          Paint()
            ..shader = ui.Gradient.radial(o, c * .55, [
              Color.fromRGBO(255, 236, 140, .55 + .25 * sin(t * 6)),
              const Color(0x00FFEC8C)
            ]));
    }
    if (choisi == i) {
      gros *= 1.12 + .04 * sin(t * 8);
      angle = sin(t * 10) * .06;
    } else if (conseil) {
      angle = sin(t * 14) * .12 * (sin(t * 3) > 0 ? 1 : 0);
    }
    // les pieds restent au sol quand il s'ecrase ou respire
    if (q.estAnimal) o += Offset(0, (1 - sy) * c * .44);
    dessinerPiece(cv, q, o, gros, sx, sy, angle);
  }

  void dessinerAnimaux(Canvas cv) {
    final w = niv.w;
    // les animaux qui arrivent du ciel restent dans le cadre
    cv.save();
    cv.clipRect(Rect.fromLTRB(ox + bx0 * c - c * .1, oy + by0 * c - c * .1,
        ox + (bx1 + 1) * c + c * .1, oy + (by1 + 1) * c + c * .1));
    final ind = indice;
    final ombre = Paint()
      ..color = const Color(0x40553010)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .05);
    // les ombres au sol : elles retrecissent quand l'animal saute
    for (var i = 0; i < w * niv.h; i++) {
      final q = g.p[i];
      if (q == null || q.estObstacle) continue;
      final sol = versEcran(positionDe(q, i));
      final (h, _, _, _) = humeur(q);
      final l = c * .62 * (1 - min(.5, (h + envol(q)) * 1.4));
      cv.drawOval(
          Rect.fromCenter(center: sol + Offset(0, c * .36), width: l, height: l * .26),
          ombre);
    }
    // ceux qui echangent leur place passent devant les autres
    final devant = <(int, Piece)>[];
    for (var i = 0; i < w * niv.h; i++) {
      final q = g.p[i];
      if (q == null) continue;
      final m = mouv[q.id];
      if (m != null && !m.chute && t >= m.debut) {
        devant.add((i, q));
        continue;
      }
      dessinerAnimal(cv, i, q, ind);
    }
    for (final (i, q) in devant) {
      dessinerAnimal(cv, i, q, ind);
    }
    cv.restore();
    // les obstacles se brisent ; les animaux liberes s'envolent
    for (final p in partants) {
      if (t < p.debut) {
        dessinerPiece(cv, p.q, p.o, 1, 1, 1, 0);
        continue;
      }
      if (p.q.estObstacle) {
        final k = ((t - p.debut) / .3).clamp(0.0, 1.0);
        final gros = k < .35 ? 1 + k / .35 * .2 : 1.2 * (1 - (k - .35) / .65);
        if (gros > 0) dessinerPiece(cv, p.q, p.o, gros, 1, 1, 0, alpha: 1 - k * .6);
        continue;
      }
      final k = ((t - p.debut) / .85).clamp(0.0, 1.0);
      // un petit saut de joie, puis l'envol
      final saut = sin((k / .25).clamp(0.0, 1.0) * pi) * c * .35;
      final vol = ((k - .2) / .8).clamp(0.0, 1.0);
      final but = p.but;
      Offset o;
      if (but != null) {
        o = Offset.lerp(p.o, but, Curves.easeInCubic.transform(vol))! -
            Offset(0, saut + sin(vol * pi) * c * 1.5);
      } else {
        o = p.o +
            Offset(p.derive * c * 1.5 * vol,
                -saut - Curves.easeInQuad.transform(vol) * ecran.height * .8);
      }
      final gros = (1 + sin(k * pi) * .25) * (but != null ? 1 - vol * .45 : 1);
      dessinerPiece(cv, p.q, o, gros, 1, 1, p.derive * vol * 1.2,
          alpha: but != null ? 1 : 1 - vol * vol);
    }
  }

  // un dessin rate ne doit jamais casser l'ecran
  void dessinerPiece(Canvas cv, Piece q, Offset o, double gros, double sx,
      double sy, double angle,
      {double alpha = 1}) {
    final n = cv.getSaveCount();
    try {
      _dessinerPiece(cv, q, o, gros, sx, sy, angle, alpha: alpha);
    } catch (e) {
      debugPrint('piece : $e');
    }
    while (cv.getSaveCount() > n) {
      cv.restore();
    }
  }

  void _dessinerPiece(Canvas cv, Piece q, Offset o, double gros, double sx,
      double sy, double angle,
      {double alpha = 1}) {
    final taille = c * (q.estObstacle ? .96 : 1.04) * gros;
    if (q.special == loup) {
      // un arc-en-ciel qui tourne autour du Loup Blanc
      cv.save();
      cv.translate(o.dx, o.dy);
      cv.rotate(t * 3);
      cv.drawCircle(
          Offset.zero,
          taille * .55,
          Paint()
            ..shader = ui.Gradient.sweep(Offset.zero, const [
              Color(0xFFFF5A5A), Color(0xFFFFD84A), Color(0xFF6BE36B),
              Color(0xFF4AC6FF), Color(0xFFB36BFF), Color(0xFFFF5A5A)
            ], const [0, .2, .4, .6, .8, 1])
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, taille * .08));
      cv.restore();
    } else if (q.estSpecial) {
      // une lueur douce sous l'avion et la montgolfiere
      cv.drawCircle(
          o,
          taille * .55,
          Paint()
            ..shader = ui.Gradient.radial(o, taille * .6,
                const [Color(0x99FFF1A8), Color(0x00FFF1A8)]));
    }
    cv.save();
    cv.translate(o.dx, o.dy);
    cv.rotate(angle);
    cv.scale(sx, sy);
    final r = Rect.fromCenter(center: Offset.zero, width: taille, height: taille);
    switch (q.special) {
      case rayeH:
      case rayeV:
        // l'avion, tourne dans le sens de son vol
        if (q.special == rayeV) cv.rotate(-pi / 2);
        cv.rotate(sin(t * 4 + q.id) * .06);
        poserImage(cv, 's_avion',
            Rect.fromCenter(center: Offset.zero, width: taille * 1.05, height: taille * .52),
            alpha: alpha);
      case bombe:
        cv.rotate(sin(t * 2 + q.id) * .08);
        poserImage(cv, 's_montgolfiere',
            Rect.fromCenter(center: Offset.zero, width: taille * .72, height: taille * .95),
            alpha: alpha);
      default:
        poserImage(cv, imageAnimal(q), r, alpha: alpha);
    }
    if (q.estObstacle && q.vie < vieObstacles[q.type]) {
      // l'obstacle est fendu
      final f = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = taille * .045
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(50, 25, 10, .8 * alpha);
      final chemin = Path()
        ..moveTo(-taille * .3, -taille * .35)
        ..lineTo(-taille * .05, -taille * .05)
        ..lineTo(-taille * .15, taille * .12)
        ..lineTo(taille * .2, taille * .38);
      if (q.vie == 1 && vieObstacles[q.type] == 3) {
        chemin
          ..moveTo(taille * .32, -taille * .3)
          ..lineTo(taille * .08, -taille * .02)
          ..lineTo(taille * .3, taille * .1);
      }
      cv.drawPath(chemin, f);
    }
    // la prison, par-dessus l'animal
    switch (q.prison) {
      case bulle:
        final b = 1 + .04 * sin(t * 3 + q.id);
        final rb = taille * .47 * b;
        cv.drawCircle(Offset.zero, rb,
            Paint()..color = Color.fromRGBO(255, 255, 255, .18 * alpha));
        cv.drawCircle(
            Offset.zero,
            rb,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = taille * .06
              ..color = Color.fromRGBO(255, 255, 255, .95 * alpha));
        cv.drawCircle(
            Offset.zero,
            rb + taille * .03,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = taille * .02
              ..color = Color.fromRGBO(70, 140, 220, .8 * alpha));
        // le reflet de la bulle
        cv.drawOval(
            Rect.fromCenter(
                center: Offset(-rb * .45, -rb * .5),
                width: rb * .45,
                height: rb * .25),
            Paint()..color = Color.fromRGBO(255, 255, 255, .9 * alpha));
      case glace:
        poserImage(cv, 'o_glace', r.inflate(taille * .02), alpha: .55 * alpha);
      case chaines:
        poserImage(cv, 'o_chaines', r.inflate(taille * .04), alpha: alpha);
      case cage:
        poserImage(cv, 'o_cage', r.inflate(taille * .06),
            alpha: (q.pv == 1 ? .75 : 1) * alpha);
    }
    cv.restore();
  }

  void dessinerEffets(Canvas cv) {
    for (final (o, debut, col) in anneaux) {
      final k = ((t - debut) / .35).clamp(0.0, 1.0);
      cv.drawCircle(
          o,
          c * (.25 + k * .45),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = c * .1 * (1 - k)
            ..color = Color.lerp(Colors.white, col, k)!.withOpacity(1 - k));
    }
    for (final r in rayons) {
      final k = ((t - r.debut) / .45).clamp(0.0, 1.0);
      final a = 1 - k;
      switch (r.sorte) {
        case rayeH:
        case rayeV:
          // l'avion traverse la ligne et laisse une trainee
          final horizontal = r.sorte == rayeH;
          final debut = horizontal
              ? Offset(ox + bx0 * c - c, r.o.dy)
              : Offset(r.o.dx, oy + (by1 + 1) * c + c);
          final fin = horizontal
              ? Offset(ox + (bx1 + 1) * c + c, r.o.dy)
              : Offset(r.o.dx, oy + by0 * c - c);
          final p = Offset.lerp(debut, fin, Curves.easeInOut.transform(k))!;
          cv.drawLine(
              debut,
              p,
              Paint()
                ..color = Color.fromRGBO(255, 255, 255, .5 * a)
                ..strokeWidth = c * .25
                ..strokeCap = StrokeCap.round
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .15));
          cv.save();
          cv.translate(p.dx, p.dy);
          if (!horizontal) cv.rotate(-pi / 2);
          poserImage(cv, 's_avion',
              Rect.fromCenter(center: Offset.zero, width: c * 1.3, height: c * .65));
          cv.restore();
        case bombe:
          // la montgolfiere monte, avec une onde douce
          cv.drawCircle(
              r.o,
              c * (.5 + k * 1.8),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = c * .25 * a
                ..color = Color.fromRGBO(255, 241, 168, .7 * a)
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .1));
          poserImage(
              cv,
              's_montgolfiere',
              Rect.fromCenter(
                  center: r.o - Offset(0, k * c * 3),
                  width: c * .9,
                  height: c * 1.2),
              alpha: a);
        case loup:
          final p = Paint()
            ..color = r.c.withOpacity(.85 * a)
            ..strokeCap = StrokeCap.round
            ..strokeWidth = c * .12
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .1);
          for (final o in r.cibles) {
            cv.drawLine(r.o, Offset.lerp(r.o, o, min(1.0, k * 2.5))!, p);
          }
          // le hurlement : des cercles qui s'agrandissent
          for (var n = 0; n < 3; n++) {
            final kk = (k * 1.5 - n * .2).clamp(0.0, 1.0);
            cv.drawCircle(
                r.o,
                c * (.5 + kk * 3),
                Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 3
                  ..color = Color.fromRGBO(255, 255, 255, .6 * (1 - kk)));
          }
      }
    }
    // le parachute descend, attrape l'animal, puis remonte avec lui
    for (final p in parachutes) {
      final k = ((t - p.debut) / 1.3).clamp(0.0, 1.0);
      final descente = Curves.easeOutBack.transform((k / .35).clamp(0.0, 1.0));
      final montee = Curves.easeInQuad.transform(((k - .35) / .65).clamp(0.0, 1.0));
      final hautP = p.o.dy - c * 1.1;
      final yP = -c * 2 + (hautP + c * 2) * descente - montee * (hautP + c * 3);
      final x = p.o.dx + sin(t * 3) * c * .1;
      poserImage(cv, 's_parachute',
          Rect.fromCenter(center: Offset(x, yP), width: c * 1.3, height: c * 1.25));
      if (k > .3) {
        dessinerPiece(cv, p.q, Offset(x, yP + c * 1.05), .9, 1, 1, sin(t * 4) * .1);
      }
    }
    for (final e in etincelles) {
      final a = (e.vie / e.duree).clamp(0.0, 1.0);
      switch (e.forme) {
        case 1:
          poserImage(cv, 'u_etoile',
              Rect.fromCircle(center: e.p, radius: e.taille * 1.5),
              alpha: a);
        case 2:
          // un petit eclat qui tourne (bois, feuille, glace, maillon)
          cv.save();
          cv.translate(e.p.dx, e.p.dy);
          cv.rotate(e.angle);
          cv.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(
                      center: Offset.zero,
                      width: e.taille * 1.8,
                      height: e.taille * .9),
                  Radius.circular(e.taille * .3)),
              Paint()..color = e.c.withOpacity(a));
          cv.restore();
        case 3:
          // un petit coeur qui monte
          poserImage(cv, 'u_coeur',
              Rect.fromCircle(center: e.p, radius: e.taille * 1.6),
              alpha: a);
        default:
          cv.drawCircle(e.p, e.taille * (.5 + a * .5),
              Paint()..color = e.c.withOpacity(a));
      }
    }
    for (final b in bulles) {
      final k = (t - b.debut) / 1.1;
      final gros = Curves.elasticOut.transform((k * 2.5).clamp(0.0, 1.0));
      ecrire(cv, b.texte, b.p - Offset(0, k * 40), b.taille * max(.2, gros),
          b.c,
          alpha: (1 - k) * 2);
    }
  }

  // le Loup Blanc glisse depuis le bord, dit sa phrase, puis repart
  void dessinerMascotte(Canvas cv) {
    final r = reaction;
    if (r == null) return;
    final (image, texte, debut) = r;
    final k = t - debut;
    if (k > 2.2) return;
    final entree = Curves.easeOutBack.transform((k / .35).clamp(0.0, 1.0));
    final sortie = Curves.easeIn.transform(((k - 1.85) / .35).clamp(0.0, 1.0));
    final hauteur = min(150.0, ecran.height * .17);
    final im = art[image]!;
    final larg = hauteur * im.width / im.height;
    final x = -larg + (larg + 6) * (entree - sortie);
    final y = ecran.height - 112 - hauteur;
    final rebond = sin(k * 6) * 3;
    poserImage(cv, image, Rect.fromLTWH(x, y + rebond, larg, hauteur));
    // la bulle de parole
    final alpha = (entree - sortie).clamp(0.0, 1.0);
    if (alpha <= 0) return;
    final tp = TextPainter(
        text: TextSpan(
            text: texte,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF6B3410).withOpacity(alpha))),
        textDirection: TextDirection.ltr)
      ..layout(maxWidth: 170);
    final bx = x + larg * .82, by = y + hauteur * .08;
    final bulle = RRect.fromRectAndRadius(
        Rect.fromLTWH(bx, by, tp.width + 22, tp.height + 14),
        const Radius.circular(14));
    cv.drawRRect(bulle.shift(const Offset(0, 3)),
        Paint()..color = Color.fromRGBO(0, 0, 0, .25 * alpha));
    cv.drawRRect(bulle, Paint()..color = Color.fromRGBO(255, 248, 230, alpha));
    cv.drawRRect(
        bulle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Color.fromRGBO(200, 120, 40, alpha));
    tp.paint(cv, Offset(bx + 11, by + 7));
  }

  // ---------- l'interface en bois ----------
  Widget puce(String image, String texte, {bool fait = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('$dossier$image.webp', width: 26, height: 26),
          const SizedBox(width: 2),
          fait
              ? const Icon(Icons.check_circle,
                  color: Color(0xFF34C759), size: 20)
              : Text(texte, style: styleBrun(16)),
        ],
      );

  List<Widget> puces() => switch (niv.objectif) {
        Objectif.animaux => [
            for (final k in niv.cibles)
              puce('b_${nomsAnimaux[k]}',
                  '${max(0, niv.quantite - g.collecte[k])}',
                  fait: g.collecte[k] >= niv.quantite)
          ],
        Objectif.prisonniers => [
            for (final k in const [bulle, glace, chaines, cage])
              if (niv.prisons.contains(k))
                puce(nomsPrisons[k], '${restants(k, false)}',
                    fait: restants(k, false) == 0)
          ],
        Objectif.obstacles => [
            for (var k = 0; k < 4; k++)
              if (niv.obst.contains(k + 1))
                puce(nomsObstacles[k], '${restants(k, true)}',
                    fait: restants(k, true) == 0)
          ],
      };

  // combien il reste de prisonniers (ou d'obstacles) de cette sorte
  int restants(int k, bool obst) => g.p
      .where((q) =>
          q != null &&
          (obst ? q.estObstacle && q.type == k : q.prison == k))
      .length;

  Widget barreScore() {
    final maxi = niv.etoiles[2] * 1.1;
    final part = (g.score / maxi).clamp(0.0, 1.0);
    return LayoutBuilder(builder: (context, k) {
      final l = k.maxWidth;
      // la fente sombre de la barre en bois
      final x0 = l * .08, x1 = l * .92;
      return SizedBox(
        height: 64,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 0,
            right: 0,
            top: 24,
            height: 34,
            child: Image.asset('${dossier}u_barre.webp', fit: BoxFit.fill),
          ),
          Positioned(
            left: x0,
            top: 33,
            height: 15,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: (x1 - x0) * part,
              decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFF9BE85A), Color(0xFFFFE14A)]),
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
          for (var e = 0; e < 3; e++)
            if (niv.etoiles[e] > 0)
              Positioned(
                left: x0 + (x1 - x0) * niv.etoiles[e] / maxi - 13,
                top: 27,
                child: Opacity(
                  opacity: g.score >= niv.etoiles[e] ? 1 : .45,
                  child: Image.asset('${dossier}u_etoile.webp', width: 26),
                ),
              ),
          Positioned(
            right: 4,
            top: 0,
            child: texteContour('${g.score}', 17),
          ),
        ]),
      );
    });
  }

  Widget entete() => Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 6, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Image.asset('${dossier}ic_retour.webp', width: 38, height: 38),
          ),
          // les coups qui restent, sur une planche
          SizedBox(
            width: 84,
            height: 66,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                  child: Image.asset('${dossier}u_bois.webp', fit: BoxFit.fill)),
              Column(mainAxisSize: MainAxisSize.min, children: [
                texteContour('$coups', 26,
                    couleur: coups <= 5 ? const Color(0xFFFF6B5B) : Colors.white),
                Transform.translate(
                    offset: const Offset(0, -4),
                    child: texteContour('coups', 12)),
              ]),
            ]),
          ),
          const SizedBox(width: 2),
          // le niveau et l'objectif, sur un parchemin
          SizedBox(
            width: 122,
            height: 78,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                  child: Image.asset('${dossier}u_parchemin.webp',
                      fit: BoxFit.fill)),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Niv. $niveauActuel', style: styleBrun(13)),
                  FittedBox(
                    child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final p in puces()) ...[
                            p,
                            const SizedBox(width: 4)
                          ]
                        ]),
                  ),
                ]),
              ),
            ]),
          ),
          const SizedBox(width: 2),
          Expanded(child: barreScore()),
        ]),
      );

  Widget boutonBonus(Bonus b) {
    final actif = bonusActif == b;
    return GestureDetector(
      onTap: () => choisirBonus(b),
      child: AnimatedScale(
        scale: actif ? 1.18 : 1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutBack,
        child: SizedBox(
          width: 60,
          height: 60,
          child: Stack(clipBehavior: Clip.none, children: [
            if (actif)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                    BoxShadow(
                        color: const Color(0xFFFFE14A).withOpacity(.9),
                        blurRadius: 16,
                        spreadRadius: 2)
                  ]),
                ),
              ),
            Positioned.fill(
                child: Image.asset('$dossier${imagesBonus[b.index]}.webp')),
            // le prix, dans une pastille violette
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF8E3FD8),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Text('${prixBonus[b.index]}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 13)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // la patte d'or : sa jauge de combinaisons et le nombre de pattes
  Widget boutonPattes() {
    final jauge =
        (g.combinaisons % combinaisonsParPatte) / combinaisonsParPatte;
    return GestureDetector(
      onTap: montrerPattes,
      child: SizedBox(
        width: 62,
        height: 62,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: CircularProgressIndicator(
              value: jauge,
              strokeWidth: 5,
              backgroundColor: const Color(0x55FFFFFF),
              valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD54A)),
            ),
          ),
          Positioned.fill(
              child: Padding(
            padding: const EdgeInsets.all(3),
            child: Image.asset('${dossier}u_pattes.webp'),
          )),
          Positioned(
            right: -6,
            bottom: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF2FA84F),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('${dossier}u_piece.webp', width: 14),
                const SizedBox(width: 2),
                Text('$pattes',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 13)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget bas() => Column(mainAxisSize: MainAxisSize.min, children: [
        if (bonusActif != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: texteContour(aideBonus[bonusActif!.index], 14),
          ),
        SizedBox(
          height: 96,
          child: Stack(children: [
            // l'etagere en bois
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 70,
              child: Image.asset('${dossier}u_etagere.webp', fit: BoxFit.fill),
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 26,
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final b in Bonus.values) boutonBonus(b),
                    boutonPattes(),
                  ]),
            ),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF7FC84A),
      body: !pret
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(builder: (context, k) {
              ecran = Size(k.maxWidth, k.maxHeight);
              final pad = MediaQuery.of(context).padding;
              final haut = pad.top + 84, basH = pad.bottom + 104;
              // on cadre sur les cases utilisees : un plateau etroit
              // a de plus grandes cases
              bx0 = niv.w;
              by0 = niv.h;
              bx1 = 0;
              by1 = 0;
              for (var i = 0; i < niv.w * niv.h; i++) {
                if (!niv.forme[i]) continue;
                bx0 = min(bx0, i % niv.w);
                bx1 = max(bx1, i % niv.w);
                by0 = min(by0, i ~/ niv.w);
                by1 = max(by1, i ~/ niv.w);
              }
              final bw = bx1 - bx0 + 1, bh = by1 - by0 + 1;
              c = min(
                  min((ecran.width - 22) / bw,
                      (ecran.height - haut - basH) / bh),
                  ecran.width / 7.4);
              ox = (ecran.width - c * bw) / 2 - bx0 * c;
              oy = haut + (ecran.height - haut - basH - c * bh) / 2 - by0 * c;
              return Stack(children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => toucher(d.localPosition),
                    onPanStart: (d) {
                      depart = caseSous(d.localPosition);
                      debutDoigt = d.localPosition;
                      tire = Offset.zero;
                    },
                    onPanUpdate: (d) => glisserDoigt(d.localPosition),
                    onPanEnd: (_) {
                      depart = null;
                      tire = Offset.zero;
                    },
                    child: CustomPaint(size: ecran, painter: _Peintre(this)),
                  ),
                ),
                SafeArea(
                  child: Column(children: [entete(), const Spacer(), bas()]),
                ),
              ]);
            }),
    );
  }
}

class _Peintre extends CustomPainter {
  final _AventureState jeu;
  _Peintre(this.jeu) : super(repaint: jeu.vue);
  @override
  void paint(Canvas canvas, Size size) => jeu.peindre(canvas, size);
  @override
  bool shouldRepaint(_Peintre old) => true;
}
