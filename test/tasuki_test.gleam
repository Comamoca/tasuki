import fake_socket
import gleam/json
import gleam/list
import gleam/option.{Some}
import gleam/string
import gleeunit
import hinoto/websocket
import tasuki/crypto
import tasuki/hub
import tasuki/nostr/event.{type Event, Event}
import tasuki/nostr/filter.{Filter}
import tasuki/nostr/message
import tasuki/relay
import tasuki/repository
import tasuki/repository/sqlite as sqlite_repository
import tasuki/stats

pub fn main() -> Nil {
  gleeunit.main()
}

const secret_key =
  "037ed39e07fec9741b4133e3560a5188a1b6eda007817e319c79a5f425530280"

const other_secret_key =
  "46c930bc7bb4db7f55da20798697421b98c4175a52c630294d75a84b9c126236"

fn note(created_at: Int, kind: Int, tags: List(List(String)), content: String) {
  Event(id: "", pubkey: "", created_at:, kind:, tags:, content:, sig: "")
  |> crypto.sign(secret_key)
}

fn new_repository() -> repository.EventRepository {
  let assert Ok(connection) = sqlite_repository.open(":memory:")
  sqlite_repository.new(connection)
}

// --- crypto -------------------------------------------------------------

pub fn signed_event_verifies_test() {
  let event = note(1_700_000_000, 1, [["e", "abc"]], "hello \"nostr\"\n")
  assert crypto.verify(event) == Ok(Nil)
}

pub fn tampered_content_is_rejected_test() {
  let event = note(1_700_000_000, 1, [], "hello")
  assert crypto.verify(Event(..event, content: "bye"))
    == Error(crypto.IdMismatch)
}

pub fn signature_from_other_key_is_rejected_test() {
  let event = note(1_700_000_000, 1, [], "hello")
  let forged =
    Event(..event, pubkey: crypto.public_key(other_secret_key))
    |> fn(e) { Event(..e, id: crypto.compute_id(e)) }
  assert crypto.verify(forged) == Error(crypto.BadSignature)
}

pub fn uppercase_hex_is_rejected_test() {
  let event = note(1_700_000_000, 1, [], "hello")
  assert crypto.verify(Event(..event, id: "AB" <> event.id))
    == Error(crypto.MalformedField("id"))
}

// --- message ------------------------------------------------------------

