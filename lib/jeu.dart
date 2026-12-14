import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

int niveauActuel = 1;

const pasX = [0, 1, 0, -1];
const pasY = [-1, 0, 1, 0];
const chevre = 3;
const cochon = 2;
const emojis = ['🐑', '🐔', '🐖', '🐐', '🐄'];
const couleurs = [
  Color(0xFFFFF3D6),
  Color(0xFFFFD9A8),
  Color(0xFFFFC2D4),
  Color(0xFFC9D8FF),
  Color(0xFFE3CBFF),
];

// Hasard propre a HAFO : memes niveaux sur tous les telephones
class Hasard {
  int s;
  Hasard(int graine) : s = (graine * 2654435761 + 12345) & 0xFFFFFFFF {
    if (s == 0) s = 1;
    for (var i = 0; i < 5; i++) {
      suivant(2);
    }
  }
  int suivant(int n) {
    s ^= (s << 13) & 0xFFFFFFFF;
    s ^= s >> 17;
    s ^= (s << 5) & 0xFFFFFFFF;
    return s % n;
  }
}

class Bete {
  final int espece, poids, pos, dir;
  final List<int> chemin;
  Bete(this.espece, this.poids, this.pos, this.dir, this.chemin);
  String get emoji => poids == 2 ? '🐏' : emojis[espece];
}

class Niveau {
  final int w, h;
  final List<Bete> betes;
  final Set<int> rochers;
  final Set<Bete> dormeurs;
  Niveau(this.w, this.h, this.betes, this.rochers, this.dormeurs);
}

class Etat {
  final Set<Bete> plateau, dormeurs;
  final List<Bete> abri;
  Etat(this.plateau, this.abri, this.dormeurs);
  Etat copie() => Etat(Set.of(plateau), List.of(abri), Set.of(dormeurs));
}

List<int>? trace(int pos, int d, bool coude, int w, int h) {
  var x = pos % w, y = pos ~/ w;
  final res = <int>[];
  if (coude) {
    x += pasX[d];
    y += pasY[d];
    if (x < 0 || x >= w || y < 0 || y >= h) return null;
    res.add(y * w + x);
    d = (d + 1) % 4;
  }
  x += pasX[d];
  y += pasY[d];
  while (x >= 0 && x < w && y >= 0 && y < h) {
    res.add(y * w + x);
    x += pasX[d];
    y += pasY[d];
  }
  return res;
}

bool voisins(int a, int b, int w) =>
    (a - b).abs() == w || ((a - b).abs() == 1 && a ~/ w == b ~/ w);

int occupees(List<Bete> abri) => abri.fold<int>(0, (s, a) => s + a.poids);

void ranger(List<Bete> abri, Bete b) {
  abri.add(b);
  if (abri.where((a) => a.espece == b.espece).length == 3) {
    abri.removeWhere((a) => a.espece == b.espece);
  }
}

// 1. un ordre de sortie gagnant : (groupe, poids)
List<(int, int)> ordreGagnant(
    Hasard r, int n, int k, bool beliers, int chanceBelier) {
  final c = List.filled(k, 0), p = List.filled(k, 0);
  final res = <(int, int)>[];
  for (var i = 0; i < n; i++) {
    var tot = 0, besoin = 0;
    for (var j = 0; j < k; j++) {
      tot += p[j];
      if (c[j] > 0) besoin += 3 - c[j];
    }
    final choix = <(int, int)>[];
    for (var g = 0; g < k; g++) {
      for (var poids = 1; poids <= (beliers && g == 0 ? 2 : 1); poids++) {
        final complet = c[g] == 2;
        final apres = complet ? tot - p[g] : tot + poids;
        final reste = c[g] == 0 ? besoin + 2 : besoin - 1;
        if (reste > n - i - 1 || apres > 4) continue;
        if (apres == 4) {
          var deux = false;
          for (var j = 0; j < k; j++) {
            final nb = j == g ? (complet ? 0 : c[j] + 1) : c[j];
            if (nb == 2) deux = true;
          }
          if (!deux) continue;
        }
        choix.add((g, poids));
      }
    }
    final neufs = choix.where((x) => x.$2 == 1 && c[x.$1] == 0).toList();
    final vieux = choix.where((x) => x.$2 == 1 && c[x.$1] > 0).toList();
    final liste = neufs.isNotEmpty && (vieux.isEmpty || r.suivant(10) < 7)
        ? neufs
        : vieux;
    var (g, poids) = liste[r.suivant(liste.length)];
    if (g == 0 && choix.contains((0, 2)) && r.suivant(10) < chanceBelier) {
      poids = 2;
    }
    res.add((g, poids));
    if (c[g] == 2) {
      c[g] = 0;
      p[g] = 0;
    } else {
      c[g]++;
      p[g] += poids;
    }
  }
  return res;
}

