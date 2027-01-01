//// The route bot's fights on a whole server: the client's tables, the real ground and four
//// spawn rows of the world database (the folder's NOTICE).

import bots/fight_plan
import bots/game_client
import bots/route_bot/bot_state
import bots/route_bot/hearing
import bots/telegraph_step
import data/world/terrain_support
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/shared/spell/spell_plan
import gleam/bool
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import pog
import support/already_there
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
        outfit: route_bot_support.NoviceSet,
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
        outfit: route_bot_support.NoviceSet,
        level: 10,
        world_id: 22,
        world_zone_id: 588,
        position: #(-4565.11, -937.5377, -1049.614),
        creature: 24_145,
      ),
    ),
  ]
  let _told = fights_won(world:, rows:)
  Nil
}

// Whole server: the strikes of two creatures and the bot's answer to each meet only there
pub fn the_route_bot_kills_every_unit_that_strikes_it_at_level_46_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  // The retail record lists Maelstrom (Spell4 51993, nine circles of 10 m on itself) for the
  // Pummeler (Jabbithole /npcs/grimrock-pummeler, captured 20170915173525). A run on the real
  // data imports it; this world has only the migrations' rows, so the row is put in here.
  let world =
    quest_walk_support.start_whole_with(folder:, add: fn(db) {
      let assert Ok(_) =
        pog.query(
          "insert into creature_special (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, source) values (52863, 51993, 0, 10000, 'server_choice', 'retail_record')",
        )
        |> pog.execute(on: db)
        as "the Pummeler's Maelstrom is put in"
      Nil
    })
  // 52863 stands 11.5 m from a 52841 (Grimvault).
  let rows = [
    #(
      "an Exile Medic of level 46 at a Devastator, which hunts the Pummeler beside it",
      route_bot_support.Fight(
        number: 3,
        name: "Fight Grimvault",
        creation_id: 477,
        outfit: route_bot_support.LevelGear,
        level: 46,
        world_id: 1061,
        world_zone_id: 2752,
        position: #(235.9, -966.5, -3506.0),
        creature: 52_863,
      ),
    ),
  ]
  let told = fights_won(world:, rows:)
  assert list.any(told, fn(one) {
    one == bot_state.Telegraph(spell4_id: 51_993, came: telegraph_step.LeftIt)
  })
    as "the bot walks out of at least one strike of the Maelstrom"
}

/// Each fight fought on the world, which then stops: the bot lives, the creature is dead, and
/// so is every unit that struck the bot. It gives what the bots told of their fights.
fn fights_won(
  world world: quest_walk_support.World,
  rows rows: List(#(String, route_bot_support.Fight)),
) -> List(bot_state.Told) {
  let told = process.new_subject()
  let fought =
    list.map(rows, fn(row) {
      #(
        row,
        route_bot_support.fight_with(world:, fight: row.1, changed: fn(env) {
          bot_state.Env(..env, told: process.send(told, _))
        }),
      )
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
    assert hearing.kills_since(
        units:,
        creatures: [fight.creature],
        before: dict.new(),
      )
      >= 1
      as { name <> ": the creature is dead" }
    assert list.filter(strikers(fought), fn(unit) {
        !dict.has_key(units.deaths, unit)
      })
      == []
      as { name <> ": every unit that struck the bot is dead" }
  })
  already_there.drained(
    from: told,
    because: "the runs' own process told each thing it did",
  )
}

/// Spell4Base 38017, the Warrior's Kick, whose Spell4.spellCoolDown is 20,000 ms, and 37968,
/// its Rampage.
const kick_base = 38_017

const rampage_base = 37_968

/// The bot's rows of Kick changed, so that it takes the ability for ready early: its next
/// turn 786 ms after the press, then a free strike every 750 ms, and its own recharge over at
/// 19,166 ms. So its second Kick is pressed 19,536 ms after the first, 464 ms before the
/// server's recharge ends and inside the 500 ms the server holds a press for (`0x1403b14c0`).
/// Rampage is left unpressed (a method the turn rule never presses), so no other press moves
/// the clock between. The server's rows are the client's.
fn pressing_kick_early(env: bot_state.Env) -> bot_state.Env {
  let kick = spell_of(env.rows, kick_base)
  let early =
    spell_plan.Spell(
      ..kick,
      cooldown_ms: 19_000,
      global_cooldown: spell_plan.GlobalCooldown(
        ..kick.global_cooldown,
        starts_for_ms: Some(786),
      ),
    )
  let unpressed =
    spell_plan.Spell(
      ..spell_of(env.rows, rampage_base),
      method: spell_plan.ChargeRelease,
    )
  bot_state.Env(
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
      outfit: route_bot_support.NoviceSet,
      level: 6,
      world_id: 426,
      world_zone_id: 602,
      position: #(4399.587, -699.1951, -5131.237),
      creature: 12_526,
    )
  let advanced = process.new_subject()
  let fought =
    route_bot_support.fight_with(world:, fight:, changed: fn(env) {
      let env = pressing_kick_early(env)
      bot_state.Env(..env, advance: fn(ms) {
        process.send(advanced, ms)
        env.advance(ms)
      })
    })
  quest_walk_support.stop(world:)
  assert hearing.kills_since(
      units: heard(fought),
      creatures: [fight.creature],
      before: dict.new(),
    )
    == 1
    as "the held press was answered and the fight went on to the creature's death"
  assert list.contains(
    already_there.drained(
      from: advanced,
      because: "the bot moved the clock in this process",
    ),
    500,
  )
    as "a press was held, and the bot waited the queue window out"
}

/// The units whose casts did damage on the bot.
fn strikers(fought: route_bot_support.Fought) -> List(Int) {
  let events = game_client.fight_in(frames: fought.frames)
  let casters =
    list.fold(events, dict.new(), fn(casters, event) {
      case event {
        game_client.Started(cast_id:, caster_unit_id:, ..) ->
          dict.insert(casters, cast_id, caster_unit_id)
        _ -> casters
      }
    })
  list.filter_map(events, fn(event) {
    case event {
      game_client.Went(cast_id:, targets:) -> {
        use <- bool.guard(
          when: list.flatten(list.key_filter(targets, fought.own)) == [],
          return: Error(Nil),
        )
        dict.get(casters, cast_id)
      }
      _ -> Error(Nil)
    }
  })
  |> list.unique
  |> list.filter(fn(unit) { unit != fought.own })
}

/// What the run's frames tell of the units.
fn heard(fought: route_bot_support.Fought) -> bot_state.Units {
  hearing.hear(units: bot_state.no_units(), frames: fought.frames)
}
