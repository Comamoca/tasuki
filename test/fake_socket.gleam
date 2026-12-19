import hinoto/websocket.{type WebSocket}

@external(javascript, "./fake_socket_ffi.mjs", "create")
pub fn new() -> WebSocket

/// これまでに送られたテキストを古い順に返す。
@external(javascript, "./fake_socket_ffi.mjs", "sent")
pub fn sent(socket: WebSocket) -> List(String)
