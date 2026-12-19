import gleam/int
import gleam/option.{Some}
import gleam/result
import hinoto/runtime/bun
import tasuki/log
import tasuki/relay
import tasuki/repository/sqlite as sqlite_repository
import tasuki/stats
import tasuki/web

/// 統計を SQLite に書き出す間隔。
const stats_flush_interval_ms = 60_000

/// 環境変数:
/// - `TASUKI_PORT`: 待ち受けるポート (既定値 7777)
/// - `TASUKI_HOST`: 待ち受けるホスト (既定値 0.0.0.0)
/// - `TASUKI_DB`: SQLite のファイルパス (既定値 tasuki.db)
pub fn main() -> Nil {
  let port =
    get_env("TASUKI_PORT") |> result.try(int.parse) |> result.unwrap(7777)
  let host = get_env("TASUKI_HOST") |> result.unwrap("0.0.0.0")
  let db_path = get_env("TASUKI_DB") |> result.unwrap("tasuki.db")

  case sqlite_repository.open(db_path) {
    Error(error) ->
      log.error("failed to open database", [
        #("db", db_path),
        #("reason", error.message),
      ])
    Ok(connection) -> {
      let relay =
        relay.new(relay.default_config(), sqlite_repository.new(connection))
      stats.start_flushing(
        relay.stats,
        sqlite_repository.new_stats(connection),
        stats_flush_interval_ms,
      )
      log.info("starting tasuki", [
        #("version", web.version),
        #("host", host),
        #("port", int.to_string(port)),
        #("db", db_path),
      ])
      bun.start_server(bun.handler(web.handler(relay)), Some(port), Some(host))
    }
  }
}

@external(javascript, "./tasuki_ffi.mjs", "getEnv")
fn get_env(name: String) -> Result(String, Nil)
