//// event の id と署名の検証 (NIP-01、BIP-340)。

import gleam/bool
import gleam/string
import tasuki/nostr/event.{type Event}

pub type VerifyError {
  /// id、pubkey、sig が小文字 16 進の決まった長さではない。
  MalformedField(String)
  /// 再計算した id が一致しない。
  IdMismatch
  /// 署名が正しくない。
  BadSignature
}

pub fn verify(event: Event) -> Result(Nil, VerifyError) {
  use <- bool.guard(!is_hex(event.id, 64), Error(MalformedField("id")))
  use <- bool.guard(!is_hex(event.pubkey, 64), Error(MalformedField("pubkey")))
  use <- bool.guard(!is_hex(event.sig, 128), Error(MalformedField("sig")))
  use <- bool.guard(compute_id(event) != event.id, Error(IdMismatch))
  case schnorr_verify(event.sig, event.id, event.pubkey) {
    True -> Ok(Nil)
    False -> Error(BadSignature)
  }
}

pub fn compute_id(event: Event) -> String {
  sha256_hex(event.serialize_for_id(event))
}

pub fn describe(error: VerifyError) -> String {
  case error {
    MalformedField(field) -> "invalid: malformed " <> field
    IdMismatch -> "invalid: event id does not match"
    BadSignature -> "invalid: bad signature"
  }
}

/// 秘密鍵で event に id と署名を付ける。テストとツール用。
pub fn sign(event: Event, secret_key: String) -> Event {
  let event = event.Event(..event, pubkey: public_key(secret_key))
  let id = compute_id(event)
  event.Event(..event, id:, sig: schnorr_sign(id, secret_key))
}

fn is_hex(value: String, length: Int) -> Bool {
  string.length(value) == length
  && string.to_graphemes(value)
  |> all_hex
}

fn all_hex(chars: List(String)) -> Bool {
  case chars {
    [] -> True
    [c, ..rest] ->
      case c {
        "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" ->
          all_hex(rest)
        "a" | "b" | "c" | "d" | "e" | "f" -> all_hex(rest)
        _ -> False
      }
  }
}

@external(erlang, "tasuki_crypto_ffi", "sha256_hex")
@external(javascript, "./crypto_ffi.mjs", "sha256Hex")
fn sha256_hex(text: String) -> String

@external(erlang, "tasuki_crypto_ffi", "schnorr_verify")
@external(javascript, "./crypto_ffi.mjs", "schnorrVerify")
@internal
pub fn schnorr_verify(sig: String, message: String, pubkey: String) -> Bool

@external(erlang, "tasuki_crypto_ffi", "schnorr_sign")
@external(javascript, "./crypto_ffi.mjs", "schnorrSign")
fn schnorr_sign(message: String, secret_key: String) -> String

@external(erlang, "tasuki_crypto_ffi", "schnorr_public_key")
@external(javascript, "./crypto_ffi.mjs", "schnorrPublicKey")
pub fn public_key(secret_key: String) -> String
