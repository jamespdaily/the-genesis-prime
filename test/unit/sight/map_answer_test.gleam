//// What the unit does with the map's answer to a chair claim (`genesis_prime/unit/sight/viewers`,
//// `map_sent` of `ForCharacter`): it changes nothing about itself and hands the answer on, as
//// the map sent it, to its character in one event with the facts the unit holds now
//// (`genesis_prime/unit/state.event_facts_of`).

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step
import genesis_prime/shared/player/map_answer
import genesis_prime/unit/out
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import gleam/list
import tools/owned_test

pub fn the_unit_adds_the_facts_and_passes_the_maps_chair_answer_to_the_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = world_entry_support.entered_after(clock_origin_ms: 600)
  let unit_settings = world_entry_support.unit_settings()
  let now = step.Now(monotonic_ms: 4000, filetime: 0)
  [
    #("claimed", map_answer.ChairClaimed(chair_unit_id: 21)),
    #("refused", map_answer.ChairRefused(chair_unit_id: 21)),
  ]
  |> list.each(fn(row) {
    let #(kind, answer) = row
    let #(after, outs) =
      viewers.map_sent(
        entered:,
        unit_settings:,
        now:,
        notice: map_message.ForCharacter(answer:),
      )
    assert after == entered as { kind <> ": the unit itself is unchanged" }
    assert outs
      == [
        out.ToCharacter(message: character_message.Event(
          from: entered.address,
          facts: unit_state.event_facts_of(
            entered:,
            tables: unit_settings.tables,
            now:,
          ),
          event: character_message.MapAnswered(answer:),
        )),
      ]
      as {
        kind <> ": one event to the character, the answer as the map sent it"
      }
  })
}
