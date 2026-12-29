%% 接続と購読を ETS で持つ。接続ごとのプロセスから同時に読み書きされる。
%%
%% 表は create を呼んだプロセスが終わると消える。
-module(tasuki_hub_ffi).
-export([
    create/0,
    new_connection_id/0,
    register/3,
    unregister/2,
    subscription_count/2,
    has_subscription/3,
    subscribe/4,
    unsubscribe/3,
    connection_count/1,
    entries/1
]).

%% connections:   {connection id, socket}
%% subscriptions: {{connection id, subscription id}, filters}
%% ordered_set なので、connection id だけを指定した検索でも全体を走査しない。
create() ->
    Options = [public, {read_concurrency, true}],
    {hub, ets:new(connections, [set | Options]), ets:new(subscriptions, [ordered_set | Options])}.

new_connection_id() ->
    binary:encode_hex(crypto:strong_rand_bytes(16), lowercase).

register({hub, Connections, Subscriptions}, Id, Socket) ->
    delete_subscriptions(Subscriptions, Id),
    ets:insert(Connections, {Id, Socket}),
    nil.

unregister({hub, Connections, Subscriptions}, Id) ->
    ets:delete(Connections, Id),
    delete_subscriptions(Subscriptions, Id),
    nil.

subscription_count({hub, _, Subscriptions}, Id) ->
    ets:select_count(Subscriptions, [{{{Id, '_'}, '_'}, [], [true]}]).

has_subscription({hub, _, Subscriptions}, Id, SubscriptionId) ->
    ets:member(Subscriptions, {Id, SubscriptionId}).

subscribe({hub, Connections, Subscriptions}, Id, SubscriptionId, Filters) ->
    case ets:member(Connections, Id) of
        true -> ets:insert(Subscriptions, {{Id, SubscriptionId}, Filters});
        false -> ok
    end,
    nil.

unsubscribe({hub, _, Subscriptions}, Id, SubscriptionId) ->
    ets:delete(Subscriptions, {Id, SubscriptionId}),
    nil.

connection_count({hub, Connections, _}) ->
    ets:info(Connections, size).

%% [{socket, [{subscription id, filters}]}]
entries({hub, Connections, Subscriptions}) ->
    [
        {Socket, ets:select(Subscriptions, [{{{Id, '$1'}, '$2'}, [], [{{'$1', '$2'}}]}])}
     || {Id, Socket} <- ets:tab2list(Connections)
    ].

delete_subscriptions(Subscriptions, Id) ->
    ets:match_delete(Subscriptions, {{Id, '_'}, '_'}).
