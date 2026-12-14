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
  'a_hyene', 'd_grange', 'd_arbre', 'd_sapin', 'd_buisson', 'd_fleur_b',
  'd_fleur_r', 'd_fleur_j', 'd_herbe', 'd_rocher', 'd_cloture', 'd_enclos',
  'd_enclos_av', 'd_buches', 'i_etoile', 'i_zed',
];

// positions de tout ce qui est a l'ecran
class Geo {
  final Size taille;
  final int w, h, places;
  late final double tw, s, slot, rayon, yEnclos;
  late final Rect plateau, piste, grange;
  late final Offset porte;
  late final List<Offset> tour;

  Geo(this.taille, this.w, this.h, this.places) {
    final l = taille.width, ht = taille.height;
    slot = min((l - 12) / places, ht * .105);
    yEnclos = ht - 76 - slot * .5;
    tw = (l * .075).clamp(22.0, 36.0);
    final haut = ht * .09;
    final bas = yEnclos - slot * .5 - 4;
    final dispo = bas - haut - 2 * tw;
    s = min((l - 2 * (tw + 9)) / w, dispo / h);
    plateau = Rect.fromLTWH(
        (l - s * w) / 2, haut + tw + (dispo - s * h) / 2, s * w, s * h);
    piste = plateau.inflate(tw * .5 + 5);
    rayon = tw * 1.3;
    final im = art['d_grange']!;
    final gl = l * .27, gh = gl * im.height / im.width;
    grange = Rect.fromLTWH(l - gl * .9,
        max(-gh * .18, piste.top - tw * .4 - gh * .84), gl, gh);
    porte = Offset(grange.left + gl * .34, grange.top + gh * .80);
    final m = (Path()
          ..addRRect(RRect.fromRectAndRadius(piste, Radius.circular(rayon))))
        .computeMetrics()
        .first;
    tour = [
      for (var i = 0; i < 140; i++)
        m.getTangentForOffset(m.length * i / 140)!.position
    ];
  }

