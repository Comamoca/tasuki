//// HTTP と WebSocket の入口。hinoto の Bun ランタイムで動かす。

import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/javascript/promise.{type Promise}
import gleam/json
import gleam/list
import gleam/string
import hinoto.{type Hinoto}
import hinoto/body.{type Body, StringBody}
import hinoto/runtime/bun
import hinoto/websocket.{type WebSocketHandler}
import tasuki/hub.{type ConnectionId}
import tasuki/log
import tasuki/nostr/message
import tasuki/relay.{type Relay}
import tasuki/stats

pub const software = "https://github.com/Comamoca/tasuki"

pub const version = "0.1.1"

pub fn handler(
  relay: Relay,
) -> fn(Hinoto(Nil, Body)) -> Promise(Hinoto(Nil, Body)) {
  fn(ctx: Hinoto(Nil, Body)) {
    let req = ctx.request
    case is_websocket_upgrade(req) {
      True ->
        bun.upgrade_websocket(
          ctx,
          websocket_handler(relay),
          hub.new_connection_id(),
        )
      False -> {
        stats.increment(relay.stats, stats.HttpRequest)
        hinoto.handle(ctx, fn(req) {
          promise.resolve(http_response(relay, req))
        })
      }
    }
  }
}

fn http_response(relay: Relay, req: Request(Body)) -> Response(Body) {
  case req.method, accepts_nostr_json(req) {
    http.Options, _ ->
      response.new(204)
      |> response.set_body(body.EmptyBody)
      |> cors
    http.Get, True ->
      response.new(200)
      |> response.set_body(StringBody(relay_information(relay)))
      |> response.set_header("content-type", "application/nostr+json")
      |> cors
    http.Get, False ->
      response.new(200)
      |> response.set_body(StringBody(
        relay.config.name <> ": connect with a Nostr client over WebSocket.",
      ))
      |> response.set_header("content-type", "text/plain; charset=utf-8")
    _, _ ->
      response.new(405)
      |> response.set_body(StringBody("Method Not Allowed"))
  }
}

/// NIP-11 の relay 情報。
fn relay_information(relay: Relay) -> String {
  json.object([
    #("name", json.string(relay.config.name)),
    #("description", json.string(relay.config.description)),
    #("supported_nips", json.array([1, 11], json.int)),
    #("software", json.string(software)),
    #("version", json.string(version)),
    #(
      "limitation",
      json.object([
        #("max_message_length", json.int(relay.config.max_message_length)),
        #("max_subscriptions", json.int(relay.config.max_subscriptions)),
        #("max_filters", json.int(relay.config.max_filters)),
        #("max_limit", json.int(500)),
        #("max_subid_length", json.int(64)),
      ]),
    ),
  ])
  |> json.to_string
}

fn websocket_handler(relay: Relay) -> WebSocketHandler(ConnectionId, Nil) {
  websocket.handler(
    on_open: fn(socket, id, _ctx) {
      hub.register(relay.hub, id, socket)
      stats.increment(relay.stats, stats.WebSocketConnect)
      log.info("websocket connected", [
        #("connection_id", id),
        #("connections", int.to_string(hub.connection_count(relay.hub))),
      ])
      promise.resolve(id)
    },
    on_message: fn(socket, id, _ctx, msg) {
      case msg {
        websocket.Text(text) ->
          relay.handle_text(relay, id, text)
          |> list.each(fn(reply) {
            websocket.send_text(socket, message.encode(reply))
          })
        websocket.Binary(_) ->
          websocket.send_text(
            socket,
            message.encode(message.RelayNotice(
              "error: binary messages are not supported",
            )),
          )
        websocket.Close(..) | websocket.Ping | websocket.Pong -> Nil
      }
      promise.resolve(id)
    },
    on_close: fn(_socket, id, _ctx) {
      hub.unregister(relay.hub, id)
      log.info("websocket disconnected", [
        #("connection_id", id),
        #("connections", int.to_string(hub.connection_count(relay.hub))),
      ])
      promise.resolve(Nil)
    },
  )
}

fn is_websocket_upgrade(req: Request(Body)) -> Bool {
  case request.get_header(req, "upgrade") {
    Ok(value) -> string.lowercase(value) == "websocket"
    Error(_) -> False
  }
}

fn accepts_nostr_json(req: Request(Body)) -> Bool {
  case request.get_header(req, "accept") {
    Ok(value) -> string.contains(value, "application/nostr+json")
    Error(_) -> False
  }
}

fn cors(res: Response(Body)) -> Response(Body) {
  res
  |> response.set_header("access-control-allow-origin", "*")
  |> response.set_header("access-control-allow-headers", "*")
  |> response.set_header("access-control-allow-methods", "GET, OPTIONS")
}
