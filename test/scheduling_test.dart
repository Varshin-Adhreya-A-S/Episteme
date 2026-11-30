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
  test('minute interval and report minute', () {
    final minuteConfig = Config(
      id: 1,
      name: 'Minute Brief',
      topics: ['World'],
      feeds: ['BBC News'],
      interval: 5,
      unit: 'minutes',
      report: 10 * 60 + 37,
      limit: 5,
      enabled: true,
      next: 0,
      revision: 0,
    );
    expect(minuteConfig.period, const Duration(minutes: 5));
    expect(minuteConfig.cadence, 'Every 5 minutes');
    expect(clock(minuteConfig.report), '10:37');
    expect(
      Engine.reportAt(minuteConfig, DateTime(2026, 11, 30, 10, 36)),
      DateTime(2026, 11, 30, 10, 37).millisecondsSinceEpoch,
    );
  });
  test('provider detection never guesses ambiguous keys', () {
    expect(detectProvider('AIza_test'), 'gemini');
    expect(detectProvider('sk-proj-test'), 'openai');
    expect(detectProvider('sk-ant-test'), 'anthropic');
    expect(detectProvider('sk-or-test'), 'openrouter');
    expect(detectProvider('gsk_test'), 'groq');
    expect(detectProvider('sk-ambiguous'), isNull);
    expect(
      () => AiCredentials.resolve('sk-ambiguous', 'auto', ''),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      AiCredentials.resolve('sk-ambiguous', 'deepseek', '').base,
      'https://api.deepseek.com/v1',
    );
  });
  test('custom endpoint requires HTTPS and no embedded credentials', () {
    expect(
      () => AiCredentials.resolve('test', 'custom', 'http://example.com/v1'),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      () => AiCredentials.resolve(
        'test',
        'custom',
        'https://user:pass@example.com/v1',
      ),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      AiCredentials.resolve(
        'test',
        'custom',
        'https://example.com/v1/',
      ).endpoint('models').toString(),
      'https://example.com/v1/models',
    );
  });
  test('summary JSON validation', () {
    expect(AiApi.parseSummary('{"items":[]}')['items'], isEmpty);
    expect(AiApi.parseSummary('```json\n{"items":[]}\n```')['items'], isEmpty);
    expect(() => AiApi.parseSummary('invalid'), throwsA(isA<ApiFailure>()));
  });
}
