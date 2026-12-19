//// 1 行 1 件の JSON で標準出力にログを書く。

import gleam/json
import gleam/list

pub fn info(message: String, fields: List(#(String, String))) -> Nil {
  emit("info", message, fields)
}

pub fn error(message: String, fields: List(#(String, String))) -> Nil {
  emit("error", message, fields)
}

fn emit(
  level: String,
  message: String,
  fields: List(#(String, String)),
) -> Nil {
  [
    #("time", json.string(now())),
    #("level", json.string(level)),
    #("msg", json.string(message)),
    ..list.map(fields, fn(field) { #(field.0, json.string(field.1)) })
  ]
  |> json.object
  |> json.to_string
  |> write
}

@external(javascript, "./log_ffi.mjs", "write")
fn write(line: String) -> Nil

@external(javascript, "./log_ffi.mjs", "now")
fn now() -> String
