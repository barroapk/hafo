import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart';

const planches = ['a_mouton', 'a_poule', 'a_cochon', 'a_lapin'];

const imagesJeu = [
  'a_mouton', 'a_poule', 'a_cochon', 'a_lapin', 'd_grange', 'd_arbre',
  'd_sapin', 'd_buisson', 'd_foin', 'd_cloture', 'd_poussiere', 'd_herbe',
  'd_fleur_b', 'd_fleur_r', 'd_fleur_j', 'feuille', 'd_buches', 'i_etoile',
  'h_loup1', 'h_loup2', 'h_loup3', 'h_loup4',
];

// l'image du heros suit son evolution
String imageHeros(int n) => n < 60
    ? 'h_loup1'
    : n < 150
        ? 'h_loup2'
        : n < 500
            ? 'h_loup3'
            : 'h_loup4';

// le plateau est legerement penche, comme une vraie ferme vue d'en haut
const penche = -0.12;

// positions de tout ce qui est a l'ecran
class Geo {
  final Size taille;
  final int w, h;
  late final double tw, s, rayon;
  late final Rect plateau, piste, grange; // plateau et piste : avant de pencher
  late final Offset porte, milieu;
  late final List<Offset> tour, allee;

  Geo(this.taille, this.w, this.h) {
    final l = taille.width, ht = taille.height;
    tw = (l * .055).clamp(16.0, 26.0);
    final haut = ht * .1;
    final bas = ht - 84;
    final dispo = bas - haut - 2 * tw;
    final co = cos(penche), si = sin(penche).abs();
    s = min((l - 1.7 * tw) / (w * co + h * si), dispo / (h * co + w * si));
    milieu = Offset(l / 2, haut + tw + dispo / 2);
    plateau = Rect.fromCenter(center: milieu, width: s * w, height: s * h);
    piste = plateau.inflate(tw * .5 + 1);
    rayon = tw * 2;
    final im = art['d_grange']!;
    final gl = l * .3, gh = gl * im.height / im.width;
    grange = Rect.fromLTWH(
        l - gl * .84, max(-gh * .22, hautPiste - tw * .9 - gh * .86), gl, gh);
    porte = Offset(grange.left + gl * .36, grange.top + gh * .82);
    final m = (Path()
          ..addRRect(RRect.fromRectAndRadius(piste, Radius.circular(rayon))))
        .computeMetrics()
        .first;
    tour = [
      for (var i = 0; i < 160; i++)
        ecran(m.getTangentForOffset(m.length * i / 160)!.position)
    ];
    // le chemin sinueux vers la grange
    final dep = ecran(Offset(milieu.dx - plateau.width * .1, piste.top));
    final sinueux = (Path()
          ..moveTo(dep.dx, dep.dy)
          ..cubicTo(dep.dx + l * .22, dep.dy - tw * 1.2, porte.dx - tw * 2.8,
              porte.dy + tw * 1.6, porte.dx, porte.dy))
        .computeMetrics()
        .first;
    allee = [
      for (var i = 0; i <= 30; i++)
        sinueux.getTangentForOffset(sinueux.length * i / 30)!.position
    ];
  }

  double get hautPiste => ecran(Offset(
          milieu.dx + plateau.width * .3, piste.top - tw * .55))
      .dy;

  // tourne un vecteur comme le plateau
  Offset tourner(Offset d, [double a = penche]) => Offset(
      d.dx * cos(a) - d.dy * sin(a), d.dx * sin(a) + d.dy * cos(a));
  Offset ecran(Offset p) => milieu + tourner(p - milieu);
  Offset local(Offset p) => milieu + tourner(p - milieu, -penche);

  Offset caseLocale(int c) => Offset(
      plateau.left + (c % w + .5) * s, plateau.top + (c ~/ w + .5) * s);
  Offset centre(int c) => ecran(caseLocale(c));
  // le milieu du corps, a partir de la position (locale) de la tete
  Offset corps(Bete b, Offset tete) => b.longueur == 1
      ? tete
      : tete - Offset(pasX[b.dir].toDouble(), pasY[b.dir].toDouble()) * (s * .5);
  double tBete(Bete b) => s *
      (b.espece == heros
          ? 1.75
          : b.longueur == 1
              ? 1.85
              : 2.37);

  // le plus court chemin entre deux points en suivant la piste
  List<Offset> surPiste(Offset a, Offset b) {
    int proche(Offset o) {
      var meilleur = 0;
      var d = double.infinity;
      for (var i = 0; i < tour.length; i++) {
        final e = (tour[i] - o).distanceSquared;
        if (e < d) {
          d = e;
          meilleur = i;
        }
      }
      return meilleur;
    }

    final i = proche(a), j = proche(b), n = tour.length;
    final avant = (j - i + n) % n;
    final sens = avant <= n - avant ? 1 : -1;
    final res = <Offset>[];
    var k = i;
    while (k != j) {
      k = (k + sens + n) % n;
      res.add(tour[k]);
    }
    res.add(b);
    return res;
  }
}

// un animal qui court vers la grange
class Acteur {
  final Bete b;
  Offset p;
  double taille;
  int dir;
  double dist = 0, v = 0;
  final file = <(Offset, double)>[];
  Acteur(this.b, this.p, this.taille) : dir = b.dir;

  bool get marche => file.isNotEmpty;

  void suivre(List<(Offset, double)> points, double duree) {
    var long = 0.0;
    var q = p;
    for (final (o, _) in points) {
      long += (o - q).distance;
      q = o;
    }
    v = max(long / duree, 40.0);
    file
      ..clear()
      ..addAll(points);
  }

  void avancer(double dt) {
    if (file.isEmpty) return;
    var reste = v * dt;
    while (reste > 0 && file.isNotEmpty) {
      final (o, cible) = file.first;
      final d = o - p;
      final l = d.distance;
      if (l > .8) {
        dir = d.dx.abs() > d.dy.abs()
            ? (d.dx > 0 ? 1 : 3)
            : (d.dy > 0 ? 2 : 0);
      }
      if (l <= reste) {
        p = o;
        taille = cible;
        reste -= l;
        dist += l;
        file.removeAt(0);
      } else {
        p += d / l * reste;
        taille += (cible - taille) * (reste / l);
        dist += reste;
        reste = 0;
      }
    }
  }
}

