import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_server_client.dart';
import '../../providers/multi_server_provider.dart';
import '../../providers/trackers_provider.dart';
import '../../services/settings_service.dart';
import '../../services/trackers/tracker_constants.dart';
import '../../services/trackers/trakt/trakt_client.dart';
import '../../services/trackers/trakt/trakt_rating_sync.dart';
import '../../services/trackers/trakt/trakt_sync_plan.dart';
import '../../services/trackers/trakt/trakt_watched_sync.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../widgets/dialog_action_button.dart';

bool get _de => LocaleSettings.currentLocale == AppLocale.de;

String get traktWatchedSyncTitle => _de ? 'Gesehen-Status mit Trakt abgleichen' : 'Compare watched state with Trakt';

String get traktWatchedSyncSubtitle => _de
    ? 'Einmalig: Was auf Trakt oder auf einem deiner Server gesehen ist, gilt danach überall als gesehen.'
    : 'Once: what is watched on Trakt or on one of your servers will be watched everywhere.';

String get traktRatingSyncTitle => _de ? 'Bewertungen mit Trakt abgleichen' : 'Compare ratings with Trakt';

String get traktRatingSyncSubtitle => _de
    ? 'Einmalig: Ergänzt deine Bewertungen auf den Servern und auf Trakt um die, die dort fehlen.'
    : 'Once: adds your ratings that are missing on your servers or on Trakt.';

String get traktRatingToggleTitle => _de ? 'Bewertungen synchronisieren' : 'Sync ratings';

String get traktRatingToggleSubtitle => _de
    ? 'Wenn du in Plezy einen Titel deines Servers bewertest, geht die Bewertung auch an Trakt.'
    : 'When you rate an item of your server in Plezy, the rating also goes to Trakt.';

/// Plezy+: counts the movies and episodes watched on one side only, asks, and
/// then marks them on the other.
Future<void> showTraktWatchedSync(BuildContext context) => _showTraktSync(
  context,
  title: traktWatchedSyncTitle,
  prepare: (trakt, servers, isLibraryAllowed) =>
      TraktWatchedSync.prepare(trakt: trakt, servers: servers, isLibraryAllowed: isLibraryAllowed),
  describe: (plan) => [
    if (plan.count == 0)
      _de ? 'Trakt und deine Server stimmen überein.' : 'Trakt and your servers agree.'
    else ...[
      _de
          ? 'Auf deinen Servern als gesehen markieren, mit allen Editionen und Kopien:\n'
                '${plan.moviesToServer} Filme, ${plan.episodesToServer} Folgen'
          : 'To be marked as watched on your servers, counting all editions and copies:\n'
                '${plan.moviesToServer} movies, ${plan.episodesToServer} episodes',
      _de
          ? 'An Trakt als gesehen melden:\n${plan.moviesToTrakt} Filme, ${plan.episodesToTrakt} Folgen'
          : 'To be reported to Trakt as watched:\n${plan.moviesToTrakt} movies, ${plan.episodesToTrakt} episodes',
      _de
          ? 'Staffeln und Serien gelten als gesehen, sobald alle ihre Folgen gesehen sind.'
          : 'Seasons and shows count as watched once all their episodes are.',
    ],
  ],
);

/// Plezy+: counts the ratings missing on either side, asks, and adds them.
Future<void> showTraktRatingSync(BuildContext context) => _showTraktSync(
  context,
  title: traktRatingSyncTitle,
  prepare: (trakt, servers, isLibraryAllowed) =>
      TraktRatingSync.prepare(trakt: trakt, servers: servers, isLibraryAllowed: isLibraryAllowed),
  describe: (plan) => [
    if (plan.count == 0)
      _de
          ? 'Es fehlt keine Bewertung, weder auf Trakt noch auf deinen Servern.'
          : 'No rating is missing on either side.'
    else
      _de
          ? 'Von Trakt auf deine Server: ${plan.toServer}\nVon deinen Servern an Trakt: ${plan.toTrakt}'
          : 'From Trakt to your servers: ${plan.toServer}\nFrom your servers to Trakt: ${plan.toTrakt}',
    if (plan.conflicts > 0)
      _de
          ? 'Unterschiedlich bewertet: ${plan.conflicts}. Diese bleiben unverändert.'
          : 'Rated differently: ${plan.conflicts}. These stay as they are.',
  ],
);

