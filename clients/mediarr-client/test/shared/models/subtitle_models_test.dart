import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/shared/models/subtitle_models.dart';

/// UI review round 2 (2026-12-18): the movie detail subtitle list printed the
/// raw `ZHO` for a sidecar track because the language map only knew
/// two-letter codes. Three-letter codes and region tags now resolve too.
void main() {
  group('SubtitleTrack.displayLanguage', () {
    SubtitleTrack track(String code, {bool hi = false}) => SubtitleTrack(
          source: 'external',
          languageCode: code,
          isForced: false,
          isHi: hi,
        );

    test('maps ISO 639-2/B sidecar codes', () {
      expect(track('zho').displayLanguage, '中文');
      expect(track('chi').displayLanguage, '中文');
      expect(track('eng').displayLanguage, 'English');
      expect(track('jpn').displayLanguage, 'Japanese');
      expect(track('spa').displayLanguage, 'Spanish');
      expect(track('fra').displayLanguage, 'French');
      expect(track('deu').displayLanguage, 'German');
    });

    test('maps two-letter and region tags', () {
      expect(track('zh').displayLanguage, '中文');
      expect(track('zh-Hans').displayLanguage, '中文');
      expect(track('zh-CN').displayLanguage, '中文');
      expect(track('en-US').displayLanguage, 'English');
      expect(track('pt-BR').displayLanguage, 'Portuguese');
    });

    test('formats the full label without a raw code', () {
      expect(track('zho', hi: true).displayLabel, '中文 · HI');
      expect(track('eng').displayLabel, 'English');
    });

    test('unknown codes still fall back to the uppercased code', () {
      expect(track('xyz').displayLanguage, 'XYZ');
      expect(track('').displayLanguage, 'Unknown');
    });
  });
}
