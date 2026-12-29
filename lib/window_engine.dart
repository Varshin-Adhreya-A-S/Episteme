part of 'main.dart';

// Time-only windows use local wall-clock time; dated windows use epoch ms.
const quickIndianSources = [
  'The Hindu',
  'The Indian Express',
  'Times of India',
  'Hindustan Times',
  'NDTV',
  'India Today',
  'News18',
  'Economic Times',
  'Mint',
  'Business Standard',
];
const _never = 4102444800000; // 2100; completed one-time windows are dormant.
const _poll = 15 * 60 * 1000;
String windowInput(String mode, int value) => mode == 'once'
    ? DateFormat('yyyy-MM-dd HH:mm:ss').format(dateMs(value))
    : '${two(value ~/ 3600)}:${two(value ~/ 60 % 60)}:${two(value % 60)}';
int? parseWindowInput(String mode, String input) {
  try {
    if (mode == 'daily') {
      if (!RegExp(r'^\d{2}:\d{2}:\d{2}$').hasMatch(input.trim())) return null;
      final parts = input.trim().split(':').map(int.parse).toList();
      if (parts[0] > 23 || parts[1] > 59 || parts[2] > 59) return null;
      return parts[0] * 3600 + parts[1] * 60 + parts[2];
    }
    final text = input.trim();
    final dt = DateFormat('yyyy-MM-dd HH:mm:ss').parseStrict(text);
    if (dt.year < 1900 || dt.year > 2100) return null;
    return DateFormat('yyyy-MM-dd HH:mm:ss').format(dt) == text
        ? dt.millisecondsSinceEpoch
        : null;
  } catch (_) {
    return null;
  }
}

String reportClockSeconds(int mins, int seconds) {
  final label = reportClock(mins);
  return '${label.substring(0, 5)}:${two(seconds)} ${label.substring(6)}';
}

String windowLabel(Config c) =>
    '${c.windowMode == 'daily' ? 'Daily' : 'Once'} ${windowInput(c.windowMode, c.windowStart)} → ${windowInput(c.windowMode, c.windowEnd)}';

class SearchWindow {
  final int start, end;
  const SearchWindow(this.start, this.end);
  bool contains(int timestamp) => timestamp >= start && timestamp <= end;
}

DateTime _wall(DateTime day, int seconds) => DateTime(
  day.year,
  day.month,
  day.day,
  seconds ~/ 3600,
  seconds ~/ 60 % 60,
  seconds % 60,
);
SearchWindow _dailyWindow(Config c, DateTime day) {
  final a = _wall(day, c.windowStart);
  final endDay = c.windowEnd <= c.windowStart
      ? DateTime(day.year, day.month, day.day + 1)
      : day;
  return SearchWindow(
    a.millisecondsSinceEpoch,
    _wall(endDay, c.windowEnd).millisecondsSinceEpoch,
  );
}

SearchWindow? nextWindow(Config c, int now, {int previousStart = 0}) {
  if (c.windowMode == 'legacy') return null;
  if (c.windowMode == 'once') {
    return previousStart == c.windowStart
        ? null
        : SearchWindow(c.windowStart, c.windowEnd);
  }
  final day = dateMs(now);
  final yesterday = DateTime(day.year, day.month, day.day - 1);
  final options = [
    _dailyWindow(c, yesterday),
    _dailyWindow(c, day),
    _dailyWindow(c, DateTime(day.year, day.month, day.day + 1)),
  ];
  // An already scheduled daily window must still be processed if Android
  // wakes us after its end. For multi-day delays use the most recent missed
  // window; a newly created configuration does not backfill earlier days.
  final eligible = options.where((w) => w.start > previousStart).toList();
  for (final w in eligible) {
    if (w.start <= now && now <= w.end) return w;
  }
  final missed = eligible
      .where((w) => w.end < now && c.next <= w.start)
      .toList();
  if (missed.isNotEmpty) return missed.last;
  for (final w in eligible) {
    if (w.start > now) return w;
  }
  return null;
}

// Maximum matching of distinct reserved slots; highest scores first. Remaining
// capacity is filled globally. A reservation for a domain and one for a source
// never consumes the same record twice. Unmet quotas are explicitly returned.
class RankedSelection {
  final List<Map<String, dynamic>> items;
  final Map<String, int> shortages;
  const RankedSelection(this.items, this.shortages);
}

