//// Erlang では接続ごとのプロセスが同じ relay を同時に使う。

@target(erlang)
import gleam/erlang/process
@target(erlang)
import gleam/int
@target(erlang)
import gleam/list
@target(erlang)
import gleam/option.{Some}
@target(erlang)
import tasuki/crypto
@target(erlang)
import tasuki/hub
@target(erlang)
import tasuki/nostr/event.{Event}
@target(erlang)
import tasuki/nostr/filter.{Filter}
@target(erlang)
import tasuki/nostr/message
@target(erlang)
import tasuki/relay
@target(erlang)
import tasuki/repository/sqlite as sqlite_repository
@target(erlang)
import tasuki/sqlite
@target(erlang)
import tasuki/stats

@target(erlang)
const secret_key =
  "037ed39e07fec9741b4133e3560a5188a1b6eda007817e319c79a5f425530280"

@target(erlang)
/// すべての関数を別々のプロセスで実行し、終わるまで待つ。
fn run_all(jobs: List(fn() -> Nil)) -> Nil {
  let done = process.new_subject()
  list.each(jobs, fn(job) {
    process.spawn(fn() {
      job()
      process.send(done, Nil)
    })
  })
  use _ <- list.each(jobs)
  let assert Ok(Nil) = process.receive(done, 10_000)
}

@target(erlang)
pub fn events_from_many_processes_are_saved_test() {
  let assert Ok(connection) = sqlite_repository.open(":memory:")
  let r = relay.new(relay.default_config(), sqlite_repository.new(connection))
  one_to_fifty()
  |> list.map(fn(i) {
    fn() {
      let event =
        Event("", "", i, 1, [["t", "x"]], int.to_string(i), "")
        |> crypto.sign(secret_key)
      let assert [message.RelayOk(_, True, "")] =
        relay.handle(r, hub.new_connection_id(), message.ClientEvent(event))
      Nil
    }
  })
  |> run_all

  let assert Ok(events) =
    r.repository.query([Filter(..filter.empty(), tags: [#("t", ["x"])])])
  assert list.map(events, fn(e) { e.created_at })
    == list.reverse(one_to_fifty())
  let assert [#(_, "event_saved", 50)] = stats.take(r.stats)
}

@target(erlang)
pub fn other_processes_wait_for_a_transaction_test() {
  let assert Ok(connection) = sqlite.open(":memory:")
  let assert Ok(Nil) = sqlite.exec(connection, "CREATE TABLE t (n INTEGER)")
  let started = process.new_subject()
  let done = process.new_subject()
  process.spawn(fn() {
    let result =
      sqlite.transaction(connection, fn() {
        process.send(started, Nil)
        process.sleep(50)
        let _ = sqlite.run(connection, "INSERT INTO t VALUES (1)", [])
        Error(sqlite.SqliteError("rollback"))
      })
    process.send(done, result)
  })
  let assert Ok(Nil) = process.receive(started, 1000)
  // トランザクションの中で実行されると、ロールバックで消える。
  let assert Ok(1) = sqlite.run(connection, "INSERT INTO t VALUES (2)", [])
  let assert Ok(Error(_)) = process.receive(done, 1000)
  let assert Ok(1) = sqlite.run(connection, "DELETE FROM t WHERE n = 2", [])
  let assert Ok(0) = sqlite.run(connection, "DELETE FROM t", [])
}

@target(erlang)
pub fn crash_in_a_transaction_rolls_back_test() {
  let assert Ok(connection) = sqlite.open(":memory:")
  let assert Ok(Nil) = sqlite.exec(connection, "CREATE TABLE t (n INTEGER)")
  let pid =
    process.spawn_unlinked(fn() {
      let _ =
        sqlite.transaction(connection, fn() {
          let _ = sqlite.run(connection, "INSERT INTO t VALUES (1)", [])
          process.sleep(20)
          crash()
        })
      Nil
    })
  let monitor = process.monitor(pid)
  let assert Ok(_) =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive(1000)
  let assert Ok(0) = sqlite.run(connection, "DELETE FROM t", [])
}

@target(erlang)
@external(erlang, "erlang", "error")
fn raise(reason: String) -> a

@target(erlang)
fn crash() -> Result(Nil, sqlite.SqliteError) {
  raise("crash in a test")
}

@target(erlang)
pub fn integers_beyond_64_bits_are_an_error_test() {
  let assert Ok(connection) = sqlite_repository.open(":memory:")
  let repository = sqlite_repository.new(connection)
  let assert Error(_) =
    repository.query([
      Filter(..filter.empty(), since: Some(100_000_000_000_000_000_000_000)),
    ])
}

@target(erlang)
fn one_to_fifty() -> List(Int) {
  int.range(from: 50, to: 0, with: [], run: list.prepend)
}
