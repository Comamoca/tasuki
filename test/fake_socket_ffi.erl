-module(fake_socket_ffi).
-export([commands/1, identity/1]).

%% hinoto の WebSocket から、所有者への送信に使う Subject を取り出す。
commands({web_socket, {mist_socket, _Owner, Commands, _Connection}}) ->
    Commands.

identity(Value) -> Value.
