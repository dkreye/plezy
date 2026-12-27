import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/account_preferences.dart';
import 'package:plezy/media/media_server_user_profile.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/services/playback_subtitle_resolver.dart';
import 'package:plezy/services/smart_subtitles.dart';

MediaSubtitleTrack _sub(int id, String? language, {bool forced = false, bool isDefault = false}) =>
    MediaSubtitleTrack(id: id, languageCode: language, selected: false, forced: forced, isDefault: isDefault);

const _off = PlaybackSourceSubtitleChoice.off();
const _forced = PlaybackSourceSubtitleChoice.source(3);
const _full = PlaybackSourceSubtitleChoice.source(4);
const _english = PlaybackSourceSubtitleChoice.source(5);

void main() {
  final tracks = [_sub(3, 'ger', forced: true), _sub(4, 'ger'), _sub(5, 'eng')];

  PlaybackSourceSubtitleChoice? change(
    PlaybackSourceSubtitleChoice current,
    String from,
    String to, {
    SubtitlePlaybackMode mode = SubtitlePlaybackMode.smart,
  }) => subtitleChoiceAfterAudioChange(
    tracks: tracks,
    profile: AccountPreferences(preferredSubtitleLanguage: 'ger', subtitlePlaybackMode: mode),
    current: current,
    previousAudioLanguage: from,
    audioLanguage: to,
  );

  test('subtitles follow the audio', () {
    expect(change(_forced, 'ger', 'eng'), _full);
    expect(change(_full, 'eng', 'deu'), _forced);
    expect(change(_full, 'eng', 'fre'), isNull);
  });

  test('subtitles the viewer picked stay', () {
    expect(change(_off, 'ger', 'eng'), isNull);
    expect(change(_english, 'eng', 'ger'), isNull);
  });

  test('other rules do not depend on the audio', () {
    expect(change(_forced, 'ger', 'eng', mode: SubtitlePlaybackMode.onlyForced), isNull);
  });

  test('foreign audio takes the default track, native audio a forced one even without a language', () {
    final several = [_sub(1, 'ger'), _sub(2, 'ger', isDefault: true), _sub(3, null, forced: true)];

    expect(smartSubtitleForAudio(several, preferredLanguage: 'ger', audioLanguage: 'eng')?.id, 2);
    expect(smartSubtitleForAudio(several, preferredLanguage: 'ger', audioLanguage: 'ger')?.id, 3);
    expect(smartSubtitleForAudio([_sub(1, 'ger')], preferredLanguage: 'ger', audioLanguage: 'de'), isNull);
  });
}
