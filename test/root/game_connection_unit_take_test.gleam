//// What the host keeps of the unit that is a process of its own (layer: host, no process): the
//// session's counter of whispers, which the character's leave copies out, the unit's last message
//// of a failed copy, the link's hold of the character's frames until the unit's `Entered`, and a
//// last message of a unit the connection does not hold. The decisions themselves are
//// `unit_take_test`'s.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/chat as connection_chat
import genesis_prime/connection/state.{type Session, InWorld, Session}
import genesis_prime/connection/unit_handle
import genesis_prime/connection/world as connection_world
import genesis_prime/data/message/friendship_presence
import genesis_prime/link/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange.{Continue}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{ConnectionId, Now}
import genesis_prime/shared/chat/chat_tell.{Speaker}
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange as unit_exchange
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/character_tables
import support/facts_support
import support/game_connection_support as support
import tools/owned_test
import unit/life/player_life_support

fn a_player() -> #(character.State, unit_handle.Unit) {
  let character =
    world_entry_support.character(class: 4, faction: 167, level: 1)
  let world_entry_support.Played(character: played, placement:, ..) =
    world_entry_support.played_in(world_entry_support.answered_at(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      now: world_entry_support.now(),
    ))
  #(played, unit_handle.started(placement:, character: played.address))
}

fn now() -> step.Now {
  Now(monotonic_ms: 0, filetime: 0)
}

/// The player leaves the world holding a chat whose next whisper is 3 (two whispers made in the
/// stay), while the connection's own counter is still at 1: the character's `Leave` of its unit
/// copies the chat's number into the session, so that the next stay's first whisper is numbered
/// 3 and a reply to a whisper of this stay never meets a new one (`connection/leave`; the next
/// entry reads `session.next_whisper`, `world_entry.joined`).
pub fn a_whisper_after_a_camp_and_a_new_entry_takes_a_new_request_number_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(played, unit) = a_player()
  let speaker =
    Speaker(
      realm_id: 1,
      character_id: 42,
      name: "Ab Cd",
      faction_id: 166,
      unit_id: 7,
      map: MapId(world_id: 3460, instance: 0),
      incarnation: 77,
      presence: friendship_presence.Available,
    )
  let character =
    character.State(..played, chat: chat.new(speaker:, next_whisper: 3))
  let session =
    support.session_in(status: InWorld(
      holder: support.holder(),
      character:,
      unit:,
    ))
  assert session.next_whisper == 1 as "the connection counted none yet"
  let outs = [
    character_rule.ToUnit(message: unit_message.Leave(from: character.address)),
  ]
  let assert Continue(session: after, ..) =
    connection_character.entering(session:, now: now(), outs:)
    as "a leave carries on"
  assert after.next_whisper == 3
    as "the next stay numbers its whispers from the chat's next number"
}

/// A session in the world whose link waits for the unit that entered (`Unattached`, naming
/// `named`) and holds what the character wrote meanwhile.
fn waiting_for_the_unit(
  held held: Frame,
) -> #(Session, unit_handle.Unit, character.State) {
  let #(played, unit) = a_player()
  let session =
    support.session_in(status: InWorld(
      holder: support.holder(),
      character: played,
      unit:,
    ))
  let staged =
    game_link.staged(
      settings: state.link_settings(session.settings),
      connection: ConnectionId(1),
      cipher: support.base(),
      stage: game_link.Playing(holder: support.holder()),
    )
  let #(named, _) =
    game_link.step(
      staged,
      now(),
      game_link.CharacterSent(message: link_message.UnitNamed(
        unit: unit.address,
      )),
    )
  let #(linking, written) =
    game_link.step(
      named,
      now(),
      game_link.CharacterSent(message: link_message.Frames(frames: [held])),
    )
  assert written == [] as "the link holds the frame until the unit has entered"
  #(Session(..session, linking:), unit, played)
}

