//// The throw of a creature a player steps on, such as a Jumpshroom: the unit casts the
//// creature's spell on the player, whose client flies them, and gives the player the changes
//// the client works out nothing of.
////
//// ```
//// pad.walked: Thrown ─▶ begin ─▶ 0x7ff  the creature's cast, its primary target the player
////                                0x7f4  the player, with the throw and the changes
////                                0x93a  each change (gravity, speed, slow fall)
////                                a timer for the changes' time
//// the timer ─▶ due ─▶ 0x7fe, and 0x93a with the values as before
//// ```
////
//// - **The messages** are a creature's cast of the player (`Spell4Effects.209254`,
////   `opcode.0x7ff`, `opcode.0x7f4`): no other player is sent them, and only the server's
////   0x7fe ends them (`cast.target_node_end`).
//// - **The cast id** is made from the creature's unit id and the number of the throw, so it
////   meets no cast of the player's own and two throws have two ids.
//// - **A throw ends the one that runs** before its own changes begin, so two never halve
////   gravity twice.
//// - **Only a player on foot** is thrown, and not within 2.5 s of the last throw's start:
////   both bezgelor's, the time a guess of its own.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | The player rides a mount | Nobody is thrown | `begin` |
//// | The last throw began under 2.5 s ago | Nobody is thrown, and the player steps off and back | `begin` |
//// | The timer of a throw that another has ended fires | Nothing | `due` |
//// | The player dies in the air | The throw ends at its time all the same | `due` |

import genesis_prime/data/gap
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/cave_pads.{type StepOn}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type Now, type TimerId, TimerId}
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/movement/pad
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/properties as connection_properties
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/list
import gleam/option.{None, Some}

/// The least time between the starts of two throws, in milliseconds: bezgelor's choice, a
/// guess.
const again_after_ms = 2500

/// The first of this rule's timer ids, one for each of the last `timer_count` throws, so
/// that the timer of a throw that has ended is not taken for the next one's.
const first_timer = 60

const timer_count = 8

/// Whether the timer is one of this rule's.
pub fn owns(timer timer: TimerId) -> Bool {
  let TimerId(number) = timer
  number >= first_timer && number < first_timer + timer_count
}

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
  use <- bool.guard(
    ride.riding(state: entered.cast.ride) != None || too_soon,
    #(entered, []),
  )
  let #(entered, cancelled) = case entered.throw {
    Some(running) -> {
      let #(entered, ended) =
        ended(entered:, unit_settings:, now:, throw: running)
      #(entered, [out.CancelTimer(timer: running.timer), ..ended])
    }
    None -> #(entered, [])
  }
  let number = entered.throws + 1
  let cast_id = cast_state.cast_id(unit_id:, number:)
  let timer = TimerId(first_timer + number % timer_count)
  let start =
    cast_frame.creature_started(
      cast_id:,
      spell4_id: throw.spell4_id.value,
      caster_unit_id: unit_id,
      target_unit_id: entered.unit_id,
      place:,
      opening: telegraph_entries.none,
      parent: None,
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
  let #(changed, changes) =
    list.map_fold(throw.changes, entered, fn(entered, effect_id) {
      let assert Ok(effect) =
        spell4_effects.get(tables: unit_settings.tables, id: effect_id)
        as "the load took the throw's rows"
      let assert Ok(modifier) =
        pad.change_of(
          tables: unit_settings.tables,
          spell4_id: throw.spell4_id.value,
          effect:,
        )
        as "the load took the throw's changes"
      connection_properties.started(
        entered:,
        unit_settings:,
        now:,
        source: unit_properties.Source(cast_id:, effect_id:),
        modifier:,
      )
    })
  let running =
    unit_state.Throw(
      cast_id:,
      sources: list.map(throw.changes, unit_properties.Source(cast_id, _)),
      began_ms: now.monotonic_ms,
      timer:,
    )
  #(
    unit_state.State(..changed, throws: number, throw: Some(running)),
    list.flatten([
      cancelled,
      [
        out.Write(cast_frame.started_frame(start:)),
        out.Write(cast_frame.went_frame(go:)),
      ],
      list.flatten(changes),
      [out.StartTimer(timer:, after_ms: throw.lasts_ms)],
    ]),
  )
}

/// The timer of a throw fired: the throw it was set for ends, and no other.
pub fn due(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  case entered.throw {
    Some(running) if running.timer == timer ->
      ended(entered:, unit_settings:, now:, throw: running)
    Some(_) | None -> #(entered, [])
  }
}

/// The end of the running throw: its cast finished for the player's client (0x7fe), and the
/// values its changes held given back.
fn ended(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  throw throw: unit_state.Throw,
) -> #(unit_state.State, List(Out)) {
  let #(entered, restored) =
    list.map_fold(throw.sources, entered, fn(entered, source) {
      connection_properties.ended(entered:, unit_settings:, now:, source:)
    })
  #(unit_state.State(..entered, throw: None), [
    out.Write(cast_frame.finished_frame(cast_id: throw.cast_id)),
    ..list.flatten(restored)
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
      missing: "Only the four Jumpshrooms throw: the other units that throw or speed up a player who steps on them are not served.",
    ),
    gap.Entry(
      area: "Jumpshrooms",
      missing: "The server serves no fall damage, so the throw's spell that protects from it is not cast.",
    ),
  ]
}