// un animal qui glisse sur le plateau (avance, ou fait l'aller-retour du lapin)
class Glisse {
  final Offset de, a; // positions locales de la tete
  final double debut, duree;
  final bool peur;
  Glisse(this.de, this.a, this.debut, this.duree, this.peur);
}

// etoiles et confettis
class Eclat {
  Offset p, v;
  double vie;
  final double taille;
  final Color? couleur; // null = etoile
  Eclat(this.p, this.v, this.vie, this.taille, this.couleur);
}

class Montee {
  final Offset p;
  final String texte;
  double age = 0;
  Montee(this.p, this.texte);
}

class Poussiere {
  Offset p;
  final Offset v;
  final double rayon, duree;
  double vie;
  Poussiere(this.p, this.v, this.rayon, this.duree) : vie = duree;
}

class Jeu extends StatefulWidget {
  const Jeu({super.key});
  @override
  State<Jeu> createState() => _JeuState();
}

class _JeuState extends State<Jeu> with SingleTickerProviderStateMixin {
  late Niveau niv;
  late Etat etat;
  final historique = <Etat>[];
  var manche = 0, combo = 0;
  var fini = false, pret = false, secours = false;
  final coureurs = <Acteur>[]; // animaux sortis, en route vers la grange
  final glisses = <int, Glisse>{};
  final chocs = <int, double>{}; // petit ecrasement apres un choc
  final eclats = <Eclat>[];
  final montees = <Montee>[];
  final poussieres = <Poussiere>[];
  double tGrange = 9, tPouss = 0, tBravo = 9, derniereSortie = -99;
  double tRouge = 0, tBoum = 9;
  String bravo = '';
  Color bravoCouleur = const Color(0xFFFFDE28);
  final hasard = Random();
  int? secoue;
  double tSecoue = 0, t = 0, debut = 0;
  double chronoPerdu = 0; // secondes deja passees sur la bombe a chrono
  Geo? geo;
  ui.Picture? fond;
  final vue = ValueNotifier<int>(0);
  final zoom = TransformationController();
  late final Ticker horloge;

  @override
  void initState() {
    super.initState();
    charger();
    horloge = createTicker(tic)..start();
    chargerArt(imagesJeu).then((_) {
      if (!mounted) return;
      setState(() {
        pret = true;
        debut = t;
      });
      annoncer();
    });
  }

  @override
  void dispose() {
    horloge.dispose();
    vue.dispose();
    zoom.dispose();
    super.dispose();
  }

  void charger() {
    manche++;
    niv = fabriquer(niveauActuel);
    etat = depart(niv);
    historique.clear();
    coureurs.clear();
    glisses.clear();
    chocs.clear();
    eclats.clear();
    montees.clear();
    poussieres.clear();
    tGrange = 9;
    tBravo = 9;
    tRouge = 0;
    tBoum = 9;
    combo = 0;
    derniereSortie = -99;
    secoue = null;
    tSecoue = 0;
    fini = false;
    secours = false;
    chronoPerdu = 0;
    debut = t;
    geo = null;
    zoom.value = Matrix4.identity();
    if (niv.sorte >= difficile) {
      bravo = niv.sorte == tresDifficile ? 'Très difficile !' : 'Difficile !';
      bravoCouleur = niv.sorte == tresDifficile
          ? const Color(0xFFC77DFF)
          : const Color(0xFFFF5A4E);
      tBravo = -.6;
    }
  }

  Bete? get leHeros => herosDe(niv);

  // secondes restantes sur la bombe a chrono
  double get resteChrono {
    final h = leHeros;
    if (h == null || !h.chrono) return 0;
    return h.bombe! - chronoPerdu;
  }

  // ---------- animation, 60 fois par seconde ----------
  void tic(Duration ecoule) {
    final maintenant = ecoule.inMicroseconds / 1000000;
    final dt = min(maintenant - t, .05);
    t = maintenant;
    if (!pret) return;
    if (tSecoue > 0) tSecoue = max(0.0, tSecoue - dt);
    glisses.removeWhere((id, gl) {
      if (t < gl.debut + gl.duree) return false;
      if (!gl.peur) chocs[id] = .16;
      return true;
    });
    chocs.updateAll((_, v) => v - dt);
    chocs.removeWhere((_, v) => v <= 0);
    for (final a in coureurs) {
      a.avancer(dt);
    }
    coureurs.removeWhere((a) {
      if (a.marche) return false;
      eclater(a.p, 4);
      montees.add(Montee(a.p, '+1'));
      tGrange = 0;
      return true;
    });
    for (final e in eclats) {
      e.p += e.v * dt;
      e.v += Offset(0, 420 * dt);
      e.vie -= dt;
    }
    eclats.removeWhere((e) => e.vie <= 0);
    for (final m in montees) {
      m.age += dt;
    }
    montees.removeWhere((m) => m.age > 1);
    tBravo += dt;
    tGrange += dt;
    tBoum += dt;
    tRouge = max(0.0, tRouge - dt);
    // la bombe a chrono
    final h = leHeros;
    final devant = ModalRoute.of(context)?.isCurrent ?? true;
    if (h != null && h.chrono && !fini && devant && etat.pos[h.id] != null) {
      chronoPerdu += dt;
      if (resteChrono <= 0) {
        chronoPerdu = h.bombe!.toDouble();
        exploser();
      }
    }
    soulever(dt);
    if (!fini && etat.gagne && coureurs.isEmpty) victoire();
    vue.value++;
  }

  // de la poussiere derriere les animaux qui courent
  void nuage(Offset p, double taille, [int n = 1]) {
    for (var i = 0; i < n; i++) {
      poussieres.add(Poussiere(
          p +
              Offset((hasard.nextDouble() - .5) * taille * .5,
                  (hasard.nextDouble() - .2) * taille * .3),
          Offset((hasard.nextDouble() - .5) * 26,
              -6 - hasard.nextDouble() * 16),
          taille * (.17 + hasard.nextDouble() * .15),
          .45 + hasard.nextDouble() * .35));
    }
  }

