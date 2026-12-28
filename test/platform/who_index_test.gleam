//// The who index's rule, pure. Expected values come from the rule's own contract in the doc
//// comment of `genesis_prime/platform/who_index`: a row is held for each character and
//// watched through the connection that holds it; the newest `Enter` of a character owns its
//// row, so the end or the `Exit` of an older connection changes nothing; every change of a row
//// is told to the who table once, by `Put` or `Remove`; and a restart's `Started` watches
//// the rows it took back. A connection is named by its `ConnectionId` and a watch by its
//// `WatchId`; the effects name both. The watch ids a rule picks are 1, 2, ... in the order
//// it opens watches, as the sessions rule's are (`account_session_test`). A held row no `Enter`
//// tells in two resend periods of 60 seconds after `Started` is removed: the one timer the rule
//// starts.

import genesis_prime/platform/step/step.{
  AskId, Asked, CallerId, Connection, ConnectionId, CreatureNotStarted, Effects,
  OwnEffect, OwnEvent, Send, ServiceAnswered, ServiceTimerFired,
  StartServiceTimer, Started, TimerId, Unwatch, Watch, WatchEnded, WatchId,
  WhoTable,
}
import genesis_prime/platform/who_index.{
  type Message, type Outgoing, type State, type WhoRow, Enter, Exit, Put, Remove,
  WhoRow,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/string
import qcheck
import root/ask_support
import support/connection_rule_support as support
import tools/owned_test

const first = ConnectionId(1)

const second = ConnectionId(2)

const third = ConnectionId(3)

/// The row of character `character` held by `connection`, shown as `name`.
fn row(
  character character: Int,
  connection connection: step.ConnectionId,
  name name: String,
) -> WhoRow(String) {
  WhoRow(
    character_id: character,
    connection:,
    player: name,
    hides: who_index.hides_nobody(),
    account_id: 1000 + character,
  )
}

fn told(
  state state: State(String),
  message message: Message(String),
) -> #(State(String), step.QuietServiceStep(Outgoing(String))) {
  who_index.step(state, support.input(OwnEvent(step.Told(message:))))
}

fn ended(
  state state: State(String),
  watch watch: Int,
) -> #(State(String), step.QuietServiceStep(Outgoing(String))) {
  who_index.step(
    state,
    support.input(WatchEnded(watch: WatchId(watch), end: step.Crashed)),
  )
}

fn started(
  state state: State(String),
) -> #(State(String), step.QuietServiceStep(Outgoing(String))) {
  who_index.step(state, support.input(OwnEvent(Started)))
}

/// The timer of the wait for the held rows fires.
fn waited(
  state state: State(String),
) -> #(State(String), step.QuietServiceStep(Outgoing(String))) {
  who_index.step(
    state,
    support.input(OwnEvent(ServiceTimerFired(timer: TimerId(1)))),
  )
}

fn put(
  row row: WhoRow(String),
) -> step.Effect(step.ServiceEffect(Outgoing(String))) {
  OwnEffect(Send(to: WhoTable, message: Put(row:)))
}

fn remove(
  character character: Int,
) -> step.Effect(step.ServiceEffect(Outgoing(String))) {
  OwnEffect(Send(to: WhoTable, message: Remove(character_id: character)))
}

pub fn enter_puts_the_row_and_watches_its_connection_test() -> Nil {
  use <- owned_test.run(5000)
  let anna = row(character: 7, connection: first, name: "Anna")
  let #(_, entered) = told(state: who_index.new([]), message: Enter(anna))
  assert entered
    == Effects([Watch(watch: WatchId(1), target: Connection(first)), put(anna)])
    as "a first login of the character is watched under a new watch, then put"
}

pub fn enter_replaces_the_row_and_the_watch_only_for_another_connection_test() -> Nil {
  use <- owned_test.run(5000)
  let anna = row(character: 7, connection: first, name: "Anna")
  let #(state, _) = told(state: who_index.new([]), message: Enter(anna))
  // The same connection enters again, with another level shown: the row is replaced,
  // and the watch, which is of the connection, stays.
  let leveled = row(character: 7, connection: first, name: "Anna 2")
  let #(state, again) = told(state:, message: Enter(leveled))
  assert again == Effects([put(leveled)])
    as "the same connection keeps its watch and puts the new row"
  // Another connection takes the character over: the old watch goes first, so its end
  // cannot remove the new row, then the new connection is watched, then the row is put.
  let taken = row(character: 7, connection: second, name: "Anna")
  let #(_, over) = told(state:, message: Enter(taken))
  assert over
    == Effects([
      Unwatch(watch: WatchId(1)),
      Watch(watch: WatchId(2), target: Connection(second)),
      put(taken),
    ])
    as "another connection's login unwatches the old connection and watches the new"
}

