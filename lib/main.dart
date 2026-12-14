import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'jeu.dart';

const dossier = 'assets/images/';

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
  final images = <String, ui.Image>{};
  final sauts = <String, double>{};
  double depart = -6;
  int onglet = 2;

  double get temps => horloge.value * 3600;

  @override
  void initState() {
    super.initState();
    charger();
  }

  Future<void> charger() async {
    for (final nom in ['mouton', 'lion', 'girafe', 'oiseau', 'branche']) {
      final data = await rootBundle.load('$dossier$nom.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      images[nom] = (await codec.getNextFrame()).image;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    horloge.dispose();
    entree.dispose();
    super.dispose();
  }

  Offset mouton(double u, double v) {
    final p = temps % 6;
    final mache = p < 4 ? sin(temps * 11) : 0.0;
    final leve = p < 4 ? 0.0 : sin((p - 4) / 2 * pi);
    final tete = zone(u, v, .76, .66, .23);
    return Offset(tete * mache * .012, tete * (mache * .02 - leve * .11));
  }

  Offset lion(double u, double v) {
    final p = temps % 5;
    final patte =
        zone(u, v, .22, .91, .13) * (p < 1.6 ? sin(p * 2 * pi).abs() : 0.0);
    final tete = zone(u, v, .28, .42, .28) * sin(temps * 1.3);
    final dos = zone(u, v, .64, .55, .22) * (sin(temps * 1.8) + 1);
    return Offset(tete * .014, tete * .01 - patte * .09 - dos * .012);
  }

  Offset girafe(double u, double v) {
    final poids = ((u - .15 + 1 - v) / 1.4).clamp(0.0, 1.0);
    final bouche = zone(u, v, .75, .73, .14) *
        (temps % 4 < 2.5 ? sin(temps * 10) : 0.0);
    return Offset(poids * sin(temps * 1.2) * .025,
        poids * sin(temps * 2.4) * .012 + bouche * .03);
  }

  Offset oiseau(double u, double v) {
    final aile = (((u - .5).abs() - .18) / .32).clamp(0.0, 1.0);
    final battement =
        temps - depart < 4 ? sin(temps * 20) * .2 : sin(temps * 3) * .025;
    return Offset(0, aile * battement);
  }

  void toucher(String nom) {
    if (nom == 'oiseau') {
      if (temps - depart > 4) depart = temps;
    } else if (nom != 'branche') {
      sauts[nom] = temps;
    }
  }

  void dire(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Widget animal(String nom, double x, double y, double largeur,
      {Mouvement? bouge, double angle = 0, bool miroir = false}) {
    final image = images[nom];
    if (image == null) return const SizedBox();
    final saut = ((temps - (sauts[nom] ?? -1.0)) / .5).clamp(0.0, 1.0);
    Widget dessin = CustomPaint(painter: Vivant(image, bouge));
    if (miroir) dessin = Transform.flip(flipX: true, child: dessin);
    return Positioned(
      left: x,
      top: y - sin(saut * pi) * largeur * .12,
      width: largeur,
      height: largeur * image.height / image.width,
      child: GestureDetector(
        onTap: () => toucher(nom),
        child: Transform.rotate(angle: angle, child: dessin),
      ),
    );
  }

  Widget pastille(IconData icone, Color couleur, String texte) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xDD5D3411),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFFFC93C), width: 2),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, color: couleur, size: 22),
          const SizedBox(width: 6),
          Text(texte,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16)),
        ]),
      );

  Widget rond(IconData icone, Color couleur, String message) =>
      GestureDetector(
        onTap: () => dire(message),
        child: CircleAvatar(
          radius: 28,
          backgroundColor: const Color(0xFFFFC93C),
          child: CircleAvatar(
            radius: 24,
            backgroundColor: couleur,
            child: Icon(icone, color: Colors.white, size: 28),
          ),
        ),
      );

  Widget scene(double w, double h) {
    final t = temps;
    if (t - depart > 13) depart = t;
    final p = ((t - depart) / 4).clamp(0.0, 1.0);
    final vol = sin(p * pi);
    final zoom =
        Curves.elasticOut.transform((entree.value / .7).clamp(0.0, 1.0));
    final bouton = Curves.easeOutBack
        .transform(((entree.value - .6) / .4).clamp(0.0, 1.0));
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
      animal('branche', -w * .20, h * .41, w * .56, miroir: true),
      animal('girafe', -w * .14, h * .43, w * .46, bouge: girafe, angle: .38),
      animal('branche', w * .47, h * .47, w * .56),
      animal('oiseau', w * (.60 - vol * .55),
          h * .47 - w * (.12 + vol * .18 + sin(p * 2 * pi) * .06), w * .26,
          bouge: oiseau),
      animal('mouton', 0, h - w * (.40 + .43 * .76), w * .43, bouge: mouton),
      animal('lion', w * .34, h - w * (.24 + .66 * .539), w * .66,
          bouge: lion),
      Positioned(
        left: w * .07,
        top: h * .11,
        width: w * .86,
        child: Transform.translate(
          offset: Offset(0, sin(t * 1.6) * 5),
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
              pastille(Icons.favorite, Colors.redAccent, '5  Pleine'),
              pastille(Icons.monetization_on, Colors.amber, '150'),
              pastille(Icons.star, Colors.yellow, '0'),
            ],
          ),
        ),
      ),
      Positioned(
        left: w * .03,
        bottom: w * .05,
        child: rond(Icons.card_giftcard, const Color(0xFF8E44AD),
            'Cadeau du jour : bientôt'),
      ),
      Positioned(
        right: w * .03,
        bottom: w * .05,
        child: rond(Icons.ondemand_video, const Color(0xFF1E88E5),
            'Vidéo récompensée : bientôt'),
      ),
      Positioned(
        left: w * .2,
        width: w * .6,
        bottom: w * .04,
        height: w * .17,
        child: Transform.scale(
          scale: bouton * (1 + .03 * sin(t * 4)),
          child: GestureDetector(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Jeu())),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF8BE04A), Color(0xFF2E8B1F)],
                ),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: const Color(0xFFFFD54F), width: 4),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 8,
                      offset: Offset(0, 5))
                ],
              ),
              child: Text("NIVEAU $niveauActuel",
                  style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Color(0xAA14500A), offset: Offset(2, 2))
                      ])),
            ),
          ),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    const titres = ['Boutique', 'Village', 'Accueil', 'Trophées', 'Réglages'];
    const icones = [
      Icons.storefront,
      Icons.cottage,
      Icons.home,
      Icons.emoji_events,
      Icons.settings
    ];
    return Scaffold(
      body: onglet == 2
          ? LayoutBuilder(
              builder: (context, c) => AnimatedBuilder(
                animation: Listenable.merge([horloge, entree]),
                builder: (context, _) => scene(c.maxWidth, c.maxHeight),
              ),
            )
          : Center(
              child: Text('${titres[onglet]} : bientôt',
                  style: const TextStyle(fontSize: 22))),
      bottomNavigationBar: NavigationBar(
        selectedIndex: onglet,
        onDestinationSelected: (i) => setState(() => onglet = i),
        destinations: [
          for (var i = 0; i < 5; i++)
            NavigationDestination(icon: Icon(icones[i]), label: titres[i]),
        ],
      ),
    );
  }
}

class Vivant extends CustomPainter {
  final ui.Image image;
  final Mouvement? bouge;
  Vivant(this.image, this.bouge);

  @override
  void paint(Canvas canvas, Size size) {
    const n = 16;
    final points = <Offset>[], texture = <Offset>[];
    final indices = <int>[];
    for (var j = 0; j <= n; j++) {
      for (var i = 0; i <= n; i++) {
        final u = i / n, v = j / n;
        final d = bouge?.call(u, v) ?? Offset.zero;
        points.add(Offset((u + d.dx) * size.width, (v + d.dy) * size.height));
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
  }

  @override
  bool shouldRepaint(Vivant oldDelegate) => true;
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
