import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'library.dart';

class TierRank {
  TierRank(this.id, this.name, this.colour, this.entries);
  final String id;
  String name;
  int colour;
  final List<String> entries;

  Map<String, Object> get data => {
    'id': id,
    'name': name,
    'colour': colour,
    'entries': entries,
  };
}

class TierBoard {
  TierBoard(this.id, this.name, this.ranks, this.pool);
  final int id;
  String name;
  final List<TierRank> ranks;
  final List<String> pool;

  Iterable<String> get entries sync* {
    yield* pool;
    for (final rank in ranks) {
      yield* rank.entries;
    }
  }

  String encode() => jsonEncode({
    'ranks': ranks.map((rank) => rank.data).toList(),
    'pool': pool,
  });

  factory TierBoard.read(Row row) {
    final data = jsonDecode(row['data']) as Map<String, dynamic>;
    return TierBoard(
      row['id'],
      row['name'],
      (data['ranks'] as List)
          .map(
            (rank) => TierRank(
              rank['id'],
              rank['name'],
              rank['colour'],
              List<String>.from(rank['entries']),
            ),
          )
          .toList(),
      List<String>.from(data['pool']),
    );
  }

  void setEntries(Set<String> available, Iterable<String> selected) {
    final previous = entries.toSet();
    final wanted = selected.where(available.contains).toSet();
    bool removed(String id) => available.contains(id) && !wanted.contains(id);
    pool.removeWhere(removed);
    for (final rank in ranks) {
      rank.entries.removeWhere(removed);
    }
    pool.addAll(wanted.difference(previous));
  }

  void move(String entry, String? rankId, {String? before}) {
    if (before == entry || !entries.contains(entry)) return;
    final target = rankId == null
        ? pool
        : ranks.where((rank) => rank.id == rankId).firstOrNull?.entries;
    if (target == null) return;
    pool.remove(entry);
    for (final rank in ranks) {
      rank.entries.remove(entry);
    }
    final index = before == null ? -1 : target.indexOf(before);
    target.insert(index < 0 ? target.length : index, entry);
  }
}

class RankingsStore {
  RankingsStore(this.db) {
    db.execute(
      '''CREATE TABLE IF NOT EXISTS tier_boards(
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, data TEXT NOT NULL)''',
    );
    db.execute(
      '''CREATE TABLE IF NOT EXISTS duel_votes(
      id INTEGER PRIMARY KEY AUTOINCREMENT, winner TEXT NOT NULL, loser TEXT NOT NULL)''',
    );
  }

  static const rankColours = [
    0xffc26767,
    0xffbc815c,
    0xffb49a56,
    0xff779460,
    0xff619293,
    0xff8274a0,
  ];
  final Database db;

  List<({int id, String name})> boards() => [
    for (final row in db.select(
      'SELECT id,name FROM tier_boards ORDER BY id DESC',
    ))
      (id: row['id'] as int, name: row['name'] as String),
  ];

  TierBoard? board(int id) => db
      .select('SELECT id,name,data FROM tier_boards WHERE id=?', [id])
      .map(TierBoard.read)
      .firstOrNull;

  int createBoard(String name) {
    const titles = ['S', 'A', 'B', 'C', 'D', 'F'];
    final board = TierBoard(0, name.trim(), [
      for (int i = 0; i < titles.length; i++)
        TierRank(const Uuid().v4(), titles[i], rankColours[i], []),
    ], []);
    db.execute('INSERT INTO tier_boards(name,data) VALUES(?,?)', [
      board.name,
      board.encode(),
    ]);
    return db.lastInsertRowId;
  }

