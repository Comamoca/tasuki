//// クライアントと relay の間でやり取りするメッセージ (NIP-01)。

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import tasuki/nostr/event.{type Event}
import tasuki/nostr/filter.{type Filter}

pub type ClientMessage {
  ClientEvent(Event)
  ClientReq(subscription_id: String, filters: List(Filter))
  ClientClose(subscription_id: String)
}

pub type RelayMessage {
  RelayEvent(subscription_id: String, event: Event)
  RelayOk(event_id: String, accepted: Bool, message: String)
  RelayEose(subscription_id: String)
  RelayClosed(subscription_id: String, message: String)
  RelayNotice(message: String)
}

pub type ParseError {
  /// JSON として読めない、または配列ではない。
  InvalidJson
  /// 先頭要素が既知のメッセージ種別ではない。
  UnknownType(String)
  /// 種別は分かったが中身が不正。
  InvalidMessage(String)
}

pub fn parse(text: String) -> Result(ClientMessage, ParseError) {
  use items <- result.try(
    json.parse(text, decode.list(decode.dynamic))
    |> result.replace_error(InvalidJson),
  )
  case items {
    [] -> Error(InvalidJson)
    [head, ..rest] -> {
      use kind <- result.try(
        decode.run(head, decode.string) |> result.replace_error(InvalidJson),
      )
      parse_body(kind, rest)
    }
  }
}

fn parse_body(
  kind: String,
  rest: List(Dynamic),
) -> Result(ClientMessage, ParseError) {
  case kind, rest {
    "EVENT", [event] ->
      decode.run(event, event.decoder())
      |> result.map(ClientEvent)
      |> result.replace_error(InvalidMessage("invalid event"))
    "EVENT", _ -> Error(InvalidMessage("EVENT takes exactly one event"))
    "REQ", [id, ..filters] -> {
      use id <- result.try(subscription_id(id))
      filters
      |> list.try_map(decode.run(_, filter.decoder()))
      |> result.map(ClientReq(id, _))
      |> result.replace_error(InvalidMessage("invalid filter"))
    }
    "REQ", [] -> Error(InvalidMessage("REQ needs a subscription id"))
    "CLOSE", [id] -> subscription_id(id) |> result.map(ClientClose)
    "CLOSE", _ -> Error(InvalidMessage("CLOSE takes a subscription id"))
    other, _ -> Error(UnknownType(other))
  }
}

/// subscription id は空でない 64 文字以下の文字列 (NIP-01)。
fn subscription_id(value: Dynamic) -> Result(String, ParseError) {
  case decode.run(value, decode.string) {
    Ok("") -> Error(InvalidMessage("empty subscription id"))
    Ok(id) ->
      case string.length(id) <= 64 {
        True -> Ok(id)
        False -> Error(InvalidMessage("subscription id too long"))
      }
    Error(_) -> Error(InvalidMessage("subscription id must be a string"))
  }
}

pub fn encode(message: RelayMessage) -> String {
  case message {
    RelayEvent(id, event) -> [
      json.string("EVENT"),
      json.string(id),
      event.to_json(event),
    ]
    RelayOk(id, accepted, msg) -> [
      json.string("OK"),
      json.string(id),
      json.bool(accepted),
      json.string(msg),
    ]
    RelayEose(id) -> [json.string("EOSE"), json.string(id)]
    RelayClosed(id, msg) -> [
      json.string("CLOSED"),
      json.string(id),
      json.string(msg),
    ]
    RelayNotice(msg) -> [json.string("NOTICE"), json.string(msg)]
  }
  |> json.preprocessed_array
  |> json.to_string
}
