//// The run of the expedition The Gauntlet (the client's PublicEvent 446, World 2183) by the
//// map's event rule (`genesis_prime/map/public_event`): inputs in, what each player is told
//// out, and who of each side can attack whom. Expected values come from these places.
////
//// - PublicEventObjective 1869 and 1871 are of type 14 (KillClusterTargetGroup) with count 1,
////   and TargetGroup 6863 lists the three of the Goon Squad (Creature2 48588, 48589 and
////   48591) and 6865 the two of Slice and Dice (48557 and 48558). 1874 is of type 0 with
////   count 1, and TargetGroup 6867 lists Shock King (48554).
//// - PublicEventObjective 1914 and 1915, the talks with Judge Kain (48945) and Agent Lex
////   (48950), hold the flag that ends the event won.
//// - A marker is the client's WorldLocation2 row of its goal: the airlock 38909, the Swarm
////   Pit 39001, the Chamber of Choices 39559, the Faction Friction Arena 38893 and the Main
////   Event Arena 39109. The group lands at 38910.
//// - The order of the steps and the three creatures goal 1854 names are bezgelor's.
//// - Faction2Relationship 770 and 685 make a Dominion player Friendly to faction 170 and
////   Hostile to 171, and 686 and 771 an Exile player Hostile to 170 and Friendly to 171.

import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/table/id.{PublicEventObjectiveId}
import genesis_prime/data/world/dungeon_event.{Counted, Used}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{type Input, type State, Dead} as events
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/public_event/news
import genesis_prime/shared/unit/faction_level
import gleam/int
import gleam/list
import support/content_support
import support/database_support
import support/dungeon_walk_support as walk
import support/fixture_tables
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

const pilot = 48_580

const goon_squad = [48_588, 48_589, 48_591]

const slice_and_dice = [48_557, 48_558]

const shock_king = 48_554

const door_locks = [48_682, 48_683, 48_684]

/// The team a Dominion player cannot attack and an Exile player can, and the other one.
const dominion_team = [48_689, 48_695, 48_697]

const exile_team = [48_721, 48_723, 48_728]

const judge_kain = 48_945

const agent_lex = 48_950

fn units(creature_ids: List(Int)) -> List(target_group.Unit) {
  list.map(creature_ids, news_of.creature(_, 218))
}

fn loaded(number: Int) -> Input {
  news_of.loaded(number, at(537.47, -506.15))
}

fn at(x: Float, z: Float) {
  place_support.at(world_id: 2183, world_zone_id: 1, x:, y: 0.0, z:)
}

/// Event 446 with a talk with the pilot and then the goal, over the pilot and these units,
/// after the pilot's player has loaded.
fn before_the_goal(goal: Int, stored: List(Int)) -> State {
  let state =
    walk.over_units(
      world_id: 2183,
      event_id: 446,
      steps: [
        [Used(PublicEventObjectiveId(1821))],
        [Counted(PublicEventObjectiveId(goal))],
      ],
      stored: units([pilot, ..stored]),
    )
  news_of.run_at_once(state, [loaded(1)]).0
}

pub fn a_squad_goal_is_done_when_its_whole_squad_is_dead_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row: the goal, the stored units, the dead before the goal opens, those after it,
  // and the status and count player 1 is told of last.
  [
    #("1 of the 3 Goons", 1869, goon_squad, [], [48_588], #(Active, 0)),
    #("2 of the 3", 1869, goon_squad, [], [48_588, 48_589], #(Active, 0)),
    #("all 3", 1869, goon_squad, [], goon_squad, #(Succeeded, 1)),
    #("1 of Slice and Dice", 1871, slice_and_dice, [], [48_557], #(Active, 0)),
    #("both", 1871, slice_and_dice, [], slice_and_dice, #(Succeeded, 1)),
    #(
      "a death before the goal opens",
      1869,
      goon_squad,
      [48_588],
      [48_589, 48_591],
      #(Succeeded, 1),
    ),
    #(
      "a death before the goal opens, one still alive",
      1869,
      goon_squad,
      [48_588],
      [48_589],
      #(Active, 0),
    ),
    #(
      "one death of a type 0 goal with two stored",
      1874,
      [shock_king, shock_king],
      [],
      [shock_king],
      #(Succeeded, 1),
    ),
  ]
  |> list.each(fn(row) {
    let #(why, goal, stored, before, after, expected) = row
    let state = before_the_goal(goal, stored)
    let #(state, _) = news_of.run_at_once(state, [Dead(units(before))])
    let #(state, opened) =
      news_of.run_at_once(state, walk.uses(units([pilot]), from: 1))
    let #(_, counted) =
      news_of.run_at_once(state, [Dead(units(list.append(before, after)))])
    let assert Ok(told) = walk.stands(list.append(opened, counted), goal) as why
    assert #(why, told) == #(why, expected)
  })
}

