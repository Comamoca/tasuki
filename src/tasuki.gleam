import gleam/int
import gleam/io
import gleam/option.{Some}
import gleam/result
import hinoto/runtime/bun
import tasuki/relay
import tasuki/repository/sqlite as sqlite_repository
import tasuki/web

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
      io.println_error("failed to open database: " <> error.message)
    Ok(connection) -> {
      let relay =
        relay.new(relay.default_config(), sqlite_repository.new(connection))
      bun.start_server(bun.handler(web.handler(relay)), Some(port), Some(host))
    }
  }
}

@external(javascript, "./tasuki_ffi.mjs", "getEnv")
fn get_env(name: String) -> Result(String, Nil)
