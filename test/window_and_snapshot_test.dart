import 'package:flutter_test/flutter_test.dart';
import 'package:episteme/main.dart';

Config configuration({
  String mode = 'daily',
  int start = 6 * 3600,
  int end = 7 * 3600,
  int next = 0,
}) => Config(
  id: 1,
  name: 'Brief',
  topics: ['Finance', 'World'],
  feeds: ['The Hindu', 'The Indian Express'],
  interval: 1,
  unit: 'days',
  report: 8 * 60,
  limit: 3,
  enabled: true,
  next: next,
  revision: 0,
  windowMode: mode,
  windowStart: start,
  windowEnd: end,
  quotas: const {'d:Finance': 1, 's:The Indian Express': 1},
);
Map<String, dynamic> article(
  String title,
  String source,
  String domain,
  int score,
  int index,
) => {
  'title': title,
  'source': source,
  'domain': domain,
  'score': score,
  'published': index,
  'url': 'https://example.org/$index',
  'summary': 'Summary',
  'rated': true,
};
void main() {
  test('report seconds retain midnight and noon formatting', () {
    expect(reportClockSeconds(0, 9), '12:00:09 AM');
    expect(reportClockSeconds(720, 59), '12:00:59 PM');
  });
  test('strict HH:mm:ss and date parsing', () {
    expect(parseWindowInput('daily', '07:05:09'), 25509);
    expect(parseWindowInput('daily', '24:00:00'), isNull);
    expect(parseWindowInput('daily', '10:99:01'), isNull);
    expect(parseWindowInput('once', '2026-02-30 07:05:09'), isNull);
    expect(windowInput('daily', 25509), '07:05:09');
  });
  test('overnight window includes previous evening', () {
    final now = DateTime(2026, 12, 2, 1).millisecondsSinceEpoch;
    final w = nextWindow(configuration(start: 22 * 3600, end: 2 * 3600), now)!;
    expect(dateMs(w.start), DateTime(2026, 12, 1, 22));
    expect(dateMs(w.end), DateTime(2026, 12, 2, 2));
    expect(w.contains(w.end), true);
    expect(w.contains(w.end + 1), false);
  });
  test('delayed scheduled window is recovered', () {
    final start = DateTime(2026, 12, 1, 6).millisecondsSinceEpoch;
    final now = DateTime(2026, 12, 1, 9).millisecondsSinceEpoch;
    final w = nextWindow(configuration(next: start), now)!;
    expect(w.start, start);
    final newConfig = nextWindow(configuration(next: now), now)!;
    expect(dateMs(newConfig.start), DateTime(2026, 12, 2, 6));
  });
  test('one-time window never repeats after completion', () {
    final c = configuration(mode: 'once', start: 1000, end: 2000);
    expect(nextWindow(c, 3000)!.start, 1000);
    expect(nextWindow(c, 3000, previousStart: 1000), isNull);
  });
  test('reserved slots are distinct and score-ordered', () {
    final items = [
      article('Both', 'The Indian Express', 'Finance', 99, 1),
      article('Finance', 'The Hindu', 'Finance', 90, 2),
      article('World', 'The Indian Express', 'World', 80, 3),
      article('Other', 'The Hindu', 'World', 70, 4),
    ];
    final r = rankSnapshots(items, {
      'd:Finance': 1,
      's:The Indian Express': 1,
    }, 3);
    expect(r.items.length, 3);
    expect(r.shortages, isEmpty);
    expect(r.items.map((a) => a['score']), [99, 90, 80]);
  });
  test('unavailable reservations fill other slots and report deficit', () {
    final r = rankSnapshots(
      [article('One', 'The Hindu', 'World', 80, 1)],
      {'d:Finance': 2},
      3,
    );
    expect(r.items.length, 1);
    expect(r.shortages, {'d:Finance': 2});
  });
  test('duplicate title can use alternative source to meet quota', () {
    final r = rankSnapshots(
      [
        article('One', 'The Hindu', 'Finance', 99, 1),
        article('One', 'The Indian Express', 'Finance', 80, 2),
      ],
      {'s:The Indian Express': 1},
      2,
    );
    expect(r.items.single['source'], 'The Indian Express');
    expect(r.shortages, isEmpty);
  });
  test(
    'Today replacement and deletion never touch the independent saved copy',
    () async {
      final db = Store.memory();
      final restored = Store.memory();
      try {
        await db.setSetting('notifications', '0');
        final now = nowMs();
        await db.customStatement(
          'INSERT INTO snapshots(config_id,config_name,title,summary,domain,source,url,published,ready_at,delivered,saved,score) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            1,
            'Brief',
            'Original',
            'Saved summary',
            'Finance',
            'The Hindu',
            'https://example.org/old',
            now,
            now,
            now,
            1,
            90,
          ],
        );
        final legacy = await db.exportData();
        await restored.importData(legacy);
        expect(
          (await restored.snapshots(true)).single.summary,
          'Saved summary',
        );
        await restored.customStatement('DELETE FROM snapshots');
        expect(await restored.snapshots(false), isEmpty);
        expect((await restored.snapshots(true)).single.title, 'Original');
        await Engine.finish(restored, configuration(), {
          'start': now - 10000,
          'end': now,
          'successfulSources': ['The Hindu'],
          'errors': [],
        }, []);
        expect(await restored.snapshots(false), isEmpty);
        expect(await restored.setting('today_status', ''), contains('No news'));
        expect((await restored.snapshots(true)).single.title, 'Original');
      } finally {
        await db.close();
        await restored.close();
      }
    },
  );
}
