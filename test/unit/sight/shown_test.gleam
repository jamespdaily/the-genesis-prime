//// The picture of the units a client shows (`genesis_prime/unit/sight/shown`) and the
//// candidates an area takes from it. Expected values come from these places.
//// - A foe is a creature whose faction level toward the caster's player faction is
////   Hostile or Neutral, 7 or less; Friendly (8 to 10) is not attackable
////   (`0x1403ad540`, `Faction2Relationship.factionLevel`). The Virtual Battle Beast
////   (faction 1441) is hostile to Exiles and the Virtual Defense Dagun (1442) is
////   Friendly to them (`Creature2.73464`).
//// - No area strikes a dead unit, another player or the caster
////   (`Spell4ValidTargets.targetBitmask`, `Spell4Effects.targetFlags`).
//// - Dominion 166 and Exile 167 are the two player factions (`start_place`).

import character/world_entry_support
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/unit_property
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4BaseId}
import genesis_prime/data/table/spell4_base
import genesis_prime/data/world/combatant
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/shared/combat/area.{Candidate, Point, Pose}
import genesis_prime/shared/creature/creature_combat.{
  type Attackable, Attackable, Hostile,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/creature_turn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_faction.{Dominion, Exile}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/held_state
import genesis_prime/unit/sight/player_state.{type PlayerState, PlayerState}
import genesis_prime/unit/sight/shown.{ShownCreature, ShownPlayer}
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import root/unit_take_support
import shared/creature/spawn_support
import shared/quest/prerequisite_support
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support
import support/place_support
import support/player_state_support
import support/shown_creature_support
import tools/owned_test

/// The viewer of the pose tests: unit 500, standing at the origin.
/// A place in the live character's world at ground height 0.0.
fn standing(x x: Float, z z: Float) -> start_place.Place {
  place_support.at(world_id: 3460, world_zone_id: 6009, x:, y: 0.0, z:)
}

fn a_viewer() -> shown.Viewer {
  shown.Viewer(
    unit_id: 500,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    ),
  )
}

const both = Attackable(exile: True, dominion: True)

const not_exiles = Attackable(exile: False, dominion: True)

fn creature(
  x x: Float,
  attackable attackable: Attackable,
  alive alive: Bool,
) -> shown.Shown {
  ShownCreature(
    spawn_id: SpawnId(1),
    creature_id: Creature2Id(73_464),
    faction_id: 0,
    checklist_index: 0,
    path: creature_path.Standing(at: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x:,
      y: 0.0,
      z: -3.0,
    )),
    life: 4,
    alive:,
    hit_radius: 3.0,
    attackable:,
    hostile_to: Hostile(exile: False, dominion: False),
    in_combat: False,
    held: [],
    unit_states: [],
    face: option.None,
    faced_yaw: option.None,
    area_pickable: True,
  )
}

fn picture() -> shown.Picture {
  dict.from_list([
    #(1, creature(x: 1.0, attackable: both, alive: True)),
    #(2, creature(x: 2.0, attackable: both, alive: False)),
    #(3, ShownPlayer(state: player_state_support.a_player())),
    #(4, creature(x: 4.0, attackable: not_exiles, alive: True)),
    #(5, creature(x: 5.0, attackable: both, alive: True)),
    #(7, creature(x: 7.0, attackable: both, alive: True)),
  ])
}

pub fn each_shown_creature_holds_its_dead_flag_and_a_player_or_object_none_test() -> Nil {
  use <- owned_test.run(5000)
  assert shown.dead_creatures_of(picture: dict.insert(
      picture(),
      8,
      shown_creature_support.an_object(),
    ))
    == dict.from_list([
      #(1, False),
      #(2, True),
      #(4, False),
      #(5, False),
      #(7, False),
    ])
    as "creature 2 is shown dead and the others alive, and the player 3 and the object 8 hold no flag"
}

pub fn only_alive_hostile_or_neutral_creatures_other_than_the_caster_are_candidates_test() -> Nil {
  use <- owned_test.run(5000)
  assert shown.candidates(
      picture: picture(),
      faction: Exile,
      caster_unit_id: 7,
      now_ms: 0,
    )
    == [
      Candidate(
        unit_id: 1,
        at: Point(x: 1.0, z: -3.0),
        hit_radius: 3.0,
        health: 0,
        missing_health: 0,
      ),
      Candidate(
        unit_id: 5,
        at: Point(x: 5.0, z: -3.0),
        hit_radius: 3.0,
        health: 0,
        missing_health: 0,
      ),
    ]
    as "unit 2 is dead, 3 is a player, 4 is Friendly to Exiles (Friendly to Exiles), 7 is the caster; the Neutral unit 5 is struck"
}

