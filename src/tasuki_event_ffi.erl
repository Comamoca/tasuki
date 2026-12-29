-module(tasuki_event_ffi).
-export([json_string/1]).

%% 文字列を JSON.stringify と同じ形の JSON にする。
%%
%% OTP の json は制御文字を \u000B のように大文字の 16 進で書くので、
%% ハッシュを取ると他の実装と id が一致しない。
json_string(Text) ->
    <<$", (<<<<(escape(Byte))/binary>> || <<Byte>> <= Text>>)/binary, $">>.

escape($") -> <<"\\\"">>;
escape($\\) -> <<"\\\\">>;
escape($\b) -> <<"\\b">>;
escape($\t) -> <<"\\t">>;
escape($\n) -> <<"\\n">>;
escape($\f) -> <<"\\f">>;
escape($\r) -> <<"\\r">>;
escape(Byte) when Byte < 16#20 ->
    <<"\\u00", (binary:encode_hex(<<Byte>>, lowercase))/binary>>;
escape(Byte) ->
    <<Byte>>.
