import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart';
import 'plateau.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(MaterialApp(
    title: 'HAFO',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFFF59E0B)),
    home: const Accueil(),
  ));
}

typedef Mouvement = Offset Function(double u, double v);

double zone(double u, double v, double x, double y, double r) =>
    exp(-((u - x) * (u - x) + (v - y) * (v - y)) / (r * r));

double doux(double x) {
  final k = x.clamp(0.0, 1.0);
  return k * k * (3 - 2 * k);
}

// deplacement d'un point quand on tourne autour de (px, py), image de L x H
Offset tourne(double u, double v, double px, double py, double angle, double l,
    double h) {
  final dx = (u - px) * l, dy = (v - py) * h;
  final x = dx * cos(angle) - dy * sin(angle);
  final y = dx * sin(angle) + dy * cos(angle);
  return Offset((x - dx) / l, (y - dy) / h);
}

class Oeil {
  final double u, v, ru, rv;
  const Oeil(this.u, this.v, this.ru, this.rv);
}

const yeuxMouton = [Oeil(.695, .68, .062, .082), Oeil(.873, .636, .03, .062)];
const yeuxLion = [Oeil(.249, .38, .034, .062), Oeil(.378, .50, .034, .062)];
const yeuxGirafe = [Oeil(.587, .43, .07, .092), Oeil(.807, .42, .028, .07)];
const yeuxOiseau = [Oeil(.542, .253, .052, .072), Oeil(.728, .253, .042, .07)];

