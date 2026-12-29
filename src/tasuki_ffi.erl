-module(tasuki_ffi).
-export([get_env/1, now/0]).

get_env(Name) ->
    case os:getenv(unicode:characters_to_list(Name)) of
        false -> {error, nil};
        Value -> {ok, unicode:characters_to_binary(Value)}
    end.

now() ->
    list_to_binary(
        calendar:system_time_to_rfc3339(
            erlang:system_time(millisecond), [{unit, millisecond}, {offset, "Z"}]
        )
    ).
