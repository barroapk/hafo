import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'art.dart';

// ---------------------------------------------------------------------------
// Le loup vivant : une marionnette numerique.
// L'image est posee sur une grille fine ; chaque point de la grille suit des
// "os" (tete, oreilles, queue, patte, paupieres...). En bougeant les os, l'image
// se plie en douceur : le loup respire, cligne des yeux, tourne la tete, remue
// la queue, hurle, saute et salue.
// ---------------------------------------------------------------------------

// les points cles de chaque image, en fraction de sa largeur (u) et hauteur (v)
class Squelette {
  final Offset cou, tete, rayonTete;
  final Offset oreilleG, boutG, oreilleD, boutD;
  final Offset oeilG, oeilD, rayonOeil;
  final Offset queue, boutQueue;
  final Offset? epaule, patte; // la patte qui salue
  final Rect? voile; // echarpe ou cape qui flotte au vent
  const Squelette({
    required this.cou,
    required this.tete,
    required this.rayonTete,
    required this.oreilleG,
    required this.boutG,
    required this.oreilleD,
    required this.boutD,
    required this.oeilG,
    required this.oeilD,
    required this.rayonOeil,
    required this.queue,
    required this.boutQueue,
    this.epaule,
    this.patte,
    this.voile,
  });
}

const squelettes = {
  'h_loup1': Squelette(
      cou: Offset(.6, .56),
      tete: Offset(.6, .33),
      rayonTete: Offset(.33, .27),
      oreilleG: Offset(.42, .21),
      boutG: Offset(.45, .03),
      oreilleD: Offset(.83, .26),
      boutD: Offset(.93, .14),
      oeilG: Offset(.5, .36),
      oeilD: Offset(.735, .41),
      rayonOeil: Offset(.075, .07),
      queue: Offset(.3, .85),
      boutQueue: Offset(.1, .58)),
  'h_loup2': Squelette(
      cou: Offset(.66, .46),
      tete: Offset(.68, .25),
      rayonTete: Offset(.24, .22),
      oreilleG: Offset(.56, .15),
      boutG: Offset(.55, .01),
      oreilleD: Offset(.86, .16),
      boutD: Offset(.95, .06),
      oeilG: Offset(.635, .27),
      oeilD: Offset(.79, .325),
      rayonOeil: Offset(.055, .052),
      queue: Offset(.27, .75),
      boutQueue: Offset(.04, .6),
      epaule: Offset(.75, .56),
      patte: Offset(.9, .71),
      voile: Rect.fromLTRB(0, .25, .4, .5)),
  'h_loup3': Squelette(
      cou: Offset(.6, .4),
      tete: Offset(.6, .21),
      rayonTete: Offset(.19, .19),
      oreilleG: Offset(.5, .1),
      boutG: Offset(.49, 0),
      oreilleD: Offset(.74, .1),
      boutD: Offset(.8, .03),
      oeilG: Offset(.555, .215),
      oeilD: Offset(.695, .245),
      rayonOeil: Offset(.045, .045),
      queue: Offset(.38, .78),
      boutQueue: Offset(.06, .72),
      voile: Rect.fromLTRB(0, .42, .33, .66)),
  'h_loup4': Squelette(
      cou: Offset(.53, .46),
      tete: Offset(.53, .27),
      rayonTete: Offset(.21, .22),
      oreilleG: Offset(.42, .15),
      boutG: Offset(.4, .04),
      oreilleD: Offset(.68, .15),
      boutD: Offset(.72, .06),
      oeilG: Offset(.48, .28),
      oeilD: Offset(.64, .31),
      rayonOeil: Offset(.045, .045),
      queue: Offset(.35, .72),
      boutQueue: Offset(.12, .5)),
};

double _doux(double a, double b, double x) {
  final k = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return k * k * (3 - 2 * k);
}

// distance d'un point a un segment
double _segment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final k = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared)
      .clamp(0.0, 1.0);
  return (p - (a + ab * k)).distance;
}

// la pose du moment
class Pose {
  double tete = 0, teteX = 0, teteY = 0;
  double oreilleG = 0, oreilleD = 0, queue = 0;
  double yeux = 0, patte = 0, saut = 0, ecrase = 0, souffle = 0, vent = 0;
}

class LoupVivant extends StatefulWidget {
  final String image;
  final double hauteur;
  const LoupVivant({super.key, required this.image, required this.hauteur});
  @override
  State<LoupVivant> createState() => _LoupVivantState();
}