class Accueil extends StatefulWidget {
  const Accueil({super.key});
  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> with TickerProviderStateMixin {
  late final horloge =
      AnimationController(vsync: this, duration: const Duration(hours: 1))
        ..repeat();
  late final entree = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2200))
    ..forward();
  final sauts = <String, double>{};
  double depart = 1.2;
  int onglet = 2;

  double get temps => horloge.value * 3600;

  @override
  void initState() {
    super.initState();
    chargerArt([
      'mouton', 'lion', 'girafe', 'oiseau', 'branche', 'feuillage', 'd_herbe',
      'touffe', 'feuille',
      'd_fleur_b', 'd_fleur_r', 'd_fleur_j', 'd_buisson',
    ]).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    horloge.dispose();
    entree.dispose();
    super.dispose();
  }

  // ----- le mouton broute, releve la tete, mache -----
  double get teteMouton {
    final c = temps % 6;
    if (c < 2.4) return 0;
    if (c < 3.0) return doux((c - 2.4) / .6);
    if (c < 4.8) return 1;
    if (c < 5.4) return 1 - doux((c - 4.8) / .6);
    return 0;
  }

  Offset mouton(double u, double v) {
    final pattes = (1 - doux((u - .60) / .08)) * doux((v - .72) / .08);
    final poids = doux((u - .36) / .2) * doux((v - .36) / .16) * (1 - pattes);
    final lever = teteMouton;
    final mache = sin(temps * 13) * (lever < .5 ? 1.0 : .6);
    final bouche = zone(u, v, .80, .86, .12) * mache;
    final d = tourne(u, v, .58, .50, -.32 * lever * poids, 518, 393);
    return d + Offset(bouche * .008, bouche * .03);
  }

  // ----- le lion penche la tete, tape de la patte, remue la queue -----
  Offset lion(double u, double v) {
    final tete = doux((.62 - u) / .2) * doux((.86 - v) / .2);
    final d = tourne(u, v, .20, .80, sin(temps * 1.1) * .075 * tete, 904, 487);
    final p = temps % 4.5;
    final patte =
        zone(u, v, .24, .90, .13) * (p < 1.5 ? sin(p / 1.5 * pi * 3).abs() : 0.0);
    final queue = zone(u, v, .93, .83, .11);
    return d +
        Offset(queue * sin(temps * 3.2) * .03,
            -patte * .12 - queue * (sin(temps * 3.2) + 1) * .09);
  }

  // ----- la girafe tend le cou, mord les feuilles, puis les mache -----
  double get cycleGirafe => temps % 8;
  // 0 = au repos, 1 = le museau dans les feuilles
  double get allonge {
    final c = cycleGirafe;
    if (c < 1.3) return doux(c / 1.3);
    if (c < 2.5) return 1;
    if (c < 3.6) return 1 - doux((c - 2.5) / 1.1);
    return 0;
  }

  // les coups de machoire quand elle arrache les feuilles
  double get morsure {
    final c = cycleGirafe;
    if (c < 1.3 || c > 2.5) return 0;
    return sin((c - 1.3) / 1.2 * pi * 3).abs();
  }

  // ce qui reste dans la bouche (1 puis mange petit a petit)
  double get bouchee {
    final c = cycleGirafe;
    if (c < 1.9 || c > 6.0) return 0;
    if (c < 3.6) return 1;
    return 1 - (c - 3.6) / 2.4;
  }

  bool get mache => cycleGirafe > 3.0 && cycleGirafe < 6.0;

  Offset girafe(double u, double v) {
    // la tete s'avance, la base du cou reste derriere le buisson
    final tete = doux((u - .10) / .50);
    final bouche = zone(u, v, .76, .80, .13) *
        (mache ? sin(temps * 14).abs() : morsure);
    final machoire = mache ? zone(u, v, .80, .66, .25) * sin(temps * 14) : 0.0;
    return Offset(tete * allonge * .13 + machoire * .008,
        tete * allonge * .02 + bouche * .05);
  }

  Offset oiseau(double u, double v) {
    final aile = (((u - .5).abs() - .18) / .32).clamp(0.0, 1.0);
    final t = temps - depart;
    final vole = t >= 0 && t < 3.6;
    final battement = vole
        ? sin(temps * 24) * .30
        : sin(temps * 3) * .03 + (temps % 5 < .6 ? sin(temps * 22) * .14 : 0.0);
    return Offset(0, aile * battement);
  }

  void toucher(String nom) {
    if (nom == 'oiseau') {
      if (temps - depart > 3.6) depart = temps;
    } else if (nom != 'branche') {
      HapticFeedback.selectionClick();
      sauts[nom] = temps;
    }
  }

  void dire(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool cligne(double periode, double decalage) =>
      (temps + decalage) % periode < .18;

  Widget animal(String nom, double x, double y, double largeur,
      {Mouvement? bouge,
      double angle = 0,
      Alignment pivot = Alignment.center,
      double souffle = 0,
      bool miroir = false,
      List<Oeil> yeux = const [],
      Color paupiere = Colors.white,
      bool ferme = false}) {
    final image = art[nom];
    if (image == null) return const SizedBox();
    final saut = ((temps - (sauts[nom] ?? -1.0)) / .5).clamp(0.0, 1.0);
    Widget dessin = CustomPaint(
        painter: Vivant(image, bouge, ferme ? yeux : const [], paupiere));
    if (miroir) dessin = Transform.flip(flipX: true, child: dessin);
    return Positioned(
      left: x,
      top: y - sin(saut * pi) * largeur * .16,
      width: largeur,
      height: largeur * image.height / image.width,
      child: GestureDetector(
        onTap: () => toucher(nom),
        child: Transform.rotate(
          angle: angle,
          alignment: pivot,
          child: Transform.scale(
              scaleY: 1 + souffle,
              alignment: Alignment.bottomCenter,
              child: dessin),
        ),
      ),
    );
  }

  Widget plante(String nom, double cx, double bas, double largeur,
      {double balance = 0}) {
    final image = art[nom];
    if (image == null) return const SizedBox();
    final hauteur = largeur * image.height / image.width;
    return Positioned(
      left: cx - largeur / 2,
      top: bas - hauteur,
      width: largeur,
      height: hauteur,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: balance,
          alignment: Alignment.bottomCenter,
          child: RawImage(image: image, fit: BoxFit.fill),
        ),
      ),
    );
  }

  // les feuilles dans la bouche, et celle qui tombe
  List<Widget> feuillesMangees(double w, double yGirafe) {
    final image = art['feuille'], tete = art['girafe'];
    if (image == null || tete == null) return const [];
    final lg = w * .48, ht = lg * tete.height / tete.width;
    // la place de la bouche, en suivant le mouvement du cou
    final d = girafe(.76, .77);
    final pivot = Offset(lg * .075, ht * .95);
    final p = Offset((.76 + d.dx) * lg, (.77 + d.dy) * ht) - pivot;
    final a = allonge * .06;
    final bouche = Offset(-w * .05 + allonge * w * .055, yGirafe) +
        pivot +
        Offset(p.dx * cos(a) - p.dy * sin(a), p.dx * sin(a) + p.dy * cos(a));
    Widget une(Offset o, double taille, double angle, double alpha) =>
        Positioned(
          left: o.dx,
          top: o.dy - taille * .3,
          width: taille,
          height: taille * image.height / image.width,
          child: IgnorePointer(
            child: Opacity(
              opacity: alpha.clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: angle,
                alignment: Alignment.centerLeft,
                child: RawImage(image: image, fit: BoxFit.fill),
              ),
            ),
          ),
        );
    final reste = bouchee;
    final secoue = mache ? sin(temps * 14) * .18 : 0.0;
    final c = cycleGirafe;
    return [
      if (reste > 0)
        for (var i = 0; i < 3; i++)
          une(bouche, w * (.035 + .055 * reste), -.45 + i * .5 + secoue, 1),
      // une feuille s'echappe et tombe en tournant
      if (c > 2.4 && c < 4.8)
        une(
            bouche +
                Offset(sin((c - 2.4) * 4) * w * .03,
                    (c - 2.4) * (c - 2.4) * w * .055),
            w * .055,
            (c - 2.4) * 3,
            (4.8 - c) * 1.5),
    ];
  }

  Widget ombre(double cx, double cy, double largeur) => Positioned(
        left: cx - largeur / 2,
        top: cy - largeur * .09,
        width: largeur,
        height: largeur * .18,
        child: const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.rectangle,
              borderRadius: BorderRadius.all(Radius.elliptical(200, 40)),
              gradient: RadialGradient(
                  colors: [Color(0x77203000), Color(0x00203000)], radius: 1.6),
            ),
          ),
        ),
      );

  Widget pastille(String nom, String texte) => Container(
        padding: const EdgeInsets.fromLTRB(5, 3, 14, 3),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xEE7A461C), Color(0xEE3E1F08)]),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFFFD35A), width: 2),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), offset: Offset(0, 4))
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          icone(nom, 32),
          const SizedBox(width: 5),
          Text(texte, style: texteBouton),
        ]),
      );

  Widget rond(String nom, Color haut, Color bas, String message) => Bouton3D(
        haut: haut,
        bas: bas,
        rayon: 40,
        marge: const EdgeInsets.all(7),
        action: () => dire(message),
        enfant: icone(nom, 42),
      );

  Widget scene(double w, double h) {
    final t = temps;
    if (t - depart > 9) depart = t;
    final p = ((t - depart) / 3.6).clamp(0.0, 1.0);
    final vol = sin(p * pi);
    final perchoir = t % 2.8 < .3 ? sin(t % 2.8 / .3 * pi) * w * .035 : 0.0;
    final zoom =
        Curves.elasticOut.transform((entree.value / .7).clamp(0.0, 1.0));
    final bouton = Curves.easeOutBack
        .transform(((entree.value - .6) / .4).clamp(0.0, 1.0));
    final yGirafe = h * .40;
    final basMouton = h - w * .31;
    return Stack(children: [
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2F8FE8), Color(0xFF96E6FF)],
              stops: [0, .42],
            ),
          ),
        ),
      ),
      Positioned.fill(child: CustomPaint(painter: Nuages(t))),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Image.asset('${dossier}fond.webp', fit: BoxFit.fitWidth),
      ),
      animal('branche', w * .47, h * .47, w * .56),
      // les feuilles que la girafe vient brouter, au bout de la branche
      plante(
          'touffe',
          w * .50,
          yGirafe + w * .41,
          w * .22 * (1 - bouchee * .14),
          balance: sin(t * 1.3) * .03 + morsure * sin(t * 40) * .07),
      animal('girafe', -w * .05 + allonge * w * .055, yGirafe, w * .48,
          bouge: girafe,
          angle: allonge * .06,
          pivot: const Alignment(-.85, .9),
          yeux: yeuxGirafe,
          paupiere: const Color(0xFFFDC93B),
          ferme: cligne(4.1, 1.3) || (mache && temps % 1.6 < .5)),
      ...feuillesMangees(w, yGirafe),
      plante('feuillage', w * .05, yGirafe + w * .57, w * .44,
          balance: sin(t * 1.3) * .015),
      animal(
          'oiseau',
          w * (.60 - vol * .62),
          h * .47 - w * (.12 + sin(p * 2 * pi) * .08) - vol * h * .13 - perchoir,
          w * .27,
          bouge: oiseau,
          angle: p > 0 && p < 1 ? -sin(p * 2 * pi) * .3 : 0,
          yeux: yeuxOiseau,
          paupiere: const Color(0xFF1887D3),
          ferme: cligne(3.7, .4)),
      ombre(w * .22, basMouton, w * .40),
      animal('mouton', -w * .01, basMouton - w * .46 * .759, w * .46,
          bouge: mouton,
          souffle: sin(t * 2.2) * .018,
          yeux: yeuxMouton,
          paupiere: const Color(0xFFF8C4A0),
          ferme: cligne(3.3, 0)),
      plante('d_herbe', w * .375, basMouton + w * .02, w * .13,
          balance: sin(t * 13) * (teteMouton < .5 ? .07 : .012)),
      plante('d_fleur_r', w * .05, basMouton + w * .02, w * .06,
          balance: sin(t * 2) * .12),
      plante('d_fleur_b', w * .25, basMouton + w * .035, w * .05,
          balance: sin(t * 2.3) * .12),
      ombre(w * .66, h - w * .245, w * .62),
      animal('lion', w * .34, h - w * (.24 + .66 * .539), w * .66,
          bouge: lion,
          souffle: sin(t * 1.9) * .022,
          yeux: yeuxLion,
          paupiere: const Color(0xFFF8A80C),
          ferme: cligne(3.9, 2.1)),
      Positioned.fill(
          child: IgnorePointer(child: CustomPaint(painter: Papillons(t)))),
      Positioned(
        left: w * .07,
        top: h * .11,
        width: w * .86,
        child: Transform.translate(
          offset: Offset(0, sin(t * 1.6) * 6),
          child: Transform.scale(
            scale: zoom,
            child: Reflet(
                (t % 4) / 4, Image.asset('${dossier}hafo_logo.png')),
          ),
        ),
      ),
      Positioned(
        left: 8,
        right: 8,
        top: 8,
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              pastille('coeur', '5 Pleine'),
              pastille('piece', '150'),
              pastille('etoile', '0'),
            ],
          ),
        ),
      ),
      Positioned(
        left: w * .035,
        bottom: w * .05,
        child: rond('cadeau', const Color(0xFFD9A3FF), const Color(0xFF7A2FB5),
            'Cadeau du jour : bientôt'),
      ),
      Positioned(
        right: w * .035,
        bottom: w * .05,
        child: rond('video', const Color(0xFF9AD8FF), const Color(0xFF1668C9),
            'Vidéo récompensée : bientôt'),
      ),
      Positioned(
        left: w * .23,
        width: w * .54,
        bottom: w * .045,
        child: Transform.scale(
          scale: bouton * (1 + .04 * sin(t * 4)),
          child: Bouton3D(
            rayon: 34,
            marge: const EdgeInsets.symmetric(vertical: 6),
            action: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const Jeu())),
            enfant: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('JOUER',
                  style: texteBouton.copyWith(fontSize: 30, height: 1.05)),
              Text('Niveau $niveauActuel',
                  style: texteBouton.copyWith(fontSize: 14, height: 1.1)),
            ]),
          ),
        ),
      ),
    ]);
  }

  static const titres = [
    'Boutique',
    'Village',
    'Accueil',
    'Trophées',
    'Réglages'
  ];
  static const icones = [
    'boutique',
    'village',
    'accueil',
    'trophee',
    'reglages'
  ];

  Widget barre() => Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFF6DE), Color(0xFFFFD995)]),
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: const Color(0xFFB9743A), width: 3),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 70,
            child: Row(children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => onglet = i);
                    },
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedScale(
                            scale: onglet == i ? 1.3 : 1.0,
                            duration: const Duration(milliseconds: 350),
                            curve: Curves.easeOutBack,
                            child: icone(icones[i], 34),
                          ),
                          const SizedBox(height: 4),
                          Text(titres[i],
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: onglet == i
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                  color: const Color(0xFF6A3A14))),
                        ]),
                  ),
                ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFEBC0),
      body: onglet == 2
          ? LayoutBuilder(
              builder: (context, c) => AnimatedBuilder(
                animation: Listenable.merge([horloge, entree]),
                builder: (context, _) => scene(c.maxWidth, c.maxHeight),
              ),
            )
          : Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                icone(icones[onglet], 130),
                const SizedBox(height: 14),
                Text('${titres[onglet]} : bientôt',
                    style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF6A3A14))),
              ]),
            ),
      bottomNavigationBar: barre(),
    );
  }
}

