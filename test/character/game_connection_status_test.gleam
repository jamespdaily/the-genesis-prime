//// The connection's status and the player it holds in the world
//// (`genesis_prime/connection/state`): which statuses hold a player, which of them
//// a write by `with_entered` reaches and which only a write by `with_entered_in_any_status`
//// reaches, whose record of what the connection already did an answer's handler reads back.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask.{ToCharacterSelect}
import genesis_prime/character/world_entry
import genesis_prime/connection/state.{
  type Status, Asked, Entering, FromCharacterSelect, InWorld, NotPlaying,
  Waiting,
} as connection_state
import genesis_prime/connection/unit_handle
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/platform/hand_off
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/player/after_save.{Camped, Leaving, Playing}
import gleam/list
import gleam/option.{None, Some}
import support/game_connection_support as support
import tools/owned_test

/// The unit as the host holds it before and after the unit's `Entered` reached it.
fn unattached(unit: unit_handle.Unit) -> unit_handle.Unit {
  unit_handle.Unit(..unit, attachment: unit_handle.Starting)
}

fn attached(unit: unit_handle.Unit) -> unit_handle.Unit {
  unit_handle.Unit(..unit, attachment: unit_handle.Attached)
}

/// A row of the table: a status, whether it holds the player in the world, and whether a
/// write by `with_entered` reaches it (`InWorld`: the status that takes a send).
type Row {
  Row(name: String, status: Status, holds_player: Bool, takes_a_send: Bool)
}

fn rows(entered entered: unit_handle.Unit) -> List(Row) {
  let holder = support.holder()
  let #(entering, _) =
    world_entry.take(
      account_id: AccountId(7),
      request: PlayCharacter(character_id: 42),
      now_unix_ms: 0,
    )
  [
    Row("the link holds the connection", NotPlaying, False, False),
    Row(
      "the world entry asks the store",
      Waiting(holder:, on: Entering(entry: entering, from: FromCharacterSelect)),
      False,
      False,
    ),
    Row(
      "in the world",
      InWorld(
        holder:,
        character: world_entry_support.a_character(),
        unit: entered,
      ),
      True,
      True,
    ),
    Row(
      "a creature is summoned",
      asked(
        holder:,
        entered:,
        kind: character_ask.Summoning(
          creature2_id: Creature2Id(75_048),
          level: None,
        ),
      ),
      True,
      False,
    ),
    Row(
      "the place is saved and the player goes on playing",
      asked(holder:, entered:, kind: character_ask.SavingPlace(then: Playing)),
      True,
      False,
    ),
    Row(
      "the place is saved and the connection ends",
      asked(
        holder:,
        entered:,
        kind: character_ask.SavingPlace(then: Leaving(notice: None)),
      ),
      True,
      False,
    ),
    Row(
      "the place is saved and the player camps",
      asked(holder:, entered:, kind: character_ask.SavingPlace(then: Camped)),
      True,
      False,
    ),
    Row(
      "the map is asked to take the player out",
      asked(
        holder:,
        entered:,
        kind: character_ask.LeavingMap(then: ToCharacterSelect),
      ),
      True,
      False,
    ),
  ]
}

/// The status of a connection whose character has the ask `kind` out.
fn asked(
  holder holder: hand_off.Holder,
  entered entered: unit_handle.Unit,
  kind kind: character_ask.Kind,
) -> Status {
  Waiting(
    holder:,
    on: Asked(
      character: character.State(
        ..world_entry_support.a_character(),
        asking: Some(kind),
      ),
      unit: entered,
    ),
  )
}

/// A write by `with_entered_in_any_status` keeps its record in the status of every
/// player the connection holds in the world, an ask's included, and leaves the rest of
/// the status as it was; a status that holds no player is as it was. A write by
/// `with_entered` reaches only the statuses that take a send.
pub fn a_record_written_to_the_player_is_kept_in_each_status_that_holds_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = unattached(support.the_unit())
  list.each(rows(entered:), fn(row) {
    let session = support.session_in(status: row.status)
    let written =
      connection_state.with_entered_in_any_status(session:, change: attached)
    assert option.is_some(connection_state.entered_of(row.status))
      == row.holds_player
      as { row.name <> ": the status holds a player exactly when the row says" }
    case row.holds_player {
      True -> {
        let assert Some(kept) = connection_state.entered_of(written.status)
          as { row.name <> ": the player is still held" }
        assert kept.attachment == unit_handle.Attached
          as { row.name <> ": the record is kept" }
        let restored =
          connection_state.with_entered_in_any_status(
            session: written,
            change: unattached,
          )
        assert restored.status == row.status
          as { row.name <> ": nothing else of the status changed" }
      }
      False -> {
        assert written.status == row.status
          as { row.name <> ": no player is held, so the status is as it was" }
      }
    }
    let sent = connection_state.with_entered(session:, change: attached)
    case row.takes_a_send {
      True -> {
        let assert Some(kept) = connection_state.entered_of(sent.status)
          as { row.name <> ": the player is still held" }
        assert kept.attachment == unit_handle.Attached
          as { row.name <> ": a status that takes a send is written" }
      }
      False -> {
        assert sent.status == row.status
          as { row.name <> ": a status that takes no send is as it was" }
      }
    }
  })
}
