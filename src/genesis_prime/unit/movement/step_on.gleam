//// The throw of a creature a player steps on, such as a Jumpshroom: the unit casts the
//// creature's spell on the player, whose client flies them, gives the player the changes
//// the client works out nothing of, and hands the character what the spell counts for a
//// quest.
////
//// ```
//// pad.walked: Thrown ─▶ begin ─▶ 0x7ff  the creature's cast, its primary target the player
////                                0x7f4  the player, with the throw and the changes
////                                0x93a  each change (gravity, speed, slow fall)
////                                a timer for the first change to end
////                                Advanced(rows whose prerequisite passes) ─▶ character
//// the timer ─▶ due ─▶ 0x93a with the values of the changes that end as before
////                       ├ a change still runs: a timer for it
////                       └ none: 0x7fe
//// ```
////
//// - **The messages** are a creature's cast of the player (`Spell4Effects.209254`,
////   `opcode.0x7ff`, `opcode.0x7f4`): no other player is sent them, and only the server's
////   0x7fe ends them (`cast.target_node_end`).
//// - **The cast id** is made from the creature's unit id and the number of the throw, so it
////   meets no cast of the player's own and two throws have two ids.
//// - **A throw ends the one that runs** before its own changes begin, so two never halve
////   gravity twice.
//// - **Each change ends at its own time** (a jump pad's slow fall before its gravity and
////   speed), and one timer serves them in turn.
//// - **A quest row counts at the throw**, for a player who passes its target apply
////   prerequisite then (`Spell4Effects` 90480 and Prerequisite 14656, a zone): the row is
////   part of the cast itself. A throw that does not happen counts nothing.
//// - **A rider is thrown too**, as bezgelor does and the client flies the unit it rides
////   (`0x1405d6c10`). Nobody is thrown within 2.5 s of the last throw's start: bezgelor's own
////   guess.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | The last throw began under 2.5 s ago | Nobody is thrown, and the player steps off and back | `begin` |
//// | The timer fires and no throw runs | Nothing | `due` |
//// | The player dies in the air | Each change ends at its time all the same | `due` |
//// | A quest row's prerequisite fails, or the server cannot read it | The player is thrown and the row counts nothing | `begin` |

import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/cave_pads.{type StepOn}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type Now, TimerId}
import genesis_prime/shared/quest/objective_advance.{type Advance, Advance}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/objective as unit_objective
import genesis_prime/unit/sight/properties as connection_properties
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The least time between the starts of two throws, in milliseconds: bezgelor's choice, a
/// guess.
const again_after_ms = 2500

/// The timer that ends the throw that runs. A throw that ends the one before cancels it
/// first, and the shell drops a cancelled timer's late firing (genesis_prime/platform/step/timer).
pub const timer = TimerId(60)

/// The player stepped onto the unit `unit_id`, which stands at `place` and throws with
/// `throw`.
pub fn begin(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  unit_id unit_id: Int,
  place place: Place,
  throw throw: StepOn,
) -> #(unit_state.State, List(Out)) {
  let too_soon = case entered.throw {
    Some(running) -> now.monotonic_ms - running.began_ms < again_after_ms
    None -> False
  }
  use <- bool.guard(too_soon, #(entered, []))
  let #(entered, cancelled) = case entered.throw {
    Some(running) -> {
      let #(entered, ended) =
        ended(entered:, unit_settings:, now:, throw: running)
      #(entered, [out.CancelTimer(timer:), ..ended])
    }
    None -> #(entered, [])
  }
  let number = entered.throws + 1
  let cast_id = cast_state.cast_id(unit_id:, number:)
  let start =
    cast_frame.creature_started(
      cast_id:,
      spell4_id: throw.spell4_id.value,
      caster_unit_id: unit_id,
      target_unit_id: entered.unit_id,
      place:,
      opening: telegraph_entries.none,
      ancestors: [],
    )
  let go =
    cast_frame.creature_applied(
      cast_id:,
      place:,
      target_unit_id: entered.unit_id,
      effects: list.index_map(throw.effects, fn(effect_id, index) {
        cast_state.CreatureEffect(
          effect_id: effect_id.value,
          instance_id: index + 1,
          lifetime_ms: 0,
        )
      }),
    )
  let changes =
    list.map(throw.changes, fn(change) {
      #(
        unit_properties.Source(cast_id:, effect_id: change.effect_id),
        unit_properties.Change(
          property: change.property,
          mode: change.mode,
          multiplier: change.multiplier,
          flat: change.flat,
          per_level: change.per_level,
        ),
      )
    })
  let #(changed, told) =
    list.map_fold(changes, entered, fn(entered, change) {
      let #(source, modifier) = change
      connection_properties.started(
        entered:,
        unit_settings:,
        now:,
        source:,
        modifier:,
      )
    })
  let holds =
    list.map(throw.changes, fn(change) {
      #(
        now.monotonic_ms + change.lasts_ms,
        unit_properties.Source(cast_id:, effect_id: change.effect_id),
      )
    })
    |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  let running = unit_state.Throw(cast_id:, holds:, began_ms: now.monotonic_ms)
  let thrown = unit_state.State(..changed, throws: number, throw: Some(running))
  let #(thrown, counted) = case
    advances_of(entered:, tables: unit_settings.tables, throw:)
  {
    [] -> #(thrown, [])
    advances ->
      unit_objective.advanced(
        entered: thrown,
        unit_settings:,
        now:,
        advances:,
        with: None,
      )
  }
  #(
    thrown,
    list.flatten([
      cancelled,
      [
        out.Write(cast_frame.started_frame(start:)),
        out.Write(cast_frame.went_frame(go:)),
      ],
      list.flatten(told),
      next_end(holds:, now:),
      counted,
    ]),
  )
}