class _LoupVivantState extends State<LoupVivant>
    with SingleTickerProviderStateMixin {
  late final Ticker horloge;
  final temps = ValueNotifier<double>(0);
  final hasard = Random();
  String geste = '';
  double debutGeste = 0, dureeGeste = 1, prochainGeste = 1.5, prochainClin = 2;
  double clin = -9;
  final coeurs = <(double, double)>[]; // moment, decalage
  double bulle = -9;
  _Maillage? maillage;

  @override
  void initState() {
    super.initState();
    horloge = createTicker((d) => temps.value = d.inMicroseconds / 1e6)
      ..start();
    chargerArt([widget.image]).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    horloge.dispose();
    temps.dispose();
    super.dispose();
  }

  void lancer(String g, double duree) {
    geste = g;
    debutGeste = temps.value;
    dureeGeste = duree;
  }

  // le joueur caresse le loup : il saute de joie
  void caresse() {
    HapticFeedback.lightImpact();
    lancer('saut', 1.0);
    prochainGeste = temps.value + 3;
    bulle = temps.value;
    for (var i = 0; i < 4; i++) {
      coeurs.add((temps.value + i * .12, hasard.nextDouble() * 2 - 1));
    }
  }

  // choisit les gestes et calcule la pose a l'instant t
  Pose pose(double t, Squelette s) {
    final p = Pose();
    // toujours : il respire, balance un peu la tete et la queue
    p.souffle = sin(t * 2.1);
    p.tete = sin(t * .9) * .03;
    p.queue = sin(t * 1.4) * .1;
    p.oreilleG = sin(t * 1.1) * .03;
    p.oreilleD = sin(t * 1.3 + 1) * .03;
    p.vent = t;
    // les clignements
    if (t > prochainClin) {
      clin = t;
      prochainClin = t + 2.2 + hasard.nextDouble() * 3;
      if (hasard.nextDouble() < .25) prochainClin = t + .35; // double clin
    }
    final kc = (t - clin) / .16;
    if (kc >= 0 && kc <= 1) p.yeux = sin(kc * pi);
    // un geste au hasard de temps en temps
    if (geste.isEmpty && t > prochainGeste) {
      final choix = [
        'oreille',
        'penche',
        'regarde',
        'queue',
        'hurle',
        'saut',
        if (s.patte != null) 'salue',
        if (s.patte != null) 'salue',
      ];
      final g = choix[hasard.nextInt(choix.length)];
      const durees = {
        'oreille': .7,
        'penche': 1.8,
        'regarde': 2.4,
        'queue': 1.5,
        'hurle': 2.4,
        'saut': 1.0,
        'salue': 2.0,
      };
      lancer(g, durees[g]!);
    }
    if (geste.isNotEmpty) {
      final k = (t - debutGeste) / dureeGeste;
      if (k >= 1) {
        geste = '';
        prochainGeste = t + 1.8 + hasard.nextDouble() * 2.5;
      } else {
        final env = sin(k * pi);
        final lisse = _doux(0, .25, k) * (1 - _doux(.75, 1, k));
        switch (geste) {
          case 'oreille':
            final a = sin(k * pi * 4) * .45 * (1 - k);
            if (debutGeste.floor().isEven) {
              p.oreilleG += a;
            } else {
              p.oreilleD -= a;
            }
          case 'penche':
            p.tete += .2 * lisse;
            p.oreilleG += .12 * lisse;
            p.oreilleD += .08 * lisse;
          case 'regarde':
            final r = sin(k * pi * 2);
            p.teteX += r * .045 * lisse;
            p.tete += r * .09 * lisse;
          case 'queue':
            p.queue += sin(k * pi * 11) * .3 * env;
          case 'hurle':
            p.tete -= .28 * lisse;
            p.teteY -= .05 * lisse;
            p.oreilleG -= .12 * lisse;
            p.oreilleD += .12 * lisse;
            p.souffle += 1.5 * lisse;
            if (lisse > .6) p.yeux = max(p.yeux, (lisse - .6) / .4);
          case 'saut':
            if (k < .22) {
              p.ecrase = .12 * _doux(0, .22, k);
            } else if (k < .78) {
              final u = (k - .22) / .56;
              p.saut = sin(u * pi);
              p.ecrase = -.07 * sin(u * pi);
              p.queue += sin(u * pi * 4) * .3;
            } else {
              p.ecrase = .1 * sin((k - .78) / .22 * pi);
            }
          case 'salue':
            p.patte = sin(k * pi * 7) * .32 * env;
            p.tete += .08 * env;
        }
      }
    }
    return p;
  }

  @override
  Widget build(BuildContext context) {
    final im = art[widget.image];
    if (im == null) return SizedBox(height: widget.hauteur);
    final s = squelettes[widget.image] ?? squelettes['h_loup1']!;
    final largeur = widget.hauteur * im.width / im.height;
    if (maillage == null || maillage!.image != widget.image) {
      maillage = _Maillage(widget.image, im, s);
    }
    return GestureDetector(
      onTap: caresse,
      child: SizedBox(
        width: largeur,
        height: widget.hauteur,
        child: CustomPaint(
          painter: _Peintre(this, im, s, maillage!),
        ),
      ),
    );
  }
}

