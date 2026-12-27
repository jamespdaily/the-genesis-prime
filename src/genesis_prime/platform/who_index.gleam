//// The who index: the rule of the service that keeps one row for each character in the
//// world, and watches the connection that holds it. A connection tells it that its player
//// entered the world (`Enter`) or left it (`Exit`); the index tells the who table the change
//// (`Put`, `Remove`), and the table is what a /who request reads (genesis_prime/platform/who_table).
////
//// ```
//// Enter(row)         ─▶ [Unwatch(old)] [Watch(new)] Put(row)   (Watch only for a new connection)
//// Exit(id, conn)     ─▶ Unwatch(w) Remove(id)                  (only if the row is conn's)
//// WatchEnded(w)      ─▶ Remove(id)                             (only if w is a held row's watch)
//// Started            ─▶ Watch each held row, start the wait    (the rows a restart took back)
//// the wait ends      ─▶ Unwatch(w) Remove(id)                  (each held row no Enter told)
//// ```
////
//// The rows are the index's state and the table's content both: the table is written only from
//// here, so a restart of the index reads the table's rows back as `new`'s `held` and watches
//// them again at `Started`; a held row whose connection is gone ends the watch at once and is
//// removed. This is the rule of a service that makes no ask
//// (genesis_prime/platform/service/shell); an input its shell never gives is a bug and ends the
//// process.
////
//// A tell can be lost: the index ended with it unread, or no index ran. A lost `Enter` is healed
//// by the next one, within `resend_ms` (genesis_prime/character/who_list). A lost `Exit` is
//// followed by no `Enter`, so the row is dropped two periods after the index starts again.

