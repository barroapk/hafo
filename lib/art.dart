import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const dossier = 'assets/images/';
final art = <String, ui.Image>{};

Future<void> chargerArt(List<String> noms) async {
  for (final nom in noms) {
    if (art.containsKey(nom)) continue;
    final data = await rootBundle.load('$dossier$nom.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    art[nom] = (await codec.getNextFrame()).image;
  }
}

Widget icone(String nom, double taille) => Image.asset(
    '${dossier}i_$nom.webp',
    width: taille,
    height: taille,
    filterQuality: FilterQuality.medium);

void poserImage(Canvas canvas, String nom, Rect cible,
    {Rect? source, double alpha = 1.0}) {
  final im = art[nom];
  if (im == null) return;
  canvas.drawImageRect(
      im,
      source ??
          Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
      cible,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, alpha));
}

// une case d'une planche d'animal : 4 poses (colonnes), 4 directions (lignes)
void poserAnimal(Canvas canvas, String planche, int pose, int dir,
    Offset centre, double taille,
    {double alpha = 1.0, double etire = 1.0}) {
  poserImage(canvas, planche,
      Rect.fromCenter(center: centre, width: taille, height: taille * etire),
      source: Rect.fromLTWH(pose * 220.0, dir * 220.0, 220, 220),
      alpha: alpha);
}

class Vignette extends StatelessWidget {
  final String planche;
  final int pose, dir;
  final double taille;
  const Vignette(this.planche,
      {super.key, this.pose = 0, this.dir = 2, this.taille = 110});

  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.square(taille), painter: _Vignette(planche, pose, dir));
}

class _Vignette extends CustomPainter {
  final String planche;
  final int pose, dir;
  _Vignette(this.planche, this.pose, this.dir);

  @override
  void paint(Canvas canvas, Size size) => poserAnimal(
      canvas, planche, pose, dir, size.center(Offset.zero), size.width);

  @override
  bool shouldRepaint(_Vignette old) => true;
}

class Bouton3D extends StatefulWidget {
  final Widget enfant;
  final VoidCallback? action;
  final Color haut, bas;
  final double rayon;
  final EdgeInsets marge;
  const Bouton3D(
      {super.key,
      required this.enfant,
      required this.action,
      this.haut = const Color(0xFF9BE85A),
      this.bas = const Color(0xFF379B22),
      this.rayon = 26,
      this.marge = const EdgeInsets.symmetric(horizontal: 18, vertical: 10)});

  @override
  State<Bouton3D> createState() => _Bouton3DState();
}

class _Bouton3DState extends State<Bouton3D> {
  bool appuye = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => appuye = true),
      onTapUp: (_) => setState(() => appuye = false),
      onTapCancel: () => setState(() => appuye = false),
      onTap: widget.action,
      child: Opacity(
        opacity: widget.action == null ? .5 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          transform: Matrix4.translationValues(0, appuye ? 4.0 : 0.0, 0),
          padding: widget.marge,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [widget.haut, widget.bas]),
            borderRadius: BorderRadius.circular(widget.rayon),
            border: Border.all(color: const Color(0xFFFFF4D6), width: 2.5),
            boxShadow: [
              BoxShadow(
                  color: Color.lerp(widget.bas, Colors.black, .45)!,
                  offset: Offset(0, appuye ? 1.0 : 5.0)),
              const BoxShadow(
                  color: Color(0x55000000),
                  blurRadius: 8,
                  offset: Offset(0, 8)),
            ],
          ),
          child: widget.enfant,
        ),
      ),
    );
  }
}

const texteBouton = TextStyle(
    color: Colors.white,
    fontSize: 17,
    fontWeight: FontWeight.w900,
    shadows: [Shadow(color: Color(0x88000000), offset: Offset(1, 2))]);

// fenetre en bois utilisee pour les messages, la victoire et la defaite
Future<T?> panneau<T>(BuildContext context, String titre, Widget corps,
    List<Widget> Function(BuildContext) boutons) {
  return showDialog<T>(
    context: context,
    barrierDismissible: false,
    builder: (c) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 26),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: .5, end: 1.0),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
        builder: (_, v, enfant) => Transform.scale(scale: v, child: enfant),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFF8E6), Color(0xFFFFE3AE)]),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: const Color(0xFFB9743A), width: 7),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x88000000),
                  blurRadius: 20,
                  offset: Offset(0, 10))
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(titre,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF7A3E12))),
            const SizedBox(height: 12),
            corps,
            const SizedBox(height: 18),
            Wrap(
                alignment: WrapAlignment.center,
                spacing: 14,
                runSpacing: 14,
                children: boutons(c)),
          ]),
        ),
      ),
    ),
  );
}
