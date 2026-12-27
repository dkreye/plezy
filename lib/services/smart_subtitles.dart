import '../media/media_server_user_profile.dart';
import '../media/media_source_info.dart';
import '../utils/language_codes.dart';
import 'playback_subtitle_resolver.dart';

/// Plezy+: the subtitles the account rule "shown with foreign audio" picks for
/// [audioLanguage], as Jellyfin does at the start of playback: full ones in the
/// preferred language with foreign audio, else forced ones only. Null for none.
MediaSubtitleTrack? smartSubtitleForAudio(
  List<MediaSubtitleTrack> tracks, {
  required String preferredLanguage,
  required String? audioLanguage,
}) {
  final preferred = _variations(preferredLanguage);
  final isForeign = _variations(audioLanguage).intersection(preferred).isEmpty;

  MediaSubtitleTrack? best;
  var bestRank = -1;
  for (final track in tracks) {
    final language = _variations(track.languageCode ?? track.language);
    final matches = language.intersection(preferred).isNotEmpty;
    // Forced tracks often carry no language at all.
    if (isForeign ? !matches : !(track.forced && (matches || language.isEmpty))) continue;

    final rank =
        (!isForeign && matches ? 8 : 0) +
        (track.isExternalFile ? 4 : 0) +
        (track.isDefault ? 2 : 0) +
        (track.forced ? 0 : 1);
    if (rank > bestRank) {
      best = track;
      bestRank = rank;
    }
  }
  return best;
}

/// Plezy+: the subtitles to switch to after the audio changed from
/// [previousAudioLanguage] to [audioLanguage]. Null to leave them alone: the
/// account uses another rule, the viewer picked other subtitles than the rule
/// had, or the rule keeps the [current] ones.
PlaybackSourceSubtitleChoice? subtitleChoiceAfterAudioChange({
  required List<MediaSubtitleTrack> tracks,
  required MediaServerUserProfile? profile,
  required PlaybackSourceSubtitleChoice current,
  required String? previousAudioLanguage,
  required String? audioLanguage,
}) {
  final preferred = profile?.defaultSubtitleLanguage;
  if (profile?.subtitleMode != SubtitlePlaybackMode.smart || preferred == null || preferred.isEmpty) return null;

  PlaybackSourceSubtitleChoice choiceFor(String? language) {
    final track = smartSubtitleForAudio(tracks, preferredLanguage: preferred, audioLanguage: language);
    return track == null ? const PlaybackSourceSubtitleChoice.off() : PlaybackSourceSubtitleChoice.source(track.id);
  }

  if (current != choiceFor(previousAudioLanguage)) return null;
  final next = choiceFor(audioLanguage);
  return next == current ? null : next;
}

/// All codes of [language], or nothing for an unknown one.
Set<String> _variations(String? language) {
  final code = language?.trim().toLowerCase().split('-').first ?? '';
  if (const {'', 'und', 'unknown', 'mul', 'zxx'}.contains(code)) return const {};
  return {code, for (final variation in LanguageCodes.getVariations(code)) variation.toLowerCase()};
}
