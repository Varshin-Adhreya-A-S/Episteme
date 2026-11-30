import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:episteme/main.dart';

void main() {
  test('report hours and minutes, including midnight and noon', () {
    expect(reportClock(0), '12:00 AM');
    expect(reportClock(12 * 60), '12:00 PM');
    expect(reportClock(23 * 60 + 9), '11:09 PM');
    expect(reportClock(7 * 60 + 35), '07:35 AM');
    expect(elapsedTime(13000), '0m 13s');
  });
  test(
    'catalogue retains international sources and adds Indian categories',
    () {
      expect(sources.length, 264);
      expect(sources.toSet().length, sources.length);
      expect(sourceSpec('Reuters')?.category, 'International');
      expect(sourceSpec('Daily Thanthi')?.language, 'ta');
      expect(sourceSpec('Dainik Bhaskar')?.urls, isNotEmpty);
      expect(sourceSpec('The Hindu')?.urls, isNotEmpty);
      expect(
        sourceSpec('RSS: https://example.org/news.xml')?.category,
        'Custom',
      );
      expect(sourceSpec('RSS: http://example.org/news.xml'), isNull);
      expect(
        sourceSpec('RSS: https://user:password@example.org/news.xml'),
        isNull,
      );
    },
  );
  test('zero quota is different from temporary throttling', () {
    final zero = AiApi.quotaFailure(
      'Google Gemini',
      jsonEncode({
        'error': {'message': 'Quota exceeded, limit: 0'},
      }),
      '20',
    );
    expect(zero.message, contains('No quota allocated'));
    expect(zero.cooldown, const Duration(days: 1));
    final temporary = AiApi.quotaFailure(
      'Google Gemini',
      jsonEncode({
        'error': {
          'details': [
            {'retryDelay': '90s'},
          ],
        },
      }),
      '30',
    );
    expect(temporary.cooldown, const Duration(seconds: 90));
    expect(
      AiApi.quotaFailure('Google Gemini', '{}', null).cooldown,
      const Duration(minutes: 15),
    );
  });
  test(
    'logical storage preserves configurations and IDs after migration',
    () async {
      final original = Store.memory();
      final restored = Store.memory();
      try {
        Config makeConfig(String name) => Config(
          id: 0,
          name: name,
          topics: ['World'],
          feeds: ['The Hindu'],
          interval: 5,
          unit: 'minutes',
          report: 7 * 60 + 35,
          limit: 5,
          enabled: true,
          next: 0,
          revision: 0,
        );
        await original.putConfig(makeConfig('Morning'));
        await original.putConfig(makeConfig('Second'));
        final configs = await original.configs();
        await original.remove(configs.last);
        await original.setSetting('dark', '0');
        final data = await original.exportData();
        await restored.importData(data);
        expect((await restored.configs()).single.name, 'Morning');
        expect((await restored.configs()).single.report, 455);
        expect(await restored.setting('dark', '1'), '0');
        await restored.putConfig(makeConfig('Third'));
        expect(
          (await restored.configs()).last.id,
          greaterThan(configs.last.id),
        );
      } finally {
        await original.close();
        await restored.close();
      }
    },
  );
}