  void editBoard(int id, void Function(TierBoard) update) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final current = board(id);
      if (current != null) {
        update(current);
        db.execute('UPDATE tier_boards SET name=?,data=? WHERE id=?', [
          current.name,
          current.encode(),
          id,
        ]);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void deleteBoard(int id) =>
      db.execute('DELETE FROM tier_boards WHERE id=?', [id]);

  // Called within the transaction that permanently deletes the entries.
  void dropEntries(Set<String> ids) {
    if (ids.isEmpty) return;
    for (final row in db.select('SELECT id,name,data FROM tier_boards')) {
      final board = TierBoard.read(row);
      if (!board.entries.any(ids.contains)) continue;
      board.pool.removeWhere(ids.contains);
      for (final rank in board.ranks) {
        rank.entries.removeWhere(ids.contains);
      }
      db.execute('UPDATE tier_boards SET data=? WHERE id=?', [
        board.encode(),
        board.id,
      ]);
    }
  }

  // Called inside the transaction that merges the library entries.
  void replaceEntry(String removed, String kept) {
    for (final row in db.select('SELECT id,name,data FROM tier_boards')) {
      final current = TierBoard.read(row);
      if (!current.entries.contains(removed)) continue;
      var alreadyPlaced = current.entries.contains(kept);
      for (final list in [
        current.pool,
        ...current.ranks.map((rank) => rank.entries),
      ]) {
        final index = list.indexOf(removed);
        if (index >= 0 && !alreadyPlaced) {
          list[index] = kept;
          alreadyPlaced = true;
        }
        list.removeWhere((id) => id == removed);
      }
      db.execute('UPDATE tier_boards SET data=? WHERE id=?', [
        current.encode(),
        current.id,
      ]);
    }
    db.execute(
      'DELETE FROM duel_votes WHERE (winner=? AND loser=?) OR (winner=? AND loser=?)',
      [removed, kept, kept, removed],
    );
    db.execute('UPDATE duel_votes SET winner=? WHERE winner=?', [
      kept,
      removed,
    ]);
    db.execute('UPDATE duel_votes SET loser=? WHERE loser=?', [kept, removed]);
  }

  DuelHistory duels() => DuelHistory([
    for (final row in db.select(
      'SELECT winner,loser FROM duel_votes ORDER BY id',
    ))
      (row['winner'] as String, row['loser'] as String),
  ]);

  bool vote(String winner, String loser) {
    if (winner == loser) return false;
    db.execute(
      '''INSERT INTO duel_votes(winner,loser)
         SELECT ?,? WHERE (SELECT count(*) FROM entries WHERE id IN (?,?) AND deleted=0)=2''',
      [winner, loser, winner, loser],
    );
    return db.updatedRows == 1;
  }
}

typedef DuelPair = (String, String);

DuelPair duelPair(String a, String b) => a.compareTo(b) < 0 ? (a, b) : (b, a);

class DuelStanding {
  double points = 1000;
  int wins = 0;
  int losses = 0;
  int get matches => wins + losses;
}

class DuelHistory {
  DuelHistory(Iterable<DuelPair> votes) {
    for (final (winner, loser) in votes) {
      final a = standings.putIfAbsent(winner, DuelStanding.new);
      final b = standings.putIfAbsent(loser, DuelStanding.new);
      final change = 32 * (1 - 1 / (1 + pow(10, (b.points - a.points) / 400)));
      a.points += change;
      b.points -= change;
      a.wins++;
      b.losses++;
      pairs.update(
        duelPair(winner, loser),
        (total) => total + 1,
        ifAbsent: () => 1,
      );
    }
  }

  final standings = <String, DuelStanding>{};
  final pairs = <DuelPair, int>{};

  DuelPair? suggest(
    List<Entry> entries,
    Set<DuelPair> skipped, {
    DuelPair? previous,
  }) {
    final rated = entries.where((entry) => entry.score != null).toList();
    rated.sort((a, b) {
      final count = (standings[a.id]?.matches ?? 0).compareTo(
        standings[b.id]?.matches ?? 0,
      );
      return count != 0 ? count : a.id.compareTo(b.id);
    });

    for (final first in rated) {
      final eligible = rated.where((second) => first.id != second.id).toList()
        ..sort((a, b) {
          final knownA = pairs[duelPair(first.id, a.id)] ?? 0;
          final knownB = pairs[duelPair(first.id, b.id)] ?? 0;
          final distanceA = (first.score! - a.score!).abs();
          final distanceB = (first.score! - b.score!).abs();
          // Prefer close scores, then pairs which have met less often.
          final close = (distanceA > 1 ? 1 : 0).compareTo(
            distanceB > 1 ? 1 : 0,
          );
          if (close != 0) return close;
          final frequency = knownA.compareTo(knownB);
          return frequency != 0 ? frequency : distanceA.compareTo(distanceB);
        });
      for (final second in eligible) {
        final pair = duelPair(first.id, second.id);
        if (skipped.contains(pair)) continue;
        if (pair != previous) return (first.id, second.id);
      }
    }
    return null;
  }
}
