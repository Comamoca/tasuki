//// クライアントからのメッセージを処理する relay の中核。
////
//// WebSocket には依存せず、送信元へ返すメッセージを戻り値として返す。
//// 他の接続への配信だけは hub を通して行う。

import gleam/bit_array
import gleam/bool
import gleam/list
import tasuki/crypto
import tasuki/hub.{type ConnectionId, type Hub}
import tasuki/nostr/event.{type Event}
import tasuki/nostr/filter.{type Filter}
import tasuki/nostr/message.{
  type ClientMessage, type RelayMessage, ClientClose, ClientEvent, ClientReq,
  RelayClosed, RelayEose, RelayEvent, RelayNotice, RelayOk,
}
import tasuki/repository.{type EventRepository}

pub type Config {
  Config(
    name: String,
    description: String,
    /// 1 接続あたりの購読数の上限。
    max_subscriptions: Int,
    /// 1 つの REQ に含められる filter 数の上限。
    max_filters: Int,
    /// 受け付けるメッセージの最大長 (UTF-8 のバイト数)。
    max_message_length: Int,
  )
}

pub fn default_config() -> Config {
  Config(
    name: "tasuki",
    description: "A Nostr relay written in Gleam",
    max_subscriptions: 20,
    max_filters: 10,
    max_message_length: 128_000,
  )
}

pub type Relay {
  Relay(config: Config, repository: EventRepository, hub: Hub)
}

pub fn new(config: Config, repository: EventRepository) -> Relay {
  Relay(config:, repository:, hub: hub.new())
}

/// 1 つのテキストメッセージを処理し、送信元へ返すメッセージを返す。
pub fn handle_text(
  relay: Relay,
  connection: ConnectionId,
  text: String,
) -> List(RelayMessage) {
  use <- bool.guard(
    bit_array.byte_size(bit_array.from_string(text))
      > relay.config.max_message_length,
    [RelayNotice("error: message too large")],
  )
  case message.parse(text) {
    Ok(msg) -> handle(relay, connection, msg)
    Error(message.InvalidJson) -> [
      RelayNotice("error: could not parse message"),
    ]
    Error(message.UnknownType(kind)) -> [
      RelayNotice("error: unsupported message type " <> kind),
    ]
    Error(message.InvalidMessage(reason)) -> [RelayNotice("error: " <> reason)]
  }
}

pub fn handle(
  relay: Relay,
  connection: ConnectionId,
  msg: ClientMessage,
) -> List(RelayMessage) {
  case msg {
    ClientEvent(event) -> [handle_event(relay, event)]
    ClientReq(id, filters) -> handle_req(relay, connection, id, filters)
    ClientClose(id) -> {
      hub.unsubscribe(relay.hub, connection, id)
      []
    }
  }
}

fn handle_event(relay: Relay, event: Event) -> RelayMessage {
  case crypto.verify(event) {
    Error(error) -> RelayOk(event.id, False, crypto.describe(error))
    Ok(Nil) ->
      case event.classify(event.kind) {
        event.Ephemeral -> {
          hub.broadcast(relay.hub, event)
          RelayOk(event.id, True, "")
        }
        _ ->
          case relay.repository.save(event) {
            Ok(repository.Saved) -> {
              hub.broadcast(relay.hub, event)
              RelayOk(event.id, True, "")
            }
            Ok(repository.Duplicate) ->
              RelayOk(event.id, True, "duplicate: already have this event")
            Ok(repository.Superseded) ->
              RelayOk(event.id, False, "duplicate: have a newer version")
            Error(_) -> RelayOk(event.id, False, "error: could not save event")
          }
      }
  }
}

fn handle_req(
  relay: Relay,
  connection: ConnectionId,
  id: String,
  filters: List(Filter),
) -> List(RelayMessage) {
  let is_new = !hub.has_subscription(relay.hub, connection, id)
  use <- bool.guard(
    is_new
      && hub.subscription_count(relay.hub, connection)
      >= relay.config.max_subscriptions,
    [RelayClosed(id, "error: too many subscriptions")],
  )
  use <- bool.guard(list.length(filters) > relay.config.max_filters, [
    RelayClosed(id, "error: too many filters"),
  ])
  case relay.repository.query(filters) {
    Error(_) -> [RelayClosed(id, "error: could not query events")]
    Ok(events) -> {
      hub.subscribe(relay.hub, connection, id, filters)
      list.map(events, RelayEvent(id, _))
      |> list.append([RelayEose(id)])
    }
  }
}