  void soulever(double dt) {
    for (final d in poussieres) {
      d.vie -= dt;
      d.p += d.v * dt;
    }
    poussieres.removeWhere((d) => d.vie <= 0);
    tPouss += dt;
    if (tPouss < .05 || poussieres.length > 80) return;
    tPouss = 0;
    final g = geo;
    if (g == null) return;
    for (final a in coureurs) {
      if (!a.marche) continue;
      nuage(
          a.p -
              Offset(pasX[a.dir].toDouble(), pasY[a.dir].toDouble()) *
                  (a.taille * .34) +
              Offset(0, a.taille * .1),
          a.taille);
    }
    for (final e in glisses.entries) {
      final b = niv.betes[e.key];
      nuage(g.ecran(g.corps(b, teteLocale(b))), g.tBete(b) * .8);
    }
  }

  void eclater(Offset p, int n) {
    for (var i = 0; i < n; i++) {
      final a = hasard.nextDouble() * pi * 2;
      final f = 60 + hasard.nextDouble() * 120;
      eclats.add(Eclat(p, Offset(cos(a) * f, sin(a) * f - 140),
          .7 + hasard.nextDouble() * .4, 7 + hasard.nextDouble() * 9, null));
    }
  }

  void confettis() {
    final g = geo;
    if (g == null) return;
    const teintes = [
      Color(0xFFFF4D6D),
      Color(0xFFFFC300),
      Color(0xFF4CC9F0),
      Color(0xFF80ED99),
      Color(0xFFB15EFF)
    ];
    for (var i = 0; i < 60; i++) {
      final x = hasard.nextDouble() * g.taille.width;
      eclats.add(Eclat(
          Offset(x, g.taille.height * .35),
          Offset((hasard.nextDouble() - .5) * 180,
              -150 - hasard.nextDouble() * 330),
          1.6 + hasard.nextDouble(),
          6 + hasard.nextDouble() * 7,
          teintes[i % teintes.length]));
    }
  }

  // les sorties rapprochees : Super ! Genial ! Incroyable !
  void feliciter() {
    combo = t - derniereSortie < 1.5 ? combo + 1 : 0;
    derniereSortie = t;
    if (combo < 2) return;
    const mots = ['Super !', 'Génial !', 'Incroyable !', 'Champion !'];
    bravo = mots[min(combo - 2, mots.length - 1)];
    bravoCouleur = const Color(0xFFFFDE28);
    tBravo = 0;
  }

  // ---------- positions ----------
  // la position (locale) de la tete, animation comprise
  Offset teteLocale(Bete b) {
    final g = geo!;
    final gl = glisses[b.id];
    final p = etat.pos[b.id];
    if (gl == null) return g.caseLocale(p ?? b.depart);
    final k = ((t - gl.debut) / gl.duree).clamp(0.0, 1.0);
    if (gl.peur) {
      // aller vite, puis retour en courant
      final u = k < .45
          ? Curves.easeIn.transform(k / .45)
          : 1 - Curves.easeOut.transform((k - .45) / .55);
      return Offset.lerp(gl.de, gl.a, u)!;
    }
    return Offset.lerp(gl.de, gl.a, Curves.easeIn.transform(k))!;
  }

  // du plateau jusqu'a la grange : tout droit, la piste, puis le chemin
  List<(Offset, double)> trajet(Bete b, Offset tete) {
    final g = geo!;
    final gros = g.tBete(b) * (b.espece == heros ? 1.3 : 1);
    final q = g.corps(b, tete);
    final d = b.dir;
    final sortie = g.ecran(d == 0
        ? Offset(q.dx, g.piste.top)
        : d == 1
            ? Offset(g.piste.right, q.dy)
            : d == 2
                ? Offset(q.dx, g.piste.bottom)
                : Offset(g.piste.left, q.dy));
    return [
      (sortie, gros),
      for (final o in g.surPiste(sortie, g.allee.first)) (o, gros),
      for (final o in g.allee) (o, gros),
      (g.porte, gros * .45),
    ];
  }

  // ---------- jeu ----------
  void toucher(Offset o) {
    final g = geo;
    if (fini || !pret || g == null) return;
    final q = g.local(o);
    if (!g.plateau.inflate(g.s * .6).contains(q)) return;
    // l'animal dont une case est la plus proche du doigt
    Bete? choisi;
    var proche = g.s * 1.0;
    for (final b in niv.betes) {
      final p = etat.pos[b.id];
      if (p == null) continue;
      for (final c in casesDe(b, p, niv.w)) {
        final d = (g.caseLocale(c) - q).distance;
        if (d < proche) {
          proche = d;
          choisi = b;
        }
      }
    }
    if (choisi != null) jouer(choisi);
  }

  void jouer(Bete b) {
    final g = geo!;
    if (glisses.containsKey(b.id)) return;
    final coup = essayer(niv, etat, b);
    if (coup.sorte == Sorte.refus) {
      // il fait "non" de la tete
      HapticFeedback.selectionClick();
      setState(() {
        secoue = b.id;
        tSecoue = .45;
      });
      return;
    }
    historique.add(etat.copie());
    final de = g.caseLocale(coup.de), a = g.caseLocale(coup.a);
    switch (coup.sorte) {
      case Sorte.sortie:
        HapticFeedback.selectionClick();
        final acteur = Acteur(b, g.ecran(g.corps(b, de)), g.tBete(b));
        final points = trajet(b, de);
        var long = 0.0;
        var q = acteur.p;
        for (final (p, _) in points) {
          long += (p - q).distance;
          q = p;
        }
        acteur.suivre(points, (long / (g.s * 14)).clamp(.7, 1.5));
        coureurs.add(acteur);
        nuage(acteur.p, acteur.taille, 4);
        feliciter();
      case Sorte.avance:
        HapticFeedback.lightImpact();
        glisses[b.id] = Glisse(de, a, t, .05 + coup.pas * .06, false);
      case Sorte.peur:
        HapticFeedback.lightImpact();
        glisses[b.id] = Glisse(de, a, t, .25 + coup.pas * .1, true);
        montees.add(Montee(g.ecran(a), '!'));
      case Sorte.refus:
        break;
    }
    setState(() => appliquer(etat, b, coup));
    verifier();
  }

  void verifier() {
    if (etat.gagne) return; // la victoire arrive quand tous ont couru
    if (bombeEclate(niv, etat)) {
      exploser();
    } else if (coince(niv, etat)) {
      perdre('Coincé !', 'Plus aucun animal ne peut avancer.');
    }
  }