  Offset centre(int c) => Offset(
      plateau.left + (c % w + .5) * s, plateau.top + (c ~/ w + .5) * s);
  double xEnclos(double i) =>
      (taille.width - places * slot) / 2 + slot * (i + .5);
  double get tPlateau => s * 1.28;
  double get tPiste => min(s * 1.28, tw * 2.1);
  double tEnclos(Bete b) => slot * (b.poids == 2 ? 1.35 : 1.1);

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
  double age = 0;
  Montee(this.p);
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
    vue.value++;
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
          a.fete = .8;
          eclater(a.p, 6);
        }
        HapticFeedback.lightImpact();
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
        final bas = Offset(
            a.p.dx.clamp(g.piste.left + g.rayon, g.piste.right - g.rayon),
            g.piste.bottom);
        final haut = Offset(g.taille.width * .66, g.piste.top);
        a.suivre([
          (bas, g.tPiste),
          for (final o in g.surPiste(bas, haut)) (o, g.tPiste),
          (g.porte, g.tPiste * .45),
        ], 1.5 + i * .22);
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

  // du plateau jusqu'a l'enclos : la case, la piste, puis la place
  List<(Offset, double)> trajet(Bete b, Offset fin) {
    final g = geo!;
    final points = <(Offset, double)>[
      for (final c in b.chemin) (g.centre(c), g.tPlateau)
    ];
    final q = g.centre(b.chemin.isEmpty ? b.pos : b.chemin.last);
    final d = b.espece == chevre ? (b.dir + 1) % 4 : b.dir;
    final sortie = d == 0
        ? Offset(q.dx, g.piste.top)
        : d == 1
            ? Offset(g.piste.right, q.dy)
            : d == 2
                ? Offset(q.dx, g.piste.bottom)
                : Offset(g.piste.left, q.dy);
    points.add((sortie, g.tPiste));
    final bas = Offset(
        fin.dx.clamp(g.piste.left + g.rayon, g.piste.right - g.rayon),
        g.piste.bottom);
    points.addAll([for (final o in g.surPiste(sortie, bas)) (o, g.tPiste)]);
    points.add((fin, g.tEnclos(b)));
    return points;
  }

  // ---------- jeu ----------
  void toucher(Offset o) {
    final g = geo;
    if (fini || !pret || g == null || !g.plateau.contains(o)) return;
    final x = ((o.dx - g.plateau.left) / g.s).floor().clamp(0, niv.w - 1);
    final y = ((o.dy - g.plateau.top) / g.s).floor().clamp(0, niv.h - 1);
    final pos = y * niv.w + x;
    final ici = etat.plateau.where((b) => b.pos == pos).toList();
    if (ici.isEmpty) return;
    jouer(ici.first);
  }

  void jouer(Bete b) {
    final g = geo!;
    if (retours.any((a) => a.b == b)) return;
    int? obstacle;
    for (final c in b.chemin) {
      if (niv.rochers.contains(c) || etat.plateau.any((a) => a.pos == c)) {
        obstacle = c;
        break;
      }
    }
    if (obstacle != null || etat.dormeurs.contains(b)) {
      HapticFeedback.heavyImpact();
      montees.add(Montee(g.centre(b.pos)));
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
      etat.dormeurs.removeWhere((a) => voisins(a.pos, b.pos, niv.w));
      ranger(etat.abri, b);
    });
    for (final d in dormaient) {
      if (!etat.dormeurs.contains(d) && etat.plateau.contains(d)) {
        reveils[d] = .7;
      }
    }
    final a = Acteur(b, g.centre(b.pos), g.tPlateau);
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
    a.suivre(points, (long / (g.s * 9)).clamp(.8, 1.7));
    recaser();
    if (occupees(etat.abri) >= capacite) {
      defaite(true);
    } else if (etat.plateau.isEmpty) {
      victoire();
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
        for (final o in inverse.skip(1))
          (o, g.plateau.contains(o) ? g.tPlateau : g.tPiste),
        (g.centre(b.pos), g.tPlateau),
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
        Text(abriPlein ? "L'abri est plein." : 'Trois erreurs.',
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
      8: 'Les rochers bloquent le passage.',
      15: 'La chèvre avance d\'une case, puis tourne du côté de sa tête.',
      30: 'Le cochon endormi se réveille quand un voisin part.',
      45: 'Le bélier compte comme un mouton et prend 2 places.',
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
    c.drawRect(
        Offset.zero & g.taille,
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, Offset(0, ht),
              const [Color(0xFF98D655), Color(0xFF5CAB35)]));
    final r = Random(7);
    for (var i = 0; i < 80; i++) {
      c.drawOval(
          Rect.fromCenter(
              center: Offset(r.nextDouble() * l, r.nextDouble() * ht),
              width: 40 + r.nextDouble() * 90,
              height: 20 + r.nextDouble() * 36),
          Paint()
            ..color =
                i.isEven ? const Color(0x20FFFFB0) : const Color(0x16206000));
    }
    final brin = Paint()
      ..color = const Color(0x55357A1C)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 420; i++) {
      final p = Offset(r.nextDouble() * l, r.nextDouble() * ht);
      c.drawLine(p, p + const Offset(-2.5, -6), brin);
      c.drawLine(p, p + const Offset(2.5, -5), brin);
    }

    Paint trait(Color col, double e) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = e
      ..strokeCap = StrokeCap.round;
    final ronde = Path()
      ..addRRect(
          RRect.fromRectAndRadius(g.piste, Radius.circular(g.rayon)));
    final allee = Path()
      ..moveTo(g.porte.dx, g.porte.dy)
      ..quadraticBezierTo(g.porte.dx - g.tw, g.piste.top, l * .62, g.piste.top);
    final cour = RRect.fromRectAndRadius(
        Rect.fromLTRB(g.piste.left - g.tw * .3, g.piste.bottom,
            g.piste.right + g.tw * .3, g.yEnclos + g.slot * .52),
        const Radius.circular(18));
    c.drawRRect(cour, Paint()..color = const Color(0xFFE9C084));
    for (final (col, e) in [
      (const Color(0xFFB98348), g.tw + 6),
      (const Color(0xFFE9C084), g.tw),
      (const Color(0xFFF4D6A0), g.tw * .45),
    ]) {
      c.drawPath(allee, trait(col, e));
      c.drawPath(ronde, trait(col, e));
    }
    for (final o in g.tour) {
      c.drawOval(
          Rect.fromCenter(
              center: o +
                  Offset((r.nextDouble() - .5) * g.tw * .7,
                      (r.nextDouble() - .5) * g.tw * .7),
              width: 2 + r.nextDouble() * 4,
              height: 2 + r.nextDouble() * 2),
          Paint()..color = const Color(0x66A87338));
    }

    // le damier
    final cadre = RRect.fromRectAndRadius(
        g.plateau.inflate(5), const Radius.circular(17));
    c.drawRRect(cadre.shift(const Offset(0, 4)),
        Paint()..color = const Color(0x55000000));
    c.drawRRect(cadre, Paint()..color = const Color(0xFFFFEBBE));
    c.save();
    c.clipRRect(
        RRect.fromRectAndRadius(g.plateau, const Radius.circular(13)));
    for (var y = 0; y < g.h; y++) {
      for (var x = 0; x < g.w; x++) {
        final q = Rect.fromLTWH(
            g.plateau.left + x * g.s, g.plateau.top + y * g.s, g.s, g.s);
        c.drawRect(
            q,
            Paint()
              ..color = (x + y).isEven
                  ? const Color(0xFFA9C84A)
                  : const Color(0xFFE7B466));
        c.drawRect(Rect.fromLTWH(q.left, q.top, q.width, 2),
            Paint()..color = const Color(0x33FFFFFF));
      }
    }
    c.restore();

    // le decor autour
    void pied(String nom, double x, double y, double largeur) {
      final im = art[nom]!;
      final haut = largeur * im.height / im.width;
      poserImage(
          c, nom, Rect.fromLTWH(x - largeur / 2, y - haut, largeur, haut));
    }

    final libre = g.piste.inflate(g.tw * .7);
    const fleurs = ['d_fleur_b', 'd_fleur_r', 'd_fleur_j', 'd_herbe'];
    var poses = 0;
    for (var i = 0; i < 300 && poses < 46; i++) {
      final p = Offset(r.nextDouble() * l, r.nextDouble() * ht);
      if (libre.contains(p) || cour.outerRect.inflate(8).contains(p)) continue;
      pied(fleurs[poses % 4], p.dx, p.dy, l * (.03 + r.nextDouble() * .025));
      poses++;
    }
    final toit = g.piste.top - g.tw * .5;
    pied('d_cloture', l * .46, toit - 4, l * .24);
    pied('d_sapin', l * .25, toit + 2, l * .11);
    pied('d_arbre', l * .08, toit + 8, l * .19);
    poserImage(c, 'd_grange', g.grange);
    pied('d_buches', g.grange.left - l * .02, toit - 2, l * .07);
    pied('d_buisson', l * .08, ht - 4, l * .24);
    pied('d_arbre', l * .97, ht + 10, l * .22);
    pied('d_cloture', l * .77, ht - 2, l * .2);

    for (final rocher in niv.rochers) {
      poserImage(
          c,
          'd_rocher',
          Rect.fromCenter(
              center: g.centre(rocher),
              width: g.s * 1.2,
              height: g.s * 1.2 * art['d_rocher']!.height /
                  art['d_rocher']!.width));
    }
    for (var i = 0; i < g.places; i++) {
      poserImage(
          c,
          'd_enclos',
          Rect.fromCenter(
              center: Offset(g.xEnclos(i.toDouble()), g.yEnclos),
              width: g.slot * 1.2,
              height: g.slot * 1.2));
    }
    return enregistreur.endRecording();
  }

  // ---------- dessin anime ----------
  void ombre(Canvas c, Offset p, double taille) {
    c.drawOval(
        Rect.fromCenter(
            center: p + Offset(0, taille * .2),
            width: taille * .6,
            height: taille * .28),
        Paint()..color = const Color(0x38000000));
  }

  void auRepos(Canvas c, Geo g, Bete b) {
    final base = g.centre(b.pos);
    final phase = (b.pos * 1.37) % 3.7;
    final arrivee = ((t - debut - (b.pos % 17) * .035) / .45).clamp(0.0, 1.0);
    final dort = etat.dormeurs.contains(b);
    var o = Offset(0, -(1 - Curves.easeOutBack.transform(arrivee)) * g.s * 1.3);
    final pose = dort || (t + phase) % 3.7 < .15 ? 1 : 0;
    var saut = 0.0;
    final reveil = reveils[b];
    if (reveil != null) {
      saut = sin((1 - reveil / .7) * pi * 2).abs() * g.s * .22;
    } else if (!dort && (t + b.pos * 2.9) % 13 < .45) {
      saut = sin((t + b.pos * 2.9) % 13 / .45 * pi) * g.s * .1;
    }
    if (b == secoue && tSecoue > 0) {
      final k = (.6 - tSecoue) / .6;
      if (k < .4) {
        o += Offset(pasX[b.dir].toDouble(), pasY[b.dir].toDouble()) *
            (sin(k / .4 * pi) * g.s * .3);
      } else {
        o += Offset(sin((k - .4) * pi * 12) * g.s * .12 * (1 - k) / .6, 0);
      }
    }
    ombre(c, base + Offset(o.dx, 0), g.tPlateau);
    poserAnimal(c, plancheDe(b), pose, b.dir, base + o - Offset(0, saut),
        g.tPlateau,
        alpha: arrivee, etire: 1 + .025 * sin(t * 2.4 + phase));
    if (dort) {
      for (var i = 0; i < 3; i++) {
        final k = (t * .55 + i / 3) % 1;
        poserImage(
            c,
            'i_zed',
            Rect.fromCircle(
                center: base +
                    Offset(g.s * (.16 + k * .26), -g.s * (.16 + k * .55)),
                radius: g.s * (.11 + k * .09)),
            alpha: 1 - k);
      }
    }
    if (b.poids == 2) badge(c, base + Offset(g.s * .3, g.s * .3), g.s);
  }

  void badge(Canvas c, Offset p, double s) {
    c.drawCircle(p, s * .17, Paint()..color = const Color(0xFF7A3E12));
    ecrire(c, '×2', p, s * .2, Colors.white);
  }

  void ecrire(Canvas c, String texte, Offset p, double taille, Color couleur) {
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
    var saut = a.marche ? sin(pas * pi).abs() * a.taille * .07 : 0.0;
    if (a.fete > 0) saut = sin(a.fete / .8 * pi * 2).abs() * a.taille * .4;
    ombre(c, a.p, a.taille);
    poserAnimal(
        c, plancheDe(a.b), pose, a.dir, a.p - Offset(0, saut), a.taille);
    if (a.b.poids == 2) {
      badge(c, a.p + Offset(a.taille * .25, a.taille * .25), a.taille * .75);
    }
  }

  void peindre(Canvas c, Size taille) {
    final g = geo;
    if (g == null || fond == null) return;
    c.drawPicture(fond!);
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
      dessins.add((g.centre(b.pos).dy, () => auRepos(c, g, b)));
    }
    for (final a in [...enclos, ...partants, ...retours]) {
      dessins.add((a.p.dy, () => enMarche(c, g, a)));
    }
    dessins.sort((x, y) => x.$1.compareTo(y.$1));
    for (final d in dessins) {
      d.$2();
    }
    for (var i = 0; i < g.places; i++) {
      poserImage(
          c,
          'd_enclos_av',
          Rect.fromCenter(
              center: Offset(g.xEnclos(i.toDouble()), g.yEnclos),
              width: g.slot * 1.2,
              height: g.slot * 1.2));
    }
    final h = tHyene;
    if (h != null) {
      final k = Curves.easeOut.transform((h / 1.2).clamp(0.0, 1.0));
      final grand = g.slot * 2.4;
      final x = g.taille.width + grand - k * (g.taille.width * .5 + grand);
      final saut = sin(h * 11).abs() * grand * (k < 1 ? .12 : .05);
      final p = Offset(x, g.yEnclos - grand * .3);
      c.drawRect(Offset.zero & g.taille,
          Paint()..color = Color.fromRGBO(60, 0, 20, .28 * k));
      ombre(c, p, grand);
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
    for (final m in montees) {
      final p = m.p - Offset(0, g.s * (.3 + m.age));
      final alpha = (1 - m.age).clamp(0.0, 1.0);
      poserImage(c, 'i_etoile',
          Rect.fromCircle(center: p, radius: g.s * .28), alpha: alpha);
      ecrire(c, '-1', p + Offset(g.s * .45, 0), g.s * .34,
          Color.fromRGBO(200, 20, 20, alpha));
    }
  }

  // ---------- ecran ----------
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
                child: Text('NIVEAU $niveauActuel', style: texteBouton),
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
      backgroundColor: const Color(0xFF98D655),
      body: SafeArea(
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
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                              Bouton3D(
                                haut: const Color(0xFF6CC6FF),
                                bas: const Color(0xFF1668C9),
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
                    ]);
                  }),
                ),
              ]),
      ),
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