import genesis_prime/platform/step/step.{
  type ConnectionId, type QuietServiceInput, type QuietServiceRule,
  type QuietServiceStep, type WatchId, Connection, Effects, OwnEffect, Rule,
  Send, StartServiceTimer, Stop, Stopping, TimerId, Unwatch, Watch, WatchEnded,
  WatchId, WhoTable,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list

const rule_name = "genesis_prime/platform/who_index"

/// A connection tells its listed player's row again at least this often, in milliseconds.
/// Guess: it bounds how long a lost tell leaves the list wrong, and the client says nothing of
/// it.
pub const resend_ms = 60_000

/// The one timer of the index: the wait for the rows it held at `Started` to be told again.
const wait_timer = TimerId(1)

/// How long a row the table held waits for its `Enter` before it is dropped, in milliseconds:
/// two resend periods, so that a player still in the world has been told again. A live player
/// whose resend was paused may drop off then, and is back at the next resend.
fn wait_ms() -> Int {
  2 * resend_ms
}

/// Whom a row is kept from: everyone while the player is invisible, else the characters the
/// player ignores, held as a map so the table's select can test one by its key.
pub type Hides {
  Hides(invisible: Bool, ignored: Dict(Int, Nil))
}

/// A row kept from no one.
pub fn hides_nobody() -> Hides {
  Hides(invisible: False, ignored: dict.new())
}

/// Whether what the character `character_id` hides by keeps it from the character `asker`: never
/// from itself. The who table's `select` tests the same rule in its match specification.
pub fn hidden_from(
  asker asker: Int,
  character_id character_id: Int,
  hides hides: Hides,
) -> Bool {
  character_id != asker
  && { hides.invisible || dict.has_key(hides.ignored, asker) }
}

/// One row of the who list: the character, the connection whose player it is, what the list
/// shows of the player, whom it is kept from, which no reader is sent, and the number of the
/// character's account, by which the table finds the row too. The index never reads
/// `player`, which the server fixes to the who rule's `WhoPlayer`
/// (genesis_prime/shared/chat/who): a platform module may not import a shared one.
pub type WhoRow(player) {
  WhoRow(
    character_id: Int,
    connection: ConnectionId,
    player: player,
    hides: Hides,
    account_id: Int,
  )
}

/// What a connection tells the index.
pub type Message(player) {
  /// The connection's player entered the world: its row is the player's, replacing any row
  /// the character already had.
  Enter(row: WhoRow(player))
  /// The connection's player left the world; the row goes only if that connection holds it.
  Exit(character_id: Int, connection: ConnectionId)
}

/// What the index tells the who table.
pub type Outgoing(player) {
  /// Keep the row, replacing the character's.
  Put(row: WhoRow(player))
  /// Drop the character's row.
  Remove(character_id: Int)
}

/// A row and the watch of its connection. A row the table held at the start is not `told`
/// until an `Enter` tells it to this index.
type Held(player) {
  Held(row: WhoRow(player), watch: WatchId, told: Bool)
}

/// A test of one numeric field of a row's player, which the table's select keeps rows by
/// (genesis_prime/platform/who_table `select`). `field` is the field's place in the player's
/// record, counted from 1 with the record's name in the first place.
pub type Condition {
  AtLeast(field: Int, value: Int)
  Below(field: Int, value: Int)
  OneOf(field: Int, values: List(Int))
}

/// The rows held by character id, the character each open watch belongs to, the number the
/// next watch gets, and whether the wait for the held rows runs.
pub opaque type State(player) {
  State(
    rows: Dict(Int, Held(player)),
    watches: Dict(WatchId, Int),
    next_watch: Int,
    waiting: Bool,
  )
}

/// The rule, made from the rows the who table held when the index started.
pub fn rule(
  held held: List(WhoRow(player)),
) -> QuietServiceRule(
  List(WhoRow(player)),
  State(player),
  Message(player),
  Outgoing(player),
) {
  Rule(name: rule_name, settings: held, new:, step:)
}

/// The state that holds `held`, a watch of each row's connection assigned in rising character id.
pub fn new(held held: List(WhoRow(player))) -> State(player) {
  let ordered =
    list.sort(held, by: fn(a, b) { int.compare(a.character_id, b.character_id) })
  list.index_fold(
    ordered,
    State(rows: dict.new(), watches: dict.new(), next_watch: 1, waiting: False),
    fn(state, row, index) {
      let watch = WatchId(index + 1)
      State(
        ..state,
        rows: dict.insert(
          state.rows,
          row.character_id,
          Held(row:, watch:, told: False),
        ),
        watches: dict.insert(state.watches, watch, row.character_id),
        next_watch: index + 2,
      )
    },
  )
}

/// One input in, the new state and what the shell must do out. `Started` watches the rows the
/// state holds and starts their wait; `Stopping` stops. An input the shell never gives is a bug,
/// and ends the process.
pub fn step(
  state state: State(player),
  input input: QuietServiceInput(Message(player)),
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  case input.event {
    step.OwnEvent(step.Told(message: Enter(row:))) -> enter(state:, row:)
    step.OwnEvent(step.Told(message: Exit(character_id:, connection:))) ->
      exit(state:, character_id:, connection:)
    step.OwnEvent(step.Started) -> started(state)
    step.OwnEvent(step.ServiceTimerFired(timer:))
      if timer == wait_timer && state.waiting
    -> wait_over(state)
    WatchEnded(watch:, ..) -> watch_ended(state:, watch:)
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(step.Asked(..))
    | step.OwnEvent(step.ServiceTimerFired(..))
    | step.OwnEvent(step.CreatureNotStarted(..))
    | step.OwnEvent(step.UnitStarted(..))
    | step.OwnEvent(step.UnitNotStarted(..))
    | step.OwnEvent(step.ServiceAnswered(..)) ->
      panic as "the who index's shell never gives this input: the index is only told, asks no one, starts no creature or unit, and its one timer is the wait for the rows it held at its start"
  }
}

fn put(
  row: WhoRow(player),
) -> step.Effect(step.ServiceEffect(Outgoing(player))) {
  OwnEffect(Send(to: WhoTable, message: Put(row:)))
}

fn remove(
  character_id: Int,
) -> step.Effect(step.ServiceEffect(Outgoing(player))) {
  OwnEffect(Send(to: WhoTable, message: Remove(character_id:)))
}

/// Watches the connection of each held row and, with one or more of them, starts the wait for
/// their `Enter`.
fn started(
  state: State(player),
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  case in_watch_order(state) {
    [] -> #(state, Effects([]))
    held -> {
      let watches =
        list.map(held, fn(held) {
          Watch(watch: held.watch, target: Connection(held.row.connection))
        })
      let wait =
        OwnEffect(StartServiceTimer(timer: wait_timer, after_ms: wait_ms()))
      #(State(..state, waiting: True), Effects(list.append(watches, [wait])))
    }
  }
}

/// The wait is over: each row no `Enter` told goes, in watch order.
fn wait_over(
  state: State(player),
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  let #(state, dropped) =
    in_watch_order(state)
    |> list.filter(fn(held) { !held.told })
    |> list.map_fold(
      from: State(..state, waiting: False),
      with: fn(state, held) {
        unlist(state:, character_id: held.row.character_id, watch: held.watch)
      },
    )
  #(state, Effects(list.flatten(dropped)))
}

/// The held rows in the order their watches were assigned.
fn in_watch_order(state: State(player)) -> List(Held(player)) {
  state.rows
  |> dict.values
  |> list.sort(by: fn(a, b) {
    int.compare(watch_number(a.watch), watch_number(b.watch))
  })
}

/// The state without the character's row and its watch, and what the shell and the table are
/// told of it.
fn unlist(
  state state: State(player),
  character_id character_id: Int,
  watch watch: WatchId,
) -> #(State(player), List(step.Effect(step.ServiceEffect(Outgoing(player))))) {
  #(
    State(
      ..state,
      rows: dict.delete(state.rows, character_id),
      watches: dict.delete(state.watches, watch),
    ),
    [Unwatch(watch:), remove(character_id)],
  )
}