pub fn an_old_connections_watch_end_keeps_a_newer_logins_row_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    told(
      state: who_index.new([]),
      message: Enter(row(character: 7, connection: first, name: "Anna")),
    )
  let #(state, _) =
    told(
      state:,
      message: Enter(row(character: 7, connection: second, name: "Anna")),
    )
  // The end of watch 1 can still arrive after `Unwatch`: it was sent before the shell
  // cancelled it. It is the old connection's, so the row of the newer login stays.
  let #(state, old_end) = ended(state:, watch: 1)
  assert old_end == Effects([])
    as "the old connection's watch holds no row any more"
  let #(_, new_end) = ended(state:, watch: 2)
  assert new_end == Effects([remove(character: 7)])
    as "the new connection's end removes its row"
}

pub fn a_watch_end_removes_the_row_it_watches_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    told(
      state: who_index.new([]),
      message: Enter(row(character: 7, connection: first, name: "Anna")),
    )
  let #(state, _) =
    told(
      state:,
      message: Enter(row(character: 8, connection: second, name: "Ben")),
    )
  let #(state, removed) = ended(state:, watch: 1)
  assert removed == Effects([remove(character: 7)])
    as "the character whose connection ended goes, and no other"
  let #(_, second_end) = ended(state:, watch: 1)
  assert second_end == Effects([])
    as "the end of a watch is taken once: the row is already gone"
}

pub fn exit_by_the_rows_connection_removes_the_row_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    told(
      state: who_index.new([]),
      message: Enter(row(character: 7, connection: first, name: "Anna")),
    )
  let #(state, left) =
    told(state:, message: Exit(character_id: 7, connection: first))
  assert left == Effects([Unwatch(watch: WatchId(1)), remove(character: 7)])
    as "the row goes and its connection is no longer watched"
  let #(_, late_end) = ended(state:, watch: 1)
  assert late_end == Effects([])
    as "an end of the watch that was already waiting changes nothing"
}

pub fn exit_by_an_old_connection_keeps_the_row_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    told(
      state: who_index.new([]),
      message: Enter(row(character: 7, connection: first, name: "Anna")),
    )
  let #(state, _) =
    told(
      state:,
      message: Enter(row(character: 7, connection: second, name: "Anna")),
    )
  let #(state, old_exit) =
    told(state:, message: Exit(character_id: 7, connection: first))
  assert old_exit == Effects([])
    as "the exit of the connection a newer login replaced changes nothing"
  let #(state, unknown) =
    told(state:, message: Exit(character_id: 99, connection: first))
  assert unknown == Effects([])
    as "a character with no row has nothing to remove"
  let #(_, current) =
    told(state:, message: Exit(character_id: 7, connection: second))
  assert current == Effects([Unwatch(watch: WatchId(2)), remove(character: 7)])
    as "the newer connection's exit removes the row"
}

pub fn a_watch_end_nobody_holds_does_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let before =
    who_index.new([row(character: 7, connection: first, name: "Anna")])
  let #(state, unknown) = ended(state: before, watch: 5)
  assert unknown == Effects([]) as "no watch 5 was opened"
  assert state == before as "the state is not changed"
}

pub fn started_watches_every_held_row_test() -> Nil {
  use <- owned_test.run(5000)
  // The table gave the rows in no order; watch ids are assigned in rising character id.
  let state =
    who_index.new([
      row(character: 9, connection: third, name: "Cleo"),
      row(character: 7, connection: first, name: "Anna"),
      row(character: 8, connection: second, name: "Ben"),
    ])
  let #(state, started) = started(state:)
  assert started
    == Effects([
      Watch(watch: WatchId(1), target: Connection(first)),
      Watch(watch: WatchId(2), target: Connection(second)),
      Watch(watch: WatchId(3), target: Connection(third)),
      OwnEffect(StartServiceTimer(timer: TimerId(1), after_ms: 120_000)),
    ])
    as "each held row is watched and none is put, and one wait of two resend periods starts"
  let #(_, entered) =
    told(
      state:,
      message: Enter(row(
        character: 10,
        connection: ConnectionId(4),
        name: "Dan",
      )),
    )
  assert entered
    == Effects([
      Watch(watch: WatchId(4), target: Connection(ConnectionId(4))),
      put(row(character: 10, connection: ConnectionId(4), name: "Dan")),
    ])
    as "a new watch follows the held rows' ids"
}

pub fn a_held_row_whose_connection_is_gone_is_removed_at_once_test() -> Nil {
  use <- owned_test.run(5000)
  // A watch of a process that is not running ends at once (`WatchEnded`), so a row the
  // table held for a connection that ended while the index was down is removed in the
  // first inputs after `Started`.
  let state =
    who_index.new([
      row(character: 7, connection: first, name: "Anna"),
      row(character: 8, connection: second, name: "Ben"),
    ])
  let #(state, _) = started(state:)
  let #(state, removed) = ended(state:, watch: 1)
  assert removed == Effects([remove(character: 7)])
    as "the held row of the gone connection is removed"
  let #(_, kept) =
    told(state:, message: Exit(character_id: 8, connection: second))
  assert kept == Effects([Unwatch(watch: WatchId(2)), remove(character: 8)])
    as "the other held row is still held, with its watch"
}

