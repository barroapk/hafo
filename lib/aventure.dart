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
  'ile_ferme_flou',
  'ile_verger_flou',
  'i_etoile',
];

String imageAnimal(Piece q) =>
    q.special == loup ? 'b_loup' : 'b_${nomsAnimaux[q.type]}';

// les bonus que l'on paie avec des pattes d'or
enum Bonus { marteau, tornade, hurlement }

const prixBonus = [1, 1, 2];
const nomsBonus = ['Coup de patte', 'Tornade', 'Hurlement'];
const iconesBonus = ['🐾', '🌪️', '🐺'];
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
  double vie;
  final double duree, taille;
  final Color c;
  final bool etoile;
  Etincelle(this.p, this.v, this.duree, this.taille, this.c, this.etoile)
      : vie = duree;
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
  var pret = false, occupe = false, fini = false, secours = false;
  int? choisi, depart;
  Offset? debutDoigt;
  Bonus? bonusActif;
  double t = 0, dernierCoup = 0, tSecousse = 0;
  (int, int)? indice;
  int manche = 0, pattesVues = 0;
  final mouv = <int, Glisse>{};
  final apparus = <int, double>{};
  final atterris = <int, double>{};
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
        niveauActuel * 131 + manche * 7);
    coups = niv.coups;
    pattesVues = 0;
    occupe = false;
    fini = false;
    secours = false;
    choisi = null;
    bonusActif = null;
    indice = null;
    mouv.clear();
    apparus.clear();
    atterris.clear();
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
      e.v = e.v * (1 - 1.8 * dt) + Offset(0, e.etoile ? 260 * dt : 60 * dt);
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
    }
    vue.value++;
  }

  Future<void> pause(double s) =>
      Future.delayed(Duration(milliseconds: (s * 1000).round()));

  // ---------- reperes ----------
  Offset caseG(int i) => Offset((i % niv.w).toDouble(), (i ~/ niv.w).toDouble());
  Offset versEcran(Offset g) => Offset(ox + (g.dx + .5) * c, oy + (g.dy + .5) * c);
  Offset centre(int i) => versEcran(caseG(i));
  int? caseSous(Offset o) {
    final x = ((o.dx - ox) / c).floor(), y = ((o.dy - oy) / c).floor();
    if (x < 0 || y < 0 || x >= niv.w || y >= niv.h) return null;
    final i = y * niv.w + x;
    return niv.forme[i] ? i : null;
  }

  void glisser(Piece q, Offset de, Offset a, double duree, {bool chute = false}) {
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
      // aller-retour : ca ne marche pas
      HapticFeedback.selectionClick();
      glisser(qa, caseG(a), caseG(b), .13);
      glisser(qb, caseG(b), caseG(a), .13);
      await pause(.14);
      glisser(qa, caseG(b), caseG(a), .16);
      glisser(qb, caseG(a), caseG(b), .16);
      await pause(.17);
      occupe = false;
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => coups--);
    glisser(qa, caseG(a), caseG(b), .16);
    glisser(qb, caseG(b), caseG(a), .16);
    await pause(.17);
    final combo = g.estCombo(a, b);
    g.echanger(a, b);
    final e = combo ? g.combo(a, b) : g.etape(1, [a, b]);
    if (combo) tSecousse = .25;
    await cascade(e);
    occupe = false;
    dernierCoup = t;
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
      bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c / 2), 'Mélange !',
          t, 34, const Color(0xFF7FD6FF)));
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
    const mots = ['Bien !', 'Super !', 'Génial !', 'Incroyable !', 'Hurlement !!'];
    final mot = mots[min(chaine - 3, mots.length - 1)];
    bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c * .45), mot, t, 44,
        const Color(0xFFFFE14A)));
    HapticFeedback.mediumImpact();
  }

  Color couleurDe(Piece q) =>
      q.special == loup ? Colors.white : Color(couleursAnimaux[q.type]);

  Future<void> montrer(Effacement e) async {
    var somme = Offset.zero;
    for (final (i, q) in e.partis) {
      final o = centre(i);
      somme += o;
      partants.add(Partant(q, o, t));
      for (var k = 0; k < 3; k++) {
        final a = hasard.nextDouble() * pi * 2, v = 60 + hasard.nextDouble() * 140;
        etincelles.add(Etincelle(o, Offset(cos(a), sin(a)) * v,
            .45 + hasard.nextDouble() * .3, c * (.08 + hasard.nextDouble() * .08),
            couleurDe(q), k == 0));
      }
    }
    for (final (i, sp, cibles) in e.effets) {
      final col = sp == loup ? Colors.white : const Color(0xFFFFF4C2);
      rayons.add(Rayon(sp, centre(i), [for (final d in cibles) centre(d)], t, col));
      if (sp == bombe || sp == loup) tSecousse = .2;
    }
    for (final (_, q) in e.crees) {
      apparus[q.id] = t;
    }
    for (final i in e.glaceCassee) {
      final o = centre(i);
      for (var k = 0; k < 5; k++) {
        final a = hasard.nextDouble() * pi * 2, v = 80 + hasard.nextDouble() * 120;
        etincelles.add(Etincelle(o, Offset(cos(a), sin(a)) * v, .5,
            c * (.06 + hasard.nextDouble() * .07), const Color(0xFFCFF3FF), false));
      }
    }
    for (final i in e.liberes) {
      liberes.add(Libere(niv.couleurs[hasard.nextInt(niv.couleurs.length)],
          centre(i), t));
    }
    if (e.partis.isNotEmpty && e.points > 0) {
      bulles.add(Bulle(somme / e.partis.length.toDouble(), '+${e.points}', t,
          20 + min(14, e.chaine * 3).toDouble(), Colors.white));
    }
    if (e.crees.any((x) => x.$2.special == loup)) {
      bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c * .3),
          'Loup Blanc !', t, 40, Colors.white));
    }
    // la jauge des combinaisons donne des pattes d'or
    final gagnees = g.combinaisons ~/ combinaisonsParPatte;
    if (gagnees > pattesVues) {
      pattes += gagnees - pattesVues;
      pattesVues = gagnees;
      sauver();
      bulles.add(Bulle(Offset(ecran.width * .2, ecran.height - 110),
          '+1 🐾', t, 30, const Color(0xFFFFD54A)));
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
  Future<void> utiliserBonus(Bonus b, int i) async {
    final q = g.p[i];
    if (q == null || occupe || fini) return;
    final prix = prixBonus[b.index];
    if (pattes < prix) return;
    occupe = true;
    setState(() {
      pattes -= prix;
      bonusActif = null;
    });
    sauver();
    HapticFeedback.heavyImpact();
    switch (b) {
      case Bonus.marteau:
        tSecousse = .2;
        await cascade(g.effacer([i], const {}, 1));
      case Bonus.tornade:
        g.melanger();
        for (var k = 0; k < niv.w * niv.h; k++) {
          final p = g.p[k];
          if (p != null) apparus[p.id] = t;
        }
        await pause(.4);
        await cascade(g.etape(1));
      case Bonus.hurlement:
        q.special = loup;
        apparus[q.id] = t;
        bulles.add(Bulle(centre(i), 'Awouuu !', t, 30, Colors.white));
        await pause(.5);
    }
    occupe = false;
    dernierCoup = t;
    verifierFin();
  }

  // ---------- objectifs et fin ----------
  bool objectifAtteint() => switch (niv.objectif) {
        Objectif.score => g.score >= niv.quantite,
        Objectif.collecte => niv.cibles.every((k) => g.collecte[k] >= niv.quantite),
        Objectif.glace => g.glace.every((x) => x == 0),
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
    bulles.add(Bulle(Offset(ecran.width / 2, oy + niv.h * c * .4), 'Bravo !', t,
        52, const Color(0xFFFFE14A)));
    await pause(1.0);
    // le hurlement final : chaque coup restant lance un animal raye
    var n = 0;
    while (coups > 0 && mounted && m == manche) {
      setState(() => coups--);
      if (n < 12) {
        final libres = [
          for (var i = 0; i < niv.w * niv.h; i++)
            if (g.p[i] != null && g.p[i]!.special == aucun) i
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
    noterEtoiles(niveauActuel, etoiles);
    await pause(.4);
    if (!mounted) return;
    await panneau<void>(
      context,
      'Niveau $niveauActuel réussi !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var k = 0; k < 3; k++)
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 500 + k * 350),
                curve: Curves.elasticOut,
                builder: (_, v, enfant) => Transform.scale(
                    scale: k < etoiles ? v : 1, child: enfant),
                child: Opacity(
                  opacity: k < etoiles ? 1 : .25,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: k == 1 ? 14 : 0),
                    child: Image.asset('${dossier}i_etoile.webp',
                        width: k == 1 ? 74 : 58),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('${g.score} points',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        if (g.libres > 0)
          Text('${g.libres} bébés libérés de la glace',
              style: const TextStyle(fontSize: 15)),
        Text('🐾 $pattes pattes d\'or', style: const TextStyle(fontSize: 15)),
      ]),
      (ctx) => [
        Bouton3D(
          action: () => Navigator.pop(ctx),
          enfant: const Text('Niveau suivant', style: texteBouton),
        ),
      ],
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
    await pause(.6);
    if (!mounted || m != manche) return;
    final plus = await panneau<bool>(
      context,
      'Plus de coups !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('${dossier}b_loup.webp', height: 110),
        const SizedBox(height: 6),
        Text(texteObjectif(),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
      ]),
      (ctx) => [
        Bouton3D(
          haut: const Color(0xFFFFB74D),
          bas: const Color(0xFFE06A12),
          action: () => Navigator.pop(ctx, false),
          enfant: const Text('Réessayer', style: texteBouton),
        ),
        if (!secours && pattes >= 3)
          Bouton3D(
            action: () => Navigator.pop(ctx, true),
            enfant: const Text('+5 coups (3 🐾)', style: texteBouton),
          ),
      ],
    );
    if (!mounted || m != manche) return;
    setState(() {
      if (plus == true) {
        pattes -= 3;
        sauver();
        secours = true;
        coups += 5;
        fini = false;
      } else {
        charger();
      }
    });
    if (plus != true) presenter();
  }

  String texteObjectif() => switch (niv.objectif) {
        Objectif.score => 'Fais ${niv.quantite} points en ${niv.coups} coups.',
        Objectif.collecte =>
          'Ramasse ${niv.quantite} × ${niv.cibles.map((k) => nomsAnimaux[k]).join(' et ')} en ${niv.coups} coups.',
        Objectif.glace =>
          'Brise toute la glace et libère les bébés en ${niv.coups} coups.',
      };

  Future<void> presenter() async {
    if (!mounted) return;
    final m = manche;
    await pause(.7);
    if (!mounted || m != manche) return;
    await panneau<void>(
      context,
      'Niveau $niveauActuel',
      Column(mainAxisSize: MainAxisSize.min, children: [
        if (niv.sorte >= difficile)
          Text(niv.sorte == tresDifficile ? 'TRÈS DIFFICILE' : 'DIFFICILE',
              style: const TextStyle(
                  color: Color(0xFFE53935),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, children: [
          for (final k in niv.objectif == Objectif.collecte
              ? niv.cibles
              : [niv.couleurs.first])
            Image.asset(
                niv.objectif == Objectif.collecte
                    ? '${dossier}b_${nomsAnimaux[k]}.webp'
                    : '${dossier}b_loup.webp',
                height: 76),
        ]),
        const SizedBox(height: 8),
        Text(texteObjectif(),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
      ]),
      (ctx) => [
        Bouton3D(
          action: () => Navigator.pop(ctx),
          enfant: const Text('Jouer !', style: texteBouton),
        ),
      ],
    );
    dernierCoup = t;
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
    if (d == null || o0 == null || occupe || fini || bonusActif != null) return;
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
                  ..color = Color.fromRGBO(40, 20, 80, a))),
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

  void peindre(Canvas cv, Size taille) {
    if (!pret) return;
    // le fond : l'ile floue, un peu assombrie
    final fond = (niveauActuel - 1) ~/ 20 % 2 == 0 ? 'ile_ferme_flou' : 'ile_verger_flou';
    final im = art[fond]!;
    final k = max(taille.width / im.width, taille.height / im.height);
    final rect = Rect.fromCenter(
        center: taille.center(Offset.zero),
        width: im.width * k,
        height: im.height * k);
    poserImage(cv, fond, rect);
    cv.drawRect(Offset.zero & taille, Paint()..color = const Color(0x33102050));
    if (tSecousse > 0) {
      final f = tSecousse * 18;
      cv.translate((hasard.nextDouble() - .5) * f, (hasard.nextDouble() - .5) * f);
    }
    dessinerPlateau(cv);
    dessinerAnimaux(cv);
    dessinerEffets(cv);
  }

  void dessinerPlateau(Canvas cv) {
    final w = niv.w;
    final cadre = Path();
    for (var i = 0; i < w * niv.h; i++) {
      if (!niv.forme[i]) continue;
      cadre.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: centre(i), width: c * 1.12, height: c * 1.12),
          Radius.circular(c * .28)));
    }
    // un cadre de verre lumineux autour du plateau
    cv.drawPath(
        cadre,
        Paint()
          ..color = const Color(0x66FFFFFF)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .18));
    cv.drawPath(cadre, Paint()..color = const Color(0xCC1B2A6B));
    for (var i = 0; i < w * niv.h; i++) {
      if (!niv.forme[i]) continue;
      final r = Rect.fromCenter(center: centre(i), width: c * .96, height: c * .96);
      final clair = ((i % w) + (i ~/ w)).isEven;
      cv.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(c * .2)),
          Paint()..color = clair ? const Color(0x3399C8FF) : const Color(0x1F99C8FF));
      final gl = g.glace[i];
      if (gl > 0) {
        // la glace : un bloc bleu clair, plus epais avec 2 couches
        final rr = RRect.fromRectAndRadius(r.deflate(c * .02), Radius.circular(c * .18));
        cv.drawRRect(
            rr,
            Paint()
              ..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, gl == 2
                  ? const [Color(0xFFB8ECFF), Color(0xFF5FB8F0)]
                  : const [Color(0xFFE4F8FF), Color(0xFF9ED8F7)]));
        cv.drawRRect(
            rr.deflate(c * .06),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = c * .04
              ..color = const Color(0xAAFFFFFF));
        // un reflet
        cv.drawLine(
            r.topLeft + Offset(c * .2, c * .55),
            r.topLeft + Offset(c * .55, c * .2),
            Paint()
              ..strokeWidth = c * .07
              ..strokeCap = StrokeCap.round
              ..color = const Color(0x99FFFFFF));
        if (gl == 1) {
          // des fissures : bientot cassee
          final f = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = c * .025
            ..color = const Color(0xAA4A9AD0);
          final o = r.center;
          cv.drawPath(
              Path()
                ..moveTo(o.dx + c * .38, o.dy - c * .3)
                ..lineTo(o.dx + c * .1, o.dy - c * .02)
                ..lineTo(o.dx + c * .2, o.dy + c * .18)
                ..lineTo(o.dx - c * .05, o.dy + c * .38),
              f);
        }
      }
    }
    cv.drawPath(
        cadre,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0x99FFFFFF));
  }

  Offset positionDe(Piece q, int i) {
    final m = mouv[q.id];
    if (m == null) return caseG(i);
    final k = ((t - m.debut) / m.duree).clamp(0.0, 1.0);
    if (t < m.debut) return m.de;
    final u = m.chute ? Curves.easeInQuad.transform(k) : Curves.easeInOut.transform(k);
    return Offset.lerp(m.de, m.a, u)!;
  }

  void dessinerAnimaux(Canvas cv) {
    final w = niv.w;
    // les animaux qui arrivent du ciel restent dans le cadre
    cv.save();
    cv.clipRect(Rect.fromLTWH(ox - c * .1, oy - c * .1, w * c + c * .2, niv.h * c + c * .2));
    final ind = indice;
    for (var i = 0; i < w * niv.h; i++) {
      final q = g.p[i];
      if (q == null) continue;
      final o = versEcran(positionDe(q, i));
      var sx = 1.0, sy = 1.0, angle = 0.0;
      // il respire
      final ph = q.id * 1.7;
      sy += .03 * sin(t * 2.6 + ph);
      sx -= .015 * sin(t * 2.6 + ph);
      // il s'ecrase un peu en arrivant
      final at = atterris[q.id];
      if (at != null && t >= at && t < at + .16) {
        final kk = sin((t - at) / .16 * pi);
        sy -= .16 * kk;
        sx += .12 * kk;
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
    final taille = c * .94 * gros;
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
    } else if (q.special != aucun) {
      cv.drawCircle(
          o,
          taille * .5,
          Paint()
            ..shader = ui.Gradient.radial(
                o, taille * .55, [couleurDe(q).withOpacity(.75), couleurDe(q).withOpacity(0)]));
    }
    cv.save();
    cv.translate(o.dx, o.dy);
    cv.rotate(angle);
    cv.scale(sx, sy);
    poserImage(cv, imageAnimal(q),
        Rect.fromCenter(center: Offset.zero, width: taille, height: taille),
        alpha: alpha);
    if (q.special == rayeH || q.special == rayeV) {
      // des bandes de lumiere qui defilent
      cv.save();
      if (q.special == rayeV) cv.rotate(pi / 2);
      cv.clipRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: taille * .9, height: taille * .9),
          Radius.circular(taille * .3)));
      final dec = (t * .6 % 1) * taille * .3;
      for (var k = -3; k <= 3; k++) {
        cv.drawRect(
            Rect.fromLTWH(-taille, k * taille * .3 + dec - taille * .05, taille * 2,
                taille * .1),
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
      if (e.etoile) {
        poserImage(cv, 'i_etoile', Rect.fromCircle(center: e.p, radius: e.taille * 1.6),
            alpha: a);
      } else {
        cv.drawCircle(e.p, e.taille * (.5 + a * .5), Paint()..color = e.c.withOpacity(a));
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
      ecrire(cv, b.texte, b.p - Offset(0, k * 40), b.taille * max(.2, gros), b.c,
          alpha: (1 - k) * 2);
    }
  }

  // ---------- l'interface ----------
  Widget puce(Widget icone, String texte, {bool fait = false}) => Container(
        padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
        decoration: BoxDecoration(
          color: const Color(0x55FFFFFF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x99FFFFFF)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 30, height: 30, child: icone),
          const SizedBox(width: 4),
          fait
              ? const Icon(Icons.check_circle, color: Color(0xFF4CE07A), size: 22)
              : Text(texte, style: texteBouton.copyWith(fontSize: 17)),
        ]),
      );

  List<Widget> puces() {
    if (niv.objectif == Objectif.score) {
        return [
          puce(Image.asset('${dossier}i_etoile.webp'), '${niv.quantite}',
              fait: g.score >= niv.quantite)
        ];
    }
    if (niv.objectif == Objectif.collecte) {
        return [
          for (final k in niv.cibles)
            puce(Image.asset('${dossier}b_${nomsAnimaux[k]}.webp'),
                '${max(0, niv.quantite - g.collecte[k])}',
                fait: g.collecte[k] >= niv.quantite)
        ];
    }
    final reste = g.glace.fold<int>(0, (a, b) => a + b);
        return [
          puce(
              Container(
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFFE4F8FF), Color(0xFF6CC3F5)]),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white, width: 1.5)),
              ),
              '$reste',
              fait: reste == 0)
        ];
  }

  Widget barreScore() {
    final maxi = niv.etoiles[2] * 1.1;
    final part = (g.score / maxi).clamp(0.0, 1.0);
    return LayoutBuilder(builder: (context, k) {
      final l = k.maxWidth;
      return SizedBox(
        height: 22,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
              top: 6,
              bottom: 6,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: const Color(0x66001040),
                      borderRadius: BorderRadius.circular(6)))),
          Positioned(
            left: 0,
            top: 6,
            bottom: 6,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: l * part,
              decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFF9BE85A), Color(0xFFFFE14A)]),
                  borderRadius: BorderRadius.circular(6)),
            ),
          ),
          for (var e = 0; e < 3; e++)
            if (niv.etoiles[e] > 0)
              Positioned(
                left: l * niv.etoiles[e] / maxi - 11,
                top: 0,
                child: Opacity(
                  opacity: g.score >= niv.etoiles[e] ? 1 : .35,
                  child: Image.asset('${dossier}i_etoile.webp', width: 22),
                ),
              ),
        ]),
      );
    });
  }

  Widget entete() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Image.asset('${dossier}ic_retour.webp', width: 40, height: 40),
          ),
          const SizedBox(width: 6),
          // les coups qui restent
          Container(
            width: 64,
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: coups <= 5
                      ? const [Color(0xFFFF7A6B), Color(0xFFB3261E)]
                      : const [Color(0xFF6CC6FF), Color(0xFF1668C9)]),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xCCFFFFFF), width: 1.5),
            ),
            child: Column(children: [
              Text('$coups', style: texteBouton.copyWith(fontSize: 24, height: 1)),
              Text('coups', style: texteBouton.copyWith(fontSize: 10, height: 1.1)),
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              decoration: BoxDecoration(
                color: const Color(0x66102060),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0x88FFFFFF)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Text('Niv. $niveauActuel',
                      style: texteBouton.copyWith(fontSize: 13)),
                  const Spacer(),
                  Text('${g.score}', style: texteBouton.copyWith(fontSize: 15)),
                ]),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: puces()),
                const SizedBox(height: 2),
                barreScore(),
              ]),
            ),
          ),
        ]),
      );

  Widget boutonBonus(Bonus b) {
    final actif = bonusActif == b;
    final possible = pattes >= prixBonus[b.index] && !fini;
    return GestureDetector(
      onTap: !possible
          ? null
          : () {
              HapticFeedback.selectionClick();
              if (b == Bonus.tornade) {
                utiliserBonus(b, g.p.indexWhere((q) => q != null));
                return;
              }
              setState(() => bonusActif = actif ? null : b);
            },
      child: Opacity(
        opacity: possible ? 1 : .45,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 62,
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: actif ? const Color(0xCCFFD54A) : const Color(0x55102060),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: actif ? Colors.white : const Color(0x88FFFFFF), width: actif ? 2.5 : 1.2),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(iconesBonus[b.index], style: const TextStyle(fontSize: 24)),
            Text('${prixBonus[b.index]} 🐾',
                style: texteBouton.copyWith(fontSize: 11)),
          ]),
        ),
      ),
    );
  }

  Widget bas() {
    final jauge = (g.combinaisons % combinaisonsParPatte) / combinaisonsParPatte;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (bonusActif != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('${nomsBonus[bonusActif!.index]} : touche un animal',
                style: texteBouton.copyWith(fontSize: 14)),
          ),
        Row(children: [
          // la jauge des combinaisons : pleine = une patte d'or
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
            decoration: BoxDecoration(
              color: const Color(0x55102060),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x88FFFFFF)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Stack(alignment: Alignment.center, children: [
                SizedBox(
                  width: 38,
                  height: 38,
                  child: CircularProgressIndicator(
                    value: jauge,
                    strokeWidth: 5,
                    backgroundColor: const Color(0x44FFFFFF),
                    valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD54A)),
                  ),
                ),
                const Text('🐾', style: TextStyle(fontSize: 18)),
              ]),
              const SizedBox(width: 6),
              Text('$pattes', style: texteBouton.copyWith(fontSize: 20)),
            ]),
          ),
          const Spacer(),
          for (final b in Bonus.values) ...[
            boutonBonus(b),
            const SizedBox(width: 6),
          ],
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1D3A7A),
      body: !pret
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(builder: (context, k) {
              ecran = Size(k.maxWidth, k.maxHeight);
              final pad = MediaQuery.of(context).padding;
              final haut = pad.top + 128, basH = pad.bottom + 104;
              c = min((ecran.width - 20) / niv.w,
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
                    child: CustomPaint(
                        size: ecran, painter: _Peintre(this)),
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
