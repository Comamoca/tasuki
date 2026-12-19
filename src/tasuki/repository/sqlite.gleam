//// SQLite を保存先にした EventRepository の実装。

import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import tasuki/nostr/event.{type Event, Event}
import tasuki/nostr/filter.{type Filter}
import tasuki/repository.{
  type DailyCount, type EventRepository, type RepositoryError, type SaveResult,
  type StatsRepository, Duplicate, EventRepository, RepositoryError, Saved,
  StatsRepository, Superseded,
}
import tasuki/sqlite.{type Connection, type Value}

/// 1 つの filter で返す件数の上限。filter の `limit` がこれより大きくても切り詰める。
pub const max_limit = 500

const schema =
  "
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS events (
  id         TEXT PRIMARY KEY,
  pubkey     TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  kind       INTEGER NOT NULL,
  tags       TEXT NOT NULL,
  content    TEXT NOT NULL,
  sig        TEXT NOT NULL,
  d_tag      TEXT
);
CREATE INDEX IF NOT EXISTS events_created_at ON events (created_at DESC);
CREATE INDEX IF NOT EXISTS events_pubkey ON events (pubkey, created_at DESC);
CREATE INDEX IF NOT EXISTS events_kind ON events (kind, created_at DESC);
CREATE INDEX IF NOT EXISTS events_address ON events (pubkey, kind, d_tag);

