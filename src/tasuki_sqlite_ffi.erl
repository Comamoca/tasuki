%% esqlite の接続を 1 つのプロセスに持たせ、すべての操作をそこで順に実行する。
%%
%% トランザクションは接続ごとの状態なので、複数のプロセスが同じ接続を直接使うと、
%% 他のプロセスの文がトランザクションに混ざる。
-module(tasuki_sqlite_ffi).
-behaviour(gen_server).
-export([open/1, close/1, exec/2, run/3, values/3, exclusive/2, identity/1, null/0]).
-export([init/1, handle_call/3, handle_cast/2]).

open(Path) ->
    case gen_server:start_link(?MODULE, Path, []) of
        {ok, Pid} -> {ok, Pid};
        {error, Reason} -> {error, Reason}
    end.

close(Pid) ->
    gen_server:stop(Pid),
    nil.

exec(Pid, Sql) ->
    with_db(Pid, fun(Db) ->
        case esqlite3:exec(Db, Sql) of
            ok -> {ok, nil};
            {error, Reason} -> {error, describe(Db, Reason)}
        end
    end).

run(Pid, Sql, Params) ->
    with_db(Pid, fun(Db) ->
        case query(Db, Sql, Params) of
            {ok, _} -> {ok, esqlite3:changes(Db)};
            Error -> Error
        end
    end).

%% 行は、decode.field(0, ...) で列を取り出せるようにタプルで返す。
values(Pid, Sql, Params) ->
    with_db(Pid, fun(Db) ->
        case query(Db, Sql, Params) of
            {ok, Rows} -> {ok, [list_to_tuple(Row) || Row <- Rows]};
            Error -> Error
        end
    end).

%% F の中の操作の間に、他のプロセスの操作を挟まない。
exclusive(Pid, F) ->
    with_db(Pid, fun(_Db) -> F() end).

identity(Value) -> Value.

null() -> null.

query(Db, Sql, Params) ->
    %% SQLite の整数は 64 bit なので、大きすぎる値を渡すと badarg になる。
    try esqlite3:q(Db, Sql, Params) of
        {error, Reason} -> {error, describe(Db, Reason)};
        Rows -> {ok, Rows}
    catch
        error:badarg -> {error, <<"invalid parameter">>}
    end.

describe(Db, Reason) ->
    case esqlite3:error_info(Db) of
        #{errmsg := Message} -> unicode:characters_to_binary(Message);
        _ -> format(Reason)
    end.

format(Code) when is_integer(Code) ->
    <<"SQLite error code ", (integer_to_binary(Code))/binary>>;
format(Reason) ->
    unicode:characters_to_binary(io_lib:format("~tp", [Reason])).

%% 接続を持つプロセスで F を実行する。F の例外は呼び出し元で投げ直す。
with_db(Pid, F) when Pid =:= self() ->
    F(get(db));
with_db(Pid, F) ->
    case gen_server:call(Pid, {run, F}, infinity) of
        {ok, Result} -> Result;
        {raised, Class, Reason, Stack} -> erlang:raise(Class, Reason, Stack)
    end.

init(Path) ->
    %% esqlite はファイル名を latin1 の文字のリストで受け取るので、UTF-8 のバイト列を渡す。
    case esqlite3:open(binary_to_list(Path)) of
        {ok, Db} ->
            put(db, Db),
            {ok, Db};
        {error, Reason} ->
            {error, format(Reason)}
    end.

handle_call({run, F}, _From, Db) ->
    try F(Db) of
        Result -> {reply, {ok, Result}, Db}
    catch
        Class:Reason:Stack ->
            %% トランザクションの途中なら、次の操作に残さない。
            case esqlite3:get_autocommit(Db) of
                true -> ok;
                false -> esqlite3:exec(Db, "ROLLBACK")
            end,
            {reply, {raised, Class, Reason, Stack}, Db}
    end.

handle_cast(_Message, Db) ->
    {noreply, Db}.
