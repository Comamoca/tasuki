//// NIP-01 の filter 型と、その照合。

import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tasuki/nostr/event.{type Event}

pub type Filter {
  Filter(
    ids: Option(List(String)),
    authors: Option(List(String)),
    kinds: Option(List(Int)),
    /// `#e` や `#p` などのタグ条件。キーは `#` を除いた 1 文字のタグ名。
    tags: List(#(String, List(String))),
    since: Option(Int),
    until: Option(Int),
    limit: Option(Int),
  )
}

pub fn empty() -> Filter {
  Filter(
    ids: None,
    authors: None,
    kinds: None,
    tags: [],
    since: None,
    until: None,
    limit: None,
  )
}

/// filter の JSON オブジェクトを decode する。
///
/// 未知のキーは無視する。`#` の後ろが 1 文字のキーだけをタグ条件として扱う。
pub fn decoder() -> Decoder(Filter) {
  use fields <- decode.then(decode.dict(decode.string, decode.dynamic))
  case from_fields(dict.to_list(fields)) {
    Ok(filter) -> decode.success(filter)
    Error(key) -> decode.failure(empty(), "filter field " <> key)
  }
}

fn from_fields(fields: List(#(String, Dynamic))) -> Result(Filter, String) {
  list.try_fold(fields, empty(), fn(filter, field) {
    let #(key, value) = field
    let strings = fn() { run(key, value, decode.list(decode.string)) }
    case key {
      "ids" -> strings() |> result.map(fn(v) { Filter(..filter, ids: Some(v)) })
      "authors" ->
        strings() |> result.map(fn(v) { Filter(..filter, authors: Some(v)) })
      "kinds" ->
        run(key, value, decode.list(decode.int))
        |> result.map(fn(v) { Filter(..filter, kinds: Some(v)) })
      "since" ->
        run(key, value, decode.int)
        |> result.map(fn(v) { Filter(..filter, since: Some(v)) })
      "until" ->
        run(key, value, decode.int)
        |> result.map(fn(v) { Filter(..filter, until: Some(v)) })
      "limit" ->
        run(key, value, decode.int)
        |> result.map(fn(v) { Filter(..filter, limit: Some(v)) })
      "#" <> name ->
        case string.length(name) {
          1 ->
            strings()
            |> result.map(fn(v) {
              Filter(..filter, tags: [#(name, v), ..filter.tags])
            })
          _ -> Ok(filter)
        }
      _ -> Ok(filter)
    }
  })
}

fn run(key: String, value: Dynamic, decoder: Decoder(a)) -> Result(a, String) {
  decode.run(value, decoder) |> result.replace_error(key)
}

/// event が filter の条件をすべて満たすかを返す。`limit` は照合に使わない。
pub fn matches(filter: Filter, event: Event) -> Bool {
  contains(filter.ids, event.id)
  && contains(filter.authors, event.pubkey)
  && contains(filter.kinds, event.kind)
  && option.map(filter.since, fn(since) { event.created_at >= since })
  |> option.unwrap(True)
  && option.map(filter.until, fn(until) { event.created_at <= until })
  |> option.unwrap(True)
  && list.all(filter.tags, fn(condition) {
    let #(name, values) = condition
    list.any(event.tags, fn(tag) {
      case tag {
        [tag_name, value, ..] if tag_name == name -> list.contains(values, value)
        _ -> False
      }
    })
  })
}

/// filter のどれか 1 つでも満たせば True を返す。
pub fn matches_any(filters: List(Filter), event: Event) -> Bool {
  list.any(filters, matches(_, event))
}

fn contains(values: Option(List(a)), value: a) -> Bool {
  case values {
    None -> True
    Some(values) -> list.contains(values, value)
  }
}
