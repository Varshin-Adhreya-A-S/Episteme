import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:episteme/main.dart';

Config config({
  int id = 1,
  String mode = 'all',
  int report = 480,
  int second = 0,
}) => Config(
  id: id,
  name: 'Brief $id',
  topics: ['Finance', 'Cybersecurity'],
  feeds: ['The Indian Express'],
  interval: 1,
  unit: 'days',
  report: report,
  limit: 5,
  enabled: true,
  next: 0,
  revision: 1,
  windowMode: 'report',
  snapshotMode: mode,
  reportSecond: second,
);
Map<String, dynamic> candidate(int n, int stamp) => {
  'title': 'RBI financial news $n',
  'text': 'RBI and bank interest rate',
  'source': 'The Indian Express',
  'url': 'https://indianexpress.com/article/$n',
  'published': stamp,
  'domains': ['Finance'],
  'baseline': 85,
  'score': 85,
  'summary': 'RSS description',
};
Map<String, dynamic> run(int target) => {
  'target': target,
  'cutoff': target - reportLead,
  'unique': 30,
  'raw': 30,
  'invalid': 0,
  'good': ['The Indian Express'],
  'errors': [],
  'fallbacks': [],
};
void main() {
  test('report wall clock: seconds, midnight and T-15 crosses date', () {
    final c = config(report: 5, second: 7);
    final target = nextReportTarget(
      c,
      DateTime(2026, 12, 14, 23, 47).millisecondsSinceEpoch,
    );
    expect(dateMs(target), DateTime(2026, 12, 15, 0, 5, 7));
    expect(dateMs(target - reportLead), DateTime(2026, 12, 14, 23, 50, 7));
  });
  test('canonical URL strips tracking but retains identity params', () {
    expect(
      canonicalArticleUrl('https://example.org/a?utm_source=x&id=42#top'),
      'https://example.org/a?id=42',
    );
    expect(canonicalArticleUrl('javascript:alert(1)'), isEmpty);
  });
  test('RSS parser rejects undated articles and resolves relative URLs', () {
    final result = ReportFeed.parse(
      '<rss><channel><item><title>RBI policy</title><link>/news/1</link><pubDate>Mon, 14 Dec 2026 06:00:00 GMT</pubDate><category>Finance</category></item><item><title>Undated</title><link>/news/2</link></item></channel></rss>',
      {
        'source': 'The Indian Express',
        'url': 'https://indianexpress.com/feed/',
        'fallback': false,
      },
    );
    expect(result['raw'], 2);
    expect(result['invalid'], 1);
    expect(
      (result['items'] as List).single['url'],
      'https://indianexpress.com/news/1',
    );
  });
  test(
    'classification supports multiple domains and avoids substring AI matches',
    () {
      final article = {
        'title': 'Bank hit by ransomware',
        'text': 'Financial institutions report a cyber attack',
        'url': 'https://example.org/1',
        'published': 1000,
      };
      expect(
        localDomains(article, ['Finance', 'Cybersecurity', 'AI']),
        containsAll(['Finance', 'Cybersecurity']),
      );
      expect(localDomains(article, ['AI']), isEmpty);
      expect(
        baselineScore(article, 1000, ['Finance', 'Cybersecurity']),
        inInclusiveRange(0, 100),
      );
    },
  );
  test('AI validation rejects duplicate, missing and out-of-range ratings', () {
    final c = config();
    final row = {
      'index': 0,
      'domains': ['Finance'],
      'score': 90,
      'summary': 'RBI announcement.',
    };
    expect(
      ReportPipeline.validateAi(
        jsonEncode({
          'items': [row],
        }),
        c,
        1,
      ).single['aiScore'],
      90,
    );
    expect(
      () => ReportPipeline.validateAi(
        jsonEncode({
          'items': [row, row],
        }),
        c,
        1,
      ),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      () => ReportPipeline.validateAi(
        jsonEncode({
          'items': [row],
        }),
        c,
        2,
      ),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      () => ReportPipeline.validateAi(
        jsonEncode({
          'items': [
            {...row, 'score': 101},
          ],
        }),
        c,
        1,
      ),
      throwsA(isA<ApiFailure>()),
    );
  });
  test('all mode produces more than 20; limited mode respects cap; older reports cannot replace newer', () async {
    final db = Store.memory();
    try {
      await db.setSetting('notifications', '0');
      final now = nowMs(), t = now + reportLead;
      await ReportPipeline.finish(
        db,
        config(),
        run(t),
        List.generate(30, (n) => candidate(n, now)),
      );
      final all = await db.snapshots(false);
      expect(all.length, 30);
      expect(all.map((a) => a.rank), List.generate(30, (n) => n + 1));
      await db.customStatement(
        "INSERT INTO saved_records(config_id,config_name,title,summary,domain,source,url,published,ready_at,delivered,saved,score) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)",
        [
          1,
          'Brief',
          'Saved independent',
          'Original summary',
          'Finance',
          'The Indian Express',
          'https://indianexpress.com/article/0',
          now,
          now,
          now,
          1,
          85,
        ],
      );
      await ReportPipeline.finish(
        db,
        config(id: 2, mode: 'limited'),
        run(t + 1000),
        List.generate(30, (n) => candidate(n, now)),
      );
      expect((await db.snapshots(false)).length, 5);
      await ReportPipeline.finish(db, config(), run(t), []);
      expect((await db.snapshots(false)).length, 5);
      await ReportPipeline.finish(db, config(id: 2), run(t + 2000), []);
      expect(await db.snapshots(false), isEmpty);
      expect((await db.snapshots(true)).single.summary, 'Original summary');
    } finally {
      await db.close();
    }
  });
  test('migration preserves config ID and selected report clock', () async {
    final db = Store.memory();

    late String raw;
    late int originalId;

    try {
      await db.putConfig(
        config(id: 0, mode: 'limited', report: 597, second: 33),
      );

      final original = (await db.configs()).single;

      originalId = original.id;
      raw = await db.exportData();
    } finally {
      await db.close();
    }

    final copy = Store.memory();

    try {
      await copy.importData(raw);
      await ReportPipeline.migrate(copy);

      final c = (await copy.configs()).single;

      expect(c.id, originalId);
      expect(c.report, 597);
      expect(c.reportSecond, 33);
      expect(c.windowMode, 'report');
      expect(c.limit, 5);
    } finally {
      await copy.close();
    }
  });
}
