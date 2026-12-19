//// NIP-01 の event 型と、その JSON 表現。

import gleam/dynamic/decode.{type Decoder}
import gleam/json.{type Json}
import gleam/list
import gleam/result

pub type Event {
  Event(
    id: String,
    pubkey: String,
    created_at: Int,
    kind: Int,
    tags: List(List(String)),
    content: String,
    sig: String,
  )
}

/// kind による保存方法の区分 (NIP-01)。
pub type KindClass {
  /// そのまま保存する。
  Regular
  /// pubkey と kind の組で最新の 1 件だけを保存する。
  Replaceable
  /// 保存せず、購読者への配信だけを行う。
  Ephemeral
  /// pubkey、kind、`d` タグの組で最新の 1 件だけを保存する。
  Addressable
}

pub fn classify(kind: Int) -> KindClass {
  case kind {
    0 | 3 -> Replaceable
    k if k >= 10_000 && k < 20_000 -> Replaceable
    k if k >= 20_000 && k < 30_000 -> Ephemeral
    k if k >= 30_000 && k < 40_000 -> Addressable
    _ -> Regular
  }
}

/// 最初の `d` タグの値を返す。タグが無ければ空文字列とする (NIP-01)。
pub fn d_tag(event: Event) -> String {
  event.tags
  |> list.find_map(fn(tag) {
    case tag {
      ["d", value, ..] -> Ok(value)
      _ -> Error(Nil)
    }
  })
  |> result.unwrap("")
}

pub fn decoder() -> Decoder(Event) {
  use id <- decode.field("id", decode.string)
  use pubkey <- decode.field("pubkey", decode.string)
  use created_at <- decode.field("created_at", decode.int)
  use kind <- decode.field("kind", decode.int)
  use tags <- decode.field("tags", decode.list(decode.list(decode.string)))
  use content <- decode.field("content", decode.string)
  use sig <- decode.field("sig", decode.string)
  decode.success(Event(id:, pubkey:, created_at:, kind:, tags:, content:, sig:))
}

pub fn to_json(event: Event) -> Json {
  json.object([
    #("id", json.string(event.id)),
    #("pubkey", json.string(event.pubkey)),
    #("created_at", json.int(event.created_at)),
    #("kind", json.int(event.kind)),
    #("tags", tags_to_json(event.tags)),
    #("content", json.string(event.content)),
    #("sig", json.string(event.sig)),
  ])
}

pub fn tags_to_json(tags: List(List(String))) -> Json {
  json.array(tags, json.array(_, json.string))
}

/// id の計算に使うシリアライズ形式 (NIP-01)。
///
/// `[0, pubkey, created_at, kind, tags, content]` を空白なしの JSON にする。
/// JavaScript ターゲットの gleam_json は `JSON.stringify` を使うので、
/// 文字列のエスケープは NIP-01 の規定と一致する。
pub fn serialize_for_id(event: Event) -> String {
  json.preprocessed_array([
    json.int(0),
    json.string(event.pubkey),
    json.int(event.created_at),
    json.int(event.kind),
    tags_to_json(event.tags),
    json.string(event.content),
  ])
  |> json.to_string
}
