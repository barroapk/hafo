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
  'f_ferme', 'f_verger', 'f_soir', 'u_verre', 'o_glace', 'o_buisson',
  'o_caisse', 'o_chaines', 'u_etoile', 'u_piece', 'm_joie', 'm_pense',
  'm_triste', 'm_surpris',
];

String imageAnimal(Piece q) {
  if (q.estObstacle) return q.type == caisse ? 'o_caisse' : 'o_buisson';
  return q.special == loup ? 'b_loup' : 'b_${nomsAnimaux[q.type]}';
}

// les bonus, payes en pattes d'or
enum Bonus { annuler, fusee, arcenciel, marteau }

const prixBonus = [1, 2, 3, 1];
const imagesBonus = ['u_annuler', 'u_fusee', 'u_arcenciel', 'u_marteau'];
const nomsBonus = ['Annuler', 'Fusée', 'Arc-en-ciel', 'Coup de marteau'];
const aideBonus = [
  'Annule ton dernier coup.',
  'Touche un animal : sa ligne et sa colonne explosent.',
  'Touche un animal : toute sa couleur disparaît.',
  'Touche un animal ou un obstacle : il est cassé.',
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

class Partant {
  final Piece q;
  final Offset o;
  final double debut;
  Partant(this.q, this.o, this.debut);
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
  final partants = <Partant>[];
  final etincelles = <Etincelle>[];
  final bulles = <Bulle>[];
  final rayons = <Rayon>[];
  final liberes = <Libere>[];
  final hasard = Random();
  final vue = ValueNotifier<int>(0);
  late final Ticker horloge;
  // le plateau a l'ecran
  double ox = 0, oy = 0, c = 40;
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
    g = Grille(niv.w, niv.h, niv.forme, niv.glace, niv.couleurs,
        niveauActuel * 131 + manche * 7, niv.obst);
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
    for (final l in [mouv, apparus, atterris, abimes]) {
      l.clear();
    }
    partants.clear();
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
      e.v = e.v * (1 - 1.8 * dt) + Offset(0, e.forme == 0 ? 60 * dt : 380 * dt);
    }
    etincelles.removeWhere((e) => e.vie <= 0);
    partants.removeWhere((p) => t - p.debut > .35);
    bulles.removeWhere((b) => t - b.debut > 1.1);
    rayons.removeWhere((r) => t - r.debut > .5);
    liberes.removeWhere((l) => t - l.debut > 1.0);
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
  Future<void> jouer(int a, int b) async {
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
      if (qa.estObstacle || qa.chaine) {
        abimes[qa.id] = t;
      } else {
        glisser(qa, caseG(a), caseG(b), .13);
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
    glisser(qa, caseG(a), caseG(b), .16);
    glisser(qb, caseG(b), caseG(a), .16);
    await pause(.17);
    final combo = g.estCombo(a, b);
    g.echanger(a, b);
    final e = combo ? g.combo(a, b) : g.etape(1, [a, b]);
    if (combo) {
      tSecousse = .25;
      reagir('m_surpris', 'Quel combo !');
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
  Future<void> cascade(Effacement? e) async {
    var chaine = 1;
    while (e != null) {
      await montrer(e);
      final ch = g.tomber();
      await faireTomber(ch);
      chaine++;
      e = g.etape(chaine);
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
      return q.type == caisse ? const Color(0xFFC98A3E) : const Color(0xFF6BD13A);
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
      partants.add(Partant(q, o, t));
      eclats(o, 2, couleurDe(q), 0, 140);
      eclats(o, 1, Colors.white, 1, 160);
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
    for (final i in e.glaceCassee) {
      eclats(centre(i), 6, const Color(0xFFCFF3FF), 2, 170);
    }
    for (final i in e.abimes) {
      final q = g.p[i];
      if (q != null) abimes[q.id] = t;
      eclats(centre(i), 4, const Color(0xFFC98A3E), 2, 150);
    }
    for (final (i, q) in e.casses) {
      final o = centre(i);
      if (q.estObstacle) {
        partants.add(Partant(q, o, t));
        eclats(o, 9, couleurDe(q), 2, 200);
      } else {
        // la chaine se brise
        eclats(o, 8, const Color(0xFFFFC21A), 2, 190);
      }
    }
    for (final i in e.liberes) {
      liberes.add(Libere(
          niv.couleurs[hasard.nextInt(niv.couleurs.length)], centre(i), t));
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
      final duree = .14 + .045 * d;
      glisser(q, de, a, duree, chute: true);
      atterris[q.id] = t + duree;
      fin = max(fin, duree);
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
    final x = i % niv.w, y = i ~/ niv.w;
    switch (b) {
      case Bonus.marteau:
        if (q.estObstacle) q.vie = 1;
        await cascade(g.effacer([i], const {}, 1));
      case Bonus.fusee:
        rayons.add(Rayon(rayeH, centre(i), const [], t, Colors.white));
        rayons.add(Rayon(rayeV, centre(i), const [], t, Colors.white));
        await cascade(g.effacer([
          for (var k = 0; k < niv.w; k++) y * niv.w + k,
          for (var k = 0; k < niv.h; k++) k * niv.w + x,
        ], const {}, 1));
      case Bonus.arcenciel:
        if (q.estObstacle || q.special == loup) {
          await cascade(g.effacer([i], const {}, 1));
        } else {
          final cibles = [
            for (var k = 0; k < niv.w * niv.h; k++)
              if (g.typ(k) == q.type) k
          ];
          rayons.add(Rayon(loup, centre(i), [for (final d in cibles) centre(d)],
              t, Colors.white));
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
        Objectif.score => g.score >= niv.quantite,
        Objectif.collecte =>
          niv.cibles.every((k) => g.collecte[k] >= niv.quantite),
        Objectif.glace => g.glace.every((x) => x == 0),
        Objectif.obstacles => g.obstaclesRestants == 0,
      };

  int etoilesGagnees() {
    if (g.score >= niv.etoiles[2]) return 3;
    if (g.score >= niv.etoiles[1]) return 2;
    return 1;
  }

  void verifierFin() {
    if (fini) return;
    // le niveau "score" se joue jusqu'au dernier coup
    final atteint = objectifAtteint();
    if (atteint && (niv.objectif != Objectif.score || coups <= 0)) {
      victoire();
    } else if (coups <= 0) {
      if (atteint) {
        victoire();
      } else {
        defaite();
      }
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
    // le hurlement final : chaque coup restant lance un animal raye
    var n = 0;
    while (coups > 0 && mounted && m == manche) {
      setState(() => coups--);
      if (n < 12) {
        final libres = [
          for (var i = 0; i < niv.w * niv.h; i++)
            if (g.p[i] != null && g.p[i]!.special == aucun && !g.p[i]!.chaine) i
        ];
        if (libres.isNotEmpty) {
          final i = libres[hasard.nextInt(libres.length)];
          g.p[i]!.special = hasard.nextBool() ? rayeH : rayeV;
          apparus[g.p[i]!.id] = t;
          await pause(.15);
          await cascade(g.effacer([i], const {}, 1));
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
          Text('${g.libres} bébés libérés de la glace', style: styleBrun(14)),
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
        Objectif.score => 'Fais ${niv.quantite} points en ${niv.coups} coups.',
        Objectif.collecte =>
          'Ramasse ${niv.quantite} × ${niv.cibles.map((k) => nomsAnimaux[k]).join(' et ')} en ${niv.coups} coups.',
        Objectif.glace =>
          'Brise toute la glace et libère les bébés en ${niv.coups} coups.',
        Objectif.obstacles =>
          'Casse les ${niv.quantite} obstacles (buissons, caisses, chaînes) en ${niv.coups} coups.',
      };

  Future<void> presenter() async {
    if (!mounted) return;
    final m = manche;
    await pause(.7);
    if (!mounted || m != manche) return;
    final images = switch (niv.objectif) {
      Objectif.collecte => [for (final k in niv.cibles) 'b_${nomsAnimaux[k]}'],
      Objectif.glace => ['o_glace'],
      Objectif.obstacles => ['o_buisson', 'o_caisse', 'o_chaines'],
      Objectif.score => ['u_etoile'],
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
            'Chaque combinaison (animal spécial, combo, cascade) remplit la jauge. '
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
    if (ch != null && g.voisines(ch, i)) {
      jouer(ch, i);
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
    if (v.distance < c * .35) return;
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
    if (b != null && niv.forme[b]) jouer(d, b);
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

  String get fond => const ['f_ferme', 'f_verger', 'f_soir'][
      (niveauActuel - 1) ~/ 15 % 3];

  void peindre(Canvas cv, Size taille) {
    if (!pret) return;
    // le decor de la ferme, net, qui remplit l'ecran
    final im = art[fond]!;
    final k = max(taille.width / im.width, taille.height / im.height);
    poserImage(
        cv,
        fond,
        Rect.fromCenter(
            center: taille.center(Offset.zero),
            width: im.width * k,
            height: im.height * k));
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

  void dessinerPlateau(Canvas cv) {
    final w = niv.w;
    final cadre = Path();
    for (var i = 0; i < w * niv.h; i++) {
      if (!niv.forme[i]) continue;
      cadre.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: centre(i), width: c * 1.16, height: c * 1.16),
          Radius.circular(c * .3)));
    }
    // un cadre bleu lumineux autour du plateau
    cv.drawPath(
        cadre.shift(Offset(0, c * .1)),
        Paint()
          ..color = const Color(0x66000000)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .2));
    cv.drawPath(cadre, Paint()..color = const Color(0xFF2B7BE0));
    cv.drawPath(
        cadre,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c * .07
          ..color = const Color(0xFFBFE6FF));
    for (var i = 0; i < w * niv.h; i++) {
      if (!niv.forme[i]) continue;
      final r = Rect.fromCenter(center: centre(i), width: c * .98, height: c * .98);
      // une case de verre
      poserImage(cv, 'u_verre', r,
          alpha: ((i % w) + (i ~/ w)).isEven ? .95 : .8);
      final gl = g.glace[i];
      if (gl > 0) {
        // la glace : epaisse avec 2 couches, fissuree avec 1
        poserImage(cv, 'o_glace', r.deflate(c * .02), alpha: gl == 2 ? 1 : .75);
        if (gl == 2) {
          cv.drawRRect(
              RRect.fromRectAndRadius(r.deflate(c * .06), Radius.circular(c * .16)),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = c * .06
                ..color = const Color(0xCCFFFFFF));
        }
      }
    }
  }

  Offset positionDe(Piece q, int i) {
    final m = mouv[q.id];
    if (m == null) return caseG(i);
    if (t < m.debut) return m.de;
    final k = ((t - m.debut) / m.duree).clamp(0.0, 1.0);
    final u = m.chute
        ? Curves.easeInQuad.transform(k)
        : Curves.easeInOut.transform(k);
    return Offset.lerp(m.de, m.a, u)!;
  }

  void dessinerAnimaux(Canvas cv) {
    final w = niv.w;
    // les animaux qui arrivent du ciel restent dans le cadre
    cv.save();
    cv.clipRect(Rect.fromLTWH(
        ox - c * .1, oy - c * .1, w * c + c * .2, niv.h * c + c * .2));
    final ind = indice;
    for (var i = 0; i < w * niv.h; i++) {
      final q = g.p[i];
      if (q == null) continue;
      final o = versEcran(positionDe(q, i));
      var sx = 1.0, sy = 1.0, angle = 0.0;
      if (!q.estObstacle) {
        // il respire
        final ph = q.id * 1.7;
        sy += .03 * sin(t * 2.6 + ph);
        sx -= .015 * sin(t * 2.6 + ph);
      }
      // il s'ecrase un peu en arrivant
      final at = atterris[q.id];
      if (at != null && t >= at && t < at + .16) {
        final kk = sin((t - at) / .16 * pi);
        sy -= .16 * kk;
        sx += .12 * kk;
      }
      // un obstacle touche tremble
      final ab = abimes[q.id];
      if (ab != null && t - ab < .35) {
        angle = sin((t - ab) * 40) * .12 * (1 - (t - ab) / .35);
      }
      // il apparait en grossissant
      final ap = apparus[q.id];
      var gros = 1.0;
      if (ap != null && t - ap < .4) {
        gros = Curves.elasticOut.transform(((t - ap) / .4).clamp(0.0, 1.0));
      }
      if (choisi == i) {
        gros *= 1.12 + .04 * sin(t * 8);
        angle = sin(t * 10) * .06;
      }
      if (ind != null && (ind.$1 == i || ind.$2 == i)) {
        angle = sin(t * 14) * .12 * (sin(t * 3) > 0 ? 1 : 0);
      }
      dessinerPiece(cv, q, o, gros, sx, sy, angle);
    }
    cv.restore();
    // ceux qui s'en vont : ils gonflent puis disparaissent
    for (final p in partants) {
      final k = ((t - p.debut) / .3).clamp(0.0, 1.0);
      final gros = k < .35 ? 1 + k / .35 * .25 : 1.25 * (1 - (k - .35) / .65);
      if (gros <= 0) continue;
      dessinerPiece(cv, p.q, p.o, gros, 1, 1, 0, alpha: 1 - k * .6);
    }
  }

  void dessinerPiece(Canvas cv, Piece q, Offset o, double gros, double sx,
      double sy, double angle,
      {double alpha = 1}) {
    final taille = c * (q.estObstacle ? .96 : .92) * gros;
    // les speciaux brillent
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
            ])
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, taille * .08));
      cv.restore();
    } else if (q.special == bombe) {
      cv.drawCircle(
          o,
          taille * (.5 + .04 * sin(t * 6)),
          Paint()
            ..shader = ui.Gradient.radial(o, taille * .55,
                const [Color(0xCCFFE066), Color(0x00FFB300)]));
    } else if (q.estSpecial) {
      cv.drawCircle(
          o,
          taille * .5,
          Paint()
            ..shader = ui.Gradient.radial(o, taille * .55, [
              couleurDe(q).withOpacity(.75),
              couleurDe(q).withOpacity(0)
            ]));
    }
    cv.save();
    cv.translate(o.dx, o.dy);
    cv.rotate(angle);
    cv.scale(sx, sy);
    final r = Rect.fromCenter(center: Offset.zero, width: taille, height: taille);
    poserImage(cv, imageAnimal(q), r, alpha: alpha);
    if (q.estObstacle && q.type == caisse && q.vie == 1) {
      // la caisse est fendue
      final f = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = taille * .04
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(60, 25, 5, .8 * alpha);
      cv.drawPath(
          Path()
            ..moveTo(-taille * .3, -taille * .35)
            ..lineTo(-taille * .05, -taille * .05)
            ..lineTo(-taille * .15, taille * .12)
            ..lineTo(taille * .2, taille * .38),
          f);
    }
    if (q.chaine) {
      poserImage(cv, 'o_chaines', r.inflate(taille * .04), alpha: alpha);
    }
    if (q.special == rayeH || q.special == rayeV) {
      // des bandes de lumiere qui defilent
      cv.save();
      if (q.special == rayeV) cv.rotate(pi / 2);
      cv.clipRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset.zero, width: taille * .9, height: taille * .9),
          Radius.circular(taille * .3)));
      final dec = (t * .6 % 1) * taille * .3;
      for (var k = -3; k <= 3; k++) {
        cv.drawRect(
            Rect.fromLTWH(-taille, k * taille * .3 + dec - taille * .05,
                taille * 2, taille * .1),
            Paint()..color = Color.fromRGBO(255, 255, 255, .45 * alpha));
      }
      cv.restore();
    }
    if (q.special == bombe) {
      for (var k = 0; k < 5; k++) {
        final a = t * 2.4 + k * pi * 2 / 5;
        cv.drawCircle(Offset(cos(a), sin(a)) * taille * .48, taille * .05,
            Paint()..color = Color.fromRGBO(255, 236, 140, alpha));
      }
    }
    cv.restore();
  }

  void dessinerEffets(Canvas cv) {
    for (final r in rayons) {
      final k = ((t - r.debut) / .45).clamp(0.0, 1.0);
      final a = 1 - k;
      final p = Paint()
        ..color = r.c.withOpacity(.85 * a)
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .12);
      switch (r.sorte) {
        case rayeH:
          p.strokeWidth = c * (.5 + k * .4);
          cv.drawLine(Offset(ox, r.o.dy), Offset(ox + niv.w * c, r.o.dy), p);
        case rayeV:
          p.strokeWidth = c * (.5 + k * .4);
          cv.drawLine(Offset(r.o.dx, oy), Offset(r.o.dx, oy + niv.h * c), p);
        case bombe:
          p
            ..style = PaintingStyle.stroke
            ..strokeWidth = c * .35 * a;
          cv.drawCircle(r.o, c * (.5 + k * 2.2), p);
        case loup:
          p.strokeWidth = c * .14;
          for (final o in r.cibles) {
            cv.drawLine(r.o, Offset.lerp(r.o, o, min(1.0, k * 2.5))!, p);
          }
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
        default:
          cv.drawCircle(e.p, e.taille * (.5 + a * .5),
              Paint()..color = e.c.withOpacity(a));
      }
    }
    // les bebes liberes s'envolent vers l'objectif
    for (final l in liberes) {
      final k = ((t - l.debut) / 1.0).clamp(0.0, 1.0);
      final but = Offset(ecran.width / 2, 70);
      final o = Offset.lerp(l.de, but, Curves.easeInCubic.transform(k))! -
          Offset(0, sin(k * pi) * c * 2);
      final s = c * (.7 + sin(k * pi) * .5) * (1 - k * .5);
      poserImage(cv, 'b_${nomsAnimaux[l.type]}',
          Rect.fromCenter(center: o, width: s, height: s));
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
        Objectif.score => [
            puce('u_etoile', '${niv.quantite}', fait: g.score >= niv.quantite)
          ],
        Objectif.collecte => [
            for (final k in niv.cibles)
              puce('b_${nomsAnimaux[k]}',
                  '${max(0, niv.quantite - g.collecte[k])}',
                  fait: g.collecte[k] >= niv.quantite)
          ],
        Objectif.glace => [
            puce('o_glace', '${g.glace.fold<int>(0, (a, b) => a + b)}',
                fait: g.glace.every((x) => x == 0))
          ],
        Objectif.obstacles => [
            puce('o_caisse', '${g.obstaclesRestants}',
                fait: g.obstaclesRestants == 0)
          ],
      };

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
              c = min((ecran.width - 22) / niv.w,
                  (ecran.height - haut - basH) / niv.h);
              ox = (ecran.width - c * niv.w) / 2;
              oy = haut + (ecran.height - haut - basH - c * niv.h) / 2;
              return Stack(children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => toucher(d.localPosition),
                    onPanStart: (d) {
                      depart = caseSous(d.localPosition);
                      debutDoigt = d.localPosition;
                    },
                    onPanUpdate: (d) => glisserDoigt(d.localPosition),
                    onPanEnd: (_) => depart = null,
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
