//// The presence lookup a character's 0x0597 ends in, through the server's directory: the who
//// table's row as the asker is shown it, then the registry's group of the name. The connection
//// rule makes the request, so that the asker and the character asked about are its own.
//// Expected values come from `opcode.0x597`, `opcode.0x599` and the step's decision: a player
//// that ignores the asker, or is invisible, reads as offline; a missing row is offline only from
//// a table at least two resend periods old, as for a friend.

import genesis_prime/character/character_name
import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/socket/exchange.{
  AskGame, AskStore, FromGame, FromStore,
} as _
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/deadline
import genesis_prime/platform/step/step.{type ConnectionStep, ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_index.{type Hides, Hides, Put, WhoRow}
import genesis_prime/platform/who_table.{type Command, LookedUp, TableGone}
import genesis_prime/root/server
import genesis_prime/shared/chat/who.{type WhoPlayer}
import genesis_prime/unit/exchange.{
  type Request, AskFriends, AskPresence, FromFriends, FromPresence, ReadAs,
}
import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Name}
import gleam/list
import gleam/option.{Some}
import pog
import root/ask_support
import support/already_there
import support/character_info_support as info_support
import support/driven_time
import support/event_wait
import support/friendship_support
import support/game_connection_support as support
import support/login_support
import support/who_support
import tools/owned_test

/// The character the tests' connection plays.
const asker = 42

const rival = 44

const ignored = 45

const friend = 43

const shown = 46

@external(erlang, "genesis_prime_who_table_ffi", "create")
fn create(name: Name(Command(player))) -> Nil

@external(erlang, "ets", "insert")
fn insert(name: Name(Command(player)), object: #(Atom, Int, Int)) -> Dynamic

@external(erlang, "erlang", "monotonic_time")
fn monotonic_time(unit: Atom) -> Int

/// A table that was made 200 seconds ago and holds no row, owned by the test.
fn old_table() -> Name(Command(WhoPlayer)) {
  let table = process.new_name("who_table_old")
  create(table)
  let since = monotonic_time(atom.create("millisecond")) - 200_000
  let _inserted = insert(table, #(atom.create("started"), since, 1))
  table
}

fn name_of(id: Int) -> String {
  case id {
    43 -> "Fri End"
    44 -> "Ri Val"
    45 -> "Ig Nored"
    _ -> "Sh Own"
  }
}

/// The 0x0597 of the character `id`, answered by the store, up to the step that asks the
/// directory whether it is online.
fn looked_up(id id: Int) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) =
    support.entered_holding_friendships([
      friendship_support.entry(id: 1, other: friend, number: 0, note: ""),
      friendship_support.entry(id: 2, other: rival, number: 3, note: ""),
      friendship_support.entry(id: 3, other: ignored, number: 1, note: ""),
    ])
  let #(state, taken) =
    support.read(
      state:,
      bytes: info_support.client_bytes(request: info_support.request(
        kind: 2,
        realm: info_support.realm(),
        character_id: id,
      )),
    )
  // A friend with no card: the table is read first, and then the store.
  let #(state, taken) = case support.ask_request(taken) {
    AskGame(AskFriends(..)) ->
      support.answer(
        state:,
        taken:,
        outcome: step.Answer(
          FromGame(
            FromFriends(Ok(
              LookedUp(..who_support.looked_up(players: []), start: 1),
            )),
          ),
        ),
      )
    _ -> #(state, taken)
  }
  let assert AskStore(store.Info(..)) = support.ask_request(taken)
  support.answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromStore(
        store.ForInfo(
          store.InfoFound(info_support.row(
            character_id: id,
            name: name_of(id),
            faction_id: 166,
            class_id: 1,
            path: 0,
            level: 10,
          )),
        ),
      ),
    ),
  )
}

/// What the directory of a server with the who table `table` answers to `request`.
fn answer_of(
  settings settings: server.Settings,
  table table: Name(Command(WhoPlayer)),
  request request: Request,
) -> Bool {
  let settings =
    server.Settings(..settings, who: server.Who(..settings.who, table:))
  let answered = process.new_subject()
  let assert Ok(_) =
    server.directory(settings)(request, deadline.ending_at(1000), fn(answer) {
      process.send(answered, answer)
    })
    as "the directory answers a presence lookup at once"
  let assert Ok(FromGame(FromPresence(online:))) =
    already_there.look(
      answered,
      because: "the directory ran in this process and answers an ask at once",
    )
  online
}

pub fn a_hidden_player_reads_offline_by_the_presence_lookup_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings =
    login_support.settings(
      pool: pog.default_config(process.new_name("pool")),
      time: driven_time.new(),
    )
  let young = process.new_name("who_table_young")
  let _tree = ask_support.start_tree(who_table.supervised(young))
  let _registry = ask_support.start_tree(registry.supervised(settings.registry))
  // The test stands in for every looked-up player's connection.
  list.each([rival, ignored, friend, shown], fn(id) {
    registry.join_group(
      registry: settings.registry,
      address: step.CharacterNamed(
        folded_name: character_name.fold(name: name_of(id)),
      ),
    )
  })
  let ignoring =
    Hides(invisible: False, ignored: dict.from_list([#(asker, Nil)]))
  let rows: List(#(Int, Hides)) = [
    #(rival, ignoring),
    #(ignored, Hides(invisible: True, ignored: dict.new())),
    #(friend, ignoring),
    #(shown, who_index.hides_nobody()),
  ]
  list.each(rows, fn(row) {
    let #(id, hides) = row
    let assert Ok(Nil) =
      who_table.apply(
        name: young,
        from: process.self(),
        change: Put(
          WhoRow(
            ..who_support.who_row(
              character: id,
              connection: ConnectionId(id),
              player: who_support.player(character: id, name: name_of(id)),
            ),
            hides:,
          ),
        ),
      )
    Nil
  })
  event_wait.until("the table to hold the rows", fn() {
    case who_table.read_all(young) {
      Ok(held) -> list.length(held) == 4
      Error(TableGone) -> False
    }
  })

  list.each(
    [#("rival", rival), #("ignored", ignored), #("no card", friend)],
    fn(row) {
      let #(what, id) = row
      let #(_, taken) = looked_up(id:)
      let request = support.ask_request(taken)
      assert request
        == AskGame(AskPresence(
          folded_name: character_name.fold(name: name_of(id)),
          read_as: Some(ReadAs(asker:, target: id)),
        ))
        as what
      assert !answer_of(settings:, table: young, request:) as what
      // No row: an old table says offline, a young one or none leaves the registry's answer.
      assert !answer_of(settings:, table: old_table(), request:) as what
      let empty = process.new_name("who_table_empty")
      let _tree = ask_support.start_tree(who_table.supervised(empty))
      assert answer_of(settings:, table: empty, request:) as what
      assert answer_of(
        settings:,
        table: process.new_name("who_table_never_started"),
        request:,
      )
        as what
    },
  )

  // A row that is shown: the registry's answer.
  let #(_, taken) = looked_up(id: rival)
  let assert AskGame(AskPresence(..)) = support.ask_request(taken)
  assert answer_of(
    settings:,
    table: young,
    request: AskGame(AskPresence(
      folded_name: character_name.fold(name: name_of(shown)),
      read_as: Some(ReadAs(asker:, target: shown)),
    )),
  )
}
