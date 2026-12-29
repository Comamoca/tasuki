//// サーバーを起動する。JavaScript では Bun、Erlang では mist を使う。

import gleam/option.{Some}
import hinoto.{type Hinoto}
import hinoto/body.{type Body}
import tasuki/hub
import tasuki/relay.{type Relay}
import tasuki/web

@target(erlang)
import gleam/erlang/process
@target(erlang)
import hinoto/runtime/mist as hinoto_mist
@target(erlang)
import mist

@target(javascript)
import gleam/javascript/promise.{type Promise}
@target(javascript)
import hinoto/runtime/bun
@target(javascript)
import hinoto/websocket

@target(javascript)
pub fn start(relay: Relay, host: String, port: Int) -> Nil {
  bun.start_server(bun.handler(handle(relay, _)), Some(port), Some(host))
}

@target(javascript)
fn handle(relay: Relay, ctx: Hinoto(Nil, Body)) -> Promise(Hinoto(Nil, Body)) {
  case web.is_websocket_upgrade(ctx.request) {
    True ->
      bun.upgrade_websocket(
        ctx,
        websocket.from_sync(web.websocket_handler(relay)),
        hub.new_connection_id(),
      )
    False -> {
      use req <- hinoto.handle(ctx)
      promise.resolve(web.http_response(relay, req))
    }
  }
}

@target(erlang)
/// サーバーを起動し、止まるまで戻らない。起動できなければプロセスごと終了する。
pub fn start(relay: Relay, host: String, port: Int) -> Nil {
  let assert Ok(_) =
    hinoto_mist.app_handler(handle(relay, _))
    |> hinoto_mist.builder(Some(port), Some(host))
    // 既定では JSON ではない行を標準出力に書く。
    |> mist.after_start(fn(_port, _scheme, _address) { Nil })
    |> mist.start
  process.sleep_forever()
}

@target(erlang)
fn handle(relay: Relay, ctx: Hinoto(Nil, Body)) -> Hinoto(Nil, Body) {
  case web.is_websocket_upgrade(ctx.request) {
    True ->
      hinoto_mist.app_upgrade_websocket(
        ctx,
        web.websocket_handler(relay),
        hub.new_connection_id(),
      )
    False -> hinoto.handle(ctx, web.http_response(relay, _))
  }
}