fn watch_number(watch: WatchId) -> Int {
  let WatchId(number) = watch
  number
}

fn enter(
  state state: State(player),
  row row: WhoRow(player),
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  let #(state, watch, watching) = case dict.get(state.rows, row.character_id) {
    // The same connection again: its watch stays, only the row is replaced.
    Ok(Held(row: old, watch:, ..)) if old.connection == row.connection -> #(
      state,
      watch,
      [],
    )
    held -> {
      // Another connection takes the character: the old watch goes before the new one starts,
      // so an end of the old connection cannot remove the new row.
      let #(state, unwatched) = case held {
        Ok(Held(watch: old_watch, ..)) -> #(
          State(..state, watches: dict.delete(state.watches, old_watch)),
          [Unwatch(watch: old_watch)],
        )
        Error(Nil) -> #(state, [])
      }
      let #(state, watch) = open_watch(state:, character_id: row.character_id)
      #(
        state,
        watch,
        list.append(unwatched, [
          Watch(watch:, target: Connection(row.connection)),
        ]),
      )
    }
  }
  #(
    State(
      ..state,
      rows: dict.insert(
        state.rows,
        row.character_id,
        Held(row:, watch:, told: True),
      ),
    ),
    Effects(list.append(watching, [put(row)])),
  )
}

/// A new watch for the character's row.
fn open_watch(
  state state: State(player),
  character_id character_id: Int,
) -> #(State(player), WatchId) {
  let watch = WatchId(state.next_watch)
  #(
    State(
      ..state,
      watches: dict.insert(state.watches, watch, character_id),
      next_watch: state.next_watch + 1,
    ),
    watch,
  )
}

fn exit(
  state state: State(player),
  character_id character_id: Int,
  connection connection: ConnectionId,
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  case dict.get(state.rows, character_id) {
    Ok(Held(row:, watch:, ..)) if row.connection == connection -> {
      let #(state, dropped) = unlist(state:, character_id:, watch:)
      #(state, Effects(dropped))
    }
    // A newer login's row, or no row: nothing of this connection's is held.
    _ -> #(state, Effects([]))
  }
}

fn watch_ended(
  state state: State(player),
  watch watch: WatchId,
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  case dict.get(state.watches, watch) {
    Ok(character_id) -> #(
      State(
        ..state,
        rows: dict.delete(state.rows, character_id),
        watches: dict.delete(state.watches, watch),
      ),
      Effects([remove(character_id)]),
    )
    Error(Nil) -> #(state, Effects([]))
  }
}
