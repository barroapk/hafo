import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart';

// les animaux vus de dessus, la tete en haut (dans l'ordre des especes)
const vues = ['v_mouton', 'v_poussin', 'v_cochon', 'v_lapin', 'v_loup'];

const imagesJeu = [
  'v_mouton', 'v_poussin', 'v_cochon', 'v_lapin', 'v_loup', 'v_loup2',
  'v_loup4', 'i2_bombe', 'd_foin',
  'd_poussiere',
  'feuille', 'i_etoile', 'h_loup1', 'h_loup2', 'h_loup3', 'h_loup4', 'ile1',
  'ile2',
];

// le loup vu de dessus suit aussi son evolution
String vueHeros(int n) => n < 60
    ? 'v_loup'
    : n < 500
        ? 'v_loup2'
        : 'v_loup4';

// l'image du heros suit son evolution
String imageHeros(int n) => n < 60
    ? 'h_loup1'
    : n < 150
        ? 'h_loup2'
        : n < 500
            ? 'h_loup3'
            : 'h_loup4';

// vue de dessus, bien droite
const penche = 0.0;

// une ile : son image, la piste ou courent les animaux, la porte de la maison
// et la zone du plateau (en pixels de l'image 941 x 1672)
class Ile {
  final String image;
  final Rect piste, zone;
  final double rayon;
  final Offset porte;
  const Ile(this.image, this.piste, this.rayon, this.porte, this.zone);
}

const iles = [
  Ile('ile1', Rect.fromLTRB(70, 268, 875, 1375), 230, Offset(262, 245),
      Rect.fromLTRB(140, 370, 815, 1300)),
  Ile('ile2', Rect.fromLTRB(118, 335, 852, 1362), 300, Offset(298, 262),
      Rect.fromLTRB(175, 420, 800, 1280)),
];

// 25 premiers niveaux sur la prairie, puis le verger, et ainsi de suite
Ile ileDe(int n) => iles[n <= 25 ? 0 : ((n - 26) ~/ 35 + 1) % iles.length];

// positions de tout ce qui est a l'ecran
class Geo {
  final Size taille;
  final int w, h;
  final Ile ile;
  late final double k, s, rayon;
  late final Offset decal;
  late final Rect plateau, piste, image;
  late final Offset porte, milieu;
  late final List<Offset> tour;

  Geo(this.taille, this.w, this.h, this.ile) {
    // l'image de l'ile couvre tout l'ecran
    k = max(taille.width / 941, taille.height / 1672);
    decal = Offset((taille.width - 941 * k) / 2, (taille.height - 1672 * k) / 2);
    image = decal & Size(941 * k, 1672 * k);
    final zone = Rect.fromLTRB(
        max(ile.zone.left * k + decal.dx, 8),
        max(ile.zone.top * k + decal.dy, 118),
        min(ile.zone.right * k + decal.dx, taille.width - 8),
        min(ile.zone.bottom * k + decal.dy, taille.height - 96));
    // les animaux gardent une taille raisonnable sur les petits niveaux
    s = min(min(zone.width / w, zone.height / h), taille.width / 11);
    milieu = zone.center;
    plateau = Rect.fromCenter(center: milieu, width: s * w, height: s * h);
    piste = Rect.fromLTRB(ile.piste.left * k + decal.dx,
        ile.piste.top * k + decal.dy, ile.piste.right * k + decal.dx,
        ile.piste.bottom * k + decal.dy);
    rayon = ile.rayon * k;
    porte = ile.porte * k + decal;
    final m = (Path()
          ..addRRect(RRect.fromRectAndRadius(piste, Radius.circular(rayon))))
        .computeMetrics()
        .first;
    tour = [
      for (var i = 0; i < 200; i++)
        m.getTangentForOffset(m.length * i / 200)!.position
    ];
  }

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
  // la longueur de l'image a l'ecran
  double tBete(Bete b) => s * const [2.05, 1.08, 2.05, 1.22, 1.3][b.espece];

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

  // le plus court chemin entre deux points en suivant la piste
  List<Offset> surPiste(Offset a, Offset b) {
    final i = proche(a), j = proche(b), n = tour.length;
    final avant = (j - i + n) % n;
    final sens = avant <= n - avant ? 1 : -1;
    final res = <Offset>[];
    var k = i;
    while (k != j) {
      k = (k + sens + n) % n;
      res.add(tour[k]);
    }
    return res;
  }
}

