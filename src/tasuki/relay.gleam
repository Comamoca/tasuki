//// クライアントからのメッセージを処理する relay の中核。
////
//// WebSocket には依存せず、送信元へ返すメッセージを戻り値として返す。
//// 他の接続への配信だけは hub を通して行う。

import gleam/bit_array
import gleam/bool
import gleam/list
import tasuki/crypto
import tasuki/hub.{type ConnectionId, type Hub}
import tasuki/log
import tasuki/nostr/event.{type Event}
import tasuki/nostr/filter.{type Filter}
import tasuki/nostr/message.{
  type ClientMessage, type RelayMessage, ClientClose, ClientEvent, ClientReq,
  RelayClosed, RelayEose, RelayEvent, RelayNotice, RelayOk,
}
import tasuki/repository.{type EventRepository}
import tasuki/stats.{type Stats}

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
  Relay(config: Config, repository: EventRepository, hub: Hub, stats: Stats)
}

pub fn new(config: Config, repository: EventRepository) -> Relay {
  Relay(config:, repository:, hub: hub.new(), stats: stats.new())
}

/// 1 つのテキストメッセージを処理し、送信元へ返すメッセージを返す。
pub fn handle_text(
  relay: Relay,
  connection: ConnectionId,
  text: String,
) -> List(RelayMessage) {
  use <- bool.lazy_guard(
    bit_array.byte_size(bit_array.from_string(text))
      > relay.config.max_message_length,
    fn() {
      stats.increment(relay.stats, stats.InvalidMessage)
      [RelayNotice("error: message too large")]
    },
  )
  let parsed = message.parse(text)
  case parsed {
    Ok(_) -> Nil
    Error(_) -> stats.increment(relay.stats, stats.InvalidMessage)
  }
  case parsed {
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
      stats.increment(relay.stats, stats.Close)
      hub.unsubscribe(relay.hub, connection, id)
      []
    }
  }
}

fn handle_event(relay: Relay, event: Event) -> RelayMessage {
  let #(metric, reply) = process_event(relay, event)
  stats.increment(relay.stats, metric)
  reply
}

fn process_event(relay: Relay, event: Event) -> #(stats.Metric, RelayMessage) {
  case crypto.verify(event) {
    Error(error) -> #(
      stats.EventRejected,
      RelayOk(event.id, False, crypto.describe(error)),
    )
    Ok(Nil) ->
      case event.classify(event.kind) {
        event.Ephemeral -> {
          hub.broadcast(relay.hub, event)
          #(stats.EventEphemeral, RelayOk(event.id, True, ""))
        }
        _ ->
          case relay.repository.save(event) {
            Ok(repository.Saved) -> {
              hub.broadcast(relay.hub, event)
              #(stats.EventSaved, RelayOk(event.id, True, ""))
            }
            Ok(repository.Duplicate) -> #(
              stats.EventDuplicate,
              RelayOk(event.id, True, "duplicate: already have this event"),
            )
            Ok(repository.Superseded) -> #(
              stats.EventSuperseded,
              RelayOk(event.id, False, "duplicate: have a newer version"),
            )
            Error(error) -> {
              log.error("failed to save event", [
                #("event_id", event.id),
                #("reason", error.message),
              ])
              #(
                stats.EventError,
                RelayOk(event.id, False, "error: could not save event"),
              )
            }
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
  stats.increment(relay.stats, stats.Req)
  let replies = process_req(relay, connection, id, filters)
  case replies {
    [RelayClosed(..)] -> stats.increment(relay.stats, stats.ReqRejected)
    _ -> Nil
  }
  replies
}

fn process_req(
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
  // 問い合わせより先に購読する。Erlang では他の接続と並行に動くので、逆にすると
  // その間に保存された event が、結果にも配信にも含まれない。
  hub.subscribe(relay.hub, connection, id, filters)
  case relay.repository.query(filters) {
    Error(error) -> {
      hub.unsubscribe(relay.hub, connection, id)
      log.error("failed to query events", [
        #("subscription_id", id),
        #("reason", error.message),
      ])
      [RelayClosed(id, "error: could not query events")]
    }
    Ok(events) ->
      list.map(events, RelayEvent(id, _))
      |> list.append([RelayEose(id)])
  }
}