pub fn a_squad_goal_with_no_squad_does_not_run_test() -> Nil {
  use <- owned_test.run(60_000)
  [
    #("the Goon Squad is stored", goon_squad, False),
    #("nobody of the Goon Squad is stored", [], True),
  ]
  |> list.each(fn(row) {
    let #(why, stored, empty) = row
    let state =
      walk.over_units(
        world_id: 2183,
        event_id: 446,
        steps: [[Counted(PublicEventObjectiveId(1869))]],
        stored: units([pilot, ..stored]),
      )
    assert #(why, events.is_empty(state)) == #(why, empty)
  })
}

/// Whether the event holds the stored unit of the creature out of the world.
fn held(
  state: State,
  stored: List(target_group.Unit),
  creature_id: Int,
) -> Bool {
  let assert [unit] = walk.first(stored, [creature_id], 1)
  events.held(state:, unit:, spawn: SpawnId(1))
}

/// Each of these creatures is held until the goal `goal` opens, which `after` has and
/// `before` has not.
fn stands_from(
  before: State,
  after: State,
  stored: List(target_group.Unit),
  creature_ids: List(Int),
  goal: Int,
) -> Nil {
  list.each(creature_ids, fn(id) {
    let why = int.to_string(id) <> " stands from " <> int.to_string(goal)
    assert #(why, held(before, stored, id), held(after, stored, id))
      == #(why, True, False)
  })
}

/// The state once the units have died too, with the dead of the run so far.
fn slain(
  state: State,
  dead: List(target_group.Unit),
  more: List(target_group.Unit),
) {
  let dead = list.append(dead, more)
  let #(state, news) = news_of.run_at_once(state, [Dead(dead)])
  #(state, news, dead)
}

fn walked_to(state: State, x: Float, z: Float) {
  news_of.run_at_once(state, [news_of.moved(1, at(x, z))])
}