// un animal qui court vers la grange
class Acteur {
  final Bete b;
  Offset p;
  double taille;
  int dir;
  double angle;
  double dist = 0, v = 0;
  final file = <(Offset, double)>[];
  Acteur(this.b, this.p, this.taille)
      : dir = b.dir,
        angle = b.dir * pi / 2;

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
        // il tourne en douceur dans le sens de sa course
        var ecart = atan2(d.dx, -d.dy) - angle;
        while (ecart > pi) {
          ecart -= 2 * pi;
        }
        while (ecart < -pi) {
          ecart += 2 * pi;
        }
        angle += ecart * min(1.0, dt * 16);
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
  final bouscules = <int, double>{}; // l'animal heurte sursaute (moment du choc)
  final anneaux = <(Offset, double)>[]; // un cercle sous le doigt
  double tSecousse = 0;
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
    bouscules.clear();
    anneaux.clear();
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
      if (!gl.peur) {
        chocs[id] = .16;
        tSecousse = .12;
      }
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
    tSecousse = max(0.0, tSecousse - dt);
    bouscules.removeWhere((_, v) => t > v + .35);
    for (var i = 0; i < anneaux.length; i++) {
      anneaux[i] = (anneaux[i].$1, anneaux[i].$2 + dt);
    }
    anneaux.removeWhere((a) => a.$2 > .3);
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

  // du plateau jusqu'a la maison : tout droit, la piste, puis la porte
  List<(Offset, double)> trajet(Bete b, Offset tete) {
    final g = geo!;
    final gros = g.tBete(b);
    final q = g.corps(b, tete);
    final d = b.dir;
    final p = g.piste;
    final sortie = d == 0
        ? Offset(q.dx, p.top)
        : d == 1
            ? Offset(p.right, q.dy)
            : d == 2
                ? Offset(q.dx, p.bottom)
                : Offset(p.left, q.dy);
    final entree = g.tour[g.proche(g.porte)];
    return [
      (sortie, gros),
      for (final o in g.surPiste(sortie, entree)) (o, gros),
      (g.porte, gros * .4),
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
    anneaux.add((g.ecran(g.corps(b, teteLocale(b))), 0.0));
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
        acteur.suivre(points, (long / (g.s * 26)).clamp(.45, 1.0));
        coureurs.add(acteur);
        nuage(acteur.p, acteur.taille, 4);
        feliciter();
      case Sorte.avance:
        HapticFeedback.lightImpact();
        glisses[b.id] = Glisse(de, a, t + .05, .04 + coup.pas * .045, false);
        heurte(b, coup, t + .09 + coup.pas * .045);
      case Sorte.peur:
        HapticFeedback.lightImpact();
        glisses[b.id] = Glisse(de, a, t + .05, .2 + coup.pas * .08, true);
        heurte(b, coup, t + .05 + (.2 + coup.pas * .08) * .45);
        montees.add(Montee(g.ecran(a), '!'));
      case Sorte.refus:
        break;
    }
    setState(() => appliquer(etat, b, coup));
    verifier();
  }

