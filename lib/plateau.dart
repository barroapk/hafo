import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart';

const especesNom = ['mouton', 'poule', 'cochon', 'chevre', 'vache'];
String plancheDe(Bete b) =>
    b.poids == 2 ? 'a_belier' : 'a_${especesNom[b.espece]}';

const imagesJeu = [
  'a_mouton', 'a_poule', 'a_cochon', 'a_chevre', 'a_vache', 'a_belier',
  'a_hyene', 'd_grange', 'd_arbre', 'd_sapin', 'd_buisson', 'd_rocher',
  'd_cloture', 'd_enclos', 'd_poussiere', 'd_herbe', 'd_fleur_b', 'd_fleur_r',
  'd_fleur_j', 'feuille',
  'd_enclos_av', 'd_buches', 'd_elephant', 'd_barriere2', 'i_etoile', 'i_zed',
];

// le plateau est legerement penche, comme une vraie ferme vue d'en haut
const penche = -0.12;

// positions de tout ce qui est a l'ecran
class Geo {
  final Size taille;
  final int w, h, places;
  late final double tw, s, slot, rayon, yEnclos;
  late final Rect plateau, piste, grange; // plateau et piste : avant de pencher
  late final Offset porte, milieu;
  late final List<Offset> tour, allee;

  Geo(this.taille, this.w, this.h, this.places) {
    final l = taille.width, ht = taille.height;
    slot = min((l - 10) / places, ht * .085);
    yEnclos = ht - 62 - slot * .56;
    tw = (l * .062).clamp(19.0, 28.0);
    final haut = ht * .11;
    final bas = yEnclos - slot * .66;
    final dispo = bas - haut - 2 * tw;
    final co = cos(penche), si = sin(penche).abs();
    s = min((l - 1.5 * tw) / (w * co + h * si), dispo / (h * co + w * si));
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
  // le milieu du corps d'un animal
  Offset centreBete(Bete b) => (centre(b.cases.first) + centre(b.cases.last)) / 2;

  double xEnclos(double i) =>
      (taille.width - places * slot) / 2 + slot * (i + .5);
  double tBete(Bete b) => s * (b.espece == poule ? 1.85 : 2.37);
  double tEnclos(Bete b) =>
      slot * (b.espece == poule ? 1.05 : (b.poids == 2 ? 1.38 : 1.26));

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

  // le point de la piste juste au-dessus d'un enclos
  Offset basDePiste(Offset o) => ecran(Offset(
      local(o).dx.clamp(piste.left + rayon, piste.right - rayon), piste.bottom));
}

// un animal qui se deplace
class Acteur {
  final Bete b;
  Offset p;
  double taille;
  int dir = 2, groupe = 0;
  double dist = 0, v = 0, fete = -1;
  final file = <(Offset, double)>[];
  Acteur(this.b, this.p, this.taille);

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
    if (file.isEmpty) dir = 2;
  }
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
  final String? texte; // null = une etoile perdue
  double age = 0;
  Montee(this.p, [this.texte]);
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
  var etoiles = 3, capacite = 5, manche = 0, groupes = 0;
  var fini = false, sauveAbri = false, sauveEtoile = false, pret = false;
  final enclos = <Acteur>[], partants = <Acteur>[], retours = <Acteur>[];
  final eclats = <Eclat>[];
  final montees = <Montee>[];
  final poussieres = <Poussiere>[];
  double tRefus = 0, tGrange = 9;
  String bravo = '';
  double tBravo = 9, tPouss = 0, dernierTrio = -99;
  int combo = 0;
  final reveils = <Bete, double>{};
  final hasard = Random();
  Bete? secoue;
  int? gene;
  double tSecoue = 0, t = 0, debut = 0;
  double? tHyene;
  Geo? geo;
  ui.Picture? fond;
  final vue = ValueNotifier<int>(0);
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
    super.dispose();
  }

  void charger() {
    manche++;
    niv = fabriquer(niveauActuel);
    etat = Etat(niv.betes.toSet(), [], Set.of(niv.dormeurs));
    historique.clear();
    enclos.clear();
    partants.clear();
    retours.clear();
    eclats.clear();
    montees.clear();
    poussieres.clear();
    tRefus = 0;
    tGrange = 9;
    tBravo = 9;
    combo = 0;
    dernierTrio = -99;
    reveils.clear();
    etoiles = 3;
    capacite = 5;
    secoue = null;
    gene = null;
    tHyene = null;
    tSecoue = 0;
    fini = false;
    sauveAbri = false;
    sauveEtoile = false;
    debut = t;
    geo = null;
  }

  // ---------- animation, 60 fois par seconde ----------
  void tic(Duration ecoule) {
    final maintenant = ecoule.inMicroseconds / 1000000;
    final dt = min(maintenant - t, .05);
    t = maintenant;
    if (!pret) return;
    if (tSecoue > 0) {
      tSecoue = max(0.0, tSecoue - dt);
      if (tSecoue == 0) gene = null;
    }
    if (tHyene != null) tHyene = tHyene! + dt;
    reveils.updateAll((_, r) => r - dt);
    reveils.removeWhere((_, r) => r <= 0);
    for (final a in [...enclos, ...partants, ...retours]) {
      a.avancer(dt);
    }
    trios(dt);
    partants.removeWhere((a) {
      if (a.marche) return false;
      eclater(a.p, 5);
      montees.add(Montee(a.p, '+1'));
      tGrange = 0;
      return true;
    });
    retours.removeWhere((a) => !a.marche);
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
    tRefus = max(0.0, tRefus - dt);
    soulever(dt);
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
    if (tPouss < .045) return;
    tPouss = 0;
    for (final a in [...enclos, ...partants, ...retours]) {
      if (!a.marche) continue;
      nuage(
          a.p -
              Offset(pasX[a.dir].toDouble(), pasY[a.dir].toDouble()) *
                  (a.taille * .34) +
              Offset(0, a.taille * .1),
          a.taille);
    }
  }

  void feliciter() {
    combo = t - dernierTrio < 5 ? combo + 1 : 0;
    dernierTrio = t;
    const mots = ['Bien !', 'Super !', 'Génial !', 'Incroyable !', 'Champion !'];
    bravo = mots[min(combo, mots.length - 1)];
    tBravo = 0;
  }

  // trois pareils arrives : ils sautent puis partent a la grange
  void trios(double dt) {
    final g = geo;
    if (g == null) return;
    final numeros = <int>{
      for (final a in enclos)
        if (a.groupe > 0) a.groupe
    };
    for (final n in numeros) {
      final trio = enclos.where((a) => a.groupe == n).toList();
      if (trio.any((a) => a.marche)) continue;
      if (trio.first.fete < 0) {
        for (final a in trio) {
          a.fete = .55;
          eclater(a.p, 6);
        }
        HapticFeedback.lightImpact();
        feliciter();
        continue;
      }
      for (final a in trio) {
        a.fete -= dt;
      }
      if (trio.first.fete > 0) continue;
      for (var i = 0; i < trio.length; i++) {
        final a = trio[i];
        a.fete = -1;
        enclos.remove(a);
        partants.add(a);
        final bas = g.basDePiste(a.p);
        final gros = g.tBete(a.b);
        a.suivre([
          (bas, gros),
          for (final o in g.surPiste(bas, g.allee.first)) (o, gros),
          for (final o in g.allee) (o, gros),
          (g.porte, gros * .45),
        ], 1.9 + i * .22);
      }
      recaser();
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
    for (var i = 0; i < 130; i++) {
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

  // ---------- enclos ----------
  Offset placeDe(Acteur a) {
    var k = 0;
    for (final x in enclos) {
      if (x == a) break;
      // un trio qui s'en va ne compte plus pour les nouveaux
      if (a.groupe == 0 && x.groupe > 0) continue;
      k += x.b.poids;
    }
    final i = min(k + (a.b.poids - 1) / 2, capacite - 1.0);
    return Offset(geo!.xEnclos(i), geo!.yEnclos);
  }

  void recaser() {
    final g = geo;
    if (g == null) return;
    for (final a in enclos) {
      final cible = placeDe(a);
      final taille = g.tEnclos(a.b);
      if (a.marche) {
        a.file.last = (cible, taille);
      } else if ((a.p - cible).distance > 1) {
        a.suivre([(cible, taille)], .35);
      } else {
        a.taille = taille;
      }
    }
  }

  // du plateau jusqu'a l'enclos : tout droit, la piste, puis la place
  List<(Offset, double)> trajet(Bete b, Offset fin) {
    final g = geo!;
    final gros = g.tBete(b);
    final points = <(Offset, double)>[];
    var q = g.caseLocale(b.pos);
    var d = b.dir;
    if (b.espece == chevre) {
      // la chevre avance d'une case puis tourne
      q = g.caseLocale(b.chemin.first);
      points.add((g.ecran(q), gros));
      d = (d + 1) % 4;
    }
    final sortie = g.ecran(d == 0
        ? Offset(q.dx, g.piste.top)
        : d == 1
            ? Offset(g.piste.right, q.dy)
            : d == 2
                ? Offset(q.dx, g.piste.bottom)
                : Offset(g.piste.left, q.dy));
    points.add((sortie, gros));
    for (final o in g.surPiste(sortie, g.basDePiste(fin))) {
      points.add((o, gros));
    }
    points.add((fin, g.tEnclos(b)));
    return points;
  }

  // ---------- jeu ----------
  void toucher(Offset o) {
    final g = geo;
    if (fini || !pret || g == null) return;
    final q = g.local(o);
    if (!g.plateau.inflate(g.s * .4).contains(q)) return;
    // l'animal dont une case est la plus proche du doigt
    Bete? choisi;
    var proche = g.s * .95;
    for (final b in etat.plateau) {
      for (final c in b.cases) {
        final d = (g.caseLocale(c) - q).distance;
        if (d < proche) {
          proche = d;
          choisi = b;
        }
      }
    }
    if (choisi != null) jouer(choisi);
  }

  // reste-t-il un animal qui peut avancer et entrer dans l'abri ?
  bool coupPossible() {
    final pris = <int>{
      ...niv.rochers,
      for (final b in etat.plateau) ...b.cases
    };
    return etat.plateau.any((b) =>
        !etat.dormeurs.contains(b) &&
        occupees(etat.abri) + b.poids <= capacite &&
        !b.chemin.any(pris.contains));
  }

  void jouer(Bete b) {
    final g = geo!;
    if (retours.any((a) => a.b == b)) return;
    if (occupees(etat.abri) + b.poids > capacite) {
      HapticFeedback.heavyImpact();
      montees.add(Montee(g.centreBete(b), 'Il faut 2 places libres !'));
      setState(() {
        secoue = b;
        gene = null;
        tSecoue = .6;
        tRefus = 1.2;
      });
      return;
    }
    int? obstacle;
    for (final c in b.chemin) {
      if (niv.rochers.contains(c) ||
          etat.plateau.any((a) => a.cases.contains(c))) {
        obstacle = c;
        break;
      }
    }
    if (obstacle != null || etat.dormeurs.contains(b)) {
      HapticFeedback.heavyImpact();
      montees.add(Montee(g.centreBete(b)));
      setState(() {
        etoiles--;
        secoue = b;
        tSecoue = .6;
        gene = obstacle;
      });
      if (etoiles == 0) defaite(false);
      return;
    }
    historique.add(etat.copie());
    HapticFeedback.selectionClick();
    final meme = etat.abri.where((a) => a.espece == b.espece).length;
    final dormaient = Set.of(etat.dormeurs);
    setState(() {
      secoue = null;
      gene = null;
      etat.plateau.remove(b);
      etat.dormeurs.removeWhere((a) => touche(a, b, niv.w));
      ranger(etat.abri, b);
    });
    for (final d in dormaient) {
      if (!etat.dormeurs.contains(d) && etat.plateau.contains(d)) {
        reveils[d] = .7;
      }
    }
    nuage(g.centreBete(b), g.tBete(b), 6);
    final a = Acteur(b, g.centreBete(b), g.tBete(b));
    enclos.add(a);
    if (meme == 2) {
      groupes++;
      for (final x in enclos) {
        if (x.b.espece == b.espece && x.groupe == 0) x.groupe = groupes;
      }
    }
    final points = trajet(b, placeDe(a));
    var long = 0.0;
    var q = a.p;
    for (final (p, _) in points) {
      long += (p - q).distance;
      q = p;
    }
    a.suivre(points, (long / (g.s * 10)).clamp(.8, 1.7));
    recaser();
    if (occupees(etat.abri) >= capacite) {
      defaite(true);
    } else if (etat.plateau.isEmpty) {
      victoire();
    } else if (!coupPossible()) {
      defaite(true);
    }
  }

  // annuler : l'animal refait le chemin a l'envers
  void revenir() {
    final g = geo;
    if (g == null || historique.isEmpty) return;
    final avant = historique.removeLast();
    final rendus = avant.plateau.difference(etat.plateau);
    final anciens = [...enclos, ...partants];
    enclos.clear();
    partants.clear();
    for (final b in rendus) {
      final trouves = anciens.where((a) => a.b == b).toList();
      final a = trouves.isEmpty
          ? Acteur(b, Offset(g.xEnclos(2), g.yEnclos), g.tEnclos(b))
          : trouves.first;
      final inverse = trajet(b, a.p).reversed.map((e) => e.$1).toList();
      a.fete = -1;
      a.groupe = 0;
      a.suivre([
        for (final o in inverse.skip(1)) (o, g.tBete(b)),
        (g.centreBete(b), g.tBete(b)),
      ], .9);
      retours.add(a);
    }
    etat = avant;
    for (final b in etat.abri) {
      final trouves = anciens.where((a) => a.b == b).toList();
      final a = trouves.isEmpty
          ? Acteur(b, Offset(g.xEnclos(0), g.yEnclos), g.tEnclos(b))
          : trouves.first;
      a.fete = -1;
      a.groupe = 0;
      a.file.clear();
      enclos.add(a);
      if (trouves.isEmpty) {
        a.p = placeDe(a);
        eclater(a.p, 5);
      }
    }
    recaser();
    secoue = null;
    gene = null;
  }

  bool get enMouvement =>
      partants.isNotEmpty ||
      retours.isNotEmpty ||
      enclos.any((a) => a.marche || a.groupe > 0);

  Future<void> attendre(int m) async {
    for (var i = 0; i < 80 && mounted && m == manche && enMouvement; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> defaite(bool abriPlein) async {
    fini = true;
    final m = manche;
    await attendre(m);
    if (!mounted || m != manche) return;
    if (abriPlein) {
      tHyene = 0;
      HapticFeedback.heavyImpact();
    }
    await Future.delayed(Duration(milliseconds: abriPlein ? 1700 : 700));
    if (!mounted || m != manche) return;
    final secours = abriPlein ? !sauveAbri : !sauveEtoile;
    final continuer = await panneau<bool>(
      context,
      abriPlein ? 'La hyène arrive !' : "Plus d'étoiles !",
      Column(mainAxisSize: MainAxisSize.min, children: [
        Vignette(abriPlein ? 'a_hyene' : 'a_mouton',
            pose: abriPlein ? 0 : 1, taille: 130),
        Text(
            !abriPlein
                ? 'Trois erreurs.'
                : occupees(etat.abri) >= capacite
                    ? "L'abri est plein."
                    : 'Le bélier n\'a pas ses 2 places.',
            style: const TextStyle(fontSize: 17)),
      ]),
      (c) => [
        Bouton3D(
          haut: const Color(0xFFFFB74D),
          bas: const Color(0xFFE06A12),
          action: () => Navigator.pop(c, false),
          enfant: const Text('Recommencer', style: texteBouton),
        ),
        if (secours)
          Bouton3D(
            action: () => Navigator.pop(c, true),
            enfant: Text(abriPlein ? '6e place' : '+ 1 étoile',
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
      fini = false;
      tHyene = null;
      if (abriPlein) {
        sauveAbri = true;
        capacite = 6;
        geo = Geo(geo!.taille, niv.w, niv.h, 6);
        fond = dessinerFond(geo!);
        revenir();
      } else {
        sauveEtoile = true;
        etoiles = 1;
        secoue = null;
        gene = null;
      }
    });
  }

  Future<void> victoire() async {
    fini = true;
    final m = manche;
    await attendre(m);
    if (!mounted || m != manche) return;
    confettis();
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted || m != manche) return;
    await panneau<void>(
      context,
      'Bravo !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++)
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 1500),
              curve: Interval(i * .2, 1.0, curve: Curves.elasticOut),
              builder: (_, v, enfant) =>
                  Transform.scale(scale: v, child: enfant),
              child: Padding(
                padding: EdgeInsets.only(bottom: i == 1 ? 18 : 0),
                child: icone(i < etoiles ? 'etoile' : 'etoile_vide',
                    i == 1 ? 90 : 72),
              ),
            ),
        ]),
        const Text('Tous les animaux sont rentrés.',
            style: TextStyle(fontSize: 16)),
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
      1: "Touchez un animal : il avance du côté où il regarde, si la voie est libre. 3 pareils dans les enclos rentrent à la grange.",
      2: 'La barrière bloque le passage.',
      3: "L'éléphant fait la sieste : personne ne passe à travers lui.",
      8: 'Les rochers bloquent le passage.',
      15: 'La chèvre avance d\'une case, puis tourne du côté de sa tête.',
      30: 'Le cochon endormi se réveille quand un voisin part.',
      45: 'Le bélier compte comme un mouton, mais il lui faut 2 places libres.',
    };
    final message = messages[niveauActuel];
    if (message == null || !mounted) return;
    final planche = niveauActuel == 15
        ? 'a_chevre'
        : niveauActuel == 30
            ? 'a_cochon'
            : niveauActuel == 45
                ? 'a_belier'
                : 'a_mouton';
    panneau<void>(
      context,
      niveauActuel == 1 ? 'Comment jouer' : 'Nouveau !',
      Column(mainAxisSize: MainAxisSize.min, children: [
        Vignette(planche, pose: niveauActuel == 30 ? 1 : 0, taille: 120),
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
  void avancer() {
    const etapes = [8, 15, 30, 45, 50];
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
    final cour = RRect.fromRectAndRadius(
        Rect.fromLTRB(g.piste.left - g.tw * .2, g.piste.bottom,
            g.piste.right + g.tw * .2, g.yEnclos + g.slot * .56),
        const Radius.circular(18));
    incline(() => c.drawRRect(aire.shift(const Offset(0, 6)),
        Paint()..color = const Color(0x55283C00)));
    c.drawPath(chemin, trait(const Color(0xFFD6A064), g.tw * 1.4));
    incline(() => c.drawRRect(aire, trait(const Color(0xFFD6A064), 6)));
    c.drawRRect(cour, Paint()..color = const Color(0xFFF4CE94));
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
      if (cour.outerRect.contains(o)) continue;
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

    for (final rocher in niv.pierres) {
      poserImage(
          c,
          'd_rocher',
          Rect.fromCenter(
              center: g.centre(rocher),
              width: g.s * 1.15,
              height: g.s *
                  1.15 *
                  art['d_rocher']!.height /
                  art['d_rocher']!.width));
    }
    return enregistreur.endRecording();
  }

  Rect caseEnclos(Geo g, int i) => Rect.fromCenter(
      center: Offset(g.xEnclos(i.toDouble()), g.yEnclos - g.slot * .04),
      width: g.slot * 1.3,
      height: g.slot * 1.4);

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

  // les places de l'abri : libres ou occupees, et le belier sur ses 2 places
  void places(Canvas c, Geo g) {
    final pris = occupees(etat.abri);
    for (final a in enclos) {
      if (a.b.poids != 2 || a.marche) continue;
      final cadre = RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(a.p.dx, g.yEnclos),
              width: g.slot * 1.92,
              height: g.slot * 1.22),
          Radius.circular(g.slot * .2));
      c.drawRRect(
          cadre,
          Paint()
            ..color = Color.fromRGBO(255, 210, 60, .65 + .3 * sin(t * 4))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
    }
    for (var i = 0; i < g.places; i++) {
      final o = Offset(g.xEnclos(i.toDouble()), g.yEnclos + g.slot * .62);
      var couleur =
          i < pris ? const Color(0xFFFF8A1E) : const Color(0xFF8CE04A);
      if (tRefus > 0 && i >= pris && sin(tRefus * 22) > 0) {
        couleur = const Color(0xFFFF2D2D);
      }
      c.drawCircle(o, g.slot * .11, Paint()..color = const Color(0xFF5A2E0C));
      c.drawCircle(o, g.slot * .078, Paint()..color = couleur);
      c.drawCircle(o - Offset(g.slot * .025, g.slot * .03), g.slot * .022,
          Paint()..color = const Color(0xCCFFFFFF));
    }
  }

  // ---------- dessin anime ----------
  // un animal (ou un decor) pose en p, penche de l'angle demande
  void penchant(Canvas c, Offset p, double angle, void Function() dessin) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(angle);
    dessin();
    c.restore();
  }

  void auRepos(Canvas c, Geo g, Bete b) {
    // tres leger decalage : ils ne sont pas alignes au millimetre
    final base = g.centreBete(b) +
        Offset(((b.pos * 37) % 9 - 4).toDouble(),
                ((b.pos * 61) % 9 - 4).toDouble()) *
            (g.s * .01);
    final phase = (b.pos * 1.37) % 3.7;
    final arrivee = ((t - debut - (b.pos % 31) * .02) / .45).clamp(0.0, 1.0);
    final dort = etat.dormeurs.contains(b);
    var o = Offset(0, -(1 - Curves.easeOutBack.transform(arrivee)) * g.s * 1.3);
    final pose = dort || (t + phase) % 3.7 < .15 ? 1 : 0;
    var saut = 0.0;
    final reveil = reveils[b];
    if (reveil != null) {
      saut = sin((1 - reveil / .7) * pi * 2).abs() * g.s * .22;
    } else if (!dort) {
      // petits sauts (les poussins plus souvent)
      final rythme = b.espece == poule ? 7.0 : 31.0;
      final u = (t + b.pos * 2.9) % rythme;
      if (u < .45) saut = sin(u / .45 * pi) * g.s * .16;
    }
    var angle = penche;
    final v = (t + b.pos * 1.7) % 17;
    if (!dort && v < .9) angle += sin(v * 18) * .07 * (1 - v / .9);
    if (b == secoue && tSecoue > 0) {
      final k = (.6 - tSecoue) / .6;
      final avant =
          g.tourner(Offset(pasX[b.dir].toDouble(), pasY[b.dir].toDouble()));
      if (k < .4) {
        o += avant * (sin(k / .4 * pi) * g.s * .35);
      } else {
        o += Offset(sin((k - .4) * pi * 12) * g.s * .14 * (1 - k) / .6, 0);
      }
    }
    penchant(c, base + o - Offset(0, saut), angle, () {
      poserAnimal(c, plancheDe(b), pose, b.dir, Offset.zero, g.tBete(b),
          alpha: arrivee, etire: 1 + .02 * sin(t * 2.4 + phase));
    });
    if (dort) {
      for (var i = 0; i < 2; i++) {
        final k = (t * .55 + i / 2) % 1;
        poserImage(
            c,
            'i_zed',
            Rect.fromCircle(
                center: base +
                    Offset(g.s * (.3 + k * .35), -g.s * (.35 + k * .7)),
                radius: g.s * (.17 + k * .14)),
            alpha: 1 - k);
      }
    }
  }

  void badge(Canvas c, Offset p, double s) {
    c.drawCircle(p, s * .17, Paint()..color = const Color(0xFF7A3E12));
    ecrire(c, '×2', p, s * .2, Colors.white);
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
                fontSize: taille,
                fontWeight: FontWeight.w900,
                color: couleur)),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(c, p - Offset(tp.width / 2, tp.height / 2));
  }

  void enMarche(Canvas c, Geo g, Acteur a) {
    final pas = a.dist / (g.s * .26);
    final pose = a.marche
        ? 2 + pas.floor() % 2
        : ((t + a.b.pos * .7) % 3.1 < .15 ? 1 : 0);
    var saut = a.marche ? sin(pas * pi).abs() * a.taille * .05 : 0.0;
    if (a.fete > 0) saut = sin(a.fete / .55 * pi * 2).abs() * a.taille * .35;
    // droit dans les enclos, penche ailleurs
    final angle = a.p.dy > g.yEnclos - g.slot * .6 ? 0.0 : penche;
    penchant(c, a.p - Offset(0, saut), angle, () {
      poserAnimal(c, plancheDe(a.b), pose, a.dir, Offset.zero, a.taille);
    });
    if (a.b.poids == 2) {
      badge(c, a.p + Offset(a.taille * .18, a.taille * .18), a.taille * .6);
    }
  }

  void peindre(Canvas c, Size taille) {
    final g = geo;
    if (g == null || fond == null) return;
    c.drawPicture(fond!);
    jardin(c, g);
    for (var i = 0; i < g.places; i++) {
      poserImage(c, 'd_enclos', caseEnclos(g, i));
    }
    if (gene != null) {
      c.drawCircle(
          g.centre(gene!),
          g.s * (.5 + .06 * sin(t * 22)),
          Paint()
            ..color = const Color(0xFFFF2D2D)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4);
    }
    final dessins = <(double, void Function())>[];
    for (final b in etat.plateau) {
      if (retours.any((a) => a.b == b)) continue;
      dessins.add((g.centreBete(b).dy, () => auRepos(c, g, b)));
    }
    for (final a in [...enclos, ...partants, ...retours]) {
      dessins.add((a.p.dy, () => enMarche(c, g, a)));
    }
    final e = niv.elephant;
    if (e != null) {
      final p = g.ecran(g.caseLocale(e) + Offset(g.s * .5, g.s));
      dessins.add((
        p.dy,
        () {
          final souffle = 1 + .02 * sin(t * 1.7);
          penchant(c, p, penche, () {
            poserImage(
                c,
                'd_elephant',
                Rect.fromCenter(
                    center: Offset(0, -g.s * .3),
                    width: g.s * 3.9,
                    height: g.s * 3.9 * souffle));
          });
          for (var i = 0; i < 2; i++) {
            final k = (t * .4 + i / 2) % 1;
            poserImage(
                c,
                'i_zed',
                Rect.fromCircle(
                    center: p +
                        Offset(g.s * (.8 + k * .5), -g.s * (1 + k * .9)),
                    radius: g.s * (.18 + k * .16)),
                alpha: 1 - k);
          }
        }
      ));
    }
    final bar = niv.barriere;
    if (bar != null) {
      final p = g.ecran(g.caseLocale(bar) + Offset(g.s * 1.5, 0));
      dessins.add((
        p.dy,
        () => penchant(
            c,
            p,
            penche,
            () => poserImage(
                c,
                'd_barriere2',
                Rect.fromCenter(
                    center: Offset.zero,
                    width: g.s * 4.3,
                    height: g.s * 4.3 * 190 / 320)))
      ));
    }
    dessins.sort((x, y) => x.$1.compareTo(y.$1));
    for (final d in poussieres) {
      final k = 1 - d.vie / d.duree;
      poserImage(c, 'd_poussiere',
          Rect.fromCircle(center: d.p, radius: d.rayon * (.7 + k * 1.2)),
          alpha: ((1 - k) * 1.2).clamp(0.0, 1.0));
    }
    for (final d in dessins) {
      d.$2();
    }
    for (var i = 0; i < g.places; i++) {
      poserImage(c, 'd_enclos_av', caseEnclos(g, i));
    }
    places(c, g);
    airVivant(c, g);
    final h = tHyene;
    if (h != null) {
      final k = Curves.easeOut.transform((h / 1.2).clamp(0.0, 1.0));
      final grand = g.slot * 2.4;
      final x = g.taille.width + grand - k * (g.taille.width * .5 + grand);
      final saut = sin(h * 11).abs() * grand * (k < 1 ? .12 : .05);
      final p = Offset(x, g.yEnclos - grand * .3);
      c.drawRect(Offset.zero & g.taille,
          Paint()..color = Color.fromRGBO(60, 0, 20, .28 * k));
      poserAnimal(c, 'a_hyene', k < 1 ? 2 + (h * 9).floor() % 2 : 0,
          k < 1 ? 3 : 2, p - Offset(0, saut), grand);
    }
    for (final e in eclats) {
      final alpha = (e.vie * 2).clamp(0.0, 1.0);
      final couleur = e.couleur;
      if (couleur == null) {
        poserImage(
            c,
            'i_etoile',
            Rect.fromCircle(center: e.p, radius: e.taille),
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
    if (tBravo < 1.1) {
      final k = Curves.elasticOut.transform((tBravo * 2).clamp(0.0, 1.0));
      final alpha = ((1.1 - tBravo) * 3).clamp(0.0, 1.0);
      final p = Offset(g.taille.width / 2,
          g.milieu.dy - tBravo * g.s);
      final taille = max(1.0, g.taille.width * .13 * k);
      ecrire(c, bravo, p + const Offset(0, 5), taille,
          Color.fromRGBO(90, 30, 0, alpha), Color.fromRGBO(90, 30, 0, alpha));
      ecrire(c, bravo, p, taille, Color.fromRGBO(255, 222, 40, alpha),
          Color.fromRGBO(255, 255, 255, alpha));
    }
    for (final m in montees) {
      final p = m.p - Offset(0, g.s * (.3 + m.age * 1.4));
      final alpha = ((1 - m.age) * 1.8).clamp(0.0, 1.0);
      final texte = m.texte;
      if (texte != null) {
        final refus = texte != '+1';
        final x = refus
            ? p.dx.clamp(g.taille.width * .34, g.taille.width * .66)
            : p.dx;
        ecrire(
            c,
            texte,
            Offset(x, p.dy),
            refus ? g.s * .62 : g.s * .75,
            refus
                ? Color.fromRGBO(220, 30, 20, alpha)
                : Color.fromRGBO(255, 205, 20, alpha),
            Color.fromRGBO(255, 255, 255, alpha));
        continue;
      }
      poserImage(c, 'i_etoile',
          Rect.fromCircle(center: p, radius: g.s * .28), alpha: alpha);
      ecrire(c, '-1', p + Offset(g.s * .45, 0), g.s * .34,
          Color.fromRGBO(200, 20, 20, alpha));
    }
  }

  // ---------- ecran ----------
  // combien d'animaux sont rentres a la grange
  Widget progression() {
    final total = niv.betes.length;
    final sauves = total - etat.plateau.length - etat.abri.length;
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
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutBack,
          width: max(0.0, 110 * sauves / total),
          decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [Color(0xFF9BE85A), Color(0xFFFFE14A)]),
              borderRadius: BorderRadius.circular(8)),
        ),
        Center(
            child: Text('$sauves / $total',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    height: 1.0,
                    fontWeight: FontWeight.w900))),
      ]),
    );
  }

  Widget entete() {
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
              onLongPress: avancer,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFD99155), Color(0xFF8C4F22)]),
                  borderRadius: BorderRadius.circular(18),
                  border:
                      Border.all(color: const Color(0xFFFFE3A0), width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Color(0x66000000), offset: Offset(0, 4))
                  ],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('NIVEAU $niveauActuel', style: texteBouton),
                  const SizedBox(height: 3),
                  progression(),
                ]),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xCC4A2A10),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFFFE3A0), width: 2),
          ),
          child: Row(children: [
            for (var i = 0; i < 3; i++)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 500),
                transitionBuilder: (w, a) => ScaleTransition(
                    scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
                    child: w),
                child: KeyedSubtree(
                  key: ValueKey(i < etoiles),
                  child: icone(i < etoiles ? 'etoile' : 'etoile_vide', 31),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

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
                colors: [
                  Color(0x55FFF3A8),
                  Color(0x00FFF3A8),
                  Color(0x66103000)
                ],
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
                      geo = Geo(taille, niv.w, niv.h, capacite);
                      fond = dessinerFond(geo!);
                      recaser();
                    }
                    return Stack(children: [
                      Positioned.fill(
                        child: GestureDetector(
                          onTapDown: (d) => toucher(d.localPosition),
                          child: CustomPaint(painter: Peintre(this)),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 12,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                              Bouton3D(
                                haut: const Color(0xFF6CC6FF),
                                bas: const Color(0xFF1668C9),
                                marge: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 6),
                                action: fini || historique.isEmpty
                                    ? null
                                    : () => setState(revenir),
                                enfant: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      icone('annuler', 28),
                                      const SizedBox(width: 6),
                                      const Text('Annuler',
                                          style: texteBouton),
                                    ]),
                              ),
                              const SizedBox(width: 16),
                              Bouton3D(
                                haut: const Color(0xFFFFB74D),
                                bas: const Color(0xFFE06A12),
                                marge: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 6),
                                action:
                                    fini ? null : () => setState(charger),
                                enfant: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      icone('rejouer', 28),
                                      const SizedBox(width: 6),
                                      const Text('Recommencer',
                                          style: texteBouton),
                                    ]),
                              ),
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