// la grille et le poids de chaque os sur chaque point
class _Maillage {
  final String image;
  static const cols = 34, lignes = 42;
  late final Float32List uv; // en pixels de l'image
  late final Uint16List triangles;
  late final List<Float32List> poids; // tete, oreilleG, oreilleD, queue, patte, voile, oeilG, oeilD
  _Maillage(this.image, ui.Image im, Squelette s) {
    final n = (cols + 1) * (lignes + 1);
    uv = Float32List(n * 2);
    poids = List.generate(8, (_) => Float32List(n));
    for (var j = 0; j <= lignes; j++) {
      for (var i = 0; i <= cols; i++) {
        final k = j * (cols + 1) + i;
        final u = i / cols, v = j / lignes;
        uv[k * 2] = u * im.width;
        uv[k * 2 + 1] = v * im.height;
        final p = Offset(u, v);
        // la tete
        final dt = sqrt(pow((u - s.tete.dx) / s.rayonTete.dx, 2) +
            pow((v - s.tete.dy) / s.rayonTete.dy, 2));
        var wt = 1 - _doux(.8, 1.25, dt);
        // les oreilles
        final wg = (1 - _doux(.05, .11, _segment(p, s.oreilleG, s.boutG))) *
            (1 - _doux(s.oreilleG.dy, s.oreilleG.dy + .06, v));
        final wd = (1 - _doux(.05, .11, _segment(p, s.oreilleD, s.boutD))) *
            (1 - _doux(s.oreilleD.dy, s.oreilleD.dy + .06, v));
        wt = max(wt, max(wg, wd));
        // la queue : plus on va vers le bout, plus elle bouge
        final lq = (s.boutQueue - s.queue).distance;
        final dq = _segment(p, s.queue, s.boutQueue);
        final wq = (1 - _doux(.08, .16, dq)) *
            _doux(0, .7, (p - s.queue).distance / lq) *
            (1 - wt);
        // la patte qui salue
        var wp = 0.0;
        if (s.patte != null) {
          wp = (1 - _doux(.06, .12, _segment(p, s.epaule!, s.patte!))) *
              _doux(.02, .12, (p - s.epaule!).distance);
        }
        // l'echarpe ou la cape au vent
        var wv = 0.0;
        final r = s.voile;
        if (r != null) {
          wv = _doux(r.left - .02, r.left + .05, u) *
              (1 - _doux(r.right - .06, r.right, u)) *
              _doux(r.top - .02, r.top + .04, v) *
              (1 - _doux(r.bottom - .04, r.bottom + .02, v)) *
              (r.right - u) /
              r.width;
        }
        // les paupieres
        double oeil(Offset c) => exp(-(pow((u - c.dx) / s.rayonOeil.dx, 2) +
                pow((v - c.dy) / s.rayonOeil.dy, 2)) *
            1.4);
        poids[0][k] = wt;
        poids[1][k] = wg;
        poids[2][k] = wd;
        poids[3][k] = wq;
        poids[4][k] = wp;
        poids[5][k] = wv;
        poids[6][k] = oeil(s.oeilG);
        poids[7][k] = oeil(s.oeilD);
      }
    }
    final idx = <int>[];
    for (var j = 0; j < lignes; j++) {
      for (var i = 0; i < cols; i++) {
        final a = j * (cols + 1) + i, b = a + 1, c = a + cols + 1, d = c + 1;
        idx.addAll([a, b, c, b, d, c]);
      }
    }
    triangles = Uint16List.fromList(idx);
  }
}

Offset _tourne(Offset p, Offset c, double a) {
  if (a == 0) return p;
  final d = p - c;
  return c + Offset(d.dx * cos(a) - d.dy * sin(a), d.dx * sin(a) + d.dy * cos(a));
}

class _Peintre extends CustomPainter {
  final _LoupVivantState etat;
  final ui.Image im;
  final Squelette s;
  final _Maillage m;
  _Peintre(this.etat, this.im, this.s, this.m) : super(repaint: etat.temps);

  @override
  void paint(Canvas c, Size taille) {
    final t = etat.temps.value;
    final p = etat.pose(t, s);
    final w = taille.width, h = taille.height;
    Offset px(Offset uv) => Offset(uv.dx * w, uv.dy * h);
    final cou = px(s.cou), queue = px(s.queue);
    final oreilleG = px(s.oreilleG), oreilleD = px(s.oreilleD);
    final oeilG = px(s.oeilG), oeilD = px(s.oeilD);
    final epaule = s.epaule == null ? Offset.zero : px(s.epaule!);
    final pieds = h * .97;
    final saut = p.saut * h * .14;

    // l'ombre au sol, plus petite quand il saute
    final ombre = 1 - p.saut * .35;
    c.drawOval(
        Rect.fromCenter(
            center: Offset(w * .52, pieds),
            width: w * .7 * ombre,
            height: h * .07 * ombre),
        Paint()
          ..color = Color.fromRGBO(20, 30, 60, .28 * ombre)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));