  // l'animal qui recoit le choc sursaute
  void heurte(Bete b, Coup coup, double quand) {
    final c = voisin(coup.a, b.dir, niv.w, niv.h);
    if (c == null) return;
    for (final x in niv.betes) {
      final p = etat.pos[x.id];
      if (p != null && x.id != b.id && casesDe(x, p, niv.w).contains(c)) {
        bouscules[x.id] = quand;
        return;
      }
    }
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
      sauver();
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
    const vuesMsg = {3: 'v_poussin', 8: 'v_cochon', 10: 'v_lapin'};
    final image = vuesMsg[niveauActuel] ?? 'v_mouton';
    panneau<void>(
      context,
      niveauActuel == 1 ? 'Comment jouer' : 'Nouveau !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        if (niveauActuel == 15 || niveauActuel == 50)
          Image.asset('$dossier${imageHeros(niveauActuel)}.webp', height: 120)
        else if (niveauActuel == 5)
          Image.asset('${dossier}d_foin.webp', height: 90)
        else
          Image.asset('$dossier$image.webp', height: 110),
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
      sauver();
      charger();
    });
    annoncer();
  }
  // ---------- dessin du decor (une seule fois) ----------
  ui.Picture dessinerFond(Geo g) {
    final enregistreur = ui.PictureRecorder();
    final c = Canvas(enregistreur);
    // l'ile en entier
    poserImage(c, g.ile.image, g.image);
    // le plateau : une pelouse tondue en damier, aux bords fondus dans l'herbe
    final zone = g.plateau.inflate(g.s * .6);
    c.saveLayer(zone.inflate(g.s), Paint());
    c.drawRect(zone, Paint()..color = const Color(0x1A1F4D00));
    for (var j = 0; j < niv.h; j++) {
      for (var i = 0; i < niv.w; i++) {
        if ((i + j).isOdd) continue;
        c.drawRect(
            Rect.fromLTWH(
                g.plateau.left + i * g.s, g.plateau.top + j * g.s, g.s, g.s),
            Paint()..color = const Color(0x16FFFFC8));
      }
    }
    c.drawRRect(
        RRect.fromRectAndRadius(zone.deflate(g.s * .3), Radius.circular(g.s)),
        Paint()
          ..blendMode = BlendMode.dstIn
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, g.s * .5));
    c.restore();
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

  // ombres de nuages qui passent sur l'ile, et la porte qui brille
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
                const [Color(0x1E082800), Color(0x00082800)]));
    }
    if (tGrange < .6) {
      final k = tGrange / .6;
      c.drawCircle(
          g.porte,
          g.s * (1 + k * 1.5),
          Paint()
            ..shader = ui.Gradient.radial(g.porte, g.s * (1 + k * 1.5), [
              Color.fromRGBO(255, 240, 150, .7 * (1 - k)),
              const Color(0x00FFF096)
            ]));
    }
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
    final pulse = alerte ? 1 + .15 * sin(t * 14).abs() : 1 + .04 * sin(t * 5);
    final rr = r * pulse;
    final im = art['i2_bombe']!;
    poserImage(
        c,
        'i2_bombe',
        Rect.fromCenter(
            center: p, width: rr * 2.3, height: rr * 2.3 * im.height / im.width));
    ecrire(c, texte, p + Offset(-rr * .12, rr * .2), rr * (texte.length > 2 ? .85 : 1.05),
        alerte ? const Color(0xFFFF5A4E) : Colors.white, const Color(0xFF0B1240));
  }

  // un animal vu de dessus : l'image a la tete en haut, on la fait tourner.
  // L'image est posee sur une petite grille souple : la tete se balance, la
  // queue remue, le corps ondule quand il court.
  static const _cols = 4, _lignes = 8;
  final _textures = <String, Float32List>{};
  final _peintures = <String, Paint>{};
  late final Uint16List _triangles = () {
    final idx = <int>[];
    for (var j = 0; j < _lignes; j++) {
      for (var i = 0; i < _cols; i++) {
        final a = j * (_cols + 1) + i, b = a + 1, c = a + _cols + 1, d = c + 1;
        idx.addAll([a, b, c, b, d, c]);
      }
    }
    return Uint16List.fromList(idx);
  }();

  void dessinerVue(Canvas c, int espece, Offset centre, double angle, double long,
      {double sx = 1,
      double sy = 1,
      double alpha = 1,
      double tete = 0,
      double queue = 0,
      double onde = 0,
      double phase = 0,
      double souffle = 0}) {
    final nom = espece == heros ? vueHeros(niveauActuel) : vues[espece];
    final im = art[nom]!;
    final larg = long * im.width / im.height;
    final tex = _textures.putIfAbsent(nom, () {
      final l = Float32List((_cols + 1) * (_lignes + 1) * 2);
      for (var j = 0; j <= _lignes; j++) {
        for (var i = 0; i <= _cols; i++) {
          final k = j * (_cols + 1) + i;
          l[k * 2] = i / _cols * im.width;
          l[k * 2 + 1] = j / _lignes * im.height;
        }
      }
      return l;
    });
    final pos = Float32List(tex.length);
    for (var j = 0; j <= _lignes; j++) {
      final b = j / _lignes - .5; // -0.5 = la tete
      final wt = ((-.12 - b) / .38).clamp(0.0, 1.0);
      final wq = ((b - .18) / .32).clamp(0.0, 1.0);
      final decale = wt * wt * tete * long * .1 +
          wq * wq * queue * long * .11 +
          sin(b * pi * 2 + phase) * onde * larg * .07;
      for (var i = 0; i <= _cols; i++) {
        final k = j * (_cols + 1) + i;
        final a = i / _cols - .5;
        pos[k * 2] = (a * larg * (1 + souffle * .03) + decale) * sx;
        pos[k * 2 + 1] = b * long * sy;
      }
    }
    final v = ui.Vertices.raw(ui.VertexMode.triangles, pos,
        textureCoordinates: tex, indices: _triangles);
    var peinture = _peintures.putIfAbsent(
        nom,
        () => Paint()
          ..shader = ImageShader(im, TileMode.clamp, TileMode.clamp,
              Matrix4.identity().storage,
              filterQuality: FilterQuality.medium));
    if (alpha < 1) {
      peinture = Paint()
        ..shader = peinture.shader
        ..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0));
    }
    c.save();
    c.translate(centre.dx, centre.dy);
    c.rotate(angle);
    c.drawVertices(v, BlendMode.srcOver, peinture);
    c.restore();
    v.dispose();
  }

  void dessinerBete(Canvas c, Geo g, Bete b) {
    final tete = teteLocale(b);
    final base = g.ecran(g.corps(b, tete));
    final gl = glisses[b.id];
    final phase = (b.id * 1.37) % 3.7;
    // ils tombent du ciel au debut du niveau
    final arrivee =
        ((t - debut - (b.id % 31) * .02) / .4).clamp(0.0, 1.0);
    final chute = 1 + (1 - Curves.easeOutBack.transform(arrivee)) * .6;
    var angle = b.dir * pi / 2;
    var sx = 1.0, sy = 1 + .02 * sin(t * 2.4 + phase);
    // de temps en temps, il tourne la tete
    final v = (t + b.id * 2.3) % 9;
    if (v < .7 && gl == null) angle += sin(v / .7 * pi) * .2 * (b.id.isEven ? 1 : -1);
    final choc = chocs[b.id];
    if (choc != null) {
      final k = sin(choc / .16 * pi);
      sy -= .16 * k;
      sx += .1 * k;
    }
    final bq = bouscules[b.id];
    if (bq != null && t >= bq) {
      final k = (t - bq) / .35;
      angle += sin(k * pi * 5) * .18 * (1 - k);
      sy -= .08 * sin(k * pi) * (1 - k);
    }
    if (gl != null) {
      if (t < gl.debut) {
        // il se ramasse avant de foncer
        final k = 1 - (gl.debut - t) / .05;
        sy -= .14 * k;
        sx += .08 * k;
      } else {
        final pas = (t - gl.debut) / .05;
        angle += sin(pas * pi) * .1;
        sy += .1;
        sx -= .05;
      }
    }
    if (secoue == b.id && tSecoue > 0) {
      final k = (.45 - tSecoue) / .45;
      angle += sin(k * pi * 6) * .25 * (1 - k);
    } else if (b.espece == lapin && gl == null) {
      // le peureux tremble
      angle += sin(t * 31 + phase) * .03;
    }
    var gros = 1.0;
    final u = (t + b.id * 2.9) % (b.espece == poussin ? 6.0 : 23.0);
    if (gl == null && u < .4) gros += sin(u / .4 * pi) * .12;
    if (tRouge > 0 && sin(tRouge * 18) > 0) {
      c.drawCircle(base, g.tBete(b) * .45,
          Paint()..color = const Color(0x88FF2020));
    }
    // au repos : il respire, balance la tete, remue la queue
    var balTete = sin(t * 1.7 + phase * 2) * .25;
    var balQueue = sin(t * 3.1 + phase) * .35;
    var onde = 0.0, ph = 0.0;
    if (gl != null && t >= gl.debut) {
      // il court : tout le corps ondule
      final foulee = (t - gl.debut) / .05;
      balTete = sin(foulee * pi) * .6;
      balQueue = sin(foulee * pi + 1) * 1.1;
      onde = .8;
      ph = foulee * pi;
    }
    if (bq != null && t >= bq) {
      balQueue += sin((t - bq) * 40) * .8 * (1 - (t - bq) / .35);
    }
    dessinerVue(c, b.espece, base, angle, g.tBete(b) * chute * gros,
        sx: sx,
        sy: sy,
        alpha: arrivee,
        tete: balTete,
        queue: balQueue,
        onde: onde,
        phase: ph,
        souffle: sin(t * 2.4 + phase));
    if (b.espece == heros) dessinerBombe(c, g, b, base, g.tBete(b));
  }

  // la bombe du petit loup, avec son compteur
  void dessinerBombe(Canvas c, Geo g, Bete b, Offset p, double taille) {
    final o = p + Offset(taille * .45, -taille * .42);
    if (b.chrono) {
      final r = resteChrono.ceil().clamp(0, 999);
      bombe(c, o, g.s * .42, '$r', r <= 10);
    } else {
      final r = max(0, b.bombe! - etat.coups);
      bombe(c, o, g.s * .42, '$r', r <= 2);
    }
  }

  void enCourse(Canvas c, Geo g, Acteur a) {
    final pas = a.dist / (g.s * .28);
    final k = sin(pas * pi);
    dessinerVue(c, a.b.espece, a.p, a.angle + k * .08, a.taille * (1 + k.abs() * .06),
        sx: 1 - k.abs() * .04,
        sy: 1.05,
        tete: sin(pas * pi) * .7,
        queue: sin(pas * pi + 1) * 1.2,
        onde: 1,
        phase: pas * pi);
  }

  void peindre(Canvas c, Size taille) {
    final g = geo;
    if (g == null || fond == null) return;
    if (tSecousse > 0) {
      final f = tSecousse / .12 * 2;
      c.translate((hasard.nextDouble() - .5) * f, (hasard.nextDouble() - .5) * f);
    }
    c.drawPicture(fond!);
    jardin(c, g);
    for (final (p, age) in anneaux) {
      final k = age / .3;
      c.drawCircle(
          p,
          g.s * (.6 + k * .9),
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, .7 * (1 - k))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * (1 - k) + 1);
    }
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
                color: const Color(0x66001040),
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
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Image.asset('${dossier}ic_retour.webp', width: 42, height: 42),
        ),
        Expanded(
          child: Center(
            child: GestureDetector(
              onLongPress: sauter,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: niv.sorte == tresDifficile
                          ? const [Color(0xFFB06BFF), Color(0xFF5B21B6)]
                          : dur
                              ? const [Color(0xFFFF7A6B), Color(0xFFB3261E)]
                              : const [Color(0xFF6CC6FF), Color(0xFF1668C9)]),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: const Color(0xCCFFFFFF), width: 1.5),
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
                            fontSize: 9, letterSpacing: 1.2)),
                  Text('Niveau $niveauActuel',
                      style: texteBouton.copyWith(fontSize: 15)),
                  const SizedBox(height: 3),
                  progression(),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(width: 42),
      ]),
    );
  }

  // un petit bouton rond en verre, qui laisse voir le jeu
  Widget bouton(String ic, String texte, VoidCallback? action) =>
      GestureDetector(
        onTap: action,
        child: Opacity(
          opacity: action == null ? .45 : 1,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 54,
              height: 54,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0x4414306B),
                border: Border.all(color: const Color(0x99FFFFFF), width: 1.5),
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 8)
                ],
              ),
              child: Image.asset('$dossier$ic.webp'),
            ),
            const SizedBox(height: 3),
            Text(texte,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    shadows: [
                      Shadow(color: Color(0xAA000000), offset: Offset(0, 1))
                    ])),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF8FD3FF),
      body: !pret
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(builder: (context, k) {
              final taille = Size(k.maxWidth, k.maxHeight);
              if (geo == null || geo!.taille != taille) {
                geo = Geo(taille, niv.w, niv.h, ileDe(niveauActuel));
                fond = dessinerFond(geo!);
              }
              return Stack(children: [
                // zoom a deux doigts : toute l'ile grossit
                Positioned.fill(
                  child: InteractiveViewer(
                    transformationController: zoom,
                    minScale: 1,
                    maxScale: 3,
                    child: GestureDetector(
                      onTapUp: (d) => toucher(d.localPosition),
                      child:
                          CustomPaint(size: taille, painter: Peintre(this)),
                    ),
                  ),
                ),
                SafeArea(
                  child: Column(children: [
                    entete(),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            bouton(
                                'i2_retour',
                                'Annuler',
                                fini || historique.isEmpty
                                    ? null
                                    : () => setState(revenir)),
                            bouton('ic_rejouer', 'Recommencer',
                                fini ? null : () => setState(charger)),
                          ]),
                    ),
                  ]),
                ),
              ]);
            }),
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
