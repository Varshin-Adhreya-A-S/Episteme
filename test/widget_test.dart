import 'package:flutter_test/flutter_test.dart';
import 'package:episteme/main.dart';

void main() {
  final c = Config(
    id: 1,
    name: 'Morning Brief',
    topics: ['World'],
    feeds: ['BBC News'],
    interval: 6,
    unit: 'hours',
    report: 480,
    limit: 5,
    enabled: true,
    next: 0,
    revision: 0,
  );
  test('collection interval and report formatting', () {
    expect(c.period, const Duration(hours: 6));
    expect(clock(c.report), '08:00');
  });
  test('report today before the delivery time', () {
    expect(
      Engine.reportAt(c, DateTime(2026, 9, 4, 7)),
      DateTime(2026, 9, 4, 8).millisecondsSinceEpoch,
    );
  });
  test('report tomorrow after the delivery time', () {
    expect(
      Engine.reportAt(c, DateTime(2026, 9, 4, 9)),
      DateTime(2026, 9, 5, 8).millisecondsSinceEpoch,
    );
  });
  test('RSS timestamp parsing and source list', () {
    expect(
      parseDate('Fri, 04 Sep 2026 08:00:00 GMT'),
      DateTime.utc(2026, 9, 4, 8).millisecondsSinceEpoch,
    );
    expect(feedSpecs.keys.toSet(), sources.toSet());
  });
}
