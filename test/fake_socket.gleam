//// 送信内容を記録する WebSocket。

import hinoto/websocket.{type WebSocket}

@target(erlang)
import gleam/erlang/process.{type Subject}
@target(erlang)
import gleam/list
@target(erlang)
import mist

@target(javascript)
@external(javascript, "./fake_socket_ffi.mjs", "create")
pub fn new() -> WebSocket

@target(javascript)
/// これまでに送られたテキストを古い順に返す。
@external(javascript, "./fake_socket_ffi.mjs", "sent")
pub fn sent(socket: WebSocket) -> List(String)

@target(erlang)
/// 別のプロセスが持つ接続として作る。hinoto は所有者に送信を頼むので、
/// その依頼をテストのプロセスで受け取る。
pub fn new() -> WebSocket {
  let commands = process.new_subject()
  let reply = process.new_subject()
  process.spawn(fn() {
    process.send(reply, websocket.from_mist(no_connection(Nil), commands))
  })
  let assert Ok(socket) = process.receive(reply, 1000)
  socket
}

@target(erlang)
/// これまでに送られたテキストを古い順に返す。
pub fn sent(socket: WebSocket) -> List(String) {
  let commands = commands(socket)
  let received = receive_all(commands, [])
  // 次に呼ばれたときも返せるように戻しておく。
  list.each(received, process.send(commands, _))
  list.filter_map(received, fn(command) {
    case command {
      websocket.SendText(text) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

@target(erlang)
fn receive_all(
  commands: Subject(websocket.Command),
  received: List(websocket.Command),
) -> List(websocket.Command) {
  case process.receive(commands, 0) {
    Ok(command) -> receive_all(commands, [command, ..received])
    Error(Nil) -> list.reverse(received)
  }
}

@target(erlang)
@external(erlang, "fake_socket_ffi", "commands")
fn commands(socket: WebSocket) -> Subject(websocket.Command)

@target(erlang)
/// 所有者のプロセスでは書き込まないので、中身は使われない。
@external(erlang, "fake_socket_ffi", "identity")
fn no_connection(value: Nil) -> mist.WebsocketConnection