pub fn started_with_no_held_row_starts_no_wait_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, nothing) = started(state: who_index.new([]))
  assert nothing == Effects([]) as "no row waits for an Enter"
}

pub fn a_held_row_nobody_tells_again_is_removed_when_the_wait_ends_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    who_index.new([
      row(character: 8, connection: second, name: "Ben"),
      row(character: 7, connection: first, name: "Anna"),
    ])
  let #(state, _) = started(state:)
  let #(state, over) = waited(state:)
  assert over
    == Effects([
      Unwatch(watch: WatchId(1)),
      remove(character: 7),
      Unwatch(watch: WatchId(2)),
      remove(character: 8),
    ])
    as "each row no Enter told is unwatched and removed, in watch order"
  let #(_, late_end) = ended(state:, watch: 1)
  assert late_end == Effects([]) as "the removed row is not held"
}

pub fn only_the_held_rows_nobody_told_are_removed_when_the_wait_ends_test() -> Nil {
  use <- owned_test.run(5000)
  let fourth = ConnectionId(4)
  let state =
    who_index.new([
      row(character: 7, connection: first, name: "Anna"),
      row(character: 8, connection: second, name: "Ben"),
      row(character: 9, connection: third, name: "Cleo"),
      row(character: 10, connection: fourth, name: "Dan"),
      row(character: 11, connection: fourth, name: "Eve"),
    ])
  let #(state, _) = started(state:)
  // Anna is told by her connection, Ben by another one, Cleo leaves and Dan's watch ends.
  let #(state, _) =
    told(
      state:,
      message: Enter(row(character: 7, connection: first, name: "Anna")),
    )
  let #(state, _) =
    told(
      state:,
      message: Enter(row(character: 8, connection: third, name: "Ben")),
    )
  let #(state, _) =
    told(state:, message: Exit(character_id: 9, connection: third))
  let #(state, _) = ended(state:, watch: 4)
  let #(state, over) = waited(state:)
  assert over == Effects([Unwatch(watch: WatchId(5)), remove(character: 11)])
    as "a row told, left or ended before the wait ends is not the wait's to remove"
  let #(_, kept) =
    told(state:, message: Exit(character_id: 7, connection: first))
  assert kept == Effects([Unwatch(watch: WatchId(1)), remove(character: 7)])
    as "a row told again stays"
}

/// One thing that happens to the index in the property: a connection tells it, or a
/// connection ends.
type Op {
  Entered(character: Int, connection: Int)
  Left(character: Int, connection: Int)
  ConnectionEnded(connection: Int)
}

fn op_of(drawn: #(Int, Int, Int)) -> Op {
  let #(kind, character, connection) = drawn
  case kind {
    0 -> Entered(character:, connection:)
    1 -> Left(character:, connection:)
    _ -> ConnectionEnded(connection:)
  }
}

/// What the shell and the table make of one step's effects: the watches the shell has open,
/// each on a connection, and the rows the table holds, by character.
type World {
  World(watches: Dict(Int, Int), table: Dict(Int, #(Int, String)))
}

fn carry_out(
  world: World,
  effects: List(step.Effect(step.ServiceEffect(Outgoing(String)))),
) -> World {
  list.fold(effects, world, fn(world, effect) {
    case effect {
      Watch(watch: WatchId(id), target: Connection(ConnectionId(connection))) ->
        World(..world, watches: dict.insert(world.watches, id, connection))
      Unwatch(watch: WatchId(id)) ->
        World(..world, watches: dict.delete(world.watches, id))
      OwnEffect(Send(message: Put(row:), ..)) -> {
        let ConnectionId(connection) = row.connection
        World(
          ..world,
          table: dict.insert(world.table, row.character_id, #(
            connection,
            row.player,
          )),
        )
      }
      OwnEffect(Send(message: Remove(character_id:), ..)) ->
        World(..world, table: dict.delete(world.table, character_id))
      _ -> world
    }
  })
}

fn effects_of(
  taken: #(State(String), step.QuietServiceStep(Outgoing(String))),
) -> #(State(String), List(step.Effect(step.ServiceEffect(Outgoing(String))))) {
  let #(state, step) = taken
  let assert Effects(effects) = step
    as "a rule that makes no ask ends each step in effects"
  #(state, effects)
}