/// What the throw's quest rows count for the player: those whose prerequisite the player
/// passes, read from its subject as a visibility check reads it
/// (genesis_prime/unit/sight/visibility_check).
fn advances_of(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  throw throw: StepOn,
) -> List(Advance) {
  use <- bool.guard(list.is_empty(throw.advances), [])
  let subject =
    cast_tick.subject_of(
      cast: entered.cast,
      caster: connection_casting.caster_of(tables:, entered:),
    )
  list.filter_map(throw.advances, fn(row) {
    let passes = case row.gate {
      None -> True
      // An id the server cannot load fails, as a client's does with no row.
      Some(id) ->
        prerequisite.load(id:, lookups: prerequisite.lookups_of(tables:))
        |> result.map(fn(gate) {
          prerequisite.check(prerequisite: gate, subject:)
          == prerequisite.Passes
        })
        |> result.unwrap(or: False)
    }
    use <- bool.guard(!passes, Error(Nil))
    Ok(Advance(
      quest_id: row.quest_id,
      objective_index: row.objective_index,
      amount: row.amount,
    ))
  })
}

/// The timer fired: the changes that end next give their values back, and with the last of
/// them the throw ends.
pub fn due(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case entered.throw {
    Some(unit_state.Throw(holds: [#(end_ms, _), ..], ..) as running) -> {
      let #(over, left) =
        list.split_while(running.holds, fn(held) { held.0 == end_ms })
      use <- bool.lazy_guard(list.is_empty(left), fn() {
        ended(entered:, unit_settings:, now:, throw: running)
      })
      let #(entered, restored) =
        given_back(entered:, unit_settings:, now:, holds: over)
      let running = unit_state.Throw(..running, holds: left)
      #(
        unit_state.State(..entered, throw: Some(running)),
        list.append(restored, next_end(holds: left, now:)),
      )
    }
    Some(unit_state.Throw(holds: [], ..)) | None -> #(entered, [])
  }
}

/// The timer for the change of `holds` that ends first, if any change is held.
fn next_end(
  holds holds: List(#(Int, unit_properties.Source)),
  now now: Now,
) -> List(Out) {
  case holds {
    [#(end_ms, _), ..] -> [
      out.StartTimer(timer:, after_ms: int.max(end_ms - now.monotonic_ms, 0)),
    ]
    [] -> []
  }
}

/// The values the changes `holds` held, given back.
fn given_back(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  holds holds: List(#(Int, unit_properties.Source)),
) -> #(unit_state.State, List(Out)) {
  let #(entered, restored) =
    list.map_fold(holds, entered, fn(entered, held) {
      connection_properties.ended(
        entered:,
        unit_settings:,
        now:,
        source: held.1,
      )
    })
  #(entered, list.flatten(restored))
}

/// The end of the running throw: its cast finished for the player's client (0x7fe), and the
/// values its changes still held given back.
fn ended(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  throw throw: unit_state.Throw,
) -> #(unit_state.State, List(Out)) {
  let #(entered, restored) =
    given_back(entered:, unit_settings:, now:, holds: throw.holds)
  #(unit_state.State(..entered, throw: None), [
    out.Write(cast_frame.finished_frame(cast_id: throw.cast_id)),
    ..restored
  ])
}

/// What the server does not know or serve of the throws, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Jumpshrooms",
      missing: "How high a Jumpshroom throws is not settled: the client's launch gives 30 m at full gravity and 60 m at half, and 47 to 48 m was once seen on a client.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "Which spell each mushroom throws with, the sphere the player steps into and the 2.5 s before a player is thrown again are bezgelor's and not the client's.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "The sphere a player steps into stands straight above the unit, so a mushroom that stands tilted, as many in World 51 do, has its sphere off the middle of its cap.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "A player who lands on a cap within 2.5 s of the last throw is not thrown and has to step off and back on, which the 10 m throw of Creature2 51462 can bring about.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "Other players see a thrown player's flight and not the spell's own visual.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "Only the four Jumpshrooms, the jump pad of the crashed ships and the dust devils of Malgrave throw: the other units that throw or speed up a player who steps on them are not served.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "The server serves no fall damage, so the throw's spell that protects from it is not cast.",
    ),
    gap.Entry(
      area: "Jump pads",
      missing: "How high a jump pad of the crashed ships throws is not settled: the client's launch gives 45 m at full gravity and 90 m at half.",
    ),
    gap.Entry(
      area: "Jump pads",
      missing: "Which spell a jump pad throws with and its sphere of 4.6 m are bezgelor's and not the client's.",
    ),
    gap.Entry(
      area: "Jump pads",
      missing: "The server serves no fall damage, so the pad's spell that takes falling damage away (Spell4 41888) is not cast.",
    ),
    gap.Entry(
      area: "Dust devils",
      missing: "The sphere a player steps into, 3 m round the dust devil's foot, is bezgelor's and not the client's, whose spell on the dust devil reaches 7 m.",
    ),
    gap.Entry(
      area: "Dust devils",
      missing: "A player who stands still in a dust devil is not thrown, though the client's spell on it would throw them every 1.5 s.",
    ),
    gap.Entry(area: "Dust devils", missing: "The dust devils do not patrol."),
    gap.Entry(
      area: "Dust devils",
      missing: "The spell the throw starts after 3 s (Spell4 28076) is not cast.",
    ),
    gap.Entry(
      area: "Dust devils",
      missing: "One dust devil can be ridden six times for the quest Windy Things: no source says that each ride needs another one.",
    ),
  ]
}