    final n = m.uv.length ~/ 2;
    final pos = Float32List(n * 2);
    for (var k = 0; k < n; k++) {
      var q = Offset(m.uv[k * 2] / im.width * w, m.uv[k * 2 + 1] / im.height * h);
      // paupieres : l'oeil se ferme en s'aplatissant
      if (p.yeux > 0) {
        final eg = m.poids[6][k] * p.yeux, ed = m.poids[7][k] * p.yeux;
        if (eg > .01) q = Offset(q.dx, oeilG.dy + (q.dy - oeilG.dy) * (1 - eg * .92));
        if (ed > .01) q = Offset(q.dx, oeilD.dy + (q.dy - oeilD.dy) * (1 - ed * .92));
      }
      // echarpe ou cape au vent
      final wv = m.poids[5][k];
      if (wv > 0) {
        q += Offset(0, sin(p.vent * 6 + q.dx / w * 9) * h * .018 * wv);
      }
      // oreilles
      final wg = m.poids[1][k], wd = m.poids[2][k];
      if (wg > 0) q = _tourne(q, oreilleG, p.oreilleG * wg);
      if (wd > 0) q = _tourne(q, oreilleD, p.oreilleD * wd);
      // la patte qui salue
      final wp = m.poids[4][k];
      if (wp > 0) q = _tourne(q, epaule, -p.patte * wp);
      // la tete
      final wt = m.poids[0][k];
      if (wt > 0) {
        q = _tourne(q, cou, p.tete * wt) +
            Offset(p.teteX * w, p.teteY * h) * wt;
      }
      // la queue
      final wq = m.poids[3][k];
      if (wq > 0) q = _tourne(q, queue, p.queue * wq);
      // tout le corps : respiration, ecrasement et saut
      final haut = (pieds - q.dy) / h;
      final sy = 1 + p.souffle * .012 * haut - p.ecrase;
      final sx = 1 - p.souffle * .006 + p.ecrase * .7;
      q = Offset(w * .5 + (q.dx - w * .5) * sx, pieds - (pieds - q.dy) * sy - saut);
      pos[k * 2] = q.dx;
      pos[k * 2 + 1] = q.dy;
    }
    final v = ui.Vertices.raw(ui.VertexMode.triangles, pos,
        textureCoordinates: m.uv, indices: m.triangles);
    final peinture = Paint()
      ..shader = ImageShader(im, TileMode.clamp, TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.medium);
    c.drawVertices(v, BlendMode.srcOver, peinture);
    v.dispose();

    // des coeurs quand on le caresse
    etat.coeurs.removeWhere((e) => t - e.$1 > 1.5);
    for (final (debut, dx) in etat.coeurs) {
      final k = (t - debut) / 1.5;
      if (k < 0) continue;
      final o = Offset(w * (.55 + dx * .25) + sin(k * 9 + dx * 5) * 10,
          h * (.3 - k * .45));
      coeur(c, o, 13 + k * 6, Color.fromRGBO(255, 77, 122, 1 - k));
    }
    // la bulle "Awouuu !"
    final kb = (t - etat.bulle) / 1.6;
    if (kb >= 0 && kb < 1) {
      final e = Curves.elasticOut.transform((kb * 3).clamp(0.0, 1.0));
      final a = (1 - _doux(.75, 1, kb));
      final centre = Offset(w * .9, h * .08);
      final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: centre, width: 120 * e, height: 44 * e),
          const Radius.circular(22));
      c.drawRRect(r, Paint()..color = Color.fromRGBO(255, 255, 255, .95 * a));
      final tp = TextPainter(
          text: TextSpan(
              text: 'Awouuu !',
              style: TextStyle(
                  fontSize: 18 * e,
                  fontWeight: FontWeight.w900,
                  color: Color.fromRGBO(30, 99, 214, a))),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(c, centre - Offset(tp.width / 2, tp.height / 2));
    }
  }

  void coeur(Canvas c, Offset o, double r, Color col) {
    final chemin = Path()
      ..moveTo(o.dx, o.dy + r * .9)
      ..cubicTo(o.dx - r * 1.4, o.dy - r * .1, o.dx - r * .6, o.dy - r * 1.1,
          o.dx, o.dy - r * .35)
      ..cubicTo(o.dx + r * .6, o.dy - r * 1.1, o.dx + r * 1.4, o.dy - r * .1,
          o.dx, o.dy + r * .9);
    c.drawPath(chemin, Paint()..color = col);
  }

  @override
  bool shouldRepaint(_Peintre old) => true;
}
