import 'package:flutter/material.dart';

import '../data/adhkar_data.dart';
import '../state/app_state.dart';
import '../theme/palette.dart';

class ReorderScreen extends StatefulWidget {
  const ReorderScreen({super.key});
  @override
  State<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<ReorderScreen> {
  Palette get p => Palette.forSession(appState.tab);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg, foregroundColor: p.ink,
        title: Text('ترتيب أذكار ${appState.tab == 0 ? "الصباح" : (appState.tab == 1 ? "المساء" : "النوم")}',
            style: TextStyle(fontFamily: 'Amiri', color: p.gold, fontWeight: FontWeight.bold)),
        actions: [
          // قفل الترتيب
          IconButton(
            icon: Icon(
              appState.orderLocked ? Icons.lock : Icons.lock_open,
              color: appState.orderLocked ? p.gold : p.ink2),
            tooltip: appState.orderLocked ? 'فتح القفل' : 'قفل الترتيب',
            onPressed: () {
              appState.updateSettings(lock: !appState.orderLocked);
              setState(() {});
            },
          ),
          TextButton(
            onPressed: () { if (!appState.orderLocked) { appState.resetOrder(); setState(() {}); } },
            child: Text('ترتيب افتراضي', style: TextStyle(color: appState.orderLocked ? p.ink2.withOpacity(.4) : p.ink2, fontSize: 13)),
          ),
          TextButton(
            onPressed: () => showDialog(context: context,
              builder: (ctx) => Directionality(textDirection: TextDirection.rtl,
                child: AlertDialog(
                  backgroundColor: p.card,
                  title: Text('استعادة كل الأذكار', style: TextStyle(color: p.gold)),
                  content: Text('سيُستعاد جميع الأذكار المحذوفة وتُحذف المخصصة وتُعاد للترتيب الأصلي.',
                      style: TextStyle(color: p.ink2)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx),
                        child: Text('إلغاء', style: TextStyle(color: p.ink2))),
                    FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: p.gold),
                        onPressed: () {
                          Navigator.pop(ctx); appState.restoreSession();
                          Navigator.pop(context);
                        },
                        child: const Text('استعادة')),
                  ],
                ))),
            child: Text('استعادة', style: TextStyle(color: Colors.redAccent, fontSize: 13)),
          ),
        ],
      ),
      body: Column(children: [
        if (appState.orderLocked)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            color: p.gold.withOpacity(.12),
            child: Row(children: [
              Icon(Icons.lock, color: p.gold, size: 16),
              const SizedBox(width: 8),
              Text('الترتيب مقفول — اضغط 🔓 في الأعلى لتعديله',
                  style: TextStyle(color: p.gold, fontSize: 13)),
            ]),
          ),
        Expanded(child: ReorderableListView.builder(
        itemCount: appState.visibleOrder.length,
        buildDefaultDragHandles: !appState.orderLocked,
        onReorder: (a, b) { if (!appState.orderLocked) { appState.reorder(a, b); setState(() {}); } },
        itemBuilder: (context, pos) {
          final idx = appState.visibleOrder[pos];
          final d = appState.dhikrAt(idx);
          final snippet = d.name ??
              d.text.replaceAll('\n', ' ');
          return ListTile(
            key: ValueKey(idx),
            tileColor: p.card,
            leading: Text('${pos + 1}', style: TextStyle(
                color: p.gold, fontWeight: FontWeight.bold)),
            title: Text(snippet, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Amiri', color: p.ink, fontSize: 17)),
            subtitle: Text(countLabel(d.count),
                style: TextStyle(color: p.gold, fontSize: 11)),
            trailing: Icon(Icons.drag_handle, color: p.ink2),
          );
        },
      )),
      ]),
    );
  }
}

// ===================== الإحصائيات =====================