RankedSelection rankSnapshots(
  List<Map<String, dynamic>> items,
  Map<String, int> quotas,
  int total,
) {
  final candidates = items.where((a) => (a['score'] as int? ?? 0) > 0).toList()
    ..sort((a, b) {
      final by = (b['score'] as int).compareTo(a['score'] as int);
      if (by != 0) return by;
      final time = (b['published'] as int).compareTo(a['published'] as int);
      return time != 0
          ? time
          : (a['url'] as String).compareTo(b['url'] as String);
    });
  final slots = <String>[
    for (final e in quotas.entries)
      for (var i = 0; i < e.value; i++) e.key,
  ].take(total).toList();
  final owners = List<int>.filled(slots.length, -1);
  final groups = <String, List<int>>{};
  final urls = <String>{};
  for (var i = 0; i < candidates.length; i++) {
    final a = candidates[i];
    if (!urls.add(a['url'] as String)) continue;
    final key = (a['title'] as String).trim().toLowerCase();
    groups.putIfAbsent(key, () => []).add(i);
  }
  final choices = groups.values.toList();
  final selectedIndex = List<int>.filled(slots.length, -1);
  bool matches(int candidate, int slot) {
    final k = slots[slot];
    return k.startsWith('d:')
        ? ((candidates[candidate]['domains'] as List?)?.contains(
                k.substring(2),
              ) ??
              candidates[candidate]['domain'] == k.substring(2))
        : candidates[candidate]['source'] == k.substring(2);
  }

  bool assign(int group, Set<int> seen) {
    for (final candidate in choices[group]) {
      for (var i = 0; i < slots.length; i++) {
        if (!matches(candidate, i) || !seen.add(i)) continue;
        if (owners[i] < 0 || assign(owners[i], seen)) {
          owners[i] = group;
          selectedIndex[i] = candidate;
          return true;
        }
      }
    }
    return false;
  }

  for (var i = 0; i < choices.length; i++) {
    assign(i, <int>{});
  }
  final pickedGroups = owners.where((i) => i >= 0).toSet();
  final picked = selectedIndex.where((i) => i >= 0).toList();
  final shortages = <String, int>{};
  for (var i = 0; i < owners.length; i++) {
    if (owners[i] < 0) {
      shortages.update(slots[i], (v) => v + 1, ifAbsent: () => 1);
    }
  }
  for (var i = 0; i < choices.length; i++) {
    if (picked.length >= total) break;
    if (pickedGroups.add(i)) picked.add(choices[i].first);
  }
  picked.sort();
  return RankedSelection(picked.map((i) => candidates[i]).toList(), shortages);
}

Map<String, dynamic> _map(Object? value) =>
    Map<String, dynamic>.from(value as Map);
List<Map<String, dynamic>> _maps(Object? value) =>
    (value as List? ?? []).map(_map).toList();

class Engine {
  // Existing report-time helper remains for older tests and settings.
  static int reportAt(Config c, DateTime started) {
    var target = DateTime(
      started.year,
      started.month,
      started.day,
      c.report ~/ 60,
      c.report % 60,
    );
    if (started.isAfter(target.add(const Duration(seconds: 59)))) {
      target = DateTime(
        started.year,
        started.month,
        started.day + 1,
        c.report ~/ 60,
        c.report % 60,
      );
    }
    return target.millisecondsSinceEpoch;
  }

  static int windowReportAt(Config c, int end) {
    final d = dateMs(end);
    var t = DateTime(
      d.year,
      d.month,
      d.day,
      c.report ~/ 60,
      c.report % 60,
      c.reportSecond,
    );
    if (t.millisecondsSinceEpoch < end) {
      t = DateTime(
        d.year,
        d.month,
        d.day + 1,
        c.report ~/ 60,
        c.report % 60,
        c.reportSecond,
      );
    }
    return t.millisecondsSinceEpoch;
  }

  static Future<Map<String, dynamic>> state(Store db, Config c) async {
    final raw = await db.setting('run_${c.id}', '');
    return raw.isEmpty ? {} : _map(jsonDecode(raw));
  }

  static Future<void> put(
    Store db,
    Config c,
    Map<String, dynamic> state,
    int next,
  ) async {
    await db.setSetting('run_${c.id}', jsonEncode(state));
    await db.customStatement('UPDATE configs SET next_at=? WHERE id=?', [
      next,
      c.id,
    ]);
  }

  static Future<List<Map<String, dynamic>>> reportsFor(
    Store db,
    Config c,
  ) async {
    final raw = await db.setting('report_${c.id}', '');
    return raw.isEmpty ? [] : _maps(jsonDecode(raw));
  }