// l'image est posee sur un filet : bouger le filet fait bouger le personnage
class Vivant extends CustomPainter {
  final ui.Image image;
  final Mouvement? bouge;
  final List<Oeil> fermes;
  final Color paupiere;
  Vivant(this.image, this.bouge, this.fermes, this.paupiere);

  Offset place(double u, double v, Size size) {
    final d = bouge?.call(u, v) ?? Offset.zero;
    return Offset((u + d.dx) * size.width, (v + d.dy) * size.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const n = 24;
    final points = <Offset>[], texture = <Offset>[];
    final indices = <int>[];
    for (var j = 0; j <= n; j++) {
      for (var i = 0; i <= n; i++) {
        final u = i / n, v = j / n;
        points.add(place(u, v, size));
        texture.add(Offset(u * image.width, v * image.height));
        if (i < n && j < n) {
          final a = j * (n + 1) + i, b = a + n + 1;
          indices.addAll([a, a + 1, b, a + 1, b + 1, b]);
        }
      }
    }
    canvas.drawVertices(
      ui.Vertices(ui.VertexMode.triangles, points,
          textureCoordinates: texture, indices: indices),
      BlendMode.srcOver,
      Paint()
        ..shader = ui.ImageShader(image, TileMode.clamp, TileMode.clamp,
            Matrix4.identity().storage,
            filterQuality: FilterQuality.medium),
    );
    for (final o in fermes) {
      final c = place(o.u, o.v, size);
      final a = place(o.u + o.ru, o.v, size) - c;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(atan2(a.dy, a.dx));
      final r = Rect.fromCenter(
          center: Offset.zero,
          width: o.ru * 2 * size.width,
          height: o.rv * 2 * size.height);
      canvas.drawOval(r, Paint()..color = paupiere);
      canvas.drawArc(
          r.deflate(r.width * .08),
          .35,
          pi - .7,
          false,
          Paint()
            ..color = const Color(0xFF4A2410)
            ..style = PaintingStyle.stroke
            ..strokeWidth = r.width * .11
            ..strokeCap = StrokeCap.round);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(Vivant oldDelegate) => true;
}

class Papillons extends CustomPainter {
  final double t;
  Papillons(this.t);

  @override
  void paint(Canvas canvas, Size s) {
    const teintes = [Color(0xFFFF6FA5), Color(0xFFFFE14A), Color(0xFF8E7CFF)];
    for (var i = 0; i < 3; i++) {
      final k = t * (.23 + i * .05) + i * 2.1;
      final p = Offset(s.width * (.5 + .42 * sin(k * 1.3)),
          s.height * (.62 + .16 * sin(k * 2.1 + i)) + sin(t * 7 + i) * 6);
      final ouvre = .25 + .75 * sin(t * 14 + i).abs();
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(sin(k * 3) * .4);
      final aile = Paint()..color = teintes[i];
      for (final sens in [-1.0, 1.0]) {
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(sens * 7 * ouvre, -4),
                width: 14 * ouvre,
                height: 13),
            aile);
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(sens * 5 * ouvre, 5),
                width: 10 * ouvre,
                height: 9),
            aile);
      }
      canvas.drawLine(
          const Offset(0, -7),
          const Offset(0, 8),
          Paint()
            ..color = const Color(0xFF4A2410)
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(Papillons oldDelegate) => true;
}

class Nuages extends CustomPainter {
  final double t;
  Nuages(this.t);

  @override
  void paint(Canvas canvas, Size s) {
    final blanc = Paint()..color = const Color(0x99FFFFFF);
    for (var i = 0; i < 3; i++) {
      final x = (t * (8 + i * 5) + i * 170) % (s.width + 160) - 80;
      final y = 90.0 + i * 60;
      canvas.drawPath(
        Path()
          ..addOval(
              Rect.fromCenter(center: Offset(x, y), width: 100, height: 30))
          ..addOval(
              Rect.fromCircle(center: Offset(x - 14, y - 10), radius: 20))
          ..addOval(
              Rect.fromCircle(center: Offset(x + 18, y - 6), radius: 15)),
        blanc,
      );
    }
  }

  @override
  bool shouldRepaint(Nuages oldDelegate) => true;
}

class Reflet extends StatelessWidget {
  final double t;
  final Widget enfant;
  const Reflet(this.t, this.enfant, {super.key});

  @override
  Widget build(BuildContext context) {
    final x = t * 4 - 2;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (zone) => LinearGradient(
        begin: Alignment(x - 0.3, -0.3),
        end: Alignment(x + 0.3, 0.3),
        colors: const [
          Color(0x00FFFFFF),
          Color(0x99FFFFFF),
          Color(0x00FFFFFF)
        ],
      ).createShader(zone),
      child: enfant,
    );
  }
}