  void exploser() {
    if (fini) return;
    final g = geo;
    final h = leHeros;
    if (g != null && h != null) {
      final p = g.ecran(g.corps(h, teteLocale(h)));
      eclater(p, 14);
      nuage(p, g.s * 3, 12);
    }
    tBoum = 0;
    HapticFeedback.heavyImpact();
    perdre('La bombe a éclaté !', 'Il fallait faire sortir le loup plus vite.');
  }

  // annuler : on revient au coup d'avant
  void revenir([int n = 1]) {
    final g = geo;
    if (g == null || historique.isEmpty) return;
    Etat? avant;
    for (var i = 0; i < n && historique.isNotEmpty; i++) {
      avant = historique.removeLast();
    }
    final av = avant!;
    for (final b in niv.betes) {
      final p = av.pos[b.id];
      if (p != null && p != etat.pos[b.id]) eclater(g.centre(p), 3);
    }
    coureurs.removeWhere((a) => av.pos[a.b.id] != null);
    glisses.clear();
    etat = av;
    secoue = null;
  }

  Future<void> attendre(int m) async {
    for (var i = 0;
        i < 40 && mounted && m == manche && (coureurs.isNotEmpty || glisses.isNotEmpty);
        i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> perdre(String titre, String texte) async {
    fini = true;
    final m = manche;
    tRouge = 1.2;
    HapticFeedback.heavyImpact();
    await attendre(m);
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted || m != manche) return;
    final h = leHeros;
    final chrono = h != null && h.chrono && etat.pos[h.id] != null;
    final continuer = await panneau<bool>(
      context,
      titre,
      Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('${dossier}h_loup1.webp', height: 120),
        const SizedBox(height: 8),
        Text(texte,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
      ]),
      (c) => [
        Bouton3D(
          haut: const Color(0xFFFFB74D),
          bas: const Color(0xFFE06A12),
          action: () => Navigator.pop(c, false),
          enfant: const Text('Réessayer', style: texteBouton),
        ),
        if (!secours && (historique.isNotEmpty || chrono))
          Bouton3D(
            action: () => Navigator.pop(c, true),
            enfant: Text(chrono ? '+20 secondes' : 'Annuler 3 coups',
                style: texteBouton),
          ),
      ],
    );
    if (!mounted || m != manche) return;
    setState(() {
      if (continuer != true) {
        charger();
        return;
      }
      secours = true;
      fini = false;
      tRouge = 0;
      if (chrono) {
        chronoPerdu = max(0.0, chronoPerdu - 20);
      } else {
        revenir(3);
      }
    });
  }

