-module(tasuki_crypto_ffi).
-export([sha256_hex/1, schnorr_verify/3, schnorr_sign/2, schnorr_public_key/1]).

sha256_hex(Text) ->
    to_hex(crypto:hash(sha256, Text)).

schnorr_verify(Sig, Message, PublicKey) ->
    try {binary:decode_hex(Sig), binary:decode_hex(Message), binary:decode_hex(PublicKey)} of
        {SigBytes, MessageBytes, PublicKeyBytes} ->
            tasuki_schnorr:verify(SigBytes, MessageBytes, PublicKeyBytes)
    catch
        error:badarg -> false
    end.

%% 以下はテストとツール用。relay 本体では使わない。
schnorr_sign(Message, SecretKey) ->
    to_hex(tasuki_schnorr:sign(binary:decode_hex(Message), binary:decode_hex(SecretKey))).

schnorr_public_key(SecretKey) ->
    to_hex(tasuki_schnorr:public_key(binary:decode_hex(SecretKey))).

to_hex(Bytes) ->
    binary:encode_hex(Bytes, lowercase).
