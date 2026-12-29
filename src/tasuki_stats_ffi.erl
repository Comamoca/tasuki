-module(tasuki_stats_ffi).
-behaviour(gen_event).
-export([create/0, today/0, add/4, take/1, set_interval/2, on_exit/1]).
-export([init/1, handle_event/2, handle_call/2]).

%% {{day, metric}, count}
%% 表は create を呼んだプロセスが終わると消える。
create() ->
    ets:new(stats, [set, public, {write_concurrency, true}]).

today() ->
    {{Year, Month, Day}, _} = calendar:universal_time(),
    iolist_to_binary(io_lib:format("~4..0B-~2..0B-~2..0B", [Year, Month, Day])).

add(Stats, Day, Metric, Count) ->
    Key = {Day, Metric},
    ets:update_counter(Stats, Key, Count, {Key, 0}),
    nil.

%% 溜まったカウンタをすべて取り出し、空にする。
%% ets:take はキーごとに不可分なので、同時に加算された分も失われない。
take(Stats) ->
    Keys = ets:select(Stats, [{{'$1', '_'}, [], ['$1']}]),
    [{Day, Metric, Count} || Key <- Keys, {{Day, Metric}, Count} <- ets:take(Stats, Key)].

set_interval(Ms, F) ->
    spawn_link(fun() -> interval_loop(Ms, F) end),
    nil.

interval_loop(Ms, F) ->
    timer:sleep(Ms),
    F(),
    interval_loop(Ms, F).

%% SIGTERM を受けたら F を呼んでから終了する。
%% Erlang VM では SIGINT を受け取れないので、Ctrl-C で止めたときは呼ばれない。
on_exit(F) ->
    ok = gen_event:swap_handler(
        erl_signal_server, {erl_signal_handler, []}, {?MODULE, F}
    ),
    nil.

init({F, _}) ->
    {ok, F}.

handle_event(sigterm, F) ->
    try
        F()
    after
        init:stop()
    end,
    {ok, F};
handle_event(Signal, F) ->
    %% 置き換えた既定のハンドラに任せる。
    erl_signal_handler:handle_event(Signal, F),
    {ok, F}.

handle_call(_Request, F) ->
    {ok, ok, F}.