  Future<void> victoire() async {
    fini = true;
    final m = manche;
    confettis();
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted || m != manche) return;
    await panneau<void>(
      context,
      'Bravo !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 900),
          curve: Curves.elasticOut,
          builder: (_, v, enfant) => Transform.scale(scale: v, child: enfant),
          child: Image.asset('$dossier${imageHeros(niveauActuel)}.webp',
              height: 140),
        ),
        const SizedBox(height: 8),
        Text('Tous les animaux sont sortis en ${etat.coups} coups.',
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
      ]),
      (c) => [
        Bouton3D(
          action: () => Navigator.pop(c),
          enfant: const Text('Niveau suivant', style: texteBouton),
        ),
      ],
    );
    if (!mounted || m != manche) return;
    setState(() {
      niveauActuel++;
      charger();
    });
    annoncer();
  }

  void annoncer() {
    const messages = {
      1: "Touchez un animal : il fonce du côté où il regarde. S'il est gêné, il s'arrête devant l'obstacle. Faites sortir tout le monde !",
      3: 'Le poussin est petit : il passe partout.',
      5: 'Les bottes de foin ne bougent jamais.',
      8: 'Le cochon est large : il bouche vite un passage.',
      10: "Le lapin est peureux : s'il est gêné, il revient en courant à sa place.",
      15: 'Le petit loup porte une bombe ! Faites-le sortir avant que le compteur arrive à 0. Chaque coup compte.',
      50: 'Cette fois, la bombe a un chrono : faites vite !',
    };
    final message = messages[niveauActuel];
    if (message == null || !mounted) return;
    const planchesMsg = {3: 'a_poule', 8: 'a_cochon', 10: 'a_lapin'};
    final planche = planchesMsg[niveauActuel];
    panneau<void>(
      context,
      niveauActuel == 1 ? 'Comment jouer' : 'Nouveau !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        if (niveauActuel == 15 || niveauActuel == 50)
          Image.asset('$dossier${imageHeros(niveauActuel)}.webp', height: 120)
        else if (niveauActuel == 5)
          Image.asset('${dossier}d_foin.webp', height: 90)
        else
          Vignette(planche ?? 'a_mouton', taille: 120),
        const SizedBox(height: 6),
        Text(message,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
      ]),
      (c) => [
        Bouton3D(
          action: () => Navigator.pop(c),
          enfant: const Text('Compris', style: texteBouton),
        ),
      ],
    );
  }

  // saut de test (appui long sur le numero du niveau) : a retirer avant publication
  void sauter() {
    const etapes = [3, 5, 8, 10, 15, 20, 30, 50, 60];
    setState(() {
      niveauActuel = etapes.firstWhere((e) => e > niveauActuel,
          orElse: () => niveauActuel + 10);
      charger();
    });
    annoncer();
  }
  // ---------- dessin du decor (une seule fois) ----------
  ui.Picture dessinerFond(Geo g) {
    final enregistreur = ui.PictureRecorder();
    final c = Canvas(enregistreur);
    final l = g.taille.width, ht = g.taille.height;
    // l'herbe est une image placee derriere tout l'ecran
    final r = Random(7);

    Paint trait(Color col, double e) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = e
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // dessine avec la meme inclinaison que le plateau
    void incline(void Function() dessin) {
      c.save();
      c.translate(g.milieu.dx, g.milieu.dy);
      c.rotate(penche);
      c.translate(-g.milieu.dx, -g.milieu.dy);
      dessin();
      c.restore();
    }

    // la grande piste de sable, le chemin vers la grange et la cour
    final aire = RRect.fromRectAndRadius(
        g.piste.inflate(g.tw * .55), Radius.circular(g.rayon + g.tw * .55));
    final chemin = Path()..moveTo(g.allee.first.dx, g.allee.first.dy);
    for (final o in g.allee) {
      chemin.lineTo(o.dx, o.dy);
    }
    incline(() => c.drawRRect(aire.shift(const Offset(0, 6)),
        Paint()..color = const Color(0x55283C00)));
    c.drawPath(chemin, trait(const Color(0xFFD6A064), g.tw * 1.4));
    incline(() => c.drawRRect(aire, trait(const Color(0xFFD6A064), 6)));
    incline(() => c.drawRRect(aire, Paint()..color = const Color(0xFFF4CE94)));
    c.drawPath(chemin, trait(const Color(0xFFF4CE94), g.tw * 1.18));
    for (var passe = 0; passe < 4; passe++) {
      for (final o in [...g.tour, ...g.allee]) {
        c.drawOval(
            Rect.fromCenter(
                center: o +
                    Offset((r.nextDouble() - .5) * g.tw * .9,
                        (r.nextDouble() - .5) * g.tw * .9),
                width: 1.5 + r.nextDouble() * 4,
                height: 1 + r.nextDouble() * 2.5),
            Paint()
              ..color = r.nextBool()
                  ? const Color(0x55BE864C)
                  : const Color(0x99FFECC4));
      }
    }

    // le damier : de petits carreaux, juste pour la decoration
    final bord = RRect.fromRectAndRadius(
        g.plateau.inflate(3), Radius.circular(g.tw * 1.5));
    incline(() {
      c.save();
      c.clipRRect(bord);
      c.drawRect(g.plateau.inflate(4), Paint()..color = const Color(0xFFECAE74));
      final q = g.s * .78;
      for (var j = 0; j * q < g.plateau.height + 8; j++) {
        for (var i = 0; i * q < g.plateau.width + 8; i++) {
          if ((i + j).isOdd) continue;
          c.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromLTWH(g.plateau.left - 3 + i * q,
                      g.plateau.top - 3 + j * q, q, q),
                  Radius.circular(q * .14)),
              Paint()..color = const Color(0xEBBEB85C));
        }
      }
      c.restore();
      c.drawRRect(bord, trait(const Color(0x96FFF0C8), 3));
    });

    // un cadre en bois autour du damier, avec de petits clous dores
    incline(() {
      final cadre = RRect.fromRectAndRadius(
          g.plateau.inflate(6), Radius.circular(g.tw * 1.6));
      // ombre douce a l'interieur
      for (var i = 0; i < 4; i++) {
        c.drawRRect(cadre.deflate(6 + i * 3.0),
            trait(Color.fromRGBO(90, 40, 0, .14 - i * .03), 3.5));
      }
      c.drawRRect(cadre.shift(const Offset(0, 4)),
          trait(const Color(0x55401800), 9));
      c.drawRRect(cadre, trait(const Color(0xFF8A4E22), 9));
      c.drawRRect(cadre, trait(const Color(0xFFCB8A4C), 6));
      c.drawRRect(cadre.deflate(1.4), trait(const Color(0xAAFFE3AE), 1.4));
      final tourCadre = (Path()..addRRect(cadre)).computeMetrics().first;
      final nb = (tourCadre.length / 42).floor();
      for (var i = 0; i < nb; i++) {
        final o = tourCadre.getTangentForOffset(tourCadre.length * i / nb)!.position;
        c.drawCircle(o, 3.2, Paint()..color = const Color(0xFF7A4210));
        c.drawCircle(o, 2.3, Paint()..color = const Color(0xFFFFD45A));
        c.drawCircle(o - const Offset(.7, .7), .9,
            Paint()..color = const Color(0xFFFFF6C8));
      }
      // lumiere du soleil sur le plateau
      c.drawRRect(
          bord,
          Paint()
            ..shader = ui.Gradient.linear(
                g.plateau.topLeft,
                g.plateau.bottomRight,
                const [Color(0x38FFF8D0), Color(0x00FFF8D0), Color(0x22803000)],
                const [0, .5, 1]));
    });

    // touffes d'herbe et fleurs au bord de la piste
    final lisiere =
        (Path()..addRRect(aire.inflate(3))).computeMetrics().first;
    for (var d = 0.0; d < lisiere.length; d += 17) {
      final o = g.ecran(lisiere.getTangentForOffset(d)!.position);
      final sorte = r.nextInt(9);
      final nom = sorte == 0
          ? 'd_fleur_b'
          : sorte == 1
              ? 'd_fleur_j'
              : sorte == 2
                  ? 'd_fleur_r'
                  : 'd_herbe';
      final im = art[nom]!;
      final lg = l * (.03 + r.nextDouble() * .025);
      poserImage(
          c,
          nom,
          Rect.fromCenter(
              center: o + Offset(r.nextDouble() * 6 - 3, r.nextDouble() * 4 - 2),
              width: lg,
              height: lg * im.height / im.width));
    }

    // les clotures blanches
    void pied(String nom, double x, double y, double largeur,
        {double angle = 0}) {
      final im = art[nom]!;
      final haut = largeur * im.height / im.width;
      c.save();
      c.translate(x, y - haut / 2);
      c.rotate(angle);
      poserImage(c, nom,
          Rect.fromCenter(center: Offset.zero, width: largeur, height: haut));
      c.restore();
    }

    final hp = g.hautPiste;
    pied('d_cloture', l * .42, hp - g.tw * .45, l * .22, angle: -.25);
    pied('d_cloture', l * .60, hp - g.tw * 1.55, l * .2, angle: -.3);

    for (final f in niv.foin) {
      final im = art['d_foin']!;
      poserImage(
          c,
          'd_foin',
          Rect.fromCenter(
              center: g.centre(f) - Offset(0, g.s * .12),
              width: g.s * 1.2,
              height: g.s * 1.2 * im.height / im.width));
    }
    return enregistreur.endRecording();
  }

  // ---------- decor vivant ----------
  // arbres qui bougent au vent, grange qui sursaute, ombres de nuages
  void jardin(Canvas c, Geo g) {
    final l = g.taille.width, ht = g.taille.height;
    for (var i = 0; i < 2; i++) {
      final o = Offset((t * (11 + i * 6) + i * l * .9) % (l * 2) - l * .5,
          ht * (.22 + i * .42));
      c.drawCircle(
          o,
          l * .42,
          Paint()
            ..shader = ui.Gradient.radial(o, l * .42,
                const [Color(0x22082800), Color(0x00082800)]));
    }
    var n = 0;
    void plante(String nom, double x, double y, double largeur,
        [double vent = .028]) {
      final im = art[nom]!;
      final haut = largeur * im.height / im.width;
      n++;
      c.save();
      c.translate(x, y);
      c.rotate(sin(t * 1.3 + n * 1.7) * vent);
      poserImage(
          c, nom, Rect.fromLTWH(-largeur / 2, -haut, largeur, haut));
      c.restore();
    }

    final hp = g.hautPiste;
    final toit = g.ecran(Offset(g.plateau.left, g.piste.top - g.tw * .55)).dy;
    plante('d_sapin', l * .24, toit - g.tw * .9, l * .12, .04);
    plante('d_arbre', l * .06, toit + 4, l * .3);
    final k = tGrange < .45 ? sin(tGrange / .45 * pi) : 0.0;
    c.save();
    c.translate(g.grange.center.dx, g.grange.bottom);
    c.scale(1 + k * .06, 1 + k * .1);
    poserImage(
        c,
        'd_grange',
        Rect.fromLTWH(-g.grange.width / 2, -g.grange.height, g.grange.width,
            g.grange.height));
    c.restore();
    plante('d_buches', l * .95, hp + 2, l * .08, 0);
    plante('d_arbre', 0, ht * .56, l * .14);
    plante('d_arbre', l * 1.01, ht * .36, l * .16);
    plante('d_buisson', l, ht * .66, l * .11, .045);
    plante('d_buisson', 0, ht * .28, l * .1, .045);
    plante('d_arbre', 0, ht + 14, l * .3);
    plante('d_buisson', l * .19, ht + 4, l * .2, .045);
    plante('d_arbre', l, ht + 16, l * .3);
    plante('d_buisson', l * .81, ht + 4, l * .2, .045);
  }

  // feuilles qui volent et papillons
  void airVivant(Canvas c, Geo g) {
    final l = g.taille.width, ht = g.taille.height;
    for (var i = 0; i < 5; i++) {
      final k = (t / (7 + i) + i * .37) % 1;
      final depart = Offset(i.isEven ? l * .08 : l * .96, ht * (.05 + i * .11));
      final o = depart +
          Offset((i.isEven ? 1 : -1) * k * l * .3 + sin(k * 14 + i) * 16,
              k * ht * .3);
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(sin(k * 9 + i) * 1.6);
      poserImage(c, 'feuille', const Rect.fromLTWH(-8, -5, 16, 10),
          alpha: sin(k * pi).clamp(0.0, 1.0));
      c.restore();
    }
    const teintes = [Color(0xFFFF7BAC), Color(0xFFFFD93D), Color(0xFF9B8CFF)];
    for (var i = 0; i < 3; i++) {
      Offset vol(double u) => Offset(
          l * (.5 + .47 * sin(u * (.21 + i * .04) + i * 2.1)),
          ht * (.42 + .34 * sin(u * (.13 + i * .05) + i * 4.2)) +
              sin(u * 2.3 + i) * 14);
      final o = vol(t), avant = vol(t + .1) - vol(t);
      final aile = .25 + .75 * sin(t * 15 + i).abs();
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(atan2(avant.dy, avant.dx) + pi / 2);
      for (final sens in [-1.0, 1.0]) {
        c.drawOval(Rect.fromLTWH(sens > 0 ? 0.0 : -9 * aile, -8, 9 * aile, 10),
            Paint()..color = teintes[i]);
        c.drawOval(Rect.fromLTWH(sens > 0 ? 0.0 : -7 * aile, 0, 7 * aile, 7),
            Paint()..color = Color.lerp(teintes[i], Colors.white, .35)!);
      }
      c.drawLine(
          const Offset(0, -6),
          const Offset(0, 6),
          Paint()
            ..color = const Color(0xFF4A2410)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round);
      c.restore();
    }
  }


  // ---------- dessin anime ----------
  void penchant(Canvas c, Offset p, double angle, void Function() dessin) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(angle);
    dessin();
    c.restore();
  }

  void ecrire(Canvas c, String texte, Offset p, double taille, Color couleur,
      [Color? contour]) {
    if (contour != null) {
      final bordure = TextPainter(
          text: TextSpan(
              text: texte,
              style: TextStyle(
                  fontSize: taille,
                  fontWeight: FontWeight.w900,
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = taille * .16
                    ..strokeJoin = StrokeJoin.round
                    ..color = contour)),
          textDirection: TextDirection.ltr)
        ..layout();
      bordure.paint(c, p - Offset(bordure.width / 2, bordure.height / 2));
    }
    final tp = TextPainter(
        text: TextSpan(
            text: texte,
            style: TextStyle(
                fontSize: taille, fontWeight: FontWeight.w900, color: couleur)),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(c, p - Offset(tp.width / 2, tp.height / 2));
  }

  // la bombe du heros, avec son compteur
  void bombe(Canvas c, Offset p, double r, String texte, bool alerte) {
    final pulse = alerte ? 1 + .12 * sin(t * 14).abs() : 1.0;
    final rr = r * pulse;
    c.drawCircle(p + Offset(rr * .1, rr * .15), rr,
        Paint()..color = const Color(0x55000000));
    c.drawCircle(
        p,
        rr,
        Paint()
          ..shader = ui.Gradient.radial(p - Offset(rr * .35, rr * .35), rr * 1.3,
              [const Color(0xFF6A6F86), const Color(0xFF1C1E2B)]));
    // la meche et l'etincelle
    final m = p + Offset(rr * .55, -rr * .8);
    c.drawLine(p + Offset(rr * .35, -rr * .7), m,
        Paint()
          ..color = const Color(0xFFB98544)
          ..strokeWidth = rr * .18
          ..strokeCap = StrokeCap.round);
    final f = .7 + .3 * sin(t * 30);
    c.drawCircle(m, rr * .32 * f, Paint()..color = const Color(0xFFFFB020));
    c.drawCircle(m, rr * .17 * f, Paint()..color = const Color(0xFFFFF4B0));
    ecrire(c, texte, p + Offset(0, rr * .08), rr * (texte.length > 2 ? .8 : 1.0),
        alerte ? const Color(0xFFFF5A4E) : Colors.white);
  }

  void dessinerBete(Canvas c, Geo g, Bete b) {
    final tete = teteLocale(b);
    final base = g.ecran(g.corps(b, tete)) +
        Offset(((b.depart * 37) % 9 - 4).toDouble(),
                ((b.depart * 61) % 9 - 4).toDouble()) *
            (g.s * .008);
    final gl = glisses[b.id];
    final phase = (b.id * 1.37) % 3.7;
    final arrivee =
        ((t - debut - (b.id % 31) * .02) / .45).clamp(0.0, 1.0);
    var o = Offset(0, -(1 - Curves.easeOutBack.transform(arrivee)) * g.s * 1.3);
    var angle = penche;
    var etire = 1 + .02 * sin(t * 2.4 + phase);
    var large = 1.0;
    final choc = chocs[b.id];
    if (choc != null) {
      // ecrase contre l'obstacle
      final k = sin(choc / .16 * pi);
      etire -= .12 * k;
      large += .1 * k;
    }
    if (secoue == b.id && tSecoue > 0) {
      final k = (.45 - tSecoue) / .45;
      angle += sin(k * pi * 6) * .22 * (1 - k);
    } else if (b.espece == lapin && gl == null) {
      // les oreilles du peureux tremblent
      angle += sin(t * 31 + phase) * .025;
    }
    var pose = (t + phase) % 3.7 < .15 ? 1 : 0;
    if (gl != null) {
      final pas = ((t - gl.debut) / .07).floor();
      pose = 2 + pas % 2;
    }
    var saut = 0.0;
    final u = (t + b.id * 2.9) % (b.espece == poussin ? 7.0 : 29.0);
    if (gl == null && u < .45) saut = sin(u / .45 * pi) * g.s * .14;
    if (tRouge > 0 && sin(tRouge * 18) > 0) {
      c.drawCircle(base, g.tBete(b) * .42,
          Paint()..color = const Color(0x88FF2020));
    }
    final taille = g.tBete(b);
    if (b.espece == heros) {
      dessinerHeros(c, g, b, base + o - Offset(0, saut), taille, arrivee);
      return;
    }
    penchant(c, base + o - Offset(0, saut), angle, () {
      c.scale(large, 1);
      poserAnimal(c, planches[b.espece], pose, b.dir, Offset.zero, taille,
          alpha: arrivee, etire: etire);
    });
  }

  // le petit loup, sa fleche de direction et sa bombe
  void dessinerHeros(Canvas c, Geo g, Bete b, Offset p, double taille,
      double alpha) {
    final d = g.tourner(Offset(pasX[b.dir].toDouble(), pasY[b.dir].toDouble()));
    // la fleche doree sous ses pattes
    final pointe = p + d * (taille * .62);
    final cote = Offset(-d.dy, d.dx);
    final fleche = Path()
      ..moveTo(pointe.dx, pointe.dy)
      ..lineTo((pointe - d * (taille * .3) + cote * (taille * .2)).dx,
          (pointe - d * (taille * .3) + cote * (taille * .2)).dy)
      ..lineTo((pointe - d * (taille * .3) - cote * (taille * .2)).dx,
          (pointe - d * (taille * .3) - cote * (taille * .2)).dy)
      ..close();
    c.drawPath(fleche, Paint()..color = const Color(0xFF7A3E12));
    c.drawPath(
        fleche.shift(Offset(0, -taille * .03)),
        Paint()..color = const Color(0xFFFFC83A));
    c.drawOval(
        Rect.fromCenter(
            center: p + Offset(0, taille * .3),
            width: taille * .7,
            height: taille * .22),
        Paint()..color = const Color(0x44000000));
    final nom = imageHeros(niveauActuel);
    final im = art[nom]!;
    final haut = taille * 1.05;
    final respire = 1 + .03 * sin(t * 3);
    poserImage(
        c,
        nom,
        Rect.fromCenter(
            center: p - Offset(0, haut * .2),
            width: haut * im.width / im.height,
            height: haut * respire),
        alpha: alpha);
    if (b.chrono) {
      final r = resteChrono.ceil().clamp(0, 999);
      bombe(c, p + Offset(taille * .42, -taille * .55), taille * .27, '$r',
          r <= 10);
    } else {
      final r = max(0, b.bombe! - etat.coups);
      bombe(c, p + Offset(taille * .42, -taille * .55), taille * .27, '$r',
          r <= 2);
    }
  }

  void enCourse(Canvas c, Geo g, Acteur a) {
    final pas = a.dist / (g.s * .3);
    final pose = 2 + pas.floor() % 2;
    final saut = sin(pas * pi).abs() * a.taille * .05;
    if (a.b.espece == heros) {
      final im = art[imageHeros(niveauActuel)]!;
      poserImage(
          c,
          imageHeros(niveauActuel),
          Rect.fromCenter(
              center: a.p - Offset(0, saut + a.taille * .2),
              width: a.taille * im.width / im.height,
              height: a.taille));
      return;
    }
    penchant(c, a.p - Offset(0, saut), penche, () {
      poserAnimal(c, planches[a.b.espece], pose, a.dir, Offset.zero, a.taille);
    });
  }

  void peindre(Canvas c, Size taille) {
    final g = geo;
    if (g == null || fond == null) return;
    c.drawPicture(fond!);
    jardin(c, g);
    for (final d in poussieres) {
      final k = 1 - d.vie / d.duree;
      poserImage(c, 'd_poussiere',
          Rect.fromCircle(center: d.p, radius: d.rayon * (.7 + k * 1.2)),
          alpha: ((1 - k) * 1.2).clamp(0.0, 1.0));
    }
    final dessins = <(double, void Function())>[];
    for (final b in niv.betes) {
      if (etat.pos[b.id] == null && !glisses.containsKey(b.id)) continue;
      final y = g.ecran(g.corps(b, teteLocale(b))).dy;
      dessins.add((y, () => dessinerBete(c, g, b)));
    }
    for (final a in coureurs) {
      dessins.add((a.p.dy, () => enCourse(c, g, a)));
    }
    dessins.sort((x, y) => x.$1.compareTo(y.$1));
    for (final d in dessins) {
      d.$2();
    }
    airVivant(c, g);
    if (tBoum < .5) {
      c.drawRect(Offset.zero & g.taille,
          Paint()..color = Color.fromRGBO(255, 240, 200, (.5 - tBoum) * 1.4));
    }
    for (final e in eclats) {
      final alpha = (e.vie * 2).clamp(0.0, 1.0);
      final couleur = e.couleur;
      if (couleur == null) {
        poserImage(c, 'i_etoile', Rect.fromCircle(center: e.p, radius: e.taille),
            alpha: alpha);
      } else {
        c.save();
        c.translate(e.p.dx, e.p.dy);
        c.rotate(e.vie * 9 + e.taille);
        c.drawRect(
            Rect.fromCenter(
                center: Offset.zero, width: e.taille, height: e.taille * .55),
            Paint()..color = couleur.withOpacity(alpha));
        c.restore();
      }
    }
    if (tBravo >= 0 && tBravo < 1.3) {
      final k = Curves.elasticOut.transform((tBravo * 2).clamp(0.0, 1.0));
      final alpha = ((1.3 - tBravo) * 3).clamp(0.0, 1.0);
      final p = Offset(g.taille.width / 2, g.milieu.dy - tBravo * 30);
      final taille = max(1.0, g.taille.width * .11 * k);
      final fonce = Color.lerp(bravoCouleur, Colors.black, .6)!;
      ecrire(c, bravo, p + const Offset(0, 5), taille,
          fonce.withOpacity(alpha), fonce.withOpacity(alpha));
      ecrire(c, bravo, p, taille, bravoCouleur.withOpacity(alpha),
          Color.fromRGBO(255, 255, 255, alpha));
    }
    for (final m in montees) {
      final p = m.p - Offset(0, 14 + m.age * 40);
      final alpha = ((1 - m.age) * 1.8).clamp(0.0, 1.0);
      final peur = m.texte == '!';
      ecrire(
          c,
          m.texte,
          p,
          peur ? 26 : 22,
          peur
              ? Color.fromRGBO(230, 40, 30, alpha)
              : Color.fromRGBO(255, 205, 20, alpha),
          Color.fromRGBO(255, 255, 255, alpha));
    }
  }

  // ---------- ecran ----------
  // combien d'animaux sont sortis
  Widget progression() {
    final total = niv.betes.length;
    final sortis = etat.pos.where((p) => p == null).length;
    return SizedBox(
      width: 110,
      height: 15,
      child: Stack(children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: const Color(0x99401E00),
                borderRadius: BorderRadius.circular(8)),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutBack,
          width: max(0.0, 110 * sortis / total),
          decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [Color(0xFF9BE85A), Color(0xFFFFE14A)]),
              borderRadius: BorderRadius.circular(8)),
        ),
        Center(
            child: Text('$sortis / $total',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    height: 1.0,
                    fontWeight: FontWeight.w900))),
      ]),
    );
  }

  Widget entete() {
    final dur = niv.sorte >= difficile;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Row(children: [
        Bouton3D(
          haut: const Color(0xFFD99155),
          bas: const Color(0xFF8C4F22),
          marge: const EdgeInsets.all(6),
          action: () => Navigator.pop(context),
          enfant: icone('retour', 26),
        ),
        Expanded(
          child: Center(
            child: GestureDetector(
              onLongPress: sauter,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: niv.sorte == tresDifficile
                          ? const [Color(0xFFB06BFF), Color(0xFF5B21B6)]
                          : dur
                              ? const [Color(0xFFFF7A6B), Color(0xFFB3261E)]
                              : const [Color(0xFFD99155), Color(0xFF8C4F22)]),
                  borderRadius: BorderRadius.circular(18),
                  border:
                      Border.all(color: const Color(0xFFFFE3A0), width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Color(0x66000000), offset: Offset(0, 4))
                  ],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (dur)
                    Text(
                        niv.sorte == tresDifficile
                            ? 'TRÈS DIFFICILE'
                            : 'DIFFICILE',
                        style: texteBouton.copyWith(
                            fontSize: 11, letterSpacing: 1.2)),
                  Text('NIVEAU $niveauActuel', style: texteBouton),
                  const SizedBox(height: 3),
                  progression(),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(width: 50),
      ]),
    );
  }

  Widget bouton(String ic, String texte, Color haut, Color bas,
          VoidCallback? action) =>
      Bouton3D(
        haut: haut,
        bas: bas,
        marge: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        action: action,
        enfant: Row(mainAxisSize: MainAxisSize.min, children: [
          icone(ic, 26),
          const SizedBox(width: 6),
          Text(texte, style: texteBouton),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF6FAE34),
      body: Stack(children: [
        Positioned.fill(
            child: Image.asset('${dossier}herbe_fond.webp', fit: BoxFit.cover)),
        // soleil en haut a gauche, bords plus sombres
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-.6, -.7),
                radius: 1.6,
                colors: [Color(0x55FFF3A8), Color(0x00FFF3A8), Color(0x66103000)],
                stops: [0, .45, 1],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: SafeArea(
            child: !pret
                ? const Center(child: CircularProgressIndicator())
                : Column(children: [
                    entete(),
                    Expanded(
                      child: LayoutBuilder(builder: (context, k) {
                        final taille = Size(k.maxWidth, k.maxHeight);
                        if (geo == null || geo!.taille != taille) {
                          geo = Geo(taille, niv.w, niv.h);
                          fond = dessinerFond(geo!);
                        }
                        return Stack(children: [
                          // zoom a deux doigts sur les grands plateaux
                          Positioned.fill(
                            child: InteractiveViewer(
                              transformationController: zoom,
                              minScale: 1,
                              maxScale: 3,
                              child: GestureDetector(
                                onTapUp: (d) => toucher(d.localPosition),
                                child: CustomPaint(
                                    size: taille, painter: Peintre(this)),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 12,
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      bouton(
                                          'annuler',
                                          'Annuler',
                                          const Color(0xFF6CC6FF),
                                          const Color(0xFF1668C9),
                                          fini || historique.isEmpty
                                              ? null
                                              : () => setState(revenir)),
                                      const SizedBox(width: 14),
                                      bouton(
                                          'rejouer',
                                          'Recommencer',
                                          const Color(0xFFFFB74D),
                                          const Color(0xFFE06A12),
                                          fini
                                              ? null
                                              : () => setState(charger)),
                                    ]),
                              ),
                            ),
                          ),
                        ]);
                      }),
                    ),
                  ]),
          ),
        ),
      ]),
    );
  }
}

class Peintre extends CustomPainter {
  final _JeuState jeu;
  Peintre(this.jeu) : super(repaint: jeu.vue);

  @override
  void paint(Canvas canvas, Size size) => jeu.peindre(canvas, size);

  @override
  bool shouldRepaint(Peintre old) => true;
}
