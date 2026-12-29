//// 接続中のクライアントと、その購読を管理する。
////
//// どちらのターゲットでも、どこからでも任意の接続の WebSocket に書き込めるので、
//// 全接続を 1 か所で持つ。JavaScript では可変な Map、Erlang では ETS に置く。

import gleam/list
import hinoto/websocket.{type WebSocket}
import tasuki/nostr/event.{type Event}
import tasuki/nostr/filter.{type Filter}
import tasuki/nostr/message

pub type Hub

pub type ConnectionId =
  String

@external(erlang, "tasuki_hub_ffi", "create")
@external(javascript, "./hub_ffi.mjs", "create")
pub fn new() -> Hub

@external(erlang, "tasuki_hub_ffi", "new_connection_id")
@external(javascript, "./hub_ffi.mjs", "newConnectionId")
pub fn new_connection_id() -> ConnectionId

@external(erlang, "tasuki_hub_ffi", "register")
@external(javascript, "./hub_ffi.mjs", "register")
pub fn register(hub: Hub, id: ConnectionId, socket: WebSocket) -> Nil

@external(erlang, "tasuki_hub_ffi", "unregister")
@external(javascript, "./hub_ffi.mjs", "unregister")
pub fn unregister(hub: Hub, id: ConnectionId) -> Nil

@external(erlang, "tasuki_hub_ffi", "subscription_count")
@external(javascript, "./hub_ffi.mjs", "subscriptionCount")
pub fn subscription_count(hub: Hub, id: ConnectionId) -> Int

@external(erlang, "tasuki_hub_ffi", "has_subscription")
@external(javascript, "./hub_ffi.mjs", "hasSubscription")
pub fn has_subscription(
  hub: Hub,
  id: ConnectionId,
  subscription_id: String,
) -> Bool

/// 購読を登録する。同じ subscription id があれば置き換える。
@external(erlang, "tasuki_hub_ffi", "subscribe")
@external(javascript, "./hub_ffi.mjs", "subscribe")
pub fn subscribe(
  hub: Hub,
  id: ConnectionId,
  subscription_id: String,
  filters: List(Filter),
) -> Nil

@external(erlang, "tasuki_hub_ffi", "unsubscribe")
@external(javascript, "./hub_ffi.mjs", "unsubscribe")
pub fn unsubscribe(hub: Hub, id: ConnectionId, subscription_id: String) -> Nil

@external(erlang, "tasuki_hub_ffi", "connection_count")
@external(javascript, "./hub_ffi.mjs", "connectionCount")
pub fn connection_count(hub: Hub) -> Int

@external(erlang, "tasuki_hub_ffi", "entries")
@external(javascript, "./hub_ffi.mjs", "entries")
fn entries(hub: Hub) -> List(#(WebSocket, List(#(String, List(Filter)))))

/// event に合う購読をすべて探し、その接続へ送る。
pub fn broadcast(hub: Hub, event: Event) -> Nil {
  use #(socket, subscriptions) <- list.each(entries(hub))
  use #(subscription_id, filters) <- list.each(subscriptions)
  case filter.matches_any(filters, event) {
    True ->
      websocket.send_text(
        socket,
        message.encode(message.RelayEvent(subscription_id, event)),
      )
    False -> Nil
  }
}
