//// What the host keeps of the unit's taker that the unit cannot see (layer: host, no process):
//// the session's counter of whispers, which the character's leave copies out, and the status a
//// copy the unit cannot take undoes. The decisions themselves are `unit_take_test`'s.

import character_tables
import game_connection_support as support
import genesis_prime/connection/exchange.{Asking, Continue}
import genesis_prime/connection/frame.{Frame}
import genesis_prime/game/barrier.{Unsettled, Wait}
import genesis_prime/game/character
import genesis_prime/game/character_ask
import genesis_prime/game/character_rule
import genesis_prime/game/chat
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/state.{InWorld}
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/shared/after_save
import genesis_prime/shared/chat_tell.{Speaker}
import genesis_prime/shared/copy
import genesis_prime/step.{Now}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/map_id.{MapId}
import gleam/list
import gleam/option.{Some}
import owned_test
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
