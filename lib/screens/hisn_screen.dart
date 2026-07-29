import 'dart:math';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import '../data/hisn_data.dart';
import '../state/app_state.dart';
import '../theme/palette.dart';
import '../utils/hijri.dart';
import '../utils/share_card.dart';

/// شاشة "حصن المسلم" — مكتبة مرجعية لأدعية المناسبات
/// مختلفة عن الجلسات الثلاث: بدون عداد أو streak، فقط تصفح وقراءة ومشاركة
class HisnLibraryScreen extends StatefulWidget {
  final String? initialQuery;
  const HisnLibraryScreen({super.key, this.initialQuery});
  @override
  State<HisnLibraryScreen> createState() => _HisnLibraryScreenState();
}

class _HisnLibraryScreenState extends State<HisnLibraryScreen> {
  String _query = '';
  final Set<int> _expandedCategories = {};
  final AudioPlayer _player = AudioPlayer();
  String? _playingUrl;
  bool _loadingAudio = false;

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery ?? '';
    appState.addListener(_onState);
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() { _playingUrl = null; });
    });
  }

  @override
  void dispose() {
    appState.removeListener(_onState);
    _player.dispose();
    super.dispose();
  }

  void _onState() { if (mounted) setState(() {}); }

  Future<void> _toggleAudio(String url) async {
    if (_playingUrl == url) {
      await _player.stop();
      setState(() { _playingUrl = null; });
      return;
    }
    try {
      setState(() { _loadingAudio = true; _playingUrl = url; });
      await _player.stop();
      await _player.play(UrlSource(url));
      if (mounted) setState(() { _loadingAudio = false; });
    } catch (_) {
      if (mounted) {
        setState(() { _loadingAudio = false; _playingUrl = null; });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر تشغيل الصوت — تحقّق من الاتصال بالإنترنت')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.forSession(3);
    final q = _query.trim();
    final occasion = currentOccasion(
        gregorianToHijri(DateTime.now(), adjustment: appState.effectiveHijriAdj));

    // تصفية حسب البحث (في العنوان أو النص)
    List<HisnCategory> visible = hisnCategories;
    if (q.isNotEmpty) {
      visible = hisnCategories
          .map((cat) {
            final filtered = cat.entries
                .where((e) =>
                    e.title.contains(q) || e.text.contains(q))
                .toList();
            return HisnCategory(cat.name, cat.icon, filtered);
          })
          .where((cat) => cat.entries.isNotEmpty)
          .toList();
    }

    // الأدعية المفضّلة (من كل التصنيفات)
    final favEntries = <MapEntry<HisnCategory, HisnEntry>>[];
    if (q.isEmpty) {
      for (final cat in hisnCategories) {
        for (final e in cat.entries) {
          if (appState.isHisnFavorite(_favKey(cat.name, e.title))) {
            favEntries.add(MapEntry(cat, e));
          }
        }
      }
    }

    return Column(children: [
      // ── مناسبة اليوم (إن وُجدت) ──
      if (occasion != null && q.isEmpty)
        Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [p.gold.withOpacity(.18), p.goldSoft.withOpacity(.08)],
              begin: Alignment.topRight, end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.gold.withOpacity(.5), width: 1.2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.brightness_3, color: p.gold, size: 18),
              const SizedBox(width: 6),
              Text('مناسبة اليوم: ${occasion.title}',
                  style: TextStyle(color: p.gold, fontWeight: FontWeight.bold, fontSize: 14)),
            ]),
            const SizedBox(height: 10),
            ...occasion.duas.map((d) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(d.title, textAlign: TextAlign.right,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 4),
                Text(d.text, textAlign: TextAlign.right,
                    style: TextStyle(color: p.ink, fontFamily: 'Amiri', fontSize: 16, height: 1.6)),
                const SizedBox(height: 4),
                Text('﹝${d.source}﹞', style: TextStyle(color: p.ink2, fontSize: 11)),
              ]),
            )),
          ]),
        ),
      // ── شريط البحث + زر العشوائي ──
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              textAlign: TextAlign.right,
              style: TextStyle(color: p.ink, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'ابحث عن دعاء أو مناسبة...',
                hintStyle: TextStyle(color: p.ink2, fontSize: 13),
                prefixIcon: Icon(Icons.search, color: p.ink2, size: 20),
                filled: true,
                fillColor: p.card,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: p.track),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: p.track),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: p.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showRandomEntry(p),
              child: Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.track),
                ),
                child: Center(child: Text('🎲', style: const TextStyle(fontSize: 20))),
              ),
            ),
          ),
        ]),
      ),
      if (favEntries.isNotEmpty)
        Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.gold.withOpacity(.5)),
          ),
          child: Column(children: [
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() {
                if (_expandedCategories.contains(-1)) {
                  _expandedCategories.remove(-1);
                } else {
                  _expandedCategories.add(-1);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Icon(_expandedCategories.contains(-1) ? Icons.expand_less : Icons.expand_more,
                      color: p.gold),
                  const SizedBox(width: 8),
                  Icon(Icons.star, color: p.gold, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('المفضلة', textAlign: TextAlign.right,
                        style: TextStyle(color: p.ink, fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: p.gold.withOpacity(.25),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('${favEntries.length}',
                        style: TextStyle(color: p.gold, fontSize: 12)),
                  ),
                ]),
              ),
            ),
            if (_expandedCategories.contains(-1))
              ...favEntries.map((m) => _entryTile(p, m.value, m.key)),
          ]),
        ),
      if (visible.isEmpty)
        Expanded(
          child: Center(
            child: Text('لا توجد نتائج',
                style: TextStyle(color: p.ink2, fontSize: 15)),
          ),
        )
      else
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            itemCount: visible.length,
            itemBuilder: (context, i) => _categoryCard(p, visible[i], i),
          ),
        ),
    ]);
  }

  Widget _categoryCard(Palette p, HisnCategory cat, int idx) {
    final expanded = _expandedCategories.contains(idx) || _query.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.track.withOpacity(.6)),
      ),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            if (expanded) {
              _expandedCategories.remove(idx);
            } else {
              _expandedCategories.add(idx);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Icon(expanded ? Icons.expand_less : Icons.expand_more,
                  color: p.gold),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${cat.icon}  ${cat.name}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        color: p.ink, fontWeight: FontWeight.bold,
                        fontSize: 15)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: p.goldSoft.withOpacity(.25),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${cat.entries.length}',
                    style: TextStyle(color: p.gold, fontSize: 12)),
              ),
            ]),
          ),
        ),
        if (expanded)
          ...cat.entries.map((e) => _entryTile(p, e, cat)),
      ]),
    );
  }

  static String _favKey(String catName, String title) => '$catName|$title';

  void _showRandomEntry(Palette p) {
    final rand = Random();
    final cat = hisnCategories[rand.nextInt(hisnCategories.length)];
    final entry = cat.entries[rand.nextInt(cat.entries.length)];
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: p.bg, borderRadius: BorderRadius.circular(16),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                  child: Row(children: [
                    Text('🎲 ', style: const TextStyle(fontSize: 14)),
                    Expanded(
                      child: Text(cat.name, textAlign: TextAlign.right,
                          style: TextStyle(color: p.ink2, fontSize: 12)),
                    ),
                  ]),
                ),
                _entryTile(p, entry, cat),
              ]),
            ),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('إغلاق', style: TextStyle(color: Colors.white.withOpacity(.85))),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _showRandomEntry(p);
                },
                icon: Icon(Icons.casino, color: p.gold, size: 18),
                label: Text('آخر', style: TextStyle(color: p.gold)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _entryTile(Palette p, HisnEntry e, HisnCategory cat) {
    final favKey = _favKey(cat.name, e.title);
    final isFav = appState.isHisnFavorite(favKey);
    final audioUrl = e.audioUrl;
    final isPlaying = _playingUrl == audioUrl && audioUrl != null;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.bg.withOpacity(.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.track.withOpacity(.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          InkWell(
            onTap: () { appState.toggleHisnFavorite(favKey); setState(() {}); },
            child: Icon(isFav ? Icons.star : Icons.star_border,
                color: isFav ? p.gold : p.ink2, size: 18),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(e.title,
                textAlign: TextAlign.right,
                style: TextStyle(
                    color: p.gold, fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(e.text,
            textAlign: TextAlign.right,
            style: TextStyle(
                color: p.ink, fontFamily: 'Amiri', fontSize: 17, height: 1.6)),
        const SizedBox(height: 8),
        Row(children: [
          Text('﹝${e.source}﹞',
              style: TextStyle(color: p.ink2, fontSize: 11)),
          const Spacer(),
          if (audioUrl != null) ...[
            InkWell(
              onTap: () => _toggleAudio(audioUrl),
              child: (_loadingAudio && isPlaying)
                  ? SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: p.gold))
                  : Icon(isPlaying ? Icons.pause_circle_filled : Icons.play_circle_outline,
                      color: isPlaying ? p.gold : p.ink2, size: 20),
            ),
            const SizedBox(width: 14),
          ],
          InkWell(
            onTap: () => shareDuaCard(context, p,
                icon: cat.icon,
                title: e.title, text: e.text, source: e.source),
            child: Icon(Icons.share_outlined, color: p.ink2, size: 18),
          ),
        ]),
      ]),
    );
  }
}