pub fn a_creature_no_player_faction_may_attack_is_never_a_strike_candidate_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x1403ad540`: a player attacks a Hostile or Neutral unit, not a Friendly
  // one; a quest giver Friendly to both player factions has neither flag.
  let picture =
    dict.from_list([
      #(1, creature(x: 1.0, attackable: Attackable(False, False), alive: True)),
    ])
  list.each([Exile, Dominion], fn(faction) {
    assert shown.candidates(picture:, faction:, caster_unit_id: 7, now_ms: 0)
      == []
      as "the Friendly creature is no candidate for either faction"
  })
}

pub fn a_creature_drawn_as_a_lying_body_is_no_candidate_of_an_area_test() -> Nil {
  use <- owned_test.run(5000)
  // A creature drawn as a lying body (`Creature2.uiFlags.bit8`) is no pick of an area though
  // its faction is Hostile and attackable; unit 1, the same creature an area may pick, is the
  // control.
  let assert ShownCreature(..) as standing =
    creature(x: 3.0, attackable: both, alive: True)
  let picture =
    dict.from_list([
      #(1, standing),
      #(6, ShownCreature(..standing, area_pickable: False)),
    ])
  list.each([Exile, Dominion], fn(faction) {
    assert list.map(
        shown.candidates(picture:, faction:, caster_unit_id: 7, now_ms: 0),
        fn(candidate) { candidate.unit_id },
      )
      == [1]
      as "only the creature an area may pick is a candidate, for either faction"
  })
}

pub fn an_area_spell_whose_target_group_names_a_creature_that_never_fights_still_picks_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Base 21672 (a quest spell, Q6941) has targetGroupIdAoeGroup 3795, a type 1 group that
  // lists Creature2 32911 "Spiderweb - Q6941 - PEI B1 - HCon": flags bit 0 (a player cannot
  // target it), faction 988, no attack row of its own and no kill objective, so it never
  // fights. Which creatures an area may pick is the lying-body rule and the spell's own group,
  // not whether the creature fights, so the creature stays a candidate of the player faction
  // its faction lets attack it.
  let tables = character_tables.content_over(tables: character_tables.shared())
  let assert Ok(spell) = spell4_base.get(tables:, id: Spell4BaseId(21_672))
    as "the committed rows hold Spell4Base 21672"
  let group = spell4_base.target_group_id_aoe_group(spell).value
  let creature_id = 32_911
  assert list.contains(
    target_group.listed_creatures(tables:, group:),
    creature_id,
  )
    as "TargetGroup 3795 lists the creature"
  let assert [started] =
    spawn_support.started_over(tables:, rows: [
      spawn_support.creature_row_of(tables:, number: 1, creature_id:),
    ])
    as "the creature starts"
  assert !started.combat.fights as "the creature never fights"
  let assert ShownCreature(..) as standing =
    creature(x: 3.0, attackable: started.combat.attackable, alive: True)
  let picture =
    dict.from_list([
      #(
        1,
        ShownCreature(..standing, area_pickable: started.combat.area_pickable),
      ),
    ])
  assert list.any([Exile, Dominion], fn(faction) {
    list.map(
      shown.candidates(picture:, faction:, caster_unit_id: 7, now_ms: 0),
      fn(candidate) { candidate.unit_id },
    )
    == [1]
  })
    as "an area picks the creature its target group names, for the faction its faction lets attack it"
}

pub fn an_area_picks_a_creature_that_fights_on_sight_for_either_faction_and_not_an_untargetable_one_of_its_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // The Skeledroid Scrapper (Creature2 26326) is faction 219, Friendly to both player
  // factions, kill-named and targetable: the load makes it attackable by both. The Lifter
  // (Creature2 31320) is faction 219 and kill-named too but a player cannot target it
  // (flags bit 0), so it stays as its faction leaves it: attackable by no one.
  let shown_as = fn(spawn: creature_spawn.Spawn) {
    let assert ShownCreature(..) as standing =
      creature(x: 3.0, attackable: spawn.combat.attackable, alive: True)
    ShownCreature(..standing, area_pickable: spawn.combat.area_pickable)
  }
  let scrapper = spawn_support.loaded(creature_id: 26_326, level: 1)
  let tables = fixture_tables.shared()
  let assert Ok(lifter_row) = creature2.get(tables, Creature2Id(31_320))
    as "the committed rows hold the Lifter"
  let #(lifter_attackable, _) =
    spawn.reach_of(
      levels: faction_level.build(tables:),
      kill_named: combatant.kill_named(tables, kills: set.new()),
      has_override: False,
      creature: lifter_row,
      faction_id: lifter_row.faction_id,
    )
  assert lifter_attackable == Attackable(exile: False, dominion: False)
    as "a player cannot target the Lifter, so its faction's levels leave it attackable by no one"
  let assert ShownCreature(..) as lifter_standing =
    creature(x: 3.0, attackable: lifter_attackable, alive: True)
  let lifter =
    ShownCreature(
      ..lifter_standing,
      area_pickable: scrapper.combat.area_pickable,
    )
  let picture = dict.from_list([#(1, shown_as(scrapper)), #(2, lifter)])
  list.each([Exile, Dominion], fn(faction) {
    assert list.map(
        shown.candidates(picture:, faction:, caster_unit_id: 7, now_ms: 0),
        fn(candidate) { candidate.unit_id },
      )
      == [1]
      as "an area picks the Scrapper for a player of either faction and not the Lifter"
  })
}

pub fn an_area_picks_a_plant_and_passes_over_an_iron_node_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first damage ability of each class strikes an area alone (the Warrior's Spell4
  // 70033), so a plant an area passed over would take no such blow. Creature2 38681 is a
  // Prickly Cactus of faction 988, and 18563 an Iron Node of faction 876.
  let tables = character_tables.content_tables()
  let node = fn(number, creature_id) {
    spawn.Row(
      ..spawn_support.creature_row_of(tables:, number:, creature_id:),
      entity_type: 5,
      health: option.Some(1000.0),
    )
  }
  let started =
    spawn_support.started_over(tables:, rows: [
      node(1, 38_681),
      node(2, 18_563),
    ])
  let picture =
    list.map(started, fn(one) {
      let SpawnId(number) = one.id
      let assert ShownCreature(..) as standing =
        creature(x: 3.0, attackable: one.combat.attackable, alive: True)
      #(
        number,
        ShownCreature(..standing, area_pickable: one.combat.area_pickable),
      )
    })
    |> dict.from_list
  assert dict.size(picture) == 2 as "both nodes start"
  list.each([Exile, Dominion], fn(faction) {
    assert list.map(
        shown.candidates(picture:, faction:, caster_unit_id: 7, now_ms: 0),
        fn(candidate) { candidate.unit_id },
      )
      == [1]
      as "an area picks the cactus and passes over the Iron Node"
  })
}

pub fn a_shown_static_object_has_a_place_and_is_never_a_candidate_or_a_life_test() -> Nil {
  use <- owned_test.run(5000)
  // A server choice of the static objects' design (the issue's "Design"
  // artifact): an object has no fight state, so no area strikes it.
  let picture = dict.insert(picture(), 6, shown_creature_support.an_object())
  list.each([Exile, Dominion], fn(faction) {
    assert !list.any(
      shown.candidates(picture:, faction:, caster_unit_id: 7, now_ms: 0),
      fn(candidate) { candidate.unit_id == 6 },
    )
      as "the object is no candidate for either faction"
  })
  let assert shown.ShownObject(place:, ..) = shown_creature_support.an_object()
    as "the support builds an object"
  assert shown.place_of(picture:, unit_id: 6, now_ms: 0) == Ok(place)
    as "an object stands where its 0x262 put it, which the arc of a cast at it reads"
  assert shown.life_of(picture:, unit_id: 6) == Error(Nil)
    as "an object is not a creature: no life to address"
}

pub fn the_faction_level_read_is_the_casters_own_test() -> Nil {
  use <- owned_test.run(5000)
  let for_dominion =
    shown.candidates(
      picture: picture(),
      faction: Dominion,
      caster_unit_id: 7,
      now_ms: 0,
    )
  assert for_dominion
    == [
      Candidate(
        unit_id: 1,
        at: Point(x: 1.0, z: -3.0),
        hit_radius: 3.0,
        health: 0,
        missing_health: 0,
      ),
      Candidate(
        unit_id: 4,
        at: Point(x: 4.0, z: -3.0),
        hit_radius: 3.0,
        health: 0,
        missing_health: 0,
      ),
      Candidate(
        unit_id: 5,
        at: Point(x: 5.0, z: -3.0),
        hit_radius: 3.0,
        health: 0,
        missing_health: 0,
      ),
    ]
    as "the creature's news says whom it may be attacked by: unit 4 may be attacked by the Dominion"
}

pub fn a_creature_marked_dead_by_its_news_is_no_longer_a_candidate_test() -> Nil {
  use <- owned_test.run(5000)
  let after = shown.with_alive(picture: picture(), unit_id: 1, alive: False)
  assert shown.candidates(
      picture: after,
      faction: Exile,
      caster_unit_id: 7,
      now_ms: 0,
    )
    == [
      Candidate(
        unit_id: 5,
        at: Point(x: 5.0, z: -3.0),
        hit_radius: 3.0,
        health: 0,
        missing_health: 0,
      ),
    ]
    as "a Died news sets alive false (opcode.0x88c)"
}

pub fn combat_news_marks_only_a_shown_creature_in_combat_test() -> Nil {
  use <- owned_test.run(5000)
  let with_object =
    dict.insert(picture(), 8, shown_creature_support.an_object())
  let assert Ok(ShownCreature(in_combat: before, ..)) = dict.get(with_object, 1)
  assert !before as "a creature is shown out of combat"
  let fighting =
    shown.with_in_combat(picture: with_object, unit_id: 1, in_combat: True)
  let assert Ok(ShownCreature(in_combat: marked, ..)) = dict.get(fighting, 1)
  assert marked
    as "a CombatState news with in_combat sets the creature's state until the next one (0x89a; the client's unit word 0x2ac, read by 0x14047a060)"
  assert dict.delete(fighting, 1) == dict.delete(with_object, 1)
    as "no other unit changes"
  let calm =
    shown.with_in_combat(picture: fighting, unit_id: 1, in_combat: False)
  assert calm == with_object as "the next news clears it"
  assert shown.with_in_combat(picture: with_object, unit_id: 8, in_combat: True)
    == with_object
    as "a static object has no fight state"
  assert shown.with_in_combat(picture: with_object, unit_id: 3, in_combat: True)
    != with_object
    as "another player's unit is marked in combat too (a_shown_players_state_is_set_by_the_news_a_viewer_takes_and_no_other_units_test)"
  assert shown.with_in_combat(
      picture: with_object,
      unit_id: 99,
      in_combat: True,
    )
    == with_object
    as "a unit that is not shown stays not shown"
}

// ---- a creature's pose, for a position condition ----

/// The place of a creature standing at x and z with the yaw 0.7 (the kind 14 yaw of its create
/// message, which nothing turns afterwards: `creature.facing`).
fn turned_place(x x: Float, z z: Float) -> start_place.Place {
  start_place.turned(
    place: place_support.at(world_id: 3460, world_zone_id: 5967, x:, y: 0.0, z:),
    facing: start_place.Facing(yaw: 0.7, pitch: 0.0, roll: 0.0),
  )
}

/// A creature standing at x and z, with no face and no held yaw.
fn facing_creature(x x: Float, z z: Float) -> shown.Shown {
  shown_creature_support.a_creature(
    at: turned_place(x:, z:),
    face: option.None,
    faced_yaw: option.None,
  )
}

pub fn a_standing_creatures_pose_is_its_place_and_the_yaw_of_its_0x262_test() -> Nil {
  use <- owned_test.run(5000)
  let picture = dict.from_list([#(1, facing_creature(x: 10.0, z: -20.0))])
  assert shown.pose_of(picture:, unit_id: 1, now_ms: 0, viewer: a_viewer())
    == Ok(Pose(at: Point(x: 10.0, z: -20.0), yaw: 0.7))
}

pub fn a_running_creatures_pose_is_where_its_path_puts_it_with_the_yaw_its_path_does_not_turn_test() -> Nil {
  use <- owned_test.run(5000)
  // A path of kind 4 moves a creature without turning it (`creature.facing`): from (0, 0)
  // to (0, -20) at 10 a second from 1000 ms, the creature faces its 0x262's yaw all along.
  let assert ShownCreature(path: standing, ..) as from =
    facing_creature(x: 0.0, z: 0.0)
  let start = creature_path.end(path: standing)
  let picture =
    dict.from_list([
      #(
        1,
        ShownCreature(
          ..from,
          path: creature_path.Running(
            from: start,
            via: [],
            to: start_place.moved(place: start, x: 0.0, y: 0.0, z: -20.0),
            started_ms: 1000,
            speed: 10.0,
          ),
        ),
      ),
    ])
  assert shown.pose_of(picture:, unit_id: 1, now_ms: 1000, viewer: a_viewer())
    == Ok(Pose(at: Point(x: 0.0, z: 0.0), yaw: 0.7))
    as "at its start"
  assert shown.pose_of(picture:, unit_id: 1, now_ms: 2000, viewer: a_viewer())
    == Ok(Pose(at: Point(x: 0.0, z: -10.0), yaw: 0.7))
    as "10 units along after a second, still facing 0.7"
  assert shown.pose_of(picture:, unit_id: 1, now_ms: 9000, viewer: a_viewer())
    == Ok(Pose(at: Point(x: 0.0, z: -20.0), yaw: 0.7))
    as "at its end"
}

pub fn a_thrown_creature_that_turns_has_the_yaw_of_its_turn_test() -> Nil {
  use <- owned_test.run(5000)
  // A throw's kind 14 turns the creature: its pose has that yaw during the flight and
  // after it, not the yaw of its 0x262.
  let assert ShownCreature(path: standing, ..) as from =
    facing_creature(x: 0.0, z: 0.0)
  let start = creature_path.end(path: standing)
  let picture =
    dict.from_list([
      #(
        1,
        ShownCreature(
          ..from,
          path: creature_path.Timed(
            first: #(1000, start),
            rest: [
              #(1400, start_place.moved(place: start, x: 0.0, y: 0.0, z: -20.0)),
            ],
            turned_to: option.Some(start_place.Facing(
              yaw: 2.0,
              pitch: 0.0,
              roll: 0.0,
            )),
          ),
        ),
      ),
    ])
  assert shown.pose_of(picture:, unit_id: 1, now_ms: 1200, viewer: a_viewer())
    == Ok(Pose(at: Point(x: 0.0, z: -10.0), yaw: 2.0))
    as "during the flight"
  assert shown.pose_of(picture:, unit_id: 1, now_ms: 9000, viewer: a_viewer())
    == Ok(Pose(at: Point(x: 0.0, z: -20.0), yaw: 2.0))
    as "after it"
}

// ---- the cast group a unit belongs to ----

pub fn in_group_tests_the_shown_unit_against_the_group_test() -> Nil {
  use <- owned_test.run(10_000)
  // TargetGroup 5506 is of type 1 and lists Creature2 41604, 41609, 41611 and 41613
  // (`0x1403b4a20`: type 1 tests the unit's Creature2 id); 32668 is none of them.
  let tables = fixture_tables.shared()
  let assert ShownCreature(..) as from = facing_creature(x: 0.0, z: 0.0)
  let picture =
    dict.from_list([
      #(900, ShownCreature(..from, creature_id: Creature2Id(41_604))),
      #(902, ShownCreature(..from, creature_id: Creature2Id(32_668))),
      #(904, ShownPlayer(state: player_state_support.a_player())),
    ])
  assert shown.in_group(tables:, picture:, group: 5506, unit_id: 900)
    as "unit 900 is of Creature2 41604, which the group lists"
  assert !shown.in_group(tables:, picture:, group: 5506, unit_id: 902)
    as "unit 902 is of Creature2 32668, which it does not"
  assert !shown.in_group(tables:, picture:, group: 5506, unit_id: 903)
    as "a unit that is not shown is in no group"
  assert !shown.in_group(tables:, picture:, group: 5506, unit_id: 904)
    as "another player's unit has no Creature2 row to test"
}

pub fn a_unit_that_is_not_a_shown_creature_has_no_pose_test() -> Nil {
  use <- owned_test.run(5000)
  let picture =
    dict.from_list([
      #(1, facing_creature(x: 10.0, z: -20.0)),
      #(2, ShownPlayer(state: player_state_support.a_player())),
      #(3, shown_creature_support.an_object()),
    ])
  assert shown.pose_of(picture:, unit_id: 2, now_ms: 0, viewer: a_viewer())
    == Error(Nil)
  assert shown.pose_of(picture:, unit_id: 3, now_ms: 0, viewer: a_viewer())
    == Error(Nil)
  assert shown.pose_of(picture:, unit_id: 99, now_ms: 0, viewer: a_viewer())
    == Error(Nil)
  assert shown.poses_of(
      picture:,
      unit_ids: [1, 2, 3, 99],
      now_ms: 0,
      viewer: a_viewer(),
    )
    == dict.from_list([#(1, Pose(at: Point(x: 10.0, z: -20.0), yaw: 0.7))])
    as "the poses of the units asked for that are shown creatures, and no other"
}

/// A child cast on another unit centres its area on where the picture puts that unit. A
/// creature stands in its pose. A player stands at the place of its last position command, and
/// the stored place carries the viewer's own facing (`viewers.player_place` moves the
/// viewer's place), so the centre holds no facing: yaw 0.0. An object is no unit a strike
/// finds, and a player with no position command yet has no place.
pub fn a_strike_centre_is_a_players_place_with_no_facing_a_creatures_pose_and_none_for_an_object_or_an_unplaced_player_test() -> Nil {
  use <- owned_test.run(5000)
  let turned_place =
    start_place.turned(
      place: standing(x: 3.0, z: -4.0),
      facing: start_place.Facing(yaw: 1.3, pitch: 0.0, roll: 0.0),
    )
  let picture =
    dict.from_list([
      #(1, facing_creature(x: 10.0, z: -20.0)),
      #(2, ShownPlayer(state: player_state_support.a_player())),
      #(3, shown_creature_support.an_object()),
      #(
        4,
        ShownPlayer(
          state: PlayerState(
            ..player_state_support.a_player(),
            place: option.Some(turned_place),
          ),
        ),
      ),
      #(
        5,
        ShownPlayer(
          state: PlayerState(
            ..player_state_support.a_player(),
            place: option.Some(standing(x: -6.5, z: 2.0)),
          ),
        ),
      ),
    ])
  [
    #(1, Ok(Pose(at: Point(x: 10.0, z: -20.0), yaw: 0.7)), "a creature's pose"),
    #(2, Error(Nil), "a player with no place"),
    #(3, Error(Nil), "an object"),
    #(
      4,
      Ok(Pose(at: Point(x: 3.0, z: -4.0), yaw: 0.0)),
      "a player's place, whose stored facing is the viewer's: no yaw",
    ),
    #(
      5,
      Ok(Pose(at: Point(x: -6.5, z: 2.0), yaw: 0.0)),
      "another player's place",
    ),
    #(99, Error(Nil), "a unit the picture does not show"),
  ]
  |> list.each(fn(row) {
    let #(unit_id, expected, reason) = row
    assert shown.strike_centre_of(
        picture:,
        unit_id:,
        now_ms: 0,
        viewer: a_viewer(),
      )
      == expected
      as reason
  })
}

pub fn a_died_news_clears_a_creatures_held_states_and_only_its_own_test() -> Nil {
  use <- owned_test.run(5000)
  let holding =
    shown.with_held_applied(
      picture: picture(),
      unit_id: 1,
      state: crowd_control_state.Stun,
      instance_id: 28_673,
    )
  let assert Ok(ShownCreature(held:, ..)) = dict.get(holding, 1)
  assert held == [held_state.HeldState(crowd_control_state.Stun, 28_673)]
    as "a 0x87f gives the creature the state under its instance id"
  let dead = shown.with_alive(picture: holding, unit_id: 1, alive: False)
  let assert Ok(ShownCreature(held: after, ..)) = dict.get(dead, 1)
  assert after == []
    as "a Died news (opcode.0x88c, SetUnitDead) ends the creature's states with its life"
  let with_object =
    dict.insert(picture(), 8, shown_creature_support.an_object())
  assert shown.with_held_applied(
      picture: with_object,
      unit_id: 8,
      state: crowd_control_state.Stun,
      instance_id: 1,
    )
    == with_object
    as "a static object has no crowd-control state"
}

/// What a gate of this type, comparison and value says of a unit that holds these state numbers.
fn gate_on(
  numbers numbers: List(Int),
  condition condition: #(Int, Int, Int, Int),
) -> prerequisite.Verdict {
  prerequisite_support.verdict(
    condition:,
    subject: prerequisite.with_cc_states(
      subject: prerequisite_support.holding(held: [], second_unit: option.None),
      cc_states: numbers,
    ),
  )
}

pub fn an_entry_stays_set_until_every_hold_of_the_state_ends_test() -> Nil {
  use <- owned_test.run(5000)
  // Entry `value` of the client's table counts the effects that hold the state and is set while
  // above 0 (`0x14045d440.count`); a 0x880 lowers it by one (`0x14045d9c0`). The picture keeps
  // one `held` row per 0x87f, so two holds of Stun (state 0, instance ids 1 and 2) end one at a
  // time.
  let twice = fn(picture, unit_id) {
    picture
    |> shown.with_held_applied(
      unit_id:,
      state: crowd_control_state.Stun,
      instance_id: 1,
    )
    |> shown.with_held_applied(
      unit_id:,
      state: crowd_control_state.Stun,
      instance_id: 2,
    )
  }
  let stunned = fn(numbers) { gate_on(numbers:, condition: #(56, 1, 0, 0)) }
  // The creature at unit 1.
  let both = twice(picture(), 1)
  assert dict.get(shown.held_creatures_of(picture: both), 1) == Ok([0, 0])
    as "a creature held twice by Stun holds the state under two entries of its list"
  let one = shown.with_held_ended(picture: both, unit_id: 1, instance_id: 1)
  let assert Ok(left) = dict.get(shown.held_creatures_of(picture: one), 1)
  assert stunned(left) == prerequisite.Passes
    as "one 0x880 leaves the state set: the second hold still counts"
  let none = shown.with_held_ended(picture: one, unit_id: 1, instance_id: 2)
  let assert Ok(left) = dict.get(shown.held_creatures_of(picture: none), 1)
  assert stunned(left) == prerequisite.Fails
    as "the second 0x880 leaves the state not set"
  // The player at unit 3.
  let assert Ok(ShownPlayer(state: player)) = dict.get(twice(picture(), 3), 3)
  assert held_state.numbers(held: player.held) == [0, 0]
    as "a player held twice by Stun holds the state under two entries"
  let assert Ok(ShownPlayer(state: player)) =
    dict.get(
      shown.with_held_ended(
        picture: twice(picture(), 3),
        unit_id: 3,
        instance_id: 1,
      ),
      3,
    )
  assert stunned(held_state.numbers(held: player.held)) == prerequisite.Passes
    as "one 0x880 leaves the player's state set"
  assert shown.held_creatures_of(picture: twice(picture(), 3))
    == shown.held_creatures_of(picture: picture())
    as "a player's states are not among the creatures' lists"
}

pub fn a_death_empties_every_entry_a_gate_reads_test() -> Nil {
  use <- owned_test.run(5000)
  // A death (SetUnitDead `0x14045ec90`) calls ClearUnitCCStates (`0x14045dd00`): every entry is
  // unset, so a gate of type 77 (any entry set) on comparison 2 passes the dead unit.
  let holding = fn(picture, unit_id) {
    picture
    |> shown.with_held_applied(
      unit_id:,
      state: crowd_control_state.Stun,
      instance_id: 1,
    )
    |> shown.with_held_applied(
      unit_id:,
      state: crowd_control_state.Root,
      instance_id: 2,
    )
  }
  let none_held = fn(numbers) { gate_on(numbers:, condition: #(77, 2, 0, 0)) }
  let creature_held = holding(picture(), 1)
  assert dict.get(shown.held_creatures_of(picture: creature_held), 1)
    == Ok([0, 2])
    as "the picture lists the creature's two states by number"
  let assert Ok(before) =
    dict.get(shown.held_creatures_of(picture: creature_held), 1)
  assert none_held(before) == prerequisite.Fails
    as "a creature that holds two states is not free of them"
  let dead = shown.with_alive(picture: creature_held, unit_id: 1, alive: False)
  let assert Ok(after) = dict.get(shown.held_creatures_of(picture: dead), 1)
  assert after == [] as "a dead creature holds no state"
  assert none_held(after) == prerequisite.Passes
    as "the gate on comparison 2 passes the dead creature"
  let player_held = holding(picture(), 3)
  let assert Ok(ShownPlayer(state: player)) = dict.get(player_held, 3)
  assert none_held(held_state.numbers(held: player.held)) == prerequisite.Fails
    as "a player that holds two states is not free of them"
  let assert Ok(ShownPlayer(state: player)) =
    dict.get(
      shown.with_alive(picture: player_held, unit_id: 3, alive: False),
      3,
    )
  assert none_held(held_state.numbers(held: player.held)) == prerequisite.Passes
    as "the dead player holds no state"
}

pub fn a_unit_state_is_held_ended_by_its_number_and_cleared_at_death_test() -> Nil {
  use <- owned_test.run(5000)
  // Two casters hold state 6 on one creature under two numbers (its creature gave 1 and 2);
  // a hold ends by its own number (`Spell4Effects.effectType.15`: no frame names a state, so
  // the creature's news is the only record).
  let held_by_two =
    picture()
    |> shown.with_unit_state_held(unit_id: 1, state: 6, number: 1)
    |> shown.with_unit_state_held(unit_id: 1, state: 19, number: 2)
    |> shown.with_unit_state_held(unit_id: 1, state: 6, number: 3)
  let assert Ok(ShownCreature(unit_states:, ..)) = dict.get(held_by_two, 1)
  assert unit_states
    == [
      shown.HeldUnitState(state: 6, number: 1),
      shown.HeldUnitState(state: 19, number: 2),
      shown.HeldUnitState(state: 6, number: 3),
    ]
    as "each hold is kept under its number, in the order told, the same state twice included"
  let ended =
    shown.with_unit_state_ended(picture: held_by_two, unit_id: 1, number: 1)
  let assert Ok(ShownCreature(unit_states: after, ..)) = dict.get(ended, 1)
  assert after
    == [
      shown.HeldUnitState(state: 19, number: 2),
      shown.HeldUnitState(state: 6, number: 3),
    ]
    as "an end drops its own number only: the second state 6 is still held"
  assert shown.with_unit_state_ended(picture: ended, unit_id: 1, number: 99)
    == ended
    as "a number the creature holds no more changes nothing"
  let dead = shown.with_alive(picture: held_by_two, unit_id: 1, alive: False)
  let assert Ok(ShownCreature(unit_states: at_death, ..)) = dict.get(dead, 1)
  assert at_death == []
    as "a Died news ends the creature's unit states with its life, and the creature sends no end for them"
  assert shown.with_unit_state_held(
      picture: picture(),
      unit_id: 3,
      state: 6,
      number: 1,
    )
    == picture()
    as "another player's unit holds no state in the picture"
  assert shown.with_unit_state_held(
      picture: picture(),
      unit_id: 99,
      state: 6,
      number: 1,
    )
    == picture()
    as "nor does a unit the client does not show"
}

// ---- a creature that faces a unit, a point or a way ----

/// A quarter turn: the yaw that faces a target along -x from a unit on the origin, by the
/// client's own direction (`movement_command.kind_14.facing`, `area.bearing` with yaw 0:
/// atan2(-dx, -dz)); a target straight ahead along -z is yaw 0.
const quarter_turn = 1.5707963267948966

fn faced_creature(face face: creature_turn.Face) -> shown.Picture {
  let assert ShownCreature(..) as from = facing_creature(x: 0.0, z: 0.0)
  dict.from_list([#(1, ShownCreature(..from, face: option.Some(face)))])
}

pub fn a_shown_creature_that_faces_the_viewer_is_posed_along_the_bearing_to_the_viewer_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature stands on the origin; the viewer's unit 500 stands 10 along -x, a quarter
  // turn from straight ahead.
  let viewer =
    shown.Viewer(
      unit_id: 500,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: -10.0,
        y: 0.0,
        z: 0.0,
      ),
    )
  let picture = faced_creature(face: creature_turn.Unit(unit_id: 500))
  let assert Ok(pose) = shown.pose_of(picture:, unit_id: 1, now_ms: 0, viewer:)
  assert float.loosely_equals(pose.yaw, quarter_turn, tolerating: 0.000001)
    as "it faces the viewer, not the 0.7 of its 0x262"
  assert pose.at == Point(x: 0.0, z: 0.0)
    as "the creature stays where it stands"
  assert shown.pose_of(
      picture: faced_creature(face: creature_turn.Unit(unit_id: 501)),
      unit_id: 1,
      now_ms: 0,
      viewer:,
    )
    == Ok(Pose(at: Point(x: 0.0, z: 0.0), yaw: 0.7))
    as "a unit the picture has no place for leaves the yaw as it was, as the client leaves it"
}

pub fn a_creature_that_faces_another_player_is_posed_toward_that_player_where_the_last_position_command_put_it_test() -> Nil {
  use <- owned_test.run(5000)
  // Player B's picture: the creature faces player A (unit 501), whom B's client shows at
  // 10 along +x (minus a quarter turn) once a position command put it there.
  let before =
    dict.insert(
      faced_creature(face: creature_turn.Unit(unit_id: 501)),
      501,
      ShownPlayer(state: player_state_support.a_player()),
    )
  assert shown.pose_of(
      picture: before,
      unit_id: 1,
      now_ms: 0,
      viewer: a_viewer(),
    )
    == Ok(Pose(at: Point(x: 0.0, z: 0.0), yaw: 0.7))
    as "before A's first position command the picture has no place for A"
  let picture =
    shown.with_player_at(
      picture: before,
      unit_id: 501,
      place: standing(x: 10.0, z: 0.0),
    )
  let assert Ok(pose) =
    shown.pose_of(picture:, unit_id: 1, now_ms: 0, viewer: a_viewer())
  assert float.loosely_equals(
    pose.yaw,
    0.0 -. quarter_turn,
    tolerating: 0.000001,
  )
    as "the creature faces A, as B's client shows it"
  let moved =
    shown.with_player_at(
      picture:,
      unit_id: 501,
      place: standing(x: -10.0, z: 0.0),
    )
  let assert Ok(pose) =
    shown.pose_of(picture: moved, unit_id: 1, now_ms: 0, viewer: a_viewer())
  assert float.loosely_equals(pose.yaw, quarter_turn, tolerating: 0.000001)
    as "and follows A to the other side"
}

pub fn a_creature_whose_target_stands_on_it_keeps_the_yaw_it_showed_last_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature stands on the origin facing player A (unit 501), who stood 10 along +x
  // (minus a quarter turn) and then steps onto the creature's own ground point: the client
  // holds the rotation it had (`movement_command.kind_18`), not the 0x262's 0.7.
  let picture =
    shown.with_player_at(
      picture: dict.insert(
        faced_creature(face: creature_turn.Unit(unit_id: 501)),
        501,
        ShownPlayer(state: player_state_support.a_player()),
      ),
      unit_id: 501,
      place: standing(x: 10.0, z: 0.0),
    )
  let onto = fn(picture) {
    shown.with_player_at(
      picture:,
      unit_id: 501,
      place: standing(x: 0.0, z: 0.0),
    )
  }
  let resolved =
    onto(shown.with_resolved_ids(
      picture:,
      unit_ids: [1],
      now_ms: 0,
      viewer: a_viewer(),
    ))
  let assert Ok(pose) =
    shown.pose_of(picture: resolved, unit_id: 1, now_ms: 0, viewer: a_viewer())
  assert float.loosely_equals(
    pose.yaw,
    0.0 -. quarter_turn,
    tolerating: 0.000001,
  )
    as "A stands on the creature: it keeps facing where A stood"
  let moved =
    onto(shown.with_resolved_ids(
      picture: resolved,
      unit_ids: [1],
      now_ms: 0,
      viewer: a_viewer(),
    ))
  assert shown.pose_of(
      picture: moved,
      unit_id: 1,
      now_ms: 0,
      viewer: a_viewer(),
    )
    == shown.pose_of(
      picture: resolved,
      unit_id: 1,
      now_ms: 0,
      viewer: a_viewer(),
    )
    as "a second move on the creature leaves the yaw held"
  // After a fixed rotation the yaw it keeps is that rotation's.
  let turned =
    shown.with_face(
      picture:,
      unit_id: 1,
      face: creature_turn.Fixed(facing: start_place.Facing(
        yaw: 2.5,
        pitch: 0.0,
        roll: 0.0,
      )),
    )
  let fixed =
    onto(shown.with_face(
      picture: turned,
      unit_id: 1,
      face: creature_turn.Unit(unit_id: 501),
    ))
  assert shown.pose_of(
      picture: fixed,
      unit_id: 1,
      now_ms: 0,
      viewer: a_viewer(),
    )
    == Ok(Pose(at: Point(x: 0.0, z: 0.0), yaw: 2.5))
    as "a creature turned to a fixed way, then to a unit standing on it, keeps the fixed way"
}

pub fn a_creature_that_faces_a_point_or_a_fixed_way_is_posed_so_and_a_turning_path_clears_the_face_test() -> Nil {
  use <- owned_test.run(5000)
  let home =
    place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 0.0,
      y: 0.0,
      z: -10.0,
    )
  let assert Ok(ahead) =
    shown.pose_of(
      picture: faced_creature(face: creature_turn.Point(place: home)),
      unit_id: 1,
      now_ms: 0,
      viewer: a_viewer(),
    )
  assert float.loosely_equals(ahead.yaw, 0.0, tolerating: 0.000001)
    as "a point 10 along -z is straight ahead: yaw 0, not the 0x262's 0.7"
  assert shown.pose_of(
      picture: faced_creature(
        face: creature_turn.Fixed(facing: start_place.Facing(
          yaw: 2.5,
          pitch: 0.0,
          roll: 0.0,
        )),
      ),
      unit_id: 1,
      now_ms: 0,
      viewer: a_viewer(),
    )
    == Ok(Pose(at: Point(x: 0.0, z: 0.0), yaw: 2.5))
    as "a fixed facing is its yaw"
  let faced = faced_creature(face: creature_turn.Unit(unit_id: 500))
  let placed =
    shown.with_path(
      picture: faced,
      unit_id: 1,
      path: creature_path.Standing(at: home),
    )
  let assert Ok(ShownCreature(face: kept, ..)) = dict.get(placed, 1)
  assert kept == option.Some(creature_turn.Unit(unit_id: 500))
    as "a path that does not turn leaves the face"
  let turned =
    shown.with_path(
      picture: faced,
      unit_id: 1,
      path: creature_path.Timed(
        first: #(0, home),
        rest: [],
        turned_to: option.Some(start_place.Facing(
          yaw: 1.0,
          pitch: 0.0,
          roll: 0.0,
        )),
      ),
    )
  let assert Ok(ShownCreature(face: cleared, ..)) = dict.get(turned, 1)
  assert cleared == option.None as "a path that turns it replaces the face"
}

// ---- the yaws of the creatures an event can change, resolved by their ids ----

/// The creature of these tests on the origin, which `facing` gives a face and the held yaw.
fn on_origin() -> start_place.Place {
  turned_place(x: 0.0, z: 0.0)
}

/// The viewer's unit 500, 10 along -x: a quarter turn from a creature on the origin.
fn viewer_to_the_west() -> shown.Viewer {
  shown.Viewer(unit_id: 500, place: standing(x: -10.0, z: 0.0))
}

fn loosely(yaw yaw: option.Option(Float), is expected: Float) -> Bool {
  case yaw {
    option.Some(yaw) ->
      float.loosely_equals(yaw, expected, tolerating: 0.000001)
    option.None -> False
  }
}

pub fn no_creature_with_a_face_comes_back_with_every_entry_unchanged_test() -> Nil {
  use <- owned_test.run(5000)
  // The unit ids: 1 a creature that faces the viewer, 2 one turned to a fixed way, 3 a player,
  // 4 a creature facing the spawn's way, 5 a creature with no face, 6 an object, 7 a creature
  // that faces a point. Only 1 and 7 are a creature that faces a unit or a point.
  let way = start_place.Facing(yaw: 2.5, pitch: 0.0, roll: 0.0)
  let input =
    dict.from_list([
      #(
        1,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Unit(unit_id: 500),
        ),
      ),
      #(
        2,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Fixed(facing: way),
        ),
      ),
      #(3, ShownPlayer(state: player_state_support.a_player())),
      #(
        4,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Home(facing: way),
        ),
      ),
      #(5, facing_creature(x: 0.0, z: 0.0)),
      #(6, shown_creature_support.an_object()),
      #(
        7,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Point(place: standing(x: 0.0, z: -10.0)),
        ),
      ),
    ])
  let rows = [
    // #(name, ids, the ids whose entry the pass changes)
    #("no ids", [], []),
    #("a player", [3], []),
    #("an object", [6], []),
    #("a unit the picture does not show", [99], []),
    #("a creature turned to a fixed way", [2], []),
    #("a creature facing the spawn's way", [4], []),
    #("a creature with no face", [5], []),
    #(
      "every id that is no creature with a unit or point face",
      [2, 3, 4, 5, 6, 99],
      [],
    ),
    #("a creature that faces the viewer", [1], [1]),
    #("a creature that faces a point", [7], [7]),
    #("both, among the rest", [1, 2, 3, 4, 5, 6, 7, 99], [1, 7]),
  ]
  list.each(rows, fn(row) {
    let #(name, unit_ids, changed) = row
    let resolved =
      shown.with_resolved_ids(
        picture: input,
        unit_ids:,
        now_ms: 0,
        viewer: viewer_to_the_west(),
      )
    list.each(dict.keys(input), fn(unit_id) {
      let differs = dict.get(resolved, unit_id) != dict.get(input, unit_id)
      assert differs == list.contains(changed, unit_id)
        as {
          name
          <> ": unit "
          <> int.to_string(unit_id)
          <> case differs {
            True -> " is resolved"
            False -> " is as it was"
          }
        }
    })
  })
}

pub fn a_unit_face_gets_the_bearing_to_the_viewer_and_to_another_player_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature on the origin faces the viewer's unit 500, 10 along -x (a quarter
  // turn), or player 501, which the picture puts 10 along +x once a position command did (minus
  // a quarter turn); a unit it has no place for leaves the yaw as it was.
  let input =
    shown.with_player_at(
      picture: dict.from_list([
        #(
          1,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 500),
          ),
        ),
        #(
          2,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 501),
          ),
        ),
        #(
          3,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 500),
          ),
        ),
        #(
          4,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 502),
          ),
        ),
        #(501, ShownPlayer(state: player_state_support.a_player())),
      ]),
      unit_id: 501,
      place: standing(x: 10.0, z: 0.0),
    )
  let resolved =
    shown.with_resolved_ids(
      picture: input,
      unit_ids: [1, 2, 4],
      now_ms: 0,
      viewer: viewer_to_the_west(),
    )
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: resolved, unit_id: 1),
    is: quarter_turn,
  )
    as "the creature that faces the viewer holds the bearing to it"
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: resolved, unit_id: 2),
    is: 0.0 -. quarter_turn,
  )
    as "the creature that faces player 501 holds the bearing to where its last position command put it"
  assert shown_creature_support.held_yaw(picture: resolved, unit_id: 3)
    == option.Some(shown_creature_support.unresolved)
    as "a creature whose id is not given keeps what it held, though it faces the viewer"
  assert shown_creature_support.held_yaw(picture: resolved, unit_id: 4)
    == option.Some(shown_creature_support.unresolved)
    as "a creature that faces a unit the picture has no place for keeps what it held"
  assert shown_creature_support.held_yaw(
      picture: shown.with_resolved_ids(
        picture: input,
        unit_ids: [2],
        now_ms: 0,
        viewer: viewer_to_the_west(),
      ),
      unit_id: 1,
    )
    == option.Some(shown_creature_support.unresolved)
    as "each creature is resolved on its own id"
}

pub fn a_point_face_gets_the_bearing_to_the_point_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature on the origin faces a point 10 along -z (straight ahead, yaw 0) or 10
  // along -x (a quarter turn); a point on its own ground point leaves the yaw it held.
  let input =
    dict.from_list([
      #(
        1,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Point(place: standing(x: 0.0, z: -10.0)),
        ),
      ),
      #(
        2,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Point(place: standing(x: -10.0, z: 0.0)),
        ),
      ),
      #(
        3,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Point(place: standing(x: -10.0, z: 0.0)),
        ),
      ),
      #(
        4,
        shown_creature_support.facing(
          at: on_origin(),
          face: creature_turn.Point(place: standing(x: 0.0, z: 0.0)),
        ),
      ),
    ])
  let resolved =
    shown.with_resolved_ids(
      picture: input,
      unit_ids: [1, 2, 4],
      now_ms: 0,
      viewer: a_viewer(),
    )
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: resolved, unit_id: 1),
    is: 0.0,
  )
    as "a point straight ahead is yaw 0"
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: resolved, unit_id: 2),
    is: quarter_turn,
  )
    as "a point 10 along -x is a quarter turn"
  assert shown_creature_support.held_yaw(picture: resolved, unit_id: 3)
    == option.Some(shown_creature_support.unresolved)
    as "a creature whose id is not given keeps what it held"
  assert shown_creature_support.held_yaw(picture: resolved, unit_id: 4)
    == option.Some(shown_creature_support.unresolved)
    as "a point on the creature's own ground point leaves the yaw it held (`movement_command.kind_19`)"
}

pub fn two_creatures_resolved_together_read_the_input_picture_test() -> Nil {
  use <- owned_test.run(5000)
  let input =
    shown.with_player_at(
      picture: dict.from_list([
        #(
          1,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 500),
          ),
        ),
        #(
          2,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 501),
          ),
        ),
        #(
          3,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Point(place: standing(x: 0.0, z: -10.0)),
          ),
        ),
        #(
          4,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 500),
          ),
        ),
        #(
          5,
          shown_creature_support.facing(
            at: on_origin(),
            face: creature_turn.Unit(unit_id: 1),
          ),
        ),
        #(501, ShownPlayer(state: player_state_support.a_player())),
      ]),
      unit_id: 501,
      place: standing(x: 10.0, z: 0.0),
    )
  let resolving = fn(unit_ids) {
    shown.with_resolved_ids(
      picture: input,
      unit_ids:,
      now_ms: 0,
      viewer: viewer_to_the_west(),
    )
  }
  let together = resolving([1, 2, 3, 5])
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: together, unit_id: 1),
    is: quarter_turn,
  )
    as "the creature that faces the viewer holds the bearing to it"
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: together, unit_id: 2),
    is: 0.0 -. quarter_turn,
  )
    as "the creature that faces player 501 holds the bearing to it"
  assert loosely(
    yaw: shown_creature_support.held_yaw(picture: together, unit_id: 3),
    is: 0.0,
  )
    as "the creature that faces a point holds the bearing to it"
  assert together == resolving([5, 3, 2, 1])
    as "the order of the ids does not matter"
  assert together == resolving([2, 1, 2, 3, 1, 5])
    as "an id given twice is resolved once"
  let alone = fn(unit_id) {
    let assert Ok(entry) = dict.get(resolving([unit_id]), unit_id)
    entry
  }
  list.each([1, 2, 3, 5], fn(unit_id) {
    assert dict.get(together, unit_id) == Ok(alone(unit_id))
      as {
        "unit "
        <> int.to_string(unit_id)
        <> " is resolved as if it were the only id"
      }
  })
  assert dict.get(together, 4) == dict.get(input, 4)
    as "the creature whose id is not given is as it was"
  assert shown_creature_support.held_yaw(picture: together, unit_id: 5)
    == option.Some(shown_creature_support.unresolved)
    as "a creature that faces a creature holds its yaw: the faced creature's own yaw is not read"
}

/// The picture of the player's unit 3 after `change`, which is its state; the creature at 1
/// and the object at 8 are as they were.
fn player_after(
  change: fn(shown.Picture, Int) -> shown.Picture,
) -> PlayerState {
  let before = dict.insert(picture(), 8, shown_creature_support.an_object())
  let after = change(before, 3)
  assert dict.get(after, 1) == dict.get(before, 1)
    as "a change to the player leaves the creature as it was"
  assert dict.get(after, 8) == dict.get(before, 8)
    as "a change to the player leaves the object as it was"
  let assert Ok(ShownPlayer(state:)) = dict.get(after, 3)
    as "the player is still a shown player"
  state
}

/// The picture after `change` at the unit: unchanged when the unit is the player's arm's
/// no business.
fn unchanged_at(
  unit_id unit_id: Int,
  change change: fn(shown.Picture, Int) -> shown.Picture,
) -> Bool {
  let before = dict.insert(picture(), 8, shown_creature_support.an_object())
  change(before, unit_id) == before
}

pub fn a_shown_players_state_is_set_by_the_news_a_viewer_takes_and_no_other_units_test() -> Nil {
  use <- owned_test.run(5000)
  let defaults = player_state_support.a_player()
  let stunned = fn(picture, unit_id) {
    shown.with_held_applied(
      picture:,
      unit_id:,
      state: crowd_control_state.Stun,
      instance_id: 28_673,
    )
  }
  let silenced = fn(picture, unit_id) {
    shown.with_held_applied(
      picture: stunned(picture, unit_id),
      unit_id:,
      state: crowd_control_state.Silence,
      instance_id: 28_674,
    )
  }
  let first = standing(x: 10.0, z: 0.0)
  let second =
    place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: -10.0,
      y: 4.5,
      z: 0.0,
    )
  // A death news: the picture marks the player dead and, as a creature's does, ends its states.
  assert player_after(fn(picture, unit_id) {
      shown.with_alive(picture:, unit_id:, alive: False)
    })
    == PlayerState(..defaults, alive: False)
    as "a Died news marks the player dead (opcode.0x88c)"
  assert player_after(fn(picture, unit_id) {
      shown.with_alive(
        picture: stunned(picture, unit_id),
        unit_id:,
        alive: False,
      )
    })
    == PlayerState(..defaults, alive: False, held: [])
    as "a death clears the player's held states, as a creature's does"
  assert player_after(fn(picture, unit_id) {
      shown.with_alive(
        picture: shown.with_alive(picture:, unit_id:, alive: False),
        unit_id:,
        alive: True,
      )
    })
    == defaults
    as "a CameBack news marks the player alive again"
  assert player_after(fn(picture, unit_id) {
      shown.with_in_combat(picture:, unit_id:, in_combat: True)
    })
    == PlayerState(..defaults, in_combat: True)
    as "a CombatState news marks the player in combat"
  assert player_after(fn(picture, unit_id) {
      shown.with_in_combat(
        picture: shown.with_in_combat(picture:, unit_id:, in_combat: True),
        unit_id:,
        in_combat: False,
      )
    })
    == defaults
    as "and out of it"
  assert player_after(silenced).held
    == [
      held_state.HeldState(crowd_control_state.Stun, 28_673),
      held_state.HeldState(crowd_control_state.Silence, 28_674),
    ]
    as "a 0x87f adds the state under its instance id, after the ones held"
  assert player_after(fn(picture, unit_id) {
      shown.with_held_ended(
        picture: silenced(picture, unit_id),
        unit_id:,
        instance_id: 28_673,
      )
    }).held
    == [held_state.HeldState(crowd_control_state.Silence, 28_674)]
    as "a 0x880 ends the state of its instance id and leaves the other"
  assert player_after(fn(picture, unit_id) {
      shown.with_player_at(picture:, unit_id:, place: first)
    })
    == PlayerState(..defaults, place: option.Some(first))
    as "a position command puts the player at its x, y and z"
  assert player_after(fn(picture, unit_id) {
      shown.with_player_at(
        picture: shown.with_player_at(picture:, unit_id:, place: first),
        unit_id:,
        place: second,
      )
    })
    == PlayerState(..defaults, place: option.Some(second))
    as "a later position command replaces the place, height included"
  // Every other unit is as it was by the player's arm.
  assert list.all([8, 1, 99], fn(unit_id) {
    unchanged_at(unit_id:, change: fn(picture, unit_id) {
      shown.with_player_at(picture:, unit_id:, place: first)
    })
  })
    as "a position command of another unit changes no creature, no object and no unshown unit"
  assert unchanged_at(unit_id: 8, change: fn(picture, unit_id) {
      shown.with_alive(picture:, unit_id:, alive: False)
    })
    && unchanged_at(unit_id: 8, change: fn(picture, unit_id) {
      shown.with_in_combat(picture:, unit_id:, in_combat: True)
    })
    && unchanged_at(unit_id: 8, change: stunned)
    as "a death, a combat state and a held state change no object"
  assert unchanged_at(unit_id: 99, change: fn(picture, unit_id) {
      shown.with_alive(picture:, unit_id:, alive: False)
    })
    && unchanged_at(unit_id: 99, change: stunned)
    as "and no unit the picture does not show"
  // The ground point the creatures that face the player read is still its x and z.
  let faced =
    dict.insert(
      faced_creature(face: creature_turn.Unit(unit_id: 501)),
      501,
      ShownPlayer(state: defaults),
    )
    |> shown.with_player_at(unit_id: 501, place: second)
  let assert Ok(pose) =
    shown.pose_of(picture: faced, unit_id: 1, now_ms: 0, viewer: a_viewer())
  assert float.loosely_equals(pose.yaw, quarter_turn, tolerating: 0.000001)
    as "a creature faces the player's x and z, whatever its height (unit.ground_lift: the range y is the movement y)"
}

/// A player of the picture standing `x` metres east of the origin, at the disposition given.
fn player_at(
  x x: Float,
  disposition disposition: faction_level.Disposition,
  alive alive: Bool,
) -> shown.Shown {
  ShownPlayer(
    state: PlayerState(
      ..player_state_support.a_player(),
      alive:,
      disposition:,
      place: option.Some(standing(x:, z: -1.0)),
    ),
  )
}

/// An ally is a player whose disposition toward the caster is Friendly
/// (`GetUnitDispositionTo` 0x14045a950: the faction levels 8 to 10, or a player of the
/// caster's group whatever its faction, `UnitsShareGroup` 0x140561e60) and that is alive, since an
/// area whose valid targets hold no bit 8 strikes only the living
/// (`Spell4ValidTargets.targetBitmask`); the caster is never one of the others its area finds,
/// a creature is no ally, and a player with no position command yet has no place to measure
/// from.
pub fn only_alive_friendly_players_with_a_place_other_than_the_caster_are_ally_candidates_test() -> Nil {
  use <- owned_test.run(5000)
  let friendly = faction_level.Friendly
  let picture =
    dict.from_list([
      #(1, player_at(x: 1.0, disposition: friendly, alive: True)),
      #(2, player_at(x: 2.0, disposition: friendly, alive: False)),
      #(3, player_at(x: 3.0, disposition: faction_level.Neutral, alive: True)),
      #(4, player_at(x: 4.0, disposition: faction_level.Hostile, alive: True)),
      #(5, player_at(x: 5.0, disposition: friendly, alive: True)),
      #(
        6,
        ShownPlayer(
          state: PlayerState(
            ..player_state_support.a_player(),
            place: option.None,
          ),
        ),
      ),
      #(7, creature(x: 7.0, attackable: not_exiles, alive: True)),
      #(9, player_at(x: 9.0, disposition: friendly, alive: True)),
      #(1, player_at(x: 1.0, disposition: friendly, alive: True)),
      #(
        10,
        with_health(
          player: player_at(x: 10.0, disposition: friendly, alive: True),
          health: 1500,
          maximum_health: 5000,
        ),
      ),
      #(
        11,
        with_health(
          player: player_at(x: 11.0, disposition: friendly, alive: False),
          health: 0,
          maximum_health: 5000,
        ),
      ),
      #(
        12,
        with_health(
          player: player_at(x: 12.0, disposition: friendly, alive: True),
          health: 6000,
          maximum_health: 5000,
        ),
      ),
      // The other faction: in the caster's group 7, in another group, in none.
      #(13, hostile_in_group(x: 13.0, group_id: 7)),
      #(14, hostile_in_group(x: 14.0, group_id: 8)),
      #(15, hostile_in_group(x: 15.0, group_id: 0)),
    ])
  let candidate = fn(unit_id, x, health, missing_health) {
    Candidate(
      unit_id:,
      at: Point(x:, z: -1.0),
      hit_radius: place_support.player_hit_radius,
      health:,
      missing_health:,
    )
  }
  let full = player_state_support.full_health
  let friends = [
    candidate(1, 1.0, full, 0),
    candidate(9, 9.0, full, 0),
    candidate(10, 10.0, 1500, 3500),
    candidate(12, 12.0, 6000, 0),
  ]
  assert shown.ally_candidates(picture:, caster_unit_id: 5, group_id: 7)
    == list.append(friends, [candidate(13, 13.0, full, 0)])
    as "unit 2 is dead, 3 is Neutral and 4 Hostile to the caster, 5 is the caster, 6 has no place yet, 7 is a creature, 11 is dead and misses all its health; 13 is Hostile and of the caster's group, 14 of another group and 15 of none; unit 1, in the picture twice, is one candidate; a unit at full health misses 0, one holding 1500 of 5000 misses 3500, and one holding more than its maximum (a maximum the picture holds one news behind) misses 0, its health the picture's"
  assert shown.ally_candidates(picture:, caster_unit_id: 5, group_id: 0)
    == friends
    as "a caster in no group shares none with a player in none"
}

/// The player with the health and the maximum its viewer's client holds.
fn with_health(
  player player: shown.Shown,
  health health: Int,
  maximum_health maximum_health: Int,
) -> shown.Shown {
  changed(player:, by: fn(state) {
    PlayerState(..state, health:, maximum_health:)
  })
}

/// A player `x` metres east, Hostile to the caster by its faction, in the group `group_id`.
fn hostile_in_group(x x: Float, group_id group_id: Int) -> shown.Shown {
  player_at(x:, disposition: faction_level.Hostile, alive: True)
  |> changed(by: fn(state) { PlayerState(..state, group_id:) })
}

fn changed(
  player player: shown.Shown,
  by change: fn(PlayerState) -> PlayerState,
) -> shown.Shown {
  let assert ShownPlayer(state:) = player as "the helper is given a player"
  ShownPlayer(state: change(state))
}

pub fn facts_hold_the_talkable_creatures_and_objects_as_of_the_units_now_test() -> Nil {
  use <- owned_test.run(5000)
  // A click on a unit reads its row, life, disposition and range and not its unit type
  // (`0x14047a060`, `0x1403add00`), so a creature and a static object are both held with
  // what the click reads; another player is held as no creature or object, which the
  // vendor's check answers differently from a unit that is not shown (`opcode.0x7ea`).
  // A running creature is where its path puts it at the time asked (`creature_path.place_at`).
  let assert ShownCreature(path: standing_path, ..) as from =
    creature(x: 0.0, attackable: both, alive: True)
  let start = creature_path.end(path: standing_path)
  let running_path =
    creature_path.Running(
      from: start,
      via: [],
      to: start_place.moved(place: start, x: 0.0, y: 0.0, z: -20.0),
      started_ms: 1000,
      speed: 10.0,
    )
  let running = ShownCreature(..from, path: running_path)
  let hostile = Hostile(exile: True, dominion: False)
  let picture =
    dict.from_list([
      #(1, running),
      #(2, creature(x: 2.0, attackable: both, alive: False)),
      #(3, shown_creature_support.an_object()),
      #(4, ShownPlayer(state: player_state_support.a_player())),
      #(5, ShownCreature(..from, hostile_to: hostile)),
    ])
  let facts = facts_support.at(picture:, now_ms: 2000)
  assert dict.keys(facts.units) |> list.sort(int.compare) == [1, 2, 3, 4, 5]
    as "every unit of the picture is held, a player too"
  let assert Ok(unit_facts.Creature(talkable: moving)) =
    dict.get(facts.units, 1)
    as "a running creature is held as a creature"
  assert moving.place
    == start_place.moved(place: start, x: 0.0, y: 0.0, z: -13.0)
    as "a creature running at 10 a second from 1000 ms is 10 along from its start (z -3) after a second, at z -13"
  assert moving.alive as "a creature that lives is alive"
  assert moving.hit_radius == 3.0 as "the radius is its display's"
  let assert Ok(unit_facts.Creature(talkable: dead)) = dict.get(facts.units, 2)
    as "a dead creature is held"
  assert !dead.alive as "a creature the news says died is not alive"
  let assert Ok(unit_facts.Object(talkable: object)) = dict.get(facts.units, 3)
    as "a static object is held as an object"
  assert object.alive as "a static object is never created dead"
  assert object.hit_radius == 0.5 as "the radius is its display's"
  let assert Ok(unit_facts.AnotherPlayer(address: option.None, ..)) =
    dict.get(facts.units, 4)
    as "another player is held as no creature or object"
  let assert Ok(unit_facts.Creature(talkable: foe)) = dict.get(facts.units, 5)
    as "a hostile creature is held"
  assert foe.hostile_to == hostile
    as "which factions the creature is Hostile to is held for the click's disposition check"
  assert facts_support.at(picture:, now_ms: 1000) != facts
    as "the facts are those of the time asked, not of the picture alone"
}

/// The client asks for a duel before the group (`0x14045a950`), so an opponent is Hostile to
/// an area heal whatever its group, and an ally again after the duel. A bot and the other
/// summons strike `foe`s, which are creatures: the opponent is none.
pub fn an_opponent_of_ones_group_is_no_ally_test() -> Nil {
  use <- owned_test.run(5000)
  let grouped =
    player_at(x: 1.0, disposition: faction_level.Friendly, alive: True)
    |> changed(by: fn(state) { PlayerState(..state, group_id: 7) })
  let picture = dict.from_list([#(1, grouped)])
  let allies = fn(picture) {
    shown.ally_candidates(picture:, caster_unit_id: 5, group_id: 7)
    |> list.map(fn(candidate) { candidate.unit_id })
  }
  assert allies(picture) == [1] as "before the duel"
  let duelling = shown.with_player_dueling(picture:, unit_id: 1, dueling: True)
  assert allies(duelling) == [] as "in the duel"
  assert shown.foe(
      picture: duelling,
      unit_id: 1,
      faction: Exile,
      caster_unit_id: 5,
    )
    == Error(Nil)
    as "no summon's blow is aimed at the opponent"
  let over =
    shown.with_player_dueling(picture: duelling, unit_id: 1, dueling: False)
  assert allies(over) == [1] as "after the duel"
}

/// The viewer's unit after the owner of `unit_id` sent it `news`.
fn taken(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> unit_state.State {
  viewers.viewer_takes(
    entered:,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    news: unit_news.PeerNews(unit_id:, news:),
  ).0
}

/// What the cast rule is given of the health of the creatures the viewer's client shows.
fn healths(
  entered entered: unit_state.State,
) -> dict.Dict(Int, prerequisite.Vital) {
  casting.caster_of(
    tables: unit_take_support.the_unit_settings().tables,
    entered:,
  ).creatures_health
}

fn health_and_maximum(
  current current: Float,
  maximum maximum: Float,
) -> dict.Dict(Int, prerequisite.Vital) {
  dict.from_list([#(21, prerequisite.Vital(current:, maximum:))])
}

pub fn a_shown_creature_keeps_its_last_told_health_test() -> Nil {
  use <- owned_test.run(10_000)
  // The 0x262 of a creature carries its health (stat 0) and its Base Health (property 7);
  // a Health news (0x937) gives the health a hit left and a PropertiesChanged news (0x93a)
  // a new Base Health.
  let appearing =
    game_connection_support.beast_news(
      unit_id: 21,
      yaw: 0.0,
      casts: [],
      as_spawn: fn(beast) { creature_spawn.Spawn(..beast, max_health: 200) },
    )
  let ready =
    unit_state.State(
      ..unit_take_support.entered(),
      readiness: readiness.ClientReady,
    )
  let shown = taken(entered: ready, unit_id: 21, news: appearing.news)
  assert healths(shown) == health_and_maximum(current: 52.0, maximum: 200.0)
    as "the creation gives the health and the maximum"
  let hit =
    taken(
      entered: shown,
      unit_id: 21,
      news: unit_news.Health(health: 40, dead: False),
    )
  assert healths(hit) == health_and_maximum(current: 40.0, maximum: 200.0)
    as "a hit gives the health it left"
  // 300.0 as the bits of a 32-bit float.
  let base = 0x43960000
  let raised =
    taken(
      entered: hit,
      unit_id: 21,
      news: unit_news.PropertiesChanged(properties: [
        unit_property.UnitProperty(property_id: 7, base:, value: base),
      ]),
    )
  assert healths(raised) == health_and_maximum(current: 40.0, maximum: 300.0)
    as "a new Base Health is the new maximum"
  let dead =
    taken(
      entered: raised,
      unit_id: 21,
      news: unit_news.Health(health: 0, dead: True),
    )
  assert healths(dead) == health_and_maximum(current: 0.0, maximum: 300.0)
    as "a killing hit leaves no health"
  assert healths(taken(entered: dead, unit_id: 21, news: unit_news.Removed))
    == dict.new()
    as "a creature that is no longer shown has no health"
}
