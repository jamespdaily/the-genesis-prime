//// The entry of two players that `game_wire_support.two_players_enter_around_second` makes, in a
//// world with a creature in sight: the frame it gives as the second player's create is the second
//// player's, whichever frame of the creature the first client was sent before it, and whether the
//// second's sprint reaches the first inside that create or after it.

import bots/game_client
import gleam/list
import support/character_tables
import support/driven_time
import support/game_connection_support
import support/game_wire_support.{
  Around, TwoEntered, two_players_enter_around_second,
  world_with_a_dagun_and_late_maps,
}
import support/late_sends_support
import support/login_support
import tools/owned_test

// Whole server: the entry of two players in a world with a creature, the second unit taking its Begin before the map's notice of sight, needs the map, the creature, two units and two connections under a listener
pub fn the_second_players_sprint_in_its_create_ends_the_entry_in_a_world_with_a_creature_test() -> Nil {
  use <- owned_test.run(10_000)
  let time = driven_time.new()
  let gate = late_sends_support.new_gate()
  let started =
    world_with_a_dagun_and_late_maps(
      tables: character_tables.shared(),
      time:,
      maps_reach: late_sends_support.slowing_sight(hold: fn() {
        late_sends_support.wait_at(gate:)
      }),
    )
  let TwoEntered(first:, second:, seen_second:, ..) =
    two_players_enter_around_second(
      started:,
      first_class: 4,
      level: 1,
      around_second: Around(
        before_second: fn() { late_sends_support.shut(gate:) },
        after_second_entry: fn() { late_sends_support.open(gate:) },
      ),
    )
  let created = case game_client.player_created_in(frames: [seen_second]) {
    Ok(created) -> created
    Error(Nil) ->
      panic as "the frame given as the second player's create is a player's, not the Dagun's"
  }
  assert list.any(created.tail.casts, fn(cast) {
    cast.spell4_id == game_connection_support.sprint_spell
  })
    as "the second unit sprinted at its Begin, before the map's notice reached it, so its create lists the sprint and no start follows"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