Future<void> _showTraktSync<T extends TraktSyncPlan>(
  BuildContext context, {
  required String title,
  required Future<T> Function(
    TraktClient trakt,
    Iterable<MediaServerClient> servers,
    bool Function(String libraryGlobalKey) isLibraryAllowed,
  )
  prepare,
  required List<String> Function(T plan) describe,
}) {
  final trakt = context.read<TrackersProvider>().traktCatalogClient;
  if (trakt == null) return Future.value();
  final servers = context.read<MultiServerProvider>();
  final clients = servers.serverManager.visibleOnlineClients;
  final unreachable = servers.expectedServerIds.where((id) => !clients.containsKey(id)).length;
  return showScopedDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => TraktSyncDialog<T>(
      title: title,
      prepare: () => prepare(
        trakt,
        clients.values,
        (key) => SettingsService.instance.isLibraryAllowedForTracker(TrackerService.trakt, key),
      ),
      describe: (plan) => [
        ...describe(plan),
        if (unreachable > 0)
          _de
              ? 'Nicht erreichbare Server: $unreachable. Sie werden ausgelassen.'
              : 'Servers not reachable: $unreachable. They are left out.',
      ],
    ),
  );
}

/// Compares, says what would change, and changes it once confirmed. Closing
/// the dialog ends the work.
class TraktSyncDialog<T extends TraktSyncPlan> extends StatefulWidget {
  final String title;
  final Future<T> Function() prepare;

  /// The paragraphs that say what [T] is going to change.
  final List<String> Function(T plan) describe;

  const TraktSyncDialog({super.key, required this.title, required this.prepare, required this.describe});

  @override
  State<TraktSyncDialog<T>> createState() => _TraktSyncDialogState<T>();
}

class _TraktSyncDialogState<T extends TraktSyncPlan> extends State<TraktSyncDialog<T>> {
  T? _plan;
  bool _prepareFailed = false;
  bool _running = false;
  int _done = 0;
  int? _failed;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      final plan = await widget.prepare();
      if (mounted) setState(() => _plan = plan);
    } catch (e, st) {
      appLogger.w('Trakt sync: could not compare', error: e, stackTrace: st);
      if (mounted) setState(() => _prepareFailed = true);
    }
  }

  Future<void> _run(T plan) async {
    setState(() => _running = true);
    final failed = await plan.run(
      onProgress: (done) {
        if (mounted) setState(() => _done = done);
      },
      isCancelled: () => !mounted,
    );
    if (mounted) setState(() => _failed = failed);
  }

  String _message() {
    if (_prepareFailed) {
      return _de
          ? 'Trakt oder ein Server hat nicht geantwortet. Es wurde nichts geändert.'
          : 'Trakt or a server did not answer. Nothing was changed.';
    }
    final plan = _plan;
    if (plan == null) return _de ? 'Wird mit Trakt verglichen …' : 'Comparing with Trakt …';
    if (_failed case final failed?) {
      final changed = plan.count - failed;
      return [
        _de ? 'Fertig: $changed übernommen.' : 'Done: $changed taken over.',
        if (failed > 0) _de ? 'Nicht möglich: $failed.' : 'Not possible: $failed.',
      ].join('\n');
    }
    if (_running) return _de ? '$_done von ${plan.count}' : '$_done of ${plan.count}';
    return widget.describe(plan).join('\n\n');
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final finished = _prepareFailed || _failed != null || plan?.count == 0;
    final asking = plan != null && !finished && !_running;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Text(_message()),
          if (!finished && !asking) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: plan == null ? null : _done / plan.count),
          ],
        ],
      ),
      actions: [
        DialogActionButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          label: finished ? t.common.close : t.common.cancel,
        ),
        if (asking)
          DialogActionButton(isPrimary: true, onPressed: () => _run(plan), label: _de ? 'Übernehmen' : 'Apply'),
      ],
    );
  }
}