/// The rows the sentence of the contract gives: the newest `Enter` of a character holds its
/// row until that connection exits or ends.
fn model_after(
  model: Dict(Int, #(Int, String)),
  op: Op,
) -> Dict(Int, #(Int, String)) {
  case op {
    Entered(character:, connection:) ->
      dict.insert(model, character, #(connection, "p"))
    Left(character:, connection:) ->
      case dict.get(model, character) {
        Ok(#(held_by, _)) if held_by == connection ->
          dict.delete(model, character)
        _ -> model
      }
    ConnectionEnded(connection:) ->
      dict.filter(model, fn(_, held) { held.0 != connection })
  }
}

/// Everything the property tracks: the rule's state, what the shell and the table made of the
/// effects so far, and the rows the contract's sentence gives.
type Run {
  Run(
    state: State(String),
    world: World,
    model: Dict(Int, #(Int, String)),
    agrees: Bool,
  )
}

/// The inputs one op gives the rule: a tell, or the end of each watch open on the connection,
/// in watch order, as the shell gives them.
fn run_op(run: Run, op: Op) -> Run {
  let #(state, effects) = case op {
    Entered(character:, connection:) ->
      effects_of(told(
        state: run.state,
        message: Enter(row(
          character:,
          connection: ConnectionId(connection),
          name: "p",
        )),
      ))
    Left(character:, connection:) ->
      effects_of(told(
        state: run.state,
        message: Exit(
          character_id: character,
          connection: ConnectionId(connection),
        ),
      ))
    ConnectionEnded(connection:) ->
      dict.to_list(run.world.watches)
      |> list.filter(fn(watch) { watch.1 == connection })
      |> list.map(fn(watch) { watch.0 })
      |> list.sort(by: int.compare)
      |> list.fold(#(run.state, []), fn(so_far, id) {
        let #(state, effects) = so_far
        let #(state, more) = effects_of(ended(state:, watch: id))
        #(state, list.append(effects, more))
      })
  }
  // The ended connection's watches are over, whatever the rule does about them.
  let world = case op {
    ConnectionEnded(connection:) ->
      World(
        ..run.world,
        watches: dict.filter(run.world.watches, fn(_, on) { on != connection }),
      )
    _ -> run.world
  }
  let world = carry_out(world, effects)
  let model = model_after(run.model, op)
  Run(
    state:,
    world:,
    model:,
    agrees: run.agrees
      && world.table == model
      && dict.size(world.watches) == dict.size(world.table),
  )
}

pub fn the_rows_follow_the_model_test() -> Nil {
  use <- owned_test.run(10_000)
  qcheck.given(
    qcheck.list_from(qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 2),
      qcheck.bounded_int(from: 1, to: 3),
      qcheck.bounded_int(from: 1, to: 4),
    )),
    fn(drawn) {
      let run =
        list.fold(
          list.map(drawn, op_of),
          Run(
            state: who_index.new([]),
            world: World(watches: dict.new(), table: dict.new()),
            model: dict.new(),
            agrees: True,
          ),
          run_op,
        )
      assert run.agrees
        as "after every input the table holds the rows of the newest logins still connected, and each is watched once"
    },
  )
}

pub fn an_input_the_shell_never_gives_ends_the_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  // The index asks no one, starts no creature and no unit, no one asks it, and its one
  // timer is the wait for the rows it held at `Started`: each of these inputs is a bug in
  // the shell, and ends the process.
  let empty = who_index.new([])
  let #(waiting, _) =
    started(
      state: who_index.new([row(character: 7, connection: first, name: "Anna")]),
    )
  let #(over, _) = waited(state: waiting)
  let never = [
    #(
      empty,
      OwnEvent(Asked(
        caller: CallerId(1),
        message: Exit(character_id: 7, connection: first),
      )),
    ),
    // A timer with no held row, another timer than the wait's, and the wait's a second time.
    #(empty, OwnEvent(ServiceTimerFired(timer: TimerId(1)))),
    #(waiting, OwnEvent(ServiceTimerFired(timer: TimerId(2)))),
    #(over, OwnEvent(ServiceTimerFired(timer: TimerId(1)))),
    #(empty, OwnEvent(CreatureNotStarted(watch: WatchId(1), reason: "none"))),
    #(empty, OwnEvent(step.UnitStarted(watch: WatchId(1)))),
    #(empty, OwnEvent(step.UnitNotStarted(watch: WatchId(1), reason: "none"))),
    #(empty, OwnEvent(ServiceAnswered(ask: AskId(1), outcome: step.NotRunning))),
  ]
  list.each(never, fn(given) {
    let #(state, event) = given
    let ended =
      ask_support.ended_running(fn() {
        let _stepped = who_index.step(state, support.input(event))
        Nil
      })
    let message = ask_support.panic_message(ask_support.raised(ended))
    assert string.contains(message, "never gives")
      as "the rule ends with the reason: its shell never gives this input"
  })
}
