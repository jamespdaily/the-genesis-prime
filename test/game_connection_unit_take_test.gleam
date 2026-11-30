//// What the host keeps of the unit's taker that the unit cannot see (layer: host, no process):
//// the session's counter of whispers, which the character's leave copies out, and the status a
//// copy the unit cannot take undoes. The decisions themselves are `unit_take_test`'s.

import character_tables
import game_connection_support as support
import genesis_prime/character/message as character_message
import genesis_prime/connection/exchange.{Asking, Continue}
import genesis_prime/connection/frame.{type Frame, Frame}
import genesis_prime/game/barrier.{Unsettled, Wait}
import genesis_prime/game/character
import genesis_prime/game/character_ask
import genesis_prime/game/character_rule
import genesis_prime/game/chat
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/state.{type Session, InWorld, Session}
import genesis_prime/game/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/shared/after_save
import genesis_prime/shared/chat_tell.{Speaker}
import genesis_prime/shared/copy
import genesis_prime/shared/unit_report
import genesis_prime/step.{ConnectionId, Now}
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/mail as unit_mail
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/map_id.{MapId}
import gleam/list
import gleam/option.{None, Some}
import map_support
import owned_test
import player_life_support
import world_entry_support

fn a_player() -> #(character.State, unit_state.State) {
  let #(_, played, unit) =
    world_entry_support.entry_played(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 167, level: 1),
    )
  #(played, unit)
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
      unit_id: unit.unit_id,
      map: MapId(world_id: 3460, instance: 0),
      incarnation: 77,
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
    character_rule.ToUnit(message: unit_message.Leave(from: unit.character)),
  ]
  let assert Continue(session: after, ..) =
    connection_character.entering(session:, now: now(), outs:)
    as "a leave carries on"
  assert after.next_whisper == 3
    as "the next stay numbers its whispers from the chat's next number"
}

/// A copy the unit cannot take (a level whose bases the tables lack) ends the connection with the
/// character's step undone: the first copy of the step is applied and its frame written, and the
/// character takes the unit's `Applied` of it, which meets the wait of an intent it held and
/// changes it (the barrier's wait is gone, the intent is settled). The second copy ends the
/// connection, so the earlier effect is kept, the unit and the character are as the step began
/// them (the character still holds the wait), and the out after it is never carried
/// (`connection/character` `to_unit`).
/// The reason 8 is the ask kind's `Leaving` notice: the place is saved first (`end_with`).
pub fn a_copy_the_unit_cannot_take_restores_the_characters_status_and_keeps_only_the_earlier_effects_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(played, unit) = a_player()
  let waiting =
    character.State(
      ..played,
      barrier: barrier.Barrier(
        ..played.barrier,
        unsettled: Some(
          Unsettled(
            seq: 5,
            waiting: [
              Wait(
                kind: copy.BarsKind,
                revision: unit.copies.revisions.bars + 1,
                before: [],
              ),
            ],
            frames: [],
          ),
        ),
      ),
    )
  let session =
    support.session_in(status: InWorld(
      holder: support.holder(),
      character: waiting,
      unit:,
    ))
  let earlier = Frame(message_id: 0x0169, body: <<3>>)
  let outs = [
    character_rule.ToUnit(
      message: unit_message.Copy(
        from: unit.character,
        revision: unit.copies.revisions.bars + 1,
        change: copy.BarsChanged(bars: copy.Bars(held_tiers: [], held_amps: [])),
        before: [earlier],
      ),
    ),
    character_rule.ToUnit(
      message: unit_message.Copy(
        from: unit.character,
        revision: unit.copies.revisions.level + 1,
        change: copy.LevelChanged(
          level: 100_000,
          gear: unit.copies.gear,
          gear_revision: unit.copies.revisions.gear + 1,
          after_stat: [],
        ),
        before: [],
      ),
    ),
    character_rule.Log(level: step.LogError, text: "the later out"),
  ]
  let assert Asking(session: after, effects:, ..) =
    connection_character.entering(session:, now: now(), outs:)
    as "the end saves the place first"
  assert list.contains(effects, state.to_client(session:, inner: earlier))
    as "the earlier effect is kept"
  assert !list.any(effects, fn(effect) {
    effect == state.log(session:, level: step.LogError, text: "the later out")
  })
    as "the out after the end is not carried"
  let assert Some(held) = state.entered_of(after.status)
  assert held.copies.revisions == unit.copies.revisions
    as "the unit is as the step began it"
  let assert Some(kept) = state.character_of(after.status)
  assert kept.barrier == waiting.barrier
    as "the character still waits as the step began it: the Applied of the earlier copy is undone"
  assert kept.asking
    == Some(
      character_ask.SavingPlace(
        then: after_save.Leaving(notice: Some(LostUserServer)),
      ),
    )
    as "the client is told reason 8 once the place is saved"
}

