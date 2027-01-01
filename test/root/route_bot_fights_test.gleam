//// The route bot's fights on a whole server: the client's tables, the real ground and two
//// spawn rows of the world database (the folder's NOTICE).

import bots/fight_plan
import bots/game_client
import bots/tutorial_bot
import data/world/terrain_support
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/client_tables
import support/quest_walk_support
import support/route_bot_support
import tools/owned_test
import unitest

const folder = "test/fixture/world_data_bot_fights"

// Whole server: the heal, the class resource and the creature's swing meet only there
pub fn the_route_bot_wins_each_fight_at_its_quests_level_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  let world = quest_walk_support.start_whole(folder:)
  // Each row: what it is, and the fight. 12526 is quest 3487's third kill (quest of level 5);
  // 24145 is the weakest of quest 3509's kills.
  let rows = [
    #(
      "an Exile Medic of level 6 and a Ruinator of level 6",
      route_bot_support.Fight(
        number: 1,
        name: "Fight Exile",
        creation_id: 477,
        level: 6,
        world_id: 426,
        world_zone_id: 602,
        position: #(4399.587, -699.1951, -5131.237),
        creature: 12_526,
      ),
    ),
    #(
      "a Dominion Medic of level 10 and an Aurin caster of level 11",
      route_bot_support.Fight(
        number: 2,
        name: "Fight Dominion",
        creation_id: 489,
        level: 10,
        world_id: 22,
        world_zone_id: 588,
        position: #(-4565.11, -937.5377, -1049.614),
        creature: 24_145,
      ),
    ),
  ]
  let fought =
    list.map(rows, fn(row) {
      #(row, route_bot_support.fight(world:, fight: row.1))
    })
  quest_walk_support.stop(world:)
  list.each(fought, fn(entry) {
    let #(#(name, fight), fought) = entry
    let assert Ok(played) = fought.played
      as { name <> ": " <> string.inspect(fought.played) }
    assert played.stopped == None as { name <> ": no stop" }
    let units = heard(fought)
    assert !dict.has_key(units.deaths, fought.own)
      as { name <> ": the bot lives" }
    assert tutorial_bot.kills_since(
        units:,
        creatures: [fight.creature],
        before: dict.new(),
      )
      >= 1
      as { name <> ": the creature is dead" }
  })
}

/// Spell4Base 38017, the Warrior's Kick, whose Spell4.spellCoolDown is 20,000 ms, and 37968,
/// its Rampage.
const kick_base = 38_017

const rampage_base = 37_968

/// How long after an accepted Kick the bot of this test presses it again: 450 ms before the
/// server's recharge ends, inside the 500 ms the server holds a press for (`0x1403b14c0`).
const pressed_again_after_ms = 19_550

/// The bot's own rows changed, so that it takes Kick for ready early: no recharge of its own,
/// and its next turn `pressed_again_after_ms` after the press. Rampage is left unpressed (a
/// method the turn rule never presses), so no other press moves the clock between. The
/// server's rows are the client's.
fn pressing_kick_early(env: tutorial_bot.Env) -> tutorial_bot.Env {
  let kick = spell_of(env.rows, kick_base)
  let early =
    spell_plan.Spell(
      ..kick,
      cooldown_ms: 1,
      global_cooldown: spell_plan.GlobalCooldown(
        ..kick.global_cooldown,
        starts_for_ms: Some(pressed_again_after_ms),
      ),
    )
  let unpressed =
    spell_plan.Spell(
      ..spell_of(env.rows, rampage_base),
      method: spell_plan.ChargeRelease,
    )
  tutorial_bot.Env(
    ..env,
    rows: fight_plan.Rows(
      ..env.rows,
      plans: env.rows.plans
        |> dict.insert(kick_base, early)
        |> dict.insert(rampage_base, unpressed),
    ),
  )
}

fn spell_of(rows: fight_plan.Rows, base: Int) -> spell_plan.Spell {
  let assert Ok(spell) = spell_plan.in_plans(rows.plans, Spell4BaseId(base))
    as "the plans hold the ability"
  spell
}

// Whole server: the server's hold of a press and the clock the bot moves meet only there
pub fn a_press_held_for_the_end_of_a_recharge_gets_its_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  let world = quest_walk_support.start_whole(folder:)
  let fight =
    route_bot_support.Fight(
      number: 1,
      name: "Held Press",
      creation_id: 520,
      level: 6,
      world_id: 426,
      world_zone_id: 602,
      position: #(4399.587, -699.1951, -5131.237),
      creature: 12_526,
    )
  let fought =
    route_bot_support.fight_with(world:, fight:, changed: pressing_kick_early)
  quest_walk_support.stop(world:)
  // The two presses of Kick, client cast ids 1 and 2: a held press is answered at its cast.
  let confirmed =
    list.filter_map(game_client.casts_in(frames: fought.frames), fn(event) {
      case event {
        game_client.CastConfirmed(client_cast_id:, ..) -> Ok(client_cast_id)
        _ -> Error(Nil)
      }
    })
  assert confirmed == [1, 2]
    as "the second Kick, held 450 ms, was answered at the recharge's end"
  assert tutorial_bot.kills_since(
      units: heard(fought),
      creatures: [fight.creature],
      before: dict.new(),
    )
    == 1
    as "the fight went on to the creature's death"
}

/// What the run's frames tell of the units.
fn heard(fought: route_bot_support.Fought) -> tutorial_bot.Units {
  tutorial_bot.hear(
    units: tutorial_bot.Units(
      creatures: dict.new(),
      others: dict.new(),
      spent: set.new(),
      dead: set.new(),
      deaths: dict.new(),
      fighting: set.new(),
      factions: dict.new(),
    ),
    frames: fought.frames,
  )
}