// 2. on place les animaux en partant du dernier sorti
List<Bete>? placer(Hasard r, List<(int, int)> ordre, List<int> especes, int w,
    int h, Set<int> rochers, int essais) {
  final occ = <int>{...rochers};
  final places = <Bete>[];
  for (var i = ordre.length - 1; i >= 0; i--) {
    final (g, poids) = ordre[i];
    final e = especes[g];
    final possibles = <Bete>[];
    for (var pos = 0; pos < w * h; pos++) {
      if (occ.contains(pos)) continue;
      for (var d = 0; d < 4; d++) {
        final ch = trace(pos, d, e == chevre, w, h);
        if (ch == null || ch.any(occ.contains)) continue;
        possibles.add(Bete(e, poids, pos, d, ch));
      }
    }
    if (possibles.isEmpty) return null;
    var choisi = possibles[r.suivant(possibles.length)];
    var score = -1;
    for (var t = 0; t < essais; t++) {
      final c = possibles[r.suivant(possibles.length)];
      final s = places
          .where((a) => a.chemin.contains(c.pos) && !a.chemin.any(occ.contains))
          .length;
      if (s > score) {
        score = s;
        choisi = c;
      }
    }
    places.add(choisi);
    occ.add(choisi.pos);
  }
  return places.reversed.toList();
}

// 3. on rejoue la solution pour verifier le niveau
bool verifier(Niveau n) {
  final reste = n.betes.toSet();
  final dort = Set.of(n.dormeurs);
  final abri = <Bete>[];
  for (final b in n.betes) {
    if (dort.contains(b)) return false;
    if (b.chemin
        .any((c) => n.rochers.contains(c) || reste.any((a) => a.pos == c))) {
      return false;
    }
    reste.remove(b);
    dort.removeWhere((a) => voisins(a.pos, b.pos, n.w));
    ranger(abri, b);
    if (occupees(abri) >= 5) return false;
  }
  return abri.isEmpty;
}

Niveau fabriquer(int numero) {
  var w = 7, h = 9, n = 33, k = 3;
  if (numero < 5) {
    w = 5;
    h = 6;
    n = [9, 12, 15, 15][numero - 1];
    k = 2;
  } else if (numero < 15) {
    w = 5;
    h = 6;
    n = 18;
  } else if (numero < 30) {
    w = 6;
    h = 7;
    n = 24;
  } else if (numero < 45) {
    w = 6;
    h = 8;
    n = 30;
  }
  final intro = numero == 8 || numero == 15 || numero == 30 || numero == 45;
  var essais = numero < 15
      ? 2
      : numero < 45
          ? 5
          : 8;
  if (intro) {
    w = 5;
    h = 6;
    n = 12;
    k = 3;
    essais = 2;
  } else if (numero > 4) {
    if (numero % 50 == 0) {
      n += 3;
      k = 5;
      essais = 12;
    } else if (numero % 10 == 0) {
      n += 3;
      k = 4;
      essais = 12;
    } else if (numero % 5 == 0) {
      k = 4;
      essais = 10;
    } else if (numero > 50 && numero % 50 == 1) {
      n -= 6;
    } else if (numero > 100 && numero % 3 == 0) {
      k = 4;
    }
  }
  n = min(n, 36);
  final nbRochers = numero == 8
      ? 3
      : numero < 8 || intro
          ? 0
          : 2 + numero % 3;
  final especes = numero >= 30
      ? [0, chevre, cochon, 1, 4]
      : numero >= 15
          ? [0, chevre, 1, cochon, 4]
          : [0, 1, cochon, 4];
  for (var essai = 0;; essai++) {
    final r = Hasard(numero * 1000 + essai);
    final rochers = <int>{};
    while (rochers.length < nbRochers) {
      rochers.add(r.suivant(w * h));
    }
    final ordre = ordreGagnant(r, n, k, numero >= 45, intro ? 6 : 3);
    if (numero == 45 && !ordre.any((x) => x.$2 == 2)) continue;
    final betes = placer(r, ordre, especes, w, h, rochers, essais);
    if (betes == null) continue;
    final dormeurs = <Bete>{};
    if (numero >= 30) {
      final chance = numero == 30
          ? 10
          : intro
              ? 0
              : 5;
      for (var i = 0; i < betes.length; i++) {
        final b = betes[i];
        if (b.espece == cochon &&
            betes.take(i).any((a) => voisins(a.pos, b.pos, w)) &&
            r.suivant(10) < chance) {
          dormeurs.add(b);
        }
      }
    }
    if (numero == 30 && dormeurs.isEmpty) continue;
    final niveau = Niveau(w, h, betes, rochers, dormeurs);
    if (verifier(niveau)) return niveau;
  }
}

class Jeu extends StatefulWidget {
  const Jeu({super.key});
  @override
  State<Jeu> createState() => _JeuState();
}

