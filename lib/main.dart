import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart';
import 'loup.dart';
import 'plateau.dart';
import 'aventure.dart' show Aventure;
import 'match.dart' show sorteA;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await chargerSauvegarde();
  runApp(MaterialApp(
    title: 'Skyhowl',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF2E8EF0)),
    home: const Ouverture(),
  ));
}

// passage en fondu d'un ecran a l'autre
Route<void> fondu(Widget page) => PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, enfant) =>
          FadeTransition(opacity: a, child: enfant),
    );

// ---------- l'ouverture : le logo arrive dans un ciel etoile ----------
class Ouverture extends StatefulWidget {
  const Ouverture({super.key});
  @override
  State<Ouverture> createState() => _OuvertureState();
}

class _OuvertureState extends State<Ouverture>
    with SingleTickerProviderStateMixin {
  late final anim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 3000))
    ..forward().whenComplete(partir);
  var parti = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final n in ['ouverture', 'accueil', 'logo_skyhowl', imageHeros(niveauActuel)]) {
      precacheImage(AssetImage('$dossier$n.webp'), context);
    }
  }

  void partir() {
    if (parti || !mounted) return;
    parti = true;
    Navigator.pushReplacement(context, fondu(const Accueil()));
  }

  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: partir,
      child: Scaffold(
        body: AnimatedBuilder(
          animation: anim,
          builder: (context, _) {
            final v = anim.value;
            final logo = Curves.elasticOut
                .transform(((v - .12) / .45).clamp(0.0, 1.0));
            final flotte = sin(v * pi * 4) * 6;
            return Stack(fit: StackFit.expand, children: [
              Image.asset('${dossier}ouverture.webp', fit: BoxFit.cover),
              CustomPaint(painter: Ciel(v * 3)),
              Center(
                child: Transform.translate(
                  offset: Offset(0, flotte - 30),
                  child: Transform.scale(
                    scale: .2 + logo * .8,
                    child: Opacity(
                      opacity: ((v - .1) / .15).clamp(0.0, 1.0),
                      child: Image.asset('${dossier}logo_skyhowl.webp',
                          width: MediaQuery.of(context).size.width * .88),
                    ),
                  ),
                ),
              ),
              // la barre de chargement doree
              Positioned(
                left: 60,
                right: 60,
                bottom: 90,
                child: Container(
                  height: 14,
                  decoration: BoxDecoration(
                      color: const Color(0x44FFFFFF),
                      borderRadius: BorderRadius.circular(7)),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: Curves.easeInOut.transform(v),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFFFFE37A), Color(0xFFF5A300)]),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

// un ciel du soir : degrade, etoiles qui scintillent, lune et nuages
class Ciel extends CustomPainter {
  final double t;
  Ciel(this.t);

  @override
  void paint(Canvas c, Size s) {
    // des etoiles qui scintillent par-dessus l'image
    final h = Random(5);
    for (var i = 0; i < 40; i++) {
      final p = Offset(h.nextDouble() * s.width, h.nextDouble() * s.height * .55);
      final k = pow(sin(t * 2 + i * 1.7).abs(), 4).toDouble();
      final r = 2 + h.nextDouble() * 3;
      final paint = Paint()..color = Color.fromRGBO(255, 248, 210, k);
      c.drawCircle(p, r * .45, paint);
      c.drawRect(Rect.fromCenter(center: p, width: r * 4 * k, height: 1.2), paint);
      c.drawRect(Rect.fromCenter(center: p, width: 1.2, height: r * 4 * k), paint);
    }
  }

  @override
  bool shouldRepaint(Ciel old) => true;
}

// ---------- l'accueil : l'ile, le loup blanc vivant, et le bouton jouer ----------
class Accueil extends StatefulWidget {
  const Accueil({super.key});
  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> with SingleTickerProviderStateMixin {
  late final horloge =
      AnimationController(vsync: this, duration: const Duration(hours: 1))
        ..repeat();

  double get t => horloge.value * 3600;

  @override
  void dispose() {
    horloge.dispose();
    super.dispose();
  }

  // les etapes du loup
  static const etapes = [
    (1, 'Louveteau'),
    (20, 'Louveteau joueur'),
    (60, 'Explorateur'),
    (150, 'Gardien'),
    (300, 'Champion'),
    (500, 'Roi des Nuages'),
  ];

  (String, int, double) evolution() {
    var i = 0;
    while (i + 1 < etapes.length && niveauActuel >= etapes[i + 1].$1) {
      i++;
    }
    if (i + 1 >= etapes.length) return (etapes[i].$2, 0, 1.0);
    final de = etapes[i].$1, a = etapes[i + 1].$1;
    return (etapes[i].$2, a, (niveauActuel - de) / (a - de));
  }

  void bientot(String quoi) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('$quoi : bientôt dans Skyhowl !',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: const Color(0xCC1E63D6),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 110),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        duration: const Duration(milliseconds: 1500),
      ));
  }

  Future<void> jouer() async {
    HapticFeedback.mediumImpact();
    await Navigator.push(context, fondu(const Aventure()));
    if (mounted) setState(() {});
  }

  // un morceau de verre depoli
  Widget verre({required Widget child, double rayon = 22, EdgeInsets? marge}) =>
      ClipRRect(
        borderRadius: BorderRadius.circular(rayon),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: marge,
            decoration: BoxDecoration(
              color: const Color(0x3314306B),
              borderRadius: BorderRadius.circular(rayon),
              border: Border.all(color: const Color(0x66FFFFFF), width: 1.2),
            ),
            child: child,
          ),
        ),
      );

  Widget onglet(String icone, String nom, {bool actif = false}) =>
      GestureDetector(
        onTap: actif ? null : () => bientot(nom),
        child: SizedBox(
          width: 62,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedScale(
              scale: actif ? 1.12 : .92,
              duration: const Duration(milliseconds: 200),
              child: Image.asset('$dossier$icone.webp', width: 34, height: 34),
            ),
            const SizedBox(height: 2),
            Text(nom,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: actif ? const Color(0xFFFFE37A) : Colors.white,
                    shadows: const [
                      Shadow(color: Color(0x88000000), offset: Offset(0, 1))
                    ])),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: actif ? 16 : 0,
              height: 3,
              decoration: BoxDecoration(
                  color: const Color(0xFFFFE37A),
                  borderRadius: BorderRadius.circular(2)),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final taille = MediaQuery.of(context).size;
    final marges = MediaQuery.of(context).padding;
    final sorte = sorteA(niveauActuel);
    final (etape, prochain, part) = evolution();
    final couleurs = sorte == tresDifficile
        ? const [Color(0xFFC08CFF), Color(0xFF6D28D9)]
        : sorte >= difficile
            ? const [Color(0xFFFF8A7A), Color(0xFFC62828)]
            : const [Color(0xFFFFE37A), Color(0xFFF59E0B)];
    return Scaffold(
      body: Stack(fit: StackFit.expand, children: [
        Image.asset('${dossier}accueil.webp', fit: BoxFit.cover),
        AnimatedBuilder(
          animation: horloge,
          builder: (_, __) => CustomPaint(painter: Nuages(t)),
        ),
        // le logo flotte, et un reflet le traverse
        Positioned(
          top: marges.top + 44,
          left: taille.width * .12,
          right: taille.width * .12,
          child: AnimatedBuilder(
          animation: horloge,
          builder: (_, enfant) {
            final x = (t % 5) / 5 * 2.4 - .7;
            return Transform.translate(
              offset: Offset(0, sin(t * 1.3) * 5),
              child: ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (r) => LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: const [
                    Color(0x00FFFFFF),
                    Color(0x88FFFFFF),
                    Color(0x00FFFFFF)
                  ],
                  stops: [
                    (x - .12).clamp(0.0, 1.0),
                    x.clamp(0.0, 1.0),
                    (x + .12).clamp(0.0, 1.0)
                  ],
                ).createShader(r),
                child: enfant,
              ),
            );
          },
          child: Image.asset('${dossier}logo_skyhowl.webp'),
        ),
        ),
        // le loup blanc vivant, sur l'herbe
        Positioned(
          left: 0,
          right: 0,
          bottom: marges.bottom + 178,
          child: Center(
            child: LoupVivant(
                image: imageHeros(niveauActuel), hauteur: taille.height * .34),
          ),
        ),
        // en haut : le pseudo, l'etape du loup, les reglages
        Positioned(
          top: marges.top + 8,
          left: 12,
          child: verre(
            rayon: 20,
            marge: const EdgeInsets.fromLTRB(4, 4, 12, 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: const Color(0xFF8FD3FF),
                backgroundImage: AssetImage('${dossier}h_loup1.webp'),
              ),
              const SizedBox(width: 8),
              Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(pseudo,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(etape,
                          style: const TextStyle(
                              color: Color(0xFFFFE37A),
                              fontSize: 10,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: SizedBox(
                          width: 54,
                          height: 5,
                          child: LinearProgressIndicator(
                            value: part.clamp(0.0, 1.0),
                            backgroundColor: const Color(0x44FFFFFF),
                            valueColor: const AlwaysStoppedAnimation(
                                Color(0xFFFFC83A)),
                          ),
                        ),
                      ),
                      if (prochain > 0) ...[
                        const SizedBox(width: 4),
                        Text('$niveauActuel/$prochain',
                            style: const TextStyle(
                                color: Color(0xCCFFFFFF), fontSize: 9)),
                      ],
                    ]),
                  ]),
            ]),
          ),
        ),
        Positioned(
          top: marges.top + 8,
          right: 12,
          child: GestureDetector(
            onTap: () => bientot('Réglages'),
            child: Image.asset('${dossier}ic_reglages.webp', width: 38),
          ),
        ),
        // le bouton jouer, compact et lumineux
        Positioned(
          left: 0,
          right: 0,
          bottom: marges.bottom + 96,
          child: Center(
            child: AnimatedBuilder(
              animation: horloge,
              builder: (_, enfant) => Transform.scale(
                  scale: 1 + sin(t * 3) * .025, child: enfant),
              child: GestureDetector(
                onTap: jouer,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 7, 26, 7),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: couleurs),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: [
                      BoxShadow(
                          color: couleurs[1].withOpacity(.55),
                          blurRadius: 18,
                          spreadRadius: 1),
                      const BoxShadow(
                          color: Color(0x55000000),
                          offset: Offset(0, 4),
                          blurRadius: 6),
                    ],
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(
                          color: Color(0x33FFFFFF), shape: BoxShape.circle),
                      child: const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 34),
                    ),
                    const SizedBox(width: 10),
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('JOUER',
                              style: texteBouton.copyWith(
                                  fontSize: 22, height: 1, letterSpacing: 1.5)),
                          Text(
                              sorte >= difficile
                                  ? 'Niveau $niveauActuel · ${sorte == tresDifficile ? 'très difficile' : 'difficile'}'
                                  : 'Niveau $niveauActuel',
                              style: texteBouton.copyWith(
                                  fontSize: 12, height: 1.2)),
                        ]),
                  ]),
                ),
              ),
            ),
          ),
        ),
        // la barre des onglets, en verre, qui laisse voir l'ile
        Positioned(
          left: 12,
          right: 12,
          bottom: marges.bottom + 10,
          child: verre(
            rayon: 26,
            marge: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  onglet('ic_boutique', 'Boutique'),
                  onglet('ic_carte', 'Carte'),
                  onglet('ic_accueil', 'Accueil', actif: true),
                  onglet('ic_garderobe', 'Tenues'),
                  onglet('ic_amis', 'Amis'),
                ]),
          ),
        ),
      ]),
    );
  }
}

// de petits nuages qui passent devant l'ile
class Nuages extends CustomPainter {
  final double t;
  Nuages(this.t);

  @override
  void paint(Canvas c, Size s) {
    for (var i = 0; i < 4; i++) {
      final x = (i * s.width * .45 + t * (10 + i * 4)) % (s.width + 300) - 150;
      final y = s.height * (.3 + i * .12);
      final p = Paint()
        ..color = const Color(0x55FFFFFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
      for (var j = 0; j < 3; j++) {
        c.drawCircle(Offset(x + j * 40, y - (j == 1 ? 16 : 0)), 34, p);
      }
    }
  }

  @override
  bool shouldRepaint(Nuages old) => true;
}
