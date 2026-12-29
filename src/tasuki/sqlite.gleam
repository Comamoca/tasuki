//// SQLite の薄いラッパー。JavaScript では node:sqlite (DatabaseSync)、
//// Erlang では esqlite を使う。
////
//// ここの関数はすべて同期で結果を返す。Erlang では接続を持つプロセスが操作を
//// 順に実行するので、複数のプロセスから同じ接続を使える。

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/list
import gleam/result

pub type Connection

/// SQL のプレースホルダに渡す値。実体は各ターゲットのプリミティブ値。
pub type Value

pub type SqliteError {
  SqliteError(message: String)
  DecodeError(List(decode.DecodeError))
}

@external(erlang, "tasuki_sqlite_ffi", "identity")
@external(javascript, "./sqlite_ffi.mjs", "identity")
pub fn text(value: String) -> Value

@external(erlang, "tasuki_sqlite_ffi", "identity")
@external(javascript, "./sqlite_ffi.mjs", "identity")
pub fn int(value: Int) -> Value

@external(erlang, "tasuki_sqlite_ffi", "null")
@external(javascript, "./sqlite_ffi.mjs", "nullValue")
pub fn null() -> Value

pub fn open(path: String) -> Result(Connection, SqliteError) {
  ffi_open(path) |> result.map_error(SqliteError)
}

@external(erlang, "tasuki_sqlite_ffi", "close")
@external(javascript, "./sqlite_ffi.mjs", "close")
pub fn close(connection: Connection) -> Nil

/// 複数の文を含む SQL をそのまま実行する。プレースホルダは使えない。
pub fn exec(connection: Connection, sql: String) -> Result(Nil, SqliteError) {
  ffi_exec(connection, sql) |> result.map_error(SqliteError)
}

/// 1 つの文を実行し、変更された行数を返す。
pub fn run(
  connection: Connection,
  sql: String,
  params: List(Value),
) -> Result(Int, SqliteError) {
  ffi_run(connection, sql, params) |> result.map_error(SqliteError)
}

/// 1 つの文を実行し、各行を decoder で読み込む。
///
/// 行は列の配列 (Erlang ではタプル) として渡るので、decoder では `decode.field(0, ...)` のように
/// 添字で列を取り出す。
pub fn query(
  connection: Connection,
  sql: String,
  params: List(Value),
  decoder: Decoder(a),
) -> Result(List(a), SqliteError) {
  use rows <- result.try(
    ffi_values(connection, sql, params) |> result.map_error(SqliteError),
  )
  rows
  |> list.try_map(decode.run(_, decoder))
  |> result.map_error(DecodeError)
}

/// `f` を 1 つのトランザクションの中で実行する。
/// `f` が Error を返したらロールバックする。`f` の中では同じ接続だけを使う。
pub fn transaction(
  connection: Connection,
  f: fn() -> Result(a, SqliteError),
) -> Result(a, SqliteError) {
  use <- exclusive(connection)
  use _ <- result.try(exec(connection, "BEGIN IMMEDIATE"))
  case f() {
    Ok(value) -> {
      use _ <- result.map(exec(connection, "COMMIT"))
      value
    }
    Error(error) -> {
      let _ = exec(connection, "ROLLBACK")
      Error(error)
    }
  }
}

/// `f` の間に、他のプロセスの操作を挟まない。
@external(erlang, "tasuki_sqlite_ffi", "exclusive")
fn exclusive(_connection: Connection, f: fn() -> a) -> a {
  f()
}

@external(erlang, "tasuki_sqlite_ffi", "open")
@external(javascript, "./sqlite_ffi.mjs", "open")
fn ffi_open(path: String) -> Result(Connection, String)

@external(erlang, "tasuki_sqlite_ffi", "exec")
@external(javascript, "./sqlite_ffi.mjs", "exec")
fn ffi_exec(connection: Connection, sql: String) -> Result(Nil, String)

@external(erlang, "tasuki_sqlite_ffi", "run")
@external(javascript, "./sqlite_ffi.mjs", "run")
fn ffi_run(
  connection: Connection,
  sql: String,
  params: List(Value),
) -> Result(Int, String)

@external(erlang, "tasuki_sqlite_ffi", "values")
@external(javascript, "./sqlite_ffi.mjs", "values")
fn ffi_values(
  connection: Connection,
  sql: String,
  params: List(Value),
) -> Result(List(Dynamic), String)
