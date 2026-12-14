import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const logo = 'assets/images/hafo_logo.png';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(MaterialApp(
    title: 'HAFO',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFFF59E0B)),
    home: const Intro(),
  ));
}

class Intro extends StatefulWidget {
  const Intro({super.key});
  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with TickerProviderStateMixin {
  late final entree = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 3500))
    ..forward();
  late final boucle =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))
        ..repeat();

  @override
  void dispose() {
    entree.dispose();
    boucle.dispose();
    super.dispose();
  }

  double etape(double debut, double fin, Curve courbe) =>
      Interval(debut, fin, curve: courbe).transform(entree.value);

  void jouer() {
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 600),
      pageBuilder: (_, __, ___) => const Accueil(),
      transitionsBuilder: (_, a, __, page) =>
          FadeTransition(opacity: a, child: page),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedBuilder(
        animation: Listenable.merge([entree, boucle]),
        builder: (context, _) {
          final t = boucle.value;
          final zoom = etape(0.15, 0.7, Curves.elasticOut);
          final bouton = etape(0.75, 1, Curves.easeOutBack);
          return CustomPaint(
            painter: Savane(t, etape(0, 0.4, Curves.easeOut)),
            child: SizedBox.expand(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Transform.translate(
                    offset: Offset(0, sin(t * 2 * pi) * 8),
                    child: Transform.scale(
                      scale: zoom,
                      child: Reflet(t, Image.asset(logo)),
                    ),
                  ),
                  const SizedBox(height: 70),
                  Transform.scale(
                    scale: bouton * (1 + 0.04 * sin(t * 8 * pi)),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 48, vertical: 18),
                        textStyle: const TextStyle(
                            fontSize: 26, fontWeight: FontWeight.w900),
                      ),
                      onPressed: jouer,
                      icon: const Icon(Icons.play_arrow, size: 32),
                      label: const Text('JOUER'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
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

class Savane extends CustomPainter {
  final double t, levee;
  Savane(this.t, this.levee);

  @override
  void paint(Canvas canvas, Size s) {
    final cadre = Offset.zero & s;
    canvas.drawRect(
      cadre,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3B1C6B), Color(0xFFE8590C), Color(0xFFFFC93C)],
        ).createShader(cadre),
    );

    final soleil = Offset(s.width / 2, s.height * (0.8 - 0.42 * levee));
    final rayon = Paint()..color = const Color(0x22FFF3B0);
    final cercle = Rect.fromCircle(center: soleil, radius: s.height);
    for (var i = 0; i < 12; i++) {
      canvas.drawArc(cercle, (i + t) * pi / 6, 0.22, true, rayon);
    }

    void colline(double haut, Color couleur) {
      final y = s.height * haut;
      canvas.drawPath(
        Path()
          ..moveTo(0, y)
          ..quadraticBezierTo(s.width * 0.3, y - 70, s.width * 0.65, y)
          ..quadraticBezierTo(s.width * 0.85, y + 35, s.width, y - 20)
          ..lineTo(s.width, s.height)
          ..lineTo(0, s.height)
          ..close(),
        Paint()..color = couleur,
      );
    }

    colline(0.82, const Color(0xFF7A4A12));
    colline(0.90, const Color(0xFF3F5E1A));

    for (var i = 0; i < 30; i++) {
      final p = (t + i * 0.137) % 1;
      final x = s.width * ((i * 37) % 100) / 100;
      final y = s.height * ((i * 53) % 100) / 100 - p * 100;
      canvas.drawCircle(
        Offset(x, y),
        1.5 + i % 3,
        Paint()
          ..color = const Color(0xFFFFF1A8).withValues(alpha: sin(p * pi)),
      );
    }
  }

  @override
  bool shouldRepaint(Savane oldDelegate) => true;
}

class Jeu {
  final String nom, texte;
  final IconData icone;
  final Color couleur;
  const Jeu(this.nom, this.texte, this.icone, this.couleur);
}

const jeux = [
  Jeu('Boli', 'Guide les moutons', Icons.directions_run, Color(0xFF2E7D32)),
  Jeu('Dèmè', 'Sauve Awa', Icons.volunteer_activism, Color(0xFFC62828)),
  Jeu('Wèrè', 'Libère la ferme', Icons.pets, Color(0xFFB45309)),
  Jeu('Fiè', 'Trie les calebasses', Icons.local_drink, Color(0xFF6A1B9A)),
];

class Accueil extends StatefulWidget {
  const Accueil({super.key});
  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> {
  int choix = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: Carte(jeux[choix], key: ValueKey(choix)),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: choix,
        onDestinationSelected: (i) => setState(() => choix = i),
        destinations: [
          for (final j in jeux)
            NavigationDestination(icon: Icon(j.icone), label: j.nom),
        ],
      ),
    );
  }
}

class Carte extends StatelessWidget {
  final Jeu jeu;
  const Carte(this.jeu, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [jeu.couleur, const Color(0xFFFFE8B0)],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Image.asset(logo, height: 110),
            Text(jeu.nom,
                style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
            Text(jeu.texte,
                style: const TextStyle(fontSize: 16, color: Colors.white)),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(20),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                ),
                itemCount: 1000,
                itemBuilder: (context, i) => niveau(context, i + 1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget niveau(BuildContext context, int n) {
    final ouvert = n == 1;
    var icone = Icons.lock;
    if (n % 5 == 0) icone = Icons.local_fire_department;
    if (n % 10 == 0) icone = Icons.card_giftcard;
    if (n % 50 == 0) icone = Icons.workspace_premium;
    if (ouvert) icone = Icons.play_arrow;
    return Material(
      color: ouvert ? const Color(0xFFFFC107) : const Color(0xE6FFFFFF),
      elevation: 4,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              ouvert ? '${jeu.nom} arrive bientôt !' : 'Niveau verrouillé'),
        )),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('$n',
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w900)),
            Icon(icone, size: 18),
          ],
        ),
      ),
    );
  }
}