  static Future<void> finish(
    Store db,
    Config c,
    Map<String, dynamic> run,
    List<Map<String, dynamic>> items,
  ) async {
    final rated = items.where((v) => v['rated'] == true).toList();
    final selected = rankSnapshots(rated, c.quotas, c.limit);
    final now = nowMs();
    final errors = List<String>.from(run['errors'] as List? ?? []);
    final good = List<String>.from(run['successfulSources'] as List? ?? []);
    final unavailable = good.isEmpty && errors.isNotEmpty;
    final partial =
        errors.isNotEmpty ||
        rated.length < items.length ||
        run['overflow'] == true;
    final shortages = selected.shortages.entries
        .map((e) => '${e.key.substring(2)}: ${e.value} missing')
        .join(', ');
    final status = unavailable
        ? 'Sources unavailable — no verified result'
        : items.isEmpty
        ? (partial
              ? 'No articles retrieved — coverage incomplete'
              : 'No news in the selected time window')
        : rated.length < items.length
        ? 'Partial analysis: ${rated.length}/${items.length} rated'
        : selected.items.isEmpty
        ? 'No matching news'
        : '${selected.items.length} top snapshots';
    final details =
        '$status${partial ? ' · Incomplete coverage' : ''}${shortages.isEmpty ? '' : ' · Unmet reservations: $shortages'}';
    // Today is a replaceable view, not an archive. Saved rows are independent.
    await db.transaction(() async {
      await db.customStatement('DELETE FROM snapshots');
      for (final a in selected.items) {
        await db.customStatement(
          'INSERT INTO snapshots(config_id,config_name,title,summary,domain,source,url,published,ready_at,delivered,score) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
          [
            c.id,
            c.name,
            a['title'],
            a['summary'],
            a['domain'],
            a['source'],
            a['url'],
            a['published'],
            now,
            now,
            a['score'],
          ],
        );
      }
      await db.setSetting(
        'today_status',
        '${c.name} · $details · Collected ${items.length}; rated ${rated.length}',
      );
      await db.setSetting('today_batch', '${c.id}:${run['start']}');
      await db.setSetting('today_updated', '$now');
      await db.setSetting('finished_${c.id}', '$now');
      await db.setSetting('status_${c.id}', details);
      if (errors.isNotEmpty) {
        await db.setSetting(
          'error_${c.id}',
          'Unavailable sources: ${errors.join(', ')}',
        );
      }
      final reports = await reportsFor(db, c);
      for (final r in reports) {
        if (r['start'] == run['start']) {
          r['done'] = true;
          r['count'] = selected.items.length;
          r['status'] = details;
        }
      }
      await db.setSetting('report_${c.id}', jsonEncode(reports));
      run = {
        'start': run['start'],
        'end': run['end'],
        'done': true,
        'selected': selected.items.length,
        'status': details,
      };
      final following = nextWindow(c, now, previousStart: run['start'] as int);
      await put(db, c, run, following?.start ?? _never);
    });
    await Notices.send(
      db,
      'Search and analysis completed',
      '${c.name} · ${preciseTime(now)} · Collected ${items.length}, rated ${rated.length}, showing ${selected.items.length}. $details',
    );
  }

  // A missing feed entry, paywall, timeout, 403 or redirect is not evidence
  // of removal. Only repeated explicit HTTP 404/410 on a direct publisher URL.
  static Future<void> checkSaved(Store db) async {
    final now = nowMs();
    final last = int.tryParse(await db.setting('link_check_tick', '0')) ?? 0;
    if (now - last < 60000) return;
    final rows = await db.rows(
      "SELECT * FROM saved_records WHERE folder!='Outdated' AND check_at<=? ORDER BY check_at LIMIT 2",
      [d.Variable.withInt(now)],
    );
    if (rows.isEmpty) return;
    await db.setSetting('link_check_tick', '$now');
    final client = http.Client();
    try {
      for (final row in rows) {
        final id = row['id'] as int;
        if ((await db.rows(
          "SELECT id FROM saved_records WHERE id=? AND folder!='Outdated'",
          [d.Variable.withInt(id)],
        )).isEmpty) {
          continue;
        }
        final uri = Uri.tryParse(row['url'] as String);
        final spec = sourceSpec(row['source'] as String);
        var result = 0;
        final direct =
            uri != null &&
            spec != null &&
            (uri.host == spec.host || uri.host.endsWith('.${spec.host}'));
        if (uri != null && direct && ['https', 'http'].contains(uri.scheme)) {
          try {
            final request = http.Request('GET', uri)
              ..followRedirects = false
              ..headers['User-Agent'] = 'Episteme/2.0 (link checker)'
              ..headers['Range'] = 'bytes=0-1023';
            final response = await client
                .send(request)
                .timeout(const Duration(seconds: 10));
            result = response.statusCode;
            final stream = response.stream.listen((_) {});
            await stream.cancel();
          } catch (_) {}
        }
        final missing = result == 404 || result == 410;
        final prior = row['missing_at'] as int;
        if (missing && prior > 0 && now - prior >= 6 * 3600000) {
          await db.customStatement(
            "UPDATE saved_records SET folder='Outdated',summary='',check_at=?,missing_at=? WHERE id=?",
            [_never, prior, id],
          );
          await ReportPipeline.purgeRemoved(db, row['url'] as String);
          await Notices.send(
            db,
            'Saved source removed',
            '${row['title']} · Moved to Outdated; cached summary removed.',
          );
        } else {
          final retry = missing ? 6 * 3600000 : 24 * 3600000;
          await db.customStatement(
            'UPDATE saved_records SET check_at=?,missing_at=? WHERE id=?',
            [now + retry, missing ? (prior > 0 ? prior : now) : 0, id],
          );
        }
      }
    } finally {
      client.close();
    }
  }
}
