import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'art.dart';
import 'jeu.dart';
import 'plateau.dart';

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

// ---------- l'accueil : l'ile, le loup blanc, et le bouton jouer ----------
class Accueil extends StatefulWidget {
  const Accueil({super.key});
  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> with SingleTickerProviderStateMixin {
  late final horloge =
      AnimationController(vsync: this, duration: const Duration(hours: 1))
        ..repeat();
  double saut = -9; // moment du dernier saut du loup
  final coeurs = <double>[];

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

  (String, String, double) evolution() {
    var i = 0;
    while (i + 1 < etapes.length && niveauActuel >= etapes[i + 1].$1) {
      i++;
    }
    if (i + 1 >= etapes.length) return (etapes[i].$2, '', 1);
    final de = etapes[i].$1, a = etapes[i + 1].$1;
    return (
      etapes[i].$2,
      '${etapes[i + 1].$2} au niveau $a',
      (niveauActuel - de) / (a - de)
    );
  }

  void caresser() {
    HapticFeedback.lightImpact();
    setState(() {
      saut = t;
      coeurs.add(t);
    });
  }

  void bientot(String quoi) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('$quoi : bientôt dans Skyhowl !',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: const Color(0xFF1E63D6),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1500),
      ));
  }

  Widget onglet(String icone, String nom, {bool actif = false}) =>
      GestureDetector(
        onTap: actif ? null : () => bientot(nom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedScale(
            scale: actif ? 1.18 : 1,
            duration: const Duration(milliseconds: 200),
            child: Image.asset('$dossier$icone.webp', width: 42, height: 42),
          ),
          const SizedBox(height: 2),
          Text(nom,
              style: texteBouton.copyWith(
                  fontSize: 11,
                  color: actif ? const Color(0xFFFFE37A) : Colors.white)),
        ]),
      );

  Future<void> jouer() async {
    HapticFeedback.mediumImpact();
    await Navigator.push(context, fondu(const Jeu()));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final taille = MediaQuery.of(context).size;
    final sorte = sorteDe(niveauActuel);
    final (etape, suivante, part) = evolution();
    return Scaffold(
      body: AnimatedBuilder(
        animation: horloge,
        builder: (context, _) {
          // le loup saute tout seul de temps en temps
          final u = (t - saut) < .6 ? (t - saut) / .6 : ((t % 6) < .5 ? (t % 6) / .5 : 1.0);
          final bond = u < 1 ? sin(u * pi) : 0.0;
          coeurs.removeWhere((c) => t - c > 1.4);
          return Stack(fit: StackFit.expand, children: [
            Image.asset('${dossier}accueil.webp', fit: BoxFit.cover),
            CustomPaint(painter: Nuages(t)),
            // le logo flotte en haut
            Positioned(
              top: taille.height * .06 + sin(t * 1.4) * 5,
              left: taille.width * .08,
              right: taille.width * .08,
              child: Image.asset('${dossier}logo_skyhowl.webp'),
            ),
            // le loup blanc, au milieu de l'herbe
            Positioned(
              left: 0,
              right: 0,
              top: taille.height * .5 - bond * 40,
              child: Center(
                child: GestureDetector(
                  onTap: caresser,
                  child: Transform.scale(
                    scaleY: 1 + sin(t * 2.6) * .015 - bond * .04,
                    scaleX: 1 - sin(t * 2.6) * .01 + bond * .03,
                    alignment: Alignment.bottomCenter,
                    child: Image.asset('$dossier${imageHeros(niveauActuel)}.webp',
                        height: taille.height * .26),
                  ),
                ),
              ),
            ),
            for (final c in coeurs)
              Positioned(
                left: taille.width * .5 + sin((t - c) * 6 + c) * 30 - 14,
                top: taille.height * .5 - (t - c) * 90,
                child: Opacity(
                  opacity: (1 - (t - c) / 1.4).clamp(0.0, 1.0),
                  child: const Icon(Icons.favorite,
                      color: Color(0xFFFF4D7A), size: 28),
                ),
              ),
            // le pseudo du joueur
            Positioned(
              top: MediaQuery.of(context).padding.top + 10,
              left: 12,
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                decoration: BoxDecoration(
                  color: const Color(0xAA0E2A66),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFFFE37A), width: 2),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: const Color(0xFF8FD3FF),
                    backgroundImage: AssetImage('${dossier}v_loup.webp'),
                  ),
                  const SizedBox(width: 8),
                  Text(pseudo, style: texteBouton.copyWith(fontSize: 14)),
                ]),
              ),
            ),
            // les reglages
            Positioned(
              top: MediaQuery.of(context).padding.top + 6,
              right: 10,
              child: GestureDetector(
                onTap: () => bientot('Réglages'),
                child: Image.asset('${dossier}ic_reglages.webp', width: 46),
              ),
            ),
            // la barre des onglets
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                    8, 8, 8, MediaQuery.of(context).padding.bottom + 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xEE1E63D6), Color(0xFF0E2A66)]),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(
                      top: BorderSide(color: Color(0xFFFFE37A), width: 3)),
                ),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      onglet('ic_boutique', 'Boutique'),
                      onglet('ic_carte', 'Carte'),
                      onglet('ic_accueil', 'Accueil', actif: true),
                      onglet('ic_garderobe', 'Garde-robe'),
                      onglet('ic_amis', 'Amis'),
                    ]),
              ),
            ),
            // l'evolution du loup et le bouton jouer
            Positioned(
              left: 24,
              right: 24,
              bottom: MediaQuery.of(context).padding.bottom + 96,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xCC0E2A66),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0x88FFFFFF), width: 1.5),
                  ),
                  child: Column(children: [
                    Text(etape, style: texteBouton.copyWith(fontSize: 16)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: part.clamp(0.0, 1.0),
                        minHeight: 10,
                        backgroundColor: const Color(0x44FFFFFF),
                        valueColor:
                            const AlwaysStoppedAnimation(Color(0xFFFFC83A)),
                      ),
                    ),
                    if (suivante.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(suivante,
                          style: const TextStyle(
                              color: Color(0xFFDDF0FF), fontSize: 12)),
                    ],
                  ]),
                ),
                const SizedBox(height: 16),
                Transform.scale(
                  scale: 1 + sin(t * 3) * .03,
                  child: Bouton3D(
                    haut: sorte >= difficile
                        ? (sorte == tresDifficile
                            ? const Color(0xFFC08CFF)
                            : const Color(0xFFFF8A7A))
                        : const Color(0xFFFFE37A),
                    bas: sorte >= difficile
                        ? (sorte == tresDifficile
                            ? const Color(0xFF6D28D9)
                            : const Color(0xFFC62828))
                        : const Color(0xFFF59E0B),
                    rayon: 34,
                    marge:
                        const EdgeInsets.symmetric(horizontal: 54, vertical: 12),
                    action: jouer,
                    enfant: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (sorte >= difficile)
                        Text(
                            sorte == tresDifficile
                                ? 'TRÈS DIFFICILE'
                                : 'DIFFICILE',
                            style: texteBouton.copyWith(
                                fontSize: 12, letterSpacing: 1.5)),
                      Text('JOUER',
                          style: texteBouton.copyWith(
                              fontSize: 32, height: 1.05, letterSpacing: 2)),
                      Text('Niveau $niveauActuel',
                          style: texteBouton.copyWith(fontSize: 15)),
                    ]),
                  ),
                ),
              ]),
            ),
          ]);
        },
      ),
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