CREATE TABLE IF NOT EXISTS tags (
  event_id TEXT NOT NULL REFERENCES events (id) ON DELETE CASCADE,
  name     TEXT NOT NULL,
  value    TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS tags_name_value ON tags (name, value);
CREATE INDEX IF NOT EXISTS tags_event_id ON tags (event_id);

CREATE TABLE IF NOT EXISTS daily_stats (
  day    TEXT NOT NULL,
  metric TEXT NOT NULL,
  count  INTEGER NOT NULL,
  PRIMARY KEY (day, metric)
);
"

/// データベースを開き、スキーマを作成する。
pub fn open(path: String) -> Result(Connection, RepositoryError) {
  use connection <- result.try(sqlite.open(path) |> result.map_error(wrap))
  use _ <- result.map(sqlite.exec(connection, schema) |> result.map_error(wrap))
  connection
}

pub fn new(connection: Connection) -> EventRepository {
  EventRepository(save: save(connection, _), query: query(connection, _))
}

pub fn new_stats(connection: Connection) -> StatsRepository {
  StatsRepository(add: add_counts(connection, _), daily: fn() {
    daily(connection)
  })
}

// --- save ---------------------------------------------------------------

fn save(
  connection: Connection,
  event: Event,
) -> Result(SaveResult, RepositoryError) {
  {
    use <- sqlite.transaction(connection)
    use exists <- result.try(exists(connection, event.id))
    case exists, event.classify(event.kind) {
      True, _ -> Ok(Duplicate)
      False, event.Ephemeral -> Ok(Saved)
      False, event.Regular -> insert(connection, event) |> result.replace(Saved)
      False, event.Replaceable ->
        replace(connection, event, "pubkey = ? AND kind = ?", [
          sqlite.text(event.pubkey),
          sqlite.int(event.kind),
        ])
      False, event.Addressable ->
        replace(connection, event, "pubkey = ? AND kind = ? AND d_tag = ?", [
          sqlite.text(event.pubkey),
          sqlite.int(event.kind),
          sqlite.text(event.d_tag(event)),
        ])
    }
  }
  |> result.map_error(wrap)
}

fn exists(
  connection: Connection,
  id: String,
) -> Result(Bool, sqlite.SqliteError) {
  sqlite.query(
    connection,
    "SELECT 1 FROM events WHERE id = ?",
    [sqlite.text(id)],
    decode.success(Nil),
  )
  |> result.map(fn(rows) { rows != [] })
}

/// `where` に合う既存の event より新しければ、それらを消して保存する。
///
/// created_at が同じときは id が辞書順で小さい方を残す (NIP-01)。
fn replace(
  connection: Connection,
  event: Event,
  where: String,
  params: List(Value),
) -> Result(SaveResult, sqlite.SqliteError) {
  let row = {
    use id <- decode.field(0, decode.string)
    use created_at <- decode.field(1, decode.int)
    decode.success(#(id, created_at))
  }
  use existing <- result.try(sqlite.query(
    connection,
    "SELECT id, created_at FROM events WHERE " <> where,
    params,
    row,
  ))
  let newer_exists =
    list.any(existing, fn(old) {
      let #(old_id, old_created_at) = old
      old_created_at > event.created_at
      || old_created_at == event.created_at
      && string.compare(old_id, event.id) == order.Lt
    })
  case newer_exists {
    True -> Ok(Superseded)
    False -> {
      use _ <- result.try(sqlite.run(
        connection,
        "DELETE FROM events WHERE " <> where,
        params,
      ))
      insert(connection, event) |> result.replace(Saved)
    }
  }
}

fn insert(
  connection: Connection,
  event: Event,
) -> Result(Nil, sqlite.SqliteError) {
  let d_tag = case event.classify(event.kind) {
    event.Addressable -> sqlite.text(event.d_tag(event))
    _ -> sqlite.null()
  }
  use _ <- result.try(
    sqlite.run(
      connection,
      "INSERT INTO events (id, pubkey, created_at, kind, tags, content, sig, d_tag)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      [
        sqlite.text(event.id),
        sqlite.text(event.pubkey),
        sqlite.int(event.created_at),
        sqlite.int(event.kind),
        sqlite.text(json.to_string(event.tags_to_json(event.tags))),
        sqlite.text(event.content),
        sqlite.text(event.sig),
        d_tag,
      ],
    ),
  )
  event.tags
  |> list.filter_map(fn(tag) {
    case tag {
      [name, value, ..] ->
        case string.length(name) {
          1 -> Ok(#(name, value))
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
  |> list.try_each(fn(tag) {
    sqlite.run(
      connection,
      "INSERT INTO tags (event_id, name, value) VALUES (?, ?, ?)",
      [sqlite.text(event.id), sqlite.text(tag.0), sqlite.text(tag.1)],
    )
  })
}

// --- query --------------------------------------------------------------

fn query(
  connection: Connection,
  filters: List(Filter),
) -> Result(List(Event), RepositoryError) {
  filters
  |> list.try_map(query_one(connection, _))
  |> result.map(fn(results) {
    results
    |> list.flatten
    |> list.fold(dict.new(), fn(acc, event) {
      dict.insert(acc, event.id, event)
    })
    |> dict.values
    |> list.sort(newest_first)
  })
  |> result.map_error(wrap)
}

fn newest_first(a: Event, b: Event) -> order.Order {
  case int.compare(b.created_at, a.created_at) {
    order.Eq -> string.compare(a.id, b.id)
    other -> other
  }
}

fn query_one(
  connection: Connection,
  filter: Filter,
) -> Result(List(Event), sqlite.SqliteError) {
  let limit = case filter.limit {
    Some(limit) -> int.clamp(limit, 0, max_limit)
    None -> max_limit
  }
  case limit {
    0 -> Ok([])
    _ -> {
      let #(where, params) = build_where(filter)
      sqlite.query(
        connection,
        "SELECT id, pubkey, created_at, kind, tags, content, sig FROM events"
          <> where
          <> " ORDER BY created_at DESC, id ASC LIMIT ?",
        list.append(params, [sqlite.int(limit)]),
        row_decoder(),
      )
    }
  }
}

/// filter を WHERE 句とプレースホルダの値に変換する。値は必ずプレースホルダで渡す。
fn build_where(filter: Filter) -> #(String, List(Value)) {
  let conditions =
    [
      in_condition("id", filter.ids, sqlite.text),
      in_condition("pubkey", filter.authors, sqlite.text),
      in_condition("kind", filter.kinds, sqlite.int),
      option.map(filter.since, fn(since) {
        #("created_at >= ?", [sqlite.int(since)])
      }),
      option.map(filter.until, fn(until) {
        #("created_at <= ?", [sqlite.int(until)])
      }),
    ]
    |> option.values
    |> list.append(list.map(filter.tags, tag_condition))

  case conditions {
    [] -> #("", [])
    _ -> #(
      " WHERE " <> conditions |> list.map(fn(c) { c.0 }) |> string.join(" AND "),
      list.flat_map(conditions, fn(c) { c.1 }),
    )
  }
}

fn in_condition(
  column: String,
  values: Option(List(a)),
  to_value: fn(a) -> Value,
) -> Option(#(String, List(Value))) {
  use values <- option.map(values)
  case values {
    // 空の配列はどの event にも合わない。
    [] -> #("1 = 0", [])
    _ -> #(
      column <> " IN (" <> placeholders(values) <> ")",
      list.map(values, to_value),
    )
  }
}

fn tag_condition(condition: #(String, List(String))) -> #(String, List(Value)) {
  let #(name, values) = condition
  case values {
    [] -> #("1 = 0", [])
    _ -> #(
      "EXISTS (SELECT 1 FROM tags t WHERE t.event_id = events.id AND t.name = ? AND t.value IN ("
        <> placeholders(values)
        <> "))",
      [sqlite.text(name), ..list.map(values, sqlite.text)],
    )
  }
}

fn placeholders(values: List(a)) -> String {
  values |> list.map(fn(_) { "?" }) |> string.join(", ")
}

fn row_decoder() -> decode.Decoder(Event) {
  use id <- decode.field(0, decode.string)
  use pubkey <- decode.field(1, decode.string)
  use created_at <- decode.field(2, decode.int)
  use kind <- decode.field(3, decode.int)
  use tags_json <- decode.field(4, decode.string)
  use content <- decode.field(5, decode.string)
  use sig <- decode.field(6, decode.string)
  case json.parse(tags_json, decode.list(decode.list(decode.string))) {
    Ok(tags) ->
      decode.success(Event(
        id:,
        pubkey:,
        created_at:,
        kind:,
        tags:,
        content:,
        sig:,
      ))
    Error(_) ->
      decode.failure(
        Event(id:, pubkey:, created_at:, kind:, tags: [], content:, sig:),
        "tags JSON",
      )
  }
}

fn wrap(error: sqlite.SqliteError) -> RepositoryError {
  case error {
    sqlite.SqliteError(message) -> RepositoryError(message)
    sqlite.DecodeError(_) -> RepositoryError("failed to decode a row")
  }
}

// --- stats --------------------------------------------------------------

fn add_counts(
  connection: Connection,
  counts: List(DailyCount),
) -> Result(Nil, RepositoryError) {
  {
    use <- sqlite.transaction(connection)
    list.try_each(counts, fn(entry) {
      let #(day, metric, count) = entry
      sqlite.run(
        connection,
        "INSERT INTO daily_stats (day, metric, count) VALUES (?, ?, ?)
         ON CONFLICT (day, metric) DO UPDATE SET count = count + excluded.count",
        [sqlite.text(day), sqlite.text(metric), sqlite.int(count)],
      )
    })
  }
  |> result.map_error(wrap)
}

fn daily(connection: Connection) -> Result(List(DailyCount), RepositoryError) {
  let row = {
    use day <- decode.field(0, decode.string)
    use metric <- decode.field(1, decode.string)
    use count <- decode.field(2, decode.int)
    decode.success(#(day, metric, count))
  }
  sqlite.query(
    connection,
    "SELECT day, metric, count FROM daily_stats ORDER BY day DESC, metric ASC",
    [],
    row,
  )
  |> result.map_error(wrap)
}
