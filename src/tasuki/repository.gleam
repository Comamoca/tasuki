//// event の保存先を抽象化するリポジトリ層。
////
//// relay の処理はこの型だけに依存し、保存先の実装 (SQLite など) を知らない。
//// 実装は `tasuki/repository/*` に置く。

import tasuki/nostr/event.{type Event}
import tasuki/nostr/filter.{type Filter}

pub type SaveResult {
  /// 新しく保存した。
  Saved
  /// 同じ id の event がすでにある。
  Duplicate
  /// replaceable または addressable の event で、より新しいものがすでにある。
  Superseded
}

pub type RepositoryError {
  RepositoryError(message: String)
}

pub type EventRepository {
  EventRepository(
    /// event を保存する。replaceable と addressable は古いものを置き換える。
    /// ephemeral は呼び出し側で保存しない前提とする。
    save: fn(Event) -> Result(SaveResult, RepositoryError),
    /// filter のどれかに合う event を、新しい順に返す。
    query: fn(List(Filter)) -> Result(List(Event), RepositoryError),
  )
}

/// 日ごとのカウンタ `#(day, metric, count)`。day は UTC の `YYYY-MM-DD`。
pub type DailyCount =
  #(String, String, Int)

pub type StatsRepository {
  StatsRepository(
    /// 各カウンタに count を加算する。
    add: fn(List(DailyCount)) -> Result(Nil, RepositoryError),
    /// 保存されたカウンタを、新しい日付から順に返す。
    daily: fn() -> Result(List(DailyCount), RepositoryError),
  )
}
