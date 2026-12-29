//// 日ごとのリクエスト数などを数える。
////
//// カウンタはメモリ上で加算し、`start_flushing` で定期的に StatsRepository へ
//// 書き出す。メッセージごとに DB へ書き込まないので、異常終了したときは
//// 最後に書き出してからの分が失われる。

import gleam/int
import gleam/list
import tasuki/log
import tasuki/repository.{type StatsRepository}

pub type Stats

pub type Metric {
  /// WebSocket 以外の HTTP リクエスト (NIP-11 の取得を含む)。
  HttpRequest
  /// WebSocket の接続。
  WebSocketConnect
  /// 保存した EVENT。
  EventSaved
  /// 保存せずに配信した ephemeral の EVENT。
  EventEphemeral
  /// すでに保存済みだった EVENT。
  EventDuplicate
  /// より新しい版があるので保存しなかった replaceable / addressable の EVENT。
  EventSuperseded
  /// id や署名が不正で拒否した EVENT。
  EventRejected
  /// 保存に失敗した EVENT。
  EventError
  /// REQ の受信。
  Req
  /// REQ のうち、上限超過やクエリの失敗で CLOSED を返したもの。
  ReqRejected
  /// CLOSE の受信。
  Close
  /// 読めなかったメッセージ (NOTICE を返したもの)。
  InvalidMessage
}

pub fn metric_name(metric: Metric) -> String {
  case metric {
    HttpRequest -> "http_request"
    WebSocketConnect -> "websocket_connect"
    EventSaved -> "event_saved"
    EventEphemeral -> "event_ephemeral"
    EventDuplicate -> "event_duplicate"
    EventSuperseded -> "event_superseded"
    EventRejected -> "event_rejected"
    EventError -> "event_error"
    Req -> "req"
    ReqRejected -> "req_rejected"
    Close -> "close"
    InvalidMessage -> "invalid_message"
  }
}

@external(erlang, "tasuki_stats_ffi", "create")
@external(javascript, "./stats_ffi.mjs", "create")
pub fn new() -> Stats

/// 今日 (UTC) の metric を 1 増やす。
pub fn increment(stats: Stats, metric: Metric) -> Nil {
  add(stats, today(), metric_name(metric), 1)
}

/// 溜まったカウンタを repository に書き出す。
/// 書き出しに失敗したら、カウンタを戻して次の機会に再び書き出す。
pub fn flush(stats: Stats, repository: StatsRepository) -> Nil {
  case take(stats) {
    [] -> Nil
    entries ->
      case repository.add(entries) {
        Ok(Nil) -> Nil
        Error(error) -> {
          list.each(entries, fn(entry) { add(stats, entry.0, entry.1, entry.2) })
          log.error("failed to save stats", [#("reason", error.message)])
        }
      }
  }
}

/// `interval_ms` ごとと、プロセスの終了時にカウンタを書き出す。
///
/// Erlang では SIGINT を受け取れないので、終了時に書き出すのは SIGTERM で
/// 止めたときだけになる。
pub fn start_flushing(
  stats: Stats,
  repository: StatsRepository,
  interval_ms: Int,
) -> Nil {
  set_interval(interval_ms, fn() { flush(stats, repository) })
  on_exit(fn() { flush(stats, repository) })
  log.info("stats flushing started", [
    #("interval_ms", int.to_string(interval_ms)),
  ])
}

@external(erlang, "tasuki_stats_ffi", "today")
@external(javascript, "./stats_ffi.mjs", "today")
fn today() -> String

@external(erlang, "tasuki_stats_ffi", "add")
@external(javascript, "./stats_ffi.mjs", "add")
fn add(stats: Stats, day: String, metric: String, count: Int) -> Nil

/// 溜まったカウンタを `#(day, metric, count)` の形ですべて取り出し、空にする。
@external(erlang, "tasuki_stats_ffi", "take")
@external(javascript, "./stats_ffi.mjs", "take")
pub fn take(stats: Stats) -> List(#(String, String, Int))

@external(erlang, "tasuki_stats_ffi", "set_interval")
@external(javascript, "./stats_ffi.mjs", "setInterval_")
fn set_interval(ms: Int, f: fn() -> Nil) -> Nil

@external(erlang, "tasuki_stats_ffi", "on_exit")
@external(javascript, "./stats_ffi.mjs", "onExit")
fn on_exit(f: fn() -> Nil) -> Nil
