import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/library.dart';
import 'package:scorate/recommendations.dart';

void main() {
  test(
    'Similar entries can fill twelve places without including the current work',
    () {
      final items = List.generate(
        16,
        (i) => Entry(title: 'Фильм $i', genres: 'Драма'),
      );
      final similar = similarEntries(items.first, items);
      expect(similar, hasLength(12));
      expect(similar, isNot(contains(items.first)));
      final book = Entry(
        title: 'Солярис',
        category: 9,
        credits: 'Автор: Станислав Лем',
      );
      final other = Entry(
        title: 'Эдем',
        category: 9,
        credits: 'Станислав Лем',
        source: 'Open Library · /works/OL1W',
      );
      expect(similarEntries(book, [book, other]), [other]);
    },
  );
  test(
    'Recommendations use personal ratings, multilingual genres and known duration',
    () {
      final liked = Entry(
        title: 'Любимое',
        genres: 'Комедия',
        score: 9,
        status: 2,
      );
      final disliked = Entry(
        title: 'Не понравилось',
        genres: 'Horror',
        score: 2,
        status: 2,
      );
      final short = Entry(
        title: 'Шутка',
        genres: 'Comedy',
        credits: 'UK · 25 min',
        status: 0,
      );
      final long = Entry(
        title: 'Длинная комедия',
        genres: 'Комедия',
        minutes: 115,
      );
      final unknown = Entry(title: 'Без времени', genres: 'Комедия');
      final horror = Entry(title: 'Ужасы', genres: 'Ужасы', minutes: 25);
      final entries = [liked, disliked, short, long, unknown, horror];
      final engine = Recommendations(entries);

      final all = engine.suggest();
      expect(all.last.entry, horror);
      expect(all.first.reason, isNotNull);
      expect(
        engine
            .suggest(mood: Mood.light, genre: 'comedy', maxMinutes: 30)
            .single
            .entry,
        short,
      );
      expect(durationMinutes(long), 115);
      expect(similarEntries(short, entries), contains(liked));
      expect(similarEntries(short, entries), isNot(contains(horror)));
    },
  );
}
