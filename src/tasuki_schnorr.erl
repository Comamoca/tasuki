%% BIP-340 の Schnorr 署名 (secp256k1)。
%%
%% OTP の crypto は ECDSA と ECDH しか持たないので、点の計算を整数演算で行う。
%% 実行時間が値によって変わるので、署名はテストとツール用とする。検証は秘密の
%% 値を扱わないので問題にならない。
-module(tasuki_schnorr).
-export([verify/3, sign/2, sign/3, public_key/1]).

-define(P, 16#FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F).
-define(N, 16#FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141).
-define(GX, 16#79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798).
-define(GY, 16#483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8).

-spec verify(binary(), binary(), binary()) -> boolean().
verify(<<R:256, S:256>>, Message, <<X:256>>) when R < ?P, S < ?N, X < ?P ->
    case lift_x(X) of
        {ok, Point} ->
            E = challenge(R, X, Message),
            %% R = s*G - e*P
            Sum = add(
                multiply(S, generator_table()),
                multiply(?N - E, table(Point))
            ),
            case to_affine(Sum) of
                {R, Y} -> Y band 1 =:= 0;
                _ -> false
            end;
        error ->
            false
    end;
verify(_Signature, _Message, _PublicKey) ->
    false.

-spec sign(binary(), binary()) -> binary().
sign(Message, SecretKey) ->
    sign(Message, SecretKey, crypto:strong_rand_bytes(32)).

-spec sign(binary(), binary(), binary()) -> binary().
sign(Message, SecretKey, <<Aux:32/binary>>) ->
    {D, X} = key_pair(SecretKey),
    <<Mask:256>> = tagged_hash(<<"BIP0340/aux">>, Aux),
    K0 = hash_to_scalar(
        <<"BIP0340/nonce">>, [<<(D bxor Mask):256, X:256>>, Message]
    ),
    true = K0 =/= 0,
    {R, RY} = to_affine(multiply(K0, generator_table())),
    K = negate_if_odd(K0, RY),
    S = (K + challenge(R, X, Message) * D) rem ?N,
    <<R:256, S:256>>.

-spec public_key(binary()) -> binary().
public_key(SecretKey) ->
    {_D, X} = key_pair(SecretKey),
    <<X:256>>.

key_pair(<<D:256>>) when D > 0, D < ?N ->
    {X, Y} = to_affine(multiply(D, generator_table())),
    {negate_if_odd(D, Y), X}.

negate_if_odd(Scalar, Y) when Y band 1 =:= 0 -> Scalar;
negate_if_odd(Scalar, _Y) -> ?N - Scalar.

%% x 座標が X で、y 座標が偶数の点を返す。
lift_x(X) ->
    C = (X * X * X + 7) rem ?P,
    Y = pow(C, (?P + 1) div 4),
    case Y * Y rem ?P of
        C when Y band 1 =:= 0 -> {ok, {X, Y, 1}};
        C -> {ok, {X, ?P - Y, 1}};
        _ -> error
    end.

%% --- hash ----------------------------------------------------------------

challenge(R, X, Message) ->
    hash_to_scalar(<<"BIP0340/challenge">>, [<<R:256, X:256>>, Message]).

hash_to_scalar(Tag, Data) ->
    <<Hash:256>> = tagged_hash(Tag, Data),
    Hash rem ?N.

tagged_hash(Tag, Data) ->
    TagHash = crypto:hash(sha256, Tag),
    crypto:hash(sha256, [TagHash, TagHash, Data]).

%% --- 点の計算 ------------------------------------------------------------
%%
%% 点は無限遠点 (infinity) か、ヤコビアン座標 {X, Y, Z} で表す。Erlang の rem は
%% 負の値を返すことがあるので、座標は to_affine で 0 以上に直すまで負になりうる。

%% 上位から 4 bit ずつ処理する。
multiply(Scalar, Table) ->
    multiply(<<Scalar:256>>, Table, infinity).

multiply(<<>>, _Table, Acc) ->
    Acc;
multiply(<<Window:4, Rest/bitstring>>, Table, Acc) ->
    Shifted = double(double(double(double(Acc)))),
    multiply(Rest, Table, add(Shifted, element(Window + 1, Table))).

%% {0*P, 1*P, ..., 15*P}
table(Point) ->
    {Multiples, _} = lists:mapfoldl(
        fun(_, Acc) -> {Acc, add(Acc, Point)} end, infinity, lists:seq(0, 15)
    ),
    list_to_tuple(Multiples).

generator_table() ->
    case persistent_term:get(?MODULE, undefined) of
        undefined ->
            Table = table({?GX, ?GY, 1}),
            persistent_term:put(?MODULE, Table),
            Table;
        Table ->
            Table
    end.

double(infinity) ->
    infinity;
double({X, Y, Z}) ->
    YY = Y * Y rem ?P,
    S = 4 * X * YY rem ?P,
    M = 3 * X * X rem ?P,
    X3 = (M * M - 2 * S) rem ?P,
    {X3, (M * (S - X3) - 8 * YY * YY) rem ?P, 2 * Y * Z rem ?P}.

add(infinity, Point) ->
    Point;
add(Point, infinity) ->
    Point;
add({X1, Y1, Z1} = Point, {X2, Y2, Z2}) ->
    ZZ1 = Z1 * Z1 rem ?P,
    ZZ2 = Z2 * Z2 rem ?P,
    U1 = X1 * ZZ2 rem ?P,
    S1 = Y1 * Z2 * ZZ2 rem ?P,
    H = (X2 * ZZ1 - U1) rem ?P,
    R = (Y2 * Z1 * ZZ1 - S1) rem ?P,
    case {H, R} of
        {0, 0} ->
            double(Point);
        {0, _} ->
            infinity;
        _ ->
            HH = H * H rem ?P,
            HHH = H * HH rem ?P,
            V = U1 * HH rem ?P,
            X3 = (R * R - HHH - 2 * V) rem ?P,
            {X3, (R * (V - X3) - S1 * HHH) rem ?P, Z1 * Z2 * H rem ?P}
    end.

to_affine(infinity) ->
    infinity;
to_affine({X, Y, Z}) ->
    Inverse = pow(modulo(Z), ?P - 2),
    Square = Inverse * Inverse rem ?P,
    {modulo(X * Square), modulo(Y * Square * Inverse)}.

pow(Base, Exponent) ->
    binary:decode_unsigned(crypto:mod_pow(Base, Exponent, ?P)).

modulo(Value) ->
    case Value rem ?P of
        Rem when Rem < 0 -> Rem + ?P;
        Rem -> Rem
    end.
