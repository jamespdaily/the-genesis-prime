//// The route bot's change of leg on a whole server. The fare's rule and the ride's cast are
//// the rapid transport's own tests; what only the bot does is play on in the world it arrives
//// in.

import bots/route_bot
import bots/route_bot/report
import character/character_loot_support
import genesis_prime/character/character_settings.{QuestRules, Rules}
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import pog
import support/already_there
import support/character_rule_driver_support as driver
import support/character_tables
import support/client_tables
import support/content_support
import support/message_support
import support/quest_support
import support/quest_walk_support
import support/route_bot_support
import tools/owned_test
import unitest

// Whole server: the ride moves the character to another world's map, and only a started server gives the bot that world's entry, its unit and its control to go on with
/// A level 40 Medic made ready in Algoroc (World 51), where this world stands no creature,
/// with a next leg at TaxiNode 195 (World 1061, fare 54670: the rapid transport test's own).
/// The fare is granted, the bot rides, and it takes its next turn in World 1061.
pub fn after_a_ride_the_route_bot_plays_on_in_the_new_world_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(algoroc) =
    list.find(route_bot.legs(side: route_bot.Exile), fn(leg) { leg.level == 6 })
    as "the Exile's route has its level 6 leg"
  let far =
    route_bot.Leg(
      side: route_bot.Exile,
      zone: 1843,
      name: "TaxiNode 195",
      world: 1061,
      level: 40,
      node: Some(195),
      fare: 54_670,
      exit: None,
    )
  let stood = process.new_subject()
  let world =
    quest_walk_support.start(folder: quest_walk_support.fixture_folder)
  let ending =
    route_bot_support.play(
      world:,
      play: route_bot_support.Play(
        creation_id: 477,
        name: "Zed Qu",
        prepared: Some(#(algoroc, 40)),
        onward: fn(leg) {
          case leg == algoroc {
            True -> Some(far)
            False -> None
          }
        },
        limits: route_bot.Limits(
          quests: None,
          minutes: 2,
          one_leg: False,
          grant_fare: True,
        ),
        done: [],
        only: None,
      ),
      tell: fn(_) { Nil },
      stood: fn(standing) { process.send(stood, standing) },
    )
  quest_walk_support.stop(world:)
  assert ending
    == report.RuleStopped(route_bot.LevelShort(why: route_bot.NoPrey))
    as string.inspect(ending)
  let turns =
    already_there.drained(
      from: stood,
      because: "the route's turns were taken in this process",
    )
  assert list.any(turns, fn(standing) {
    standing.leg == 1 && standing.world == 1061
  })
    as { "a turn in the new world: " <> string.inspect(turns) }
}

// Whole server: the sets a creature carries come from the content load of the report world
/// The report world's connections hold the load's creature sets, so a kill goal by creature
/// set counts there: Quest2 4536's objective 6176 (type 8, TargetGroup 1584 of type 9)
/// counts a kill of Creature2 16632, one of four, 250 thousandths (the rule's own test).
pub fn a_kill_goal_by_creature_set_counts_in_the_report_world_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let world =
    quest_walk_support.start(folder: quest_walk_support.fixture_folder)
  let creature_sets = world.started.settings.game.settings().creature_sets
  quest_walk_support.stop(world:)
  let #(entered, rules) =
    driver.a_player_in(tables: character_tables.shared(), level: 3, quests: [
      quest_support.accepted(quest_id: 4536, progress: [0, 0]),
    ])
  let rules = Rules(..rules, quests: QuestRules(..rules.quests, creature_sets:))
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_kill_of(creature: 16_632, from: entered.unit.address),
    ])
  assert character_loot_support.quest_frames(outs:)
    == [
      message_support.quest_progress_frame(quest: 4536, index: 0, progress: 250),
    ]
}

/// Gives each character made from now on achievement 1296, Northern Wilds' last boss.
fn hold_the_last_boss(db: pog.Connection) -> Nil {
  list.each(
    [
      "create function hold_the_last_boss() returns trigger language plpgsql as $$ begin insert into character_achievement (character_id, achievement_id, word_a, word_b, completed_filetime) values (new.character_id, 1296, 1, 0, 133000000000000000); return new; end $$",
      "create trigger hold_the_last_boss after insert on character for each row execute function hold_the_last_boss()",
    ],
    fn(sql) {
      let assert Ok(_) = pog.query(sql) |> pog.execute(db) as sql
      Nil
    },
  )
}

// Whole server: the achievement the play tells, the yes and the new map's sources meet only on a started server
/// A level 6 Medic made ready in Northern Wilds (World 426) with its last boss's achievement,
/// on a world that stands the exit (Creature2 27196) and nothing else there. It takes its
/// next turn in Algoroc (World 51).
pub fn after_an_exit_the_route_bot_plays_on_in_the_next_zone_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert [northern_wilds, ..] = route_bot.start_legs(side: route_bot.Exile)
    as "the Exile's first start leg is Northern Wilds"
  let stood = process.new_subject()
  let world =
    quest_walk_support.start_adding(
      folder: content_support.fixture_folder,
      add: fn(db) {
        quest_walk_support.stand_the_northern_wilds_exit(db)
        hold_the_last_boss(db)
      },
    )
  let ending =
    route_bot_support.play(
      world:,
      play: route_bot_support.Play(
        creation_id: 477,
        name: "Zed Qu",
        // The leg has no taxi node and this world no giver to begin at, so it is begun at
        // Algoroc's node's place, and walks from there to the exit.
        prepared: Some(#(route_bot.Leg(..northern_wilds, node: Some(38)), 6)),
        onward: route_bot.onward,
        limits: route_bot.Limits(
          quests: None,
          minutes: 2,
          one_leg: False,
          grant_fare: False,
        ),
        done: [],
        only: None,
      ),
      tell: fn(_) { Nil },
      stood: fn(standing) { process.send(stood, standing) },
    )
  quest_walk_support.stop(world:)
  let turns =
    already_there.drained(
      from: stood,
      because: "the route's turns were taken in this process",
    )
  assert list.any(turns, fn(standing) {
    standing.leg == 1 && standing.world == 51
  })
    as {
      "a turn in the next zone: "
      <> string.inspect(ending)
      <> " "
      <> string.inspect(turns)
    }
}

// Whole server: the create request's answer is the server's
/// CharacterCreation rows 477 (race 1), 509 and 507: the look's labels and values that race 1
/// holds are no other race's, so the bot sends none.
pub fn the_route_bot_creates_a_character_of_any_race_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each([477, 509, 507], fn(creation_id) {
    // A server each: every character is made on the same new account.
    let world =
      quest_walk_support.start(folder: quest_walk_support.fixture_folder)
    route_bot_support.play(
      world:,
      play: route_bot_support.Play(
        creation_id:,
        name: "Zed Qu",
        prepared: None,
        onward: route_bot.onward,
        limits: route_bot.Limits(
          quests: Some(0),
          minutes: 1,
          one_leg: False,
          grant_fare: False,
        ),
        done: [],
        only: None,
      ),
      tell: fn(_) { Nil },
      stood: fn(_) { Nil },
    )
    quest_walk_support.stop(world:)
  })
}