/// What the link writes of the character's frames it held when the unit enters (`Entered`), the
/// link's own rule being the source of the bytes: the held frame follows the unit's burst, so it
/// is the last effect of the step the unit's `Entered` is taken in, and the handle is attached.
pub fn a_frame_the_character_wrote_before_the_unit_entered_is_written_after_the_units_burst_test() -> Nil {
  use <- owned_test.run(20_000)
  let held = Frame(message_id: 0x0169, body: <<4>>)
  let burst = Frame(message_id: 0x019B, body: <<1>>)
  let #(session, unit, _) = waiting_for_the_unit(held:)
  let #(_, link_outs) =
    game_link.step(
      session.linking,
      now(),
      game_link.UnitSent(
        mail: unit_exchange.Entered(from: unit.address, frames: [burst]),
      ),
    )
  let assert [
    game_link.Do(effect: burst_written),
    game_link.Do(effect: held_written),
  ] = link_outs
    as "the link writes the unit's burst and then the one held frame when the unit enters"
  let assert Continue(session: after, effects:) =
    connection_world.unit_linked(
      session:,
      now: now(),
      mail: unit_exchange.Entered(from: unit.address, frames: [burst]),
    )
  assert effects == [burst_written, held_written]
    as "the character's frame follows the unit's burst and is written once"
  let assert Some(attached) = state.entered_of(after.status)
  assert attached.attachment == unit_handle.Attached
    as "the unit's Entered attaches it"
}

/// A last message of a unit the connection does not hold is dropped by the host, with a debug
/// line, and the link is told nothing.
pub fn a_last_message_of_a_foreign_unit_is_dropped_by_the_host_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(played, unit) = a_player()
  let session =
    support.session_in(status: InWorld(
      holder: support.holder(),
      character: played,
      unit:,
    ))
  let foreign = map_support.address(number: 99)
  let assert connection_chat.Taken(handled: Continue(session: after, effects:)) =
    connection_world.unit_told(
      session:,
      now: now(),
      from: foreign,
      message: character_message.UnitFailed(
        from: foreign,
        text: "a fault",
        notice: None,
        report: unit_report.Report(
          revision: 1,
          place: player_life_support.place(),
          health: None,
        ),
      ),
    )
    as "a foreign unit's end is dropped"
  assert after == session as "nothing of the connection changed"
  assert list.length(effects) == 1 as "one debug line says so"
}

/// The host tells the link that the unit forwarded a client message, so the link keeps none for
/// the next unit. The link's rule is asked alone here: in play, the character's answer replayed
/// at the entry would hide a mark that never came.
pub fn a_message_the_unit_forwarded_is_not_the_next_units_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(session, unit, _) =
    waiting_for_the_unit(held: Frame(message_id: 0x0169, body: <<4>>))
  let intent = intent_character.LootVacuum
  let taken = fn(link, input) { game_link.step(link, now(), input).0 }
  let linking =
    session.linking
    |> taken(
      game_link.UnitSent(
        mail: unit_exchange.Entered(from: unit.address, frames: []),
      ),
    )
    |> taken(game_link.IntentTaken(intent:))
  let next = map_support.address(number: 99)
  let told_to_the_next = fn(link) {
    let link =
      link
      |> taken(game_link.UnitSent(mail: unit_exchange.Gone(from: unit.address)))
      |> taken(
        game_link.CharacterSent(message: link_message.UnitNamed(unit: next)),
      )
    game_link.step(
      link,
      now(),
      game_link.UnitSent(mail: unit_exchange.Entered(from: next, frames: [])),
    ).1
  }
  assert told_to_the_next(linking)
    == [game_link.ToUnit(message: unit_message.Client(seq: 1, intent:))]
    as "a message no unit forwarded is the next unit's"
  let assert connection_chat.Taken(handled: Continue(session: after, ..)) =
    connection_world.unit_told(
      session: Session(..session, linking:),
      now: now(),
      from: unit.address,
      message: character_message.Forwarded(
        seq: 1,
        intent:,
        facts: facts_support.none(),
      ),
    )
    as "the character takes the message"
  assert told_to_the_next(after.linking) == []
    as "a message the unit forwarded is the character's"
}