pub fn parse_req_test() {
  let assert Ok(message.ClientReq("sub", [f])) =
    message.parse(
      "[\"REQ\",\"sub\",{\"kinds\":[1],\"#e\":[\"x\"],\"#long\":[\"y\"],\"limit\":5}]",
    )
  assert f.kinds == Some([1])
  assert f.tags == [#("e", ["x"])]
  assert f.limit == Some(5)
}

pub fn parse_unknown_type_test() {
  assert message.parse("[\"AUTH\",\"x\"]") == Error(message.UnknownType("AUTH"))
}

pub fn parse_invalid_json_test() {
  assert message.parse("{}") == Error(message.InvalidJson)
}

pub fn encode_ok_test() {
  assert message.encode(message.RelayOk("abc", True, ""))
    == "[\"OK\",\"abc\",true,\"\"]"
}

// --- filter -------------------------------------------------------------

pub fn filter_matches_test() {
  let event = note(100, 1, [["p", "bob"]], "hi")
  let f = Filter(..filter.empty(), kinds: Some([1]), since: Some(50))
  assert filter.matches(f, event)
  assert !filter.matches(Filter(..f, until: Some(99)), event)
  assert filter.matches(Filter(..f, tags: [#("p", ["bob", "carol"])]), event)
  assert !filter.matches(Filter(..f, tags: [#("p", ["carol"])]), event)
  assert !filter.matches(Filter(..f, ids: Some([])), event)
}

// --- repository ---------------------------------------------------------

pub fn save_and_query_test() {
  let repo = new_repository()
  let a = note(100, 1, [["t", "gleam"]], "a")
  let b = note(200, 1, [], "b")
  let c = note(300, 7, [["t", "gleam"]], "c")
  list.each([a, b, c], fn(e) {
    let assert Ok(repository.Saved) = repo.save(e)
  })

  let assert Ok(all) = repo.query([filter.empty()])
  assert ids(all) == ids([c, b, a])

  let assert Ok(tagged) =
    repo.query([Filter(..filter.empty(), tags: [#("t", ["gleam"])])])
  assert ids(tagged) == ids([c, a])

  let assert Ok(limited) =
    repo.query([Filter(..filter.empty(), kinds: Some([1]), limit: Some(1))])
  assert ids(limited) == ids([b])

  let assert Ok(ranged) =
    repo.query([Filter(..filter.empty(), since: Some(150), until: Some(250))])
  assert ids(ranged) == ids([b])

  let assert Ok(merged) =
    repo.query([
      Filter(..filter.empty(), ids: Some([a.id])),
      Filter(..filter.empty(), ids: Some([a.id, c.id])),
    ])
  assert ids(merged) == ids([c, a])
}

pub fn duplicate_test() {
  let repo = new_repository()
  let a = note(100, 1, [], "a")
  let assert Ok(repository.Saved) = repo.save(a)
  let assert Ok(repository.Duplicate) = repo.save(a)
}

pub fn replaceable_keeps_newest_test() {
  let repo = new_repository()
  let old = note(100, 0, [], "old profile")
  let new = note(200, 0, [], "new profile")
  let assert Ok(repository.Saved) = repo.save(old)
  let assert Ok(repository.Saved) = repo.save(new)
  let assert Ok(repository.Superseded) = repo.save(note(150, 0, [], "stale"))
  let assert Ok(events) =
    repo.query([Filter(..filter.empty(), kinds: Some([0]))])
  assert ids(events) == ids([new])
}

pub fn addressable_is_keyed_by_d_tag_test() {
  let repo = new_repository()
  let x1 = note(100, 30_023, [["d", "x"]], "x v1")
  let y1 = note(100, 30_023, [["d", "y"]], "y v1")
  let x2 = note(200, 30_023, [["d", "x"]], "x v2")
  list.each([x1, y1, x2], fn(e) {
    let assert Ok(repository.Saved) = repo.save(e)
  })
  let assert Ok(events) =
    repo.query([Filter(..filter.empty(), kinds: Some([30_023]))])
  assert ids(events) == ids([x2, y1])
}

fn ids(events: List(Event)) -> List(String) {
  list.map(events, fn(e) { e.id })
}

// --- relay --------------------------------------------------------------

fn connect(r: relay.Relay) -> #(hub.ConnectionId, websocket.WebSocket) {
  let id = hub.new_connection_id()
  let socket = fake_socket.new()
  hub.register(r.hub, id, socket)
  #(id, socket)
}

fn event_text(e: Event) -> String {
  json.to_string(
    json.preprocessed_array([json.string("EVENT"), event.to_json(e)]),
  )
}

pub fn relay_event_then_req_test() {
  let r = relay.new(relay.default_config(), new_repository())
  let #(conn, _) = connect(r)
  let e = note(100, 1, [], "hello")

  let assert [message.RelayOk(id, True, "")] =
    relay.handle_text(r, conn, event_text(e))
  assert id == e.id

  let assert [message.RelayEvent("s", got), message.RelayEose("s")] =
    relay.handle_text(r, conn, "[\"REQ\",\"s\",{\"kinds\":[1]}]")
  assert got == e
}

pub fn relay_broadcasts_to_matching_subscriptions_test() {
  let r = relay.new(relay.default_config(), new_repository())
  let #(alice, _) = connect(r)
  let #(bob, bob_socket) = connect(r)
  let #(carol, carol_socket) = connect(r)
  let _ = relay.handle_text(r, bob, "[\"REQ\",\"notes\",{\"kinds\":[1]}]")
  let _ = relay.handle_text(r, carol, "[\"REQ\",\"profiles\",{\"kinds\":[0]}]")

  let e = note(100, 1, [], "hello")
  let _ = relay.handle_text(r, alice, event_text(e))
  assert fake_socket.sent(bob_socket)
    == [message.encode(message.RelayEvent("notes", e))]
  assert fake_socket.sent(carol_socket) == []

  // CLOSE の後は配信しない。
  let _ = relay.handle_text(r, bob, "[\"CLOSE\",\"notes\"]")
  let _ = relay.handle_text(r, alice, event_text(note(101, 1, [], "again")))
  assert list.length(fake_socket.sent(bob_socket)) == 1
}

pub fn relay_does_not_store_ephemeral_events_test() {
  let r = relay.new(relay.default_config(), new_repository())
  let #(conn, socket) = connect(r)
  let _ = relay.handle_text(r, conn, "[\"REQ\",\"s\",{\"kinds\":[20001]}]")
  let e = note(100, 20_001, [], "ephemeral")
  let assert [message.RelayOk(_, True, "")] =
    relay.handle_text(r, conn, event_text(e))
  assert fake_socket.sent(socket)
    == [message.encode(message.RelayEvent("s", e))]
  let assert [message.RelayEose("t")] =
    relay.handle_text(r, conn, "[\"REQ\",\"t\",{\"kinds\":[20001]}]")
}

pub fn relay_rejects_bad_signature_test() {
  let r = relay.new(relay.default_config(), new_repository())
  let e = note(100, 1, [], "hello")
  let bad = Event(..e, content: "tampered")
  let assert [message.RelayOk(_, False, "invalid: event id does not match")] =
    relay.handle(r, hub.new_connection_id(), message.ClientEvent(bad))
}

pub fn relay_limits_subscriptions_test() {
  let config = relay.Config(..relay.default_config(), max_subscriptions: 1)
  let r = relay.new(config, new_repository())
  let #(conn, _) = connect(r)
  let assert [message.RelayEose("a")] =
    relay.handle(r, conn, message.ClientReq("a", [filter.empty()]))
  // 同じ id の置き換えは数に含めない。
  let assert [message.RelayEose("a")] =
    relay.handle(r, conn, message.ClientReq("a", [filter.empty()]))
  let assert [message.RelayClosed("b", _)] =
    relay.handle(r, conn, message.ClientReq("b", [filter.empty()]))
}

// --- stats --------------------------------------------------------------

fn counts(entries: List(#(String, String, Int))) -> List(#(String, Int)) {
  entries
  |> list.map(fn(entry) { #(entry.1, entry.2) })
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
}

pub fn relay_counts_messages_test() {
  let r = relay.new(relay.default_config(), new_repository())
  let #(conn, _) = connect(r)
  let e = note(100, 1, [], "hello")
  let _ = relay.handle_text(r, conn, event_text(e))
  let _ = relay.handle_text(r, conn, event_text(e))
  let _ = relay.handle_text(r, conn, event_text(Event(..e, content: "x")))
  let _ = relay.handle_text(r, conn, "[\"REQ\",\"s\",{}]")
  let _ = relay.handle_text(r, conn, "[\"CLOSE\",\"s\"]")
  let _ = relay.handle_text(r, conn, "not json")

  assert counts(stats.take(r.stats))
    == [
      #("close", 1),
      #("event_duplicate", 1),
      #("event_rejected", 1),
      #("event_saved", 1),
      #("invalid_message", 1),
      #("req", 1),
    ]
  // take の後は空になる。
  assert stats.take(r.stats) == []
}

pub fn stats_flush_accumulates_in_sqlite_test() {
  let assert Ok(connection) = sqlite_repository.open(":memory:")
  let repo = sqlite_repository.new_stats(connection)
  let s = stats.new()

  stats.increment(s, stats.Req)
  stats.increment(s, stats.Req)
  stats.flush(s, repo)
  stats.increment(s, stats.Req)
  stats.increment(s, stats.HttpRequest)
  stats.flush(s, repo)

  let assert Ok(rows) = repo.daily()
  assert counts(rows) == [#("http_request", 1), #("req", 3)]
  // 書き出した後はメモリ上のカウンタが空になる。
  assert stats.take(s) == []
}
