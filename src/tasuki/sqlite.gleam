//// node:sqlite (DatabaseSync) の薄いラッパー。
////
//// DatabaseSync は同期 API なので、ここの関数もすべて同期で結果を返す。

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/list
import gleam/result

pub type Connection

/// SQL のプレースホルダに渡す値。実体は JavaScript のプリミティブ値。
pub type Value

pub type SqliteError {
  SqliteError(message: String)
  DecodeError(List(decode.DecodeError))
}

@external(javascript, "./sqlite_ffi.mjs", "identity")
pub fn text(value: String) -> Value

@external(javascript, "./sqlite_ffi.mjs", "identity")
pub fn int(value: Int) -> Value

@external(javascript, "./sqlite_ffi.mjs", "nullValue")
pub fn null() -> Value

pub fn open(path: String) -> Result(Connection, SqliteError) {
  ffi_open(path) |> result.map_error(SqliteError)
}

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
/// 行は列の配列として渡るので、decoder では `decode.field(0, ...)` のように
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
/// `f` が Error を返したらロールバックする。
pub fn transaction(
  connection: Connection,
  f: fn() -> Result(a, SqliteError),
) -> Result(a, SqliteError) {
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

@external(javascript, "./sqlite_ffi.mjs", "open")
fn ffi_open(path: String) -> Result(Connection, String)

@external(javascript, "./sqlite_ffi.mjs", "exec")
fn ffi_exec(connection: Connection, sql: String) -> Result(Nil, String)

@external(javascript, "./sqlite_ffi.mjs", "run")
fn ffi_run(
  connection: Connection,
  sql: String,
  params: List(Value),
) -> Result(Int, String)

@external(javascript, "./sqlite_ffi.mjs", "values")
fn ffi_values(
  connection: Connection,
  sql: String,
  params: List(Value),
) -> Result(List(Dynamic), String)
