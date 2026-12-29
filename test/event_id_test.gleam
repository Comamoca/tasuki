import gleam/int
import gleam/list
import gleam/string
import tasuki/crypto
import tasuki/nostr/event.{Event}

/// id の計算に使う文字列は、どのターゲットでも JSON.stringify と一致する。
pub fn serialize_for_id_escapes_like_json_stringify_test() {
  let control =
    int.range(from: 31, to: -1, with: [], run: list.prepend)
    |> list.filter_map(string.utf_codepoint)
    |> string.from_utf_codepoints
  let event =
    Event(
      id: "",
      pubkey: "ab",
      created_at: 1,
      kind: 1,
      tags: [["t", "\"\\/"], []],
      content: control <> "\u{7f}é😀\u{2028}\\u000B",
      sig: "",
    )
  assert event.serialize_for_id(event)
    == "[0,\"ab\",1,1,[[\"t\",\"\\\"\\\\/\"],[]],\""
    <> "\\u0000\\u0001\\u0002\\u0003\\u0004\\u0005\\u0006\\u0007\\b\\t\\n\\u000b\\f\\r\\u000e\\u000f"
    <> "\\u0010\\u0011\\u0012\\u0013\\u0014\\u0015\\u0016\\u0017\\u0018\\u0019\\u001a\\u001b\\u001c\\u001d\\u001e\\u001f"
    <> "\u{7f}é😀\u{2028}\\\\u000B\"]"
}

/// 値は JavaScript の JSON.stringify と SHA-256 で求めた。
pub fn compute_id_with_control_characters_test() {
  let event =
    Event(
      id: "",
      pubkey: string.repeat("a", 64),
      created_at: 1_700_000_000,
      kind: 1,
      tags: [],
      content: "a\u{b}b\u{1f}" <> int.to_string(1),
      sig: "",
    )
  assert crypto.compute_id(event)
    == "7a4b659a76fa2777b5bd45fe86370087aff87228ed26f5787b54aae01358e080"
}
