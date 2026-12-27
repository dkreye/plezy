import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/widgets/media_rating_badge.dart';

import '../test_helpers/media_items.dart';

void main() {
  test("the viewer's own rating takes the place of the one from the NFO", () {
    final item = testMediaItem(id: 'a', kind: MediaKind.movie).copyWith(
      ratings: const [
        MediaRatingSource(source: nfoRatingSource, value: 8),
        MediaRatingSource(source: 'imdb', value: 7),
      ],
    );
    List<String> sources(double? own) => [
      for (final rating in mediaRatingsFor(item.copyWith(userRating: own))) rating.source,
    ];

    expect(sources(null), ['nfo', 'imdb']);
    expect(sources(0), ['nfo', 'imdb']);
    expect(sources(9), ['imdb']);
  });
}