/// A session in the world whose link waits for the unit that entered (`Unattached`, naming
/// `named`) and holds what the character wrote meanwhile, and the unit that was started and not
/// begun with the burst's block.
fn waiting_for_the_unit(
  held held: Frame,
) -> #(Session, unit_state.State, character.State, List(Frame)) {
  let character =
    world_entry_support.character(class: 4, faction: 167, level: 1)
  let world_entry_support.Played(
    character: played,
    start:,
    placement:,
    block:,
    ..,
  ) =
    world_entry_support.played_in(world_entry_support.answered_at(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      now: world_entry_support.now(),
    ))
  let assert Ok(entering) =
    unit_entry.start(
      start:,
      placement:,
      rules: world_entry_support.unit_rules(),
    )
    as "the tables hold the level's rows"
  let session =
    support.session_in(status: InWorld(
      holder: support.holder(),
      character: played,
      unit: entering,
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
        unit: entering.address,
      )),
    )
  let #(linking, written) =
    game_link.step(
      named,
      now(),
      game_link.CharacterSent(message: link_message.Frames(frames: [held])),
    )
  assert written == [] as "the link holds the frame until the unit has entered"
  #(Session(..session, linking:), entering, played, block)
}

/// What the link writes of the character's frames it held when the unit enters (`Entered`), the
/// link's own rule being the source of the bytes: the held frame follows the unit's burst, so it
/// is the last effect of the step the unit begins in.
pub fn a_frame_the_character_wrote_before_the_unit_entered_is_written_after_the_units_burst_test() -> Nil {
  use <- owned_test.run(20_000)
  let held = Frame(message_id: 0x0169, body: <<4>>)
  let #(session, entering, played, block) = waiting_for_the_unit(held:)
  let #(_, link_outs) =
    game_link.step(
      session.linking,
      now(),
      game_link.UnitSent(
        mail: unit_mail.Entered(from: entering.address, frames: []),
      ),
    )
  let assert [game_link.Do(effect: held_written)] = link_outs
    as "the link writes the one held frame when the unit enters"
  let outs = [
    character_rule.ToUnit(message: unit_message.Begin(
      from: entering.character,
      block:,
      quests: played.sent_quests,
    )),
  ]
  let assert Continue(effects:, ..) =
    connection_character.entering(session:, now: now(), outs:)
    as "the unit begins"
  assert list.last(effects) == Ok(held_written)
    as "the character's frame follows the unit's burst and its standing spells"
  assert list.count(effects, fn(effect) { effect == held_written }) == 1
    as "and is written once"
}

/// A last message of a unit the link did not name is the link's debug line, which the host
/// carries before what the character does with the message.
pub fn the_link_telling_that_a_foreign_unit_ended_is_carried_out_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(played, unit) = a_player()
  let session =
    support.session_in(status: InWorld(
      holder: support.holder(),
      character: played,
      unit:,
    ))
  let foreign = map_support.address(number: 99)
  let mail = unit_mail.Gone(from: foreign)
  let #(_, link_outs) =
    game_link.step(session.linking, now(), game_link.UnitSent(mail:))
  let assert [game_link.Log(level:, text:)] = link_outs
    as "the link logs a message of a unit it did not name"
  let assert Continue(effects:, ..) =
    connection_character.taken(
      session:,
      now: now(),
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
    as "a foreign unit's end is dropped by the character"
  assert list.first(effects) == Ok(state.log(session:, level:, text:))
    as "the link's line is carried, first"
}