class _JeuState extends State<Jeu> {
  late Niveau niv;
  late Etat etat;
  final historique = <Etat>[];
  final fuyards = <Bete>[];
  var etoiles = 3, capacite = 5, secousses = 0;
  Bete? secoue;
  int? gene;
  var fini = false, sauveAbri = false, sauveEtoile = false;

  @override
  void initState() {
    super.initState();
    charger();
    WidgetsBinding.instance.addPostFrameCallback((_) => annoncer());
  }

  void charger() {
    niv = fabriquer(niveauActuel);
    etat = Etat(niv.betes.toSet(), [], Set.of(niv.dormeurs));
    historique.clear();
    fuyards.clear();
    etoiles = 3;
    capacite = 5;
    secoue = null;
    gene = null;
    fini = false;
    sauveAbri = false;
    sauveEtoile = false;
  }

  void annoncer() {
    const messages = {
      1: "Touchez un animal : il sort si la voie de sa flèche est libre. 3 pareils dans l'abri rentrent au village.",
      8: "Nouveau : les rochers bloquent le passage.",
      15: "Nouveau : la chèvre avance d'une case, puis tourne à droite.",
      30: "Nouveau : le cochon endormi 💤 se réveille quand un voisin part.",
      45: "Nouveau : le bélier compte comme un mouton et prend 2 places.",
    };
    final message = messages[niveauActuel];
    if (message == null || !mounted) return;
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(message, style: const TextStyle(fontSize: 18)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Compris'))
        ],
      ),
    );
  }

  void avancer() {
    const etapes = [8, 15, 30, 45, 50];
    setState(() {
      niveauActuel = etapes.firstWhere((e) => e > niveauActuel,
          orElse: () => niveauActuel + 10);
      charger();
    });
    annoncer();
  }

  void toucher(Bete b) {
    if (fini) return;
    int? obstacle;
    for (final c in b.chemin) {
      if (niv.rochers.contains(c) || etat.plateau.any((a) => a.pos == c)) {
        obstacle = c;
        break;
      }
    }
    if (obstacle != null || etat.dormeurs.contains(b)) {
      HapticFeedback.mediumImpact();
      setState(() {
        etoiles--;
        secoue = b;
        secousses++;
        gene = obstacle;
      });
      if (etoiles == 0) defaite(false);
      return;
    }
    historique.add(etat.copie());
    setState(() {
      secoue = null;
      gene = null;
      etat.plateau.remove(b);
      etat.dormeurs.removeWhere((a) => voisins(a.pos, b.pos, niv.w));
      ranger(etat.abri, b);
      fuyards.add(b);
    });
    if (occupees(etat.abri) >= capacite) {
      defaite(true);
    } else if (etat.plateau.isEmpty) {
      victoire();
    }
  }

  void revenir() {
    if (historique.isEmpty) return;
    etat = historique.removeLast();
    fuyards.clear();
    secoue = null;
    gene = null;
  }

  Future<void> defaite(bool abriPlein) async {
    fini = true;
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    final secours = abriPlein ? !sauveAbri : !sauveEtoile;
    final continuer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text(abriPlein ? "🐾 La hyène arrive !" : "Plus d'étoiles !"),
        content: Text(abriPlein ? "L'abri est plein." : "Trois erreurs."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Recommencer')),
          if (secours)
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(abriPlein
                  ? 'Continuer (6e place)'
                  : 'Continuer (1 étoile)'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() {
      if (continuer != true) {
        charger();
        return;
      }
      fini = false;
      if (abriPlein) {
        sauveAbri = true;
        revenir();
        capacite = 6;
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
    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Gagné ! 🎉'),
        content: Text('★' * etoiles + '☆' * (3 - etoiles),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 44, color: Color(0xFFFFA000))),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Niveau suivant'))
        ],
      ),
    );
    if (!mounted) return;
    setState(() {
      niveauActuel++;
      charger();
    });
    annoncer();
  }

  Widget tuile(Bete b, double cote) {
    const bords = [
      Alignment.topCenter,
      Alignment.centerRight,
      Alignment.bottomCenter,
      Alignment.centerLeft
    ];
    Widget dessin = Container(
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: couleurs[b.espece],
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [
          BoxShadow(
              color: Color(0x55000000), blurRadius: 2, offset: Offset(0, 2))
        ],
      ),
      child: Stack(children: [
        Center(child: Text(b.emoji, style: TextStyle(fontSize: cote * .44))),
        Align(
          alignment: bords[b.dir],
          child: RotatedBox(
            quarterTurns: b.dir,
            child: Icon(
                b.espece == chevre ? Icons.turn_right : Icons.arrow_upward,
                size: cote * .32,
                color: Colors.black87),
          ),
        ),
        if (etat.dormeurs.contains(b))
          Align(
              alignment: Alignment.topLeft,
              child: Text('💤', style: TextStyle(fontSize: cote * .24))),
        if (b.poids == 2)
          Align(
              alignment: Alignment.bottomRight,
              child: Text('×2',
                  style: TextStyle(
                      fontSize: cote * .22,
                      fontWeight: FontWeight.w900,
                      color: Colors.black))),
      ]),
    );
    if (b == secoue) {
      dessin = TweenAnimationBuilder<double>(
        key: ValueKey(secousses),
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 350),
        builder: (_, t, enfant) => Transform.translate(
            offset: Offset(sin(t * pi * 6) * 5, 0), child: enfant),
        child: dessin,
      );
    }
    return Positioned(
      key: ValueKey(b.pos),
      left: (b.pos % niv.w) * cote,
      top: (b.pos ~/ niv.w) * cote,
      width: cote,
      height: cote,
      child: GestureDetector(onTap: () => toucher(b), child: dessin),
    );
  }

  Widget fuite(Bete b, double cote) {
    final w = niv.w;
    Offset point(int c) => Offset((c % w) * cote, (c ~/ w) * cote);
    final points = [point(b.pos), for (final c in b.chemin) point(c)];
    final d = b.espece == chevre ? (b.dir + 1) % 4 : b.dir;
    points.add(points.last + Offset(pasX[d] * cote, pasY[d] * cote));
    return TweenAnimationBuilder<double>(
      key: ObjectKey(b),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 150 + 60 * points.length),
      onEnd: () {
        if (mounted) setState(() => fuyards.remove(b));
      },
      builder: (_, t, enfant) {
        final p = t * (points.length - 1);
        final i = min(p.floor(), points.length - 2);
        final o = Offset.lerp(points[i], points[i + 1], p - i)!;
        return Positioned(
            left: o.dx,
            top: o.dy,
            width: cote,
            height: cote,
            child: IgnorePointer(
                child: Opacity(opacity: 1 - t * t * t, child: enfant)));
      },
      child: Center(
          child: Text(b.emoji, style: TextStyle(fontSize: cote * .55))),
    );
  }

  Widget plateau() {
    return LayoutBuilder(builder: (context, c) {
      final cote = min(c.maxWidth / niv.w, c.maxHeight / niv.h);
      return Center(
        child: SizedBox(
          width: cote * niv.w,
          height: cote * niv.h,
          child: Stack(clipBehavior: Clip.none, children: [
            for (var i = 0; i < niv.w * niv.h; i++)
              Positioned(
                left: (i % niv.w) * cote,
                top: (i ~/ niv.w) * cote,
                width: cote,
                height: cote,
                child: Container(
                  margin: const EdgeInsets.all(1),
                  color: const Color(0xFF86C653),
                  child: niv.rochers.contains(i)
                      ? Container(
                          margin: EdgeInsets.all(cote * .1),
                          decoration: const BoxDecoration(
                              color: Color(0xFF8A8F98), shape: BoxShape.circle))
                      : null,
                ),
              ),
            for (final b in etat.plateau) tuile(b, cote),
            if (gene != null)
              Positioned(
                left: (gene! % niv.w) * cote,
                top: (gene! ~/ niv.w) * cote,
                width: cote,
                height: cote,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                        border: Border.all(color: Colors.red, width: 4),
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            for (final b in fuyards) fuite(b, cote),
          ]),
        ),
      );
    });
  }

  Widget place(String emoji) => Container(
        height: 50,
        margin: const EdgeInsets.all(3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF8D5A2B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFFFC93C), width: 2),
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 26)),
      );

  @override
  Widget build(BuildContext context) {
    final libres = capacite - occupees(etat.abri);
    return Scaffold(
      backgroundColor: const Color(0xFFFFF3D6),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5D3411),
        foregroundColor: Colors.white,
        title: GestureDetector(
            onLongPress: avancer, child: Text('Niveau $niveauActuel')),
        actions: [
          for (var i = 0; i < 3; i++)
            Icon(i < etoiles ? Icons.star : Icons.star_border,
                color: Colors.amber, size: 30),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.all(10), child: plateau())),
          Text('Abri : ${occupees(etat.abri)} / $capacite',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              for (final b in etat.abri)
                Expanded(flex: b.poids, child: place(b.emoji)),
              for (var i = 0; i < libres; i++) Expanded(child: place('')),
            ]),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            FilledButton.icon(
              onPressed: fini || historique.isEmpty
                  ? null
                  : () => setState(revenir),
              icon: const Icon(Icons.undo),
              label: const Text('Annuler'),
            ),
            OutlinedButton.icon(
              onPressed: fini ? null : () => setState(charger),
              icon: const Icon(Icons.refresh),
              label: const Text('Recommencer'),
            ),
          ]),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}
