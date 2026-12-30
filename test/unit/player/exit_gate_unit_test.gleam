//// The unit's reading of the achievement copy and of its own open questions, by the unit's
//// rule. Expected values come from these places.
//// - Prerequisite 8943, the visibility of Creature2 26263, is `7, comparison 1, Achievement
////   1386, value 1` (`gleam run -m tools/table_rows -- Prerequisite 8943`).
//// - Creature2 27196, the Northern Wilds Ship Controls, casts Spell4 32386 (castMethod 5,
////   Spell4Base 18613, ClientSideInteraction 266) behind Prerequisite 12979: achievement 1296
////   complete and question 266 not open (`Prerequisite.prerequisiteTypeId.170`).
//// - `opcode.0x805.fields`: the client's answer 2 is a No, which fails the cast and ends it.

import character/world_entry_support
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/map/message as map_message
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/unit/copy
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/dict
import gleam/list
import gleam/set
import root/unit_take_support
import support/fixture_tables
import support/portal_support
import tools/owned_test

/// The FILETIME of a completion, a time that is not 0.
const done = 133_800_000_000_000_000

const ship_controls = 27_196

fn entry(id id: Int, completed completed: Int) -> AchievementEntry {
  AchievementEntry(
    achievement_id: id,
    word_a: 0,
    word_b: 0,
    completed_filetime: completed,
  )
}

/// The character's copy of these changed entries, at this revision.
fn copied(
  unit unit: unit_state.State,
  revision revision: Int,
  entries entries: List(AchievementEntry),
) -> unit_input.Input {
  unit_input.FromCharacter(
    unit_message.Copy(
      from: unit.character,
      revision:,
      change: copy.AchievementsChanged(entries:),
      before: [],
    ),
  )
}

pub fn a_creature_is_shown_or_hidden_when_its_achievement_completes_test() -> Nil {
  use <- owned_test.run(60_000)
  let player = portal_support.player(level: 10)
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(8943),
      lookups: prerequisite.lookups_of(tables: fixture_tables.shared()),
    )
    as "the client's rows hold Prerequisite 8943"
  let unit_settings =
    UnitSettings(
      ..unit_take_support.the_unit_settings(),
      visibility: dict.from_list([#(player.map.world_id, [gate])]),
    )
  // The input, then what the unit does after every input it takes (`unit_take.settled`), where
  // it rechecks what the player sees.
  let take = fn(state, input) {
    let #(taken, taken_outs) =
      unit_take_support.take_under(
        state:,
        input:,
        monotonic_ms: 0,
        unit_settings:,
      )
    let #(settled, settled_outs) =
      unit_take.settled(
        state: taken,
        unit_settings:,
        now: world_entry_support.now(),
      )
    #(settled, list.append(taken_outs, settled_outs))
  }
  let told = fn(outs: List(Out), hidden) {
    list.contains(
      outs,
      unit_tell.to_the_map(told: map_message.VisibilityChanged(
        unit: player.address,
        hidden:,
      )),
    )
  }
  let gated = set.from_list([PrerequisiteId(8943)])

  let #(unit, outs) =
    take(player, copied(unit: player, revision: 1, entries: [entry(1386, 0)]))
  assert unit.hidden == gated && told(outs, gated)
    as "without the achievement complete the creature is hidden"
  let #(unit, outs) =
    take(unit, copied(unit:, revision: 2, entries: [entry(1386, done)]))
  assert unit.hidden == set.new() && told(outs, set.new())
    as "it is shown once the copy says the achievement is complete"
}

/// The right-click of the object shown to the unit.
fn pressed(
  unit unit: unit_state.State,
  client_cast_id client_cast_id: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state: unit,
    input: unit_input.Intended(
      intent: intent_unit.Activating(press: CastActivate(
        client_cast_id:,
        target_unit_id: portal_support.portal_unit,
      )),
    ),
  )
}

/// The server's cast ids of the casts confirmed among the outs.
fn confirmed(outs outs: List(Out)) -> List(Int) {
  list.filter_map(out.frames(outs:), fn(frame) {
    case frame.message_id == spell_cast_confirmed.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(sent) = spell_cast_confirmed.decode(frame.body)
          as "the confirmation decodes"
        Ok(sent.server_cast_id)
      }
    }
  })
}

fn refused(outs outs: List(Out)) -> Bool {
  list.any(out.frames(outs:), fn(frame) {
    frame.message_id == spell_cast_refused.message_id
  })
}

pub fn after_a_no_the_exit_can_be_pressed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let player = portal_support.player(level: 10)
  let player =
    portal_support.seeing(
      unit: player,
      creature_id: ship_controls,
      place: portal_support.along_x(unit: player, metres: 3.0),
    )
  let #(player, _) =
    unit_take_support.take(
      state: player,
      input: copied(unit: player, revision: 1, entries: [entry(1296, done)]),
    )

  let #(asking, outs) = pressed(unit: player, client_cast_id: 1)
  let assert [cast_id] = confirmed(outs:)
    as "the player holding the achievement is asked the exit's question"
  let #(asking, outs) = pressed(unit: asking, client_cast_id: 2)
  assert confirmed(outs:) == [] && refused(outs:)
    as "while the question is open the exit's gate is closed"

  let #(answered, _) =
    unit_take_support.take(
      state: asking,
      input: unit_input.Intended(
        intent: intent_unit.Casting(
          cast: intent_unit.Answered(answer: ClientSideInteractionResult(
            cast_id:,
            result: interaction_result.CancelledBeforeStart,
            spell4_base_id_plus_one: 18_614,
          )),
        ),
      ),
    )
  let #(_, outs) = pressed(unit: answered, client_cast_id: 3)
  assert list.length(confirmed(outs:)) == 1 && !refused(outs:)
    as "after a No the exit is pressed again"
}