pub fn the_gauntlet_goes_from_the_pilot_to_a_judge_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, stored) = walk.over_stored_rows(world_id: 2183)
  assert !events.is_empty(state) as "the stored rows make a run"
  let #(start, news) = news_of.run_at_once(state, [loaded(1)])
  assert walk.stands(news, 1821) == Ok(#(Active, 0))

  // Pilot Taboro, then the shuttle's airlock.
  let #(state, news) =
    news_of.run_at_once(
      start,
      walk.uses(walk.first(stored, [pilot], 1), from: 1),
    )
  assert walk.stands(news, 1821) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1818) == Ok(#(Active, 0))
  let #(state, news) = walked_to(state, 523.08, -507.94)
  assert walk.stands(news, 1818) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1819) == Ok(#(Active, 0))

  // The group lands at the arenas, and the 3 Door Locks stand from then on.
  let #(locks_open, news) = walked_to(state, -1006.84, 1187.99)
  assert walk.stands(news, 1819) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1837) == Ok(#(Active, 0))
  stands_from(state, locks_open, stored, door_locks, 1837)
  let #(state, news) =
    news_of.run_at_once(
      locks_open,
      walk.uses(walk.first(stored, door_locks, 3), from: 10),
    )
  assert walk.stands(news, 1837) == Ok(#(Succeeded, 3))
  assert walk.stands(news, 1842) == Ok(#(Active, 0))

  // The Swarm Pit.
  let #(pit, news) = walked_to(state, -1007.08, 1063.78)
  assert walk.stands(news, 1842) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1854) == Ok(#(Active, 0))
  stands_from(state, pit, stored, [48_461, 48_765, 48_793], 1854)
  let #(state, news, dead) =
    slain(pit, [], walk.first(stored, [48_461, 48_765, 48_793], 3))
  assert walk.stands(news, 1854) == Ok(#(Succeeded, 3))
  assert walk.stands(news, 1977) == Ok(#(Active, 0))

  // The Chamber of Choices, then the Faction Friction Arena.
  let #(state, news) = walked_to(state, -1007.16, 967.06)
  assert walk.stands(news, 1977) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1857) == Ok(#(Active, 0))
  let #(arena, news) = walked_to(state, -1048.82, 967.04)
  assert walk.stands(news, 1857) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1835) == Ok(#(Active, 0))
  stands_from(
    state,
    arena,
    stored,
    list.append(dominion_team, exile_team),
    1835,
  )
  // An Exile player's three.
  let #(state, news, dead) =
    slain(arena, dead, walk.first(stored, dominion_team, 3))
  assert walk.stands(news, 1835) == Ok(#(Succeeded, 3))
  assert walk.stands(news, 1858) == Ok(#(Active, 0))

  // The Main Event Arena: the Goon Squad, Slice and Dice, Shock King.
  let #(main_event, news) = walked_to(state, -1007.35, 881.15)
  assert walk.stands(news, 1858) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1869) == Ok(#(Active, 0))
  stands_from(state, main_event, stored, goon_squad, 1869)
  let #(one_down, news, dead_one) =
    slain(main_event, dead, walk.first(stored, [48_591], 1))
  assert walk.stands(news, 1869) != Ok(#(Succeeded, 1))
    as "one Goonbot does not finish the squad's goal"
  assert held(one_down, stored, 48_557)
  let #(state, news, dead) =
    slain(one_down, dead_one, walk.first(stored, [48_588, 48_589], 2))
  assert walk.stands(news, 1869) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1871) == Ok(#(Active, 0))
  stands_from(main_event, state, stored, slice_and_dice, 1871)
  let before_shock_king = state
  let #(state, news, dead) =
    slain(state, dead, walk.first(stored, slice_and_dice, 2))
  assert walk.stands(news, 1871) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1874) == Ok(#(Active, 0))
  stands_from(before_shock_king, state, stored, [shock_king], 1874)
  let #(judges, news, _) =
    slain(state, dead, walk.first(stored, [shock_king], 1))
  assert walk.stands(news, 1874) == Ok(#(Succeeded, 1))
  assert walk.stands(news, 1914) == Ok(#(Active, 0))
  assert walk.stands(news, 1915) == Ok(#(Active, 0))
  stands_from(state, judges, stored, [judge_kain], 1914)
  stands_from(state, judges, stored, [agent_lex], 1915)

  // Each judge alone ends the event, won.
  list.each([judge_kain, agent_lex], fn(judge) {
    let #(_, news) =
      news_of.run_at_once(
        judges,
        walk.uses(walk.first(stored, [judge], 1), from: 20),
      )
    let ends =
      list.filter_map(news, fn(one) {
        case one.1 {
          news.Ended(end:) -> Ok(end.won)
          _ -> Error(Nil)
        }
      })
    assert #(judge, ends) == #(judge, [True])
  })
}

pub fn each_side_of_the_gauntlet_can_attack_the_other_team_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let tables = fixture_tables.shared()
  let assert Ok(rows) =
    content_creature_faction.rows(db: content_support.connect(database:))
    as "the creature_faction rows read back"
  let assert Ok(factions) = creature_faction.select(rows:, tables:)
  let spawns = content_support.stored_spawns(database:)
  let levels = faction_level.of(tables:)
  let attackable = fn(player, creature_id) {
    let assert Ok(row) =
      list.find(spawns, fn(row) {
        row.world_id == 2183 && row.creature_id == creature_id
      })
      as { "a stored spawn of " <> int.to_string(creature_id) }
    faction_level.attackable_by(
      levels:,
      player:,
      unit: creature_faction.faction_for(
        factions:,
        creature2_id: creature_id,
        own: row.faction_id,
      ),
    )
  }
  let bosses = [shock_king, ..list.append(goon_squad, slice_and_dice)]
  // Each row: the player's side, the creatures, and whether each can be attacked.
  [
    #("an Exile", faction_level.exile_faction, dominion_team, True),
    #("an Exile", faction_level.exile_faction, exile_team, False),
    #("an Exile", faction_level.exile_faction, bosses, True),
    #("a Dominion player", faction_level.dominion_faction, exile_team, True),
    #("a Dominion player", faction_level.dominion_faction, dominion_team, False),
    #("a Dominion player", faction_level.dominion_faction, bosses, True),
  ]
  |> list.each(fn(row) {
    let #(who, player, creature_ids, expected) = row
    list.each(creature_ids, fn(id) {
      assert #(who, id, attackable(player, id)) == #(who, id, expected)
    })
  })
}
