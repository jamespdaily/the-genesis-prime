//// The creature a guild perk calls, on the map. Expected values come from these places.
//// - GuildPerk row 27: the Mobile Guild Bank, spell 52770. Spell4Effects of spell 52770:
////   effect type 21, creature 51698, for 600000 ms.
//// - `0x140479560`: the client marks a unit as a guild banker when its Creature2
////   activationFlags hold bit 0x8000, which row 51698's do.
//// - Creature2.51698: faction 219, of which the client's hostility rules make no side an
////   enemy.

import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/interaction
import genesis_prime/data/table/id.{Creature2Id, RaceId}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_facts
import gleam/dict
import gleam/list
import gleam/option.{Some}
import support/character_tables
import support/facts_support
import support/map_spawn_support as spawns
import tools/owned_test

/// The Mobile Guild Bank's perk, and its creature.
const mobile_bank_perk = 27

const mobile_bank = 51_698

const ten_minutes_ms = 600_000

pub fn guild_mobile_bank_opens_the_bank_and_leaves_after_ten_minutes_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert Some(summon) =
    guild_perk_bonus.summon(tables:, perk: mobile_bank_perk)
  assert summon
    == guild_perk_bonus.Summon(
      creature_id: Creature2Id(mobile_bank),
      lasts_ms: ten_minutes_ms,
    )

  let #(state, _) = spawns.started(at: [])
  let #(state, _) = spawns.join(state:, at_ms: 5100, connection: 1, x: 0.0)
  let #(state, taken) =
    spawns.summon_lasting(
      state:,
      at_ms: 6000,
      caller: 50,
      connection: 1,
      creature_id: summon.creature_id,
      lasts_ms: summon.lasts_ms,
    )
  let assert [#(watch, creature)] = spawns.starts(taken)
    as "the bank starts at the player"
  let assert [#(end_timer, _)] =
    list.filter(spawns.timers(taken), fn(timer) { timer.1 == ten_minutes_ms })
    as "a timer for its end"

  // The player who called it may bank at it: its guild bank window passes the click's check.
  let player =
    interaction_player.Player(
      race_id: RaceId(1),
      faction: player_faction.Dominion,
      place: spawns.at(0.0),
      level: 1,
    )
  let unit =
    unit_facts.Creature(talkable: unit_facts.Talkable(
      creature_id: Creature2Id(mobile_bank),
      faction_id: 219,
      checklist_index: 0,
      place: spawns.at(0.0),
      hit_radius: 0.5,
      alive: True,
      hostile_to: Hostile(exile: False, dominion: False),
      held: [],
      event_talk: False,
    ))
  assert interaction.guild_banker_held(
    window: Some(interaction.GuildBanker(unit_id: creature.unit_id)),
    player:,
    facts: unit_facts.Facts(
      ..facts_support.none(),
      units: dict.from_list([#(creature.unit_id, unit)]),
    ),
    tables:,
  )

  // Ten minutes on, it is told to leave, and its spawn is dropped when it has.
  let #(state, _) = spawns.start_settled(state:, at_ms: 6000, spawn: -1)
  let #(state, over) =
    spawns.start_settled(state:, at_ms: 6000 + ten_minutes_ms, spawn: end_timer)
  assert spawns.creature_sends(over) == [#(creature.unit_id, "Retire")]
  let #(state, _) =
    spawns.creature_ended(state:, at_ms: 6000 + ten_minutes_ms, watch:)
  assert map.run_spawn(state:, spawn: SpawnId(-1)) == Error(Nil)
}
