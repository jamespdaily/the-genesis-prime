//// The route bot's doors (`bots/route_bot/doors`): which stored exits and pads lead to a
//// world no leg plays in, and back. Expected values are the migrations' rows of `zone_exit`
//// and `teleporter_pad`, the client's WorldLocation2, Creature2 and Prerequisite rows, and
//// the legs of the route.
//// - World 1833, Exo-Lab XC42: Creature2 36236 lands at WorldLocation2 29589 (migration
////   0205), and the pad at 29589 leads back to 32715.
//// - World 1982, The Core: the pads 33436 and 33753 lead to each other (migration 0190).

import bots/game_client
import bots/quest_plan
import bots/route_bot
import bots/route_bot/bot_state
import bots/route_bot/doors
import bots/route_bot/hearing
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_door.{UnitCreateDoor}
import genesis_prime/data/message/unit_create_portal.{UnitCreatePortal}
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/message_support
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

pub fn a_door_and_a_portal_are_known_by_their_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // A 0x262 of type 4 (a door), 10 (a simple object) and 14 (an instance portal): each
  // body names its Creature2.
  let assert Ok(game_client.CreatureCreated(unit: beast)) =
    game_client.created_unit(
      body: tutorial_bot_support.created_beast(unit_id: 1).body,
    )
  let door =
    message_support.encoded_frame(
      0x0262,
      unit_create_door.encode(UnitCreateDoor(
        unit_id: 0x3001,
        creature_id: 36_236,
        tail: beast.tail,
      )),
    )
  let simple =
    tutorial_bot_support.created_object(
      unit_id: 0x3002,
      unit_type: static_unit_type.Simple,
      creature_id: 38_482,
      health: 100,
    )
  let portal =
    message_support.encoded_frame(
      0x0262,
      unit_create_portal.encode(UnitCreatePortal(
        unit_id: 0x3003,
        creature_id: 46_791,
        time_left: 0,
        tail: beast.tail,
      )),
    )
  let units =
    hearing.hear(units: bot_state.no_units(), frames: [door, simple, portal])
  assert list.map([0x3001, 0x3002, 0x3003], dict.get(units.creatures, _))
    == [Ok(36_236), Ok(38_482), Ok(46_791)]
}

/// Where the stored exit of the creature lands.
fn landing_of(creature: Int) -> start_place.Place {
  let assert Ok(landing) =
    list.key_find(quest_plan_support.stored_exits(), creature)
    as "the creature has a stored exit"
  landing
}

fn exit_class(creature: Int) -> doors.Class {
  doors.class_of_exit(
    creature:,
    landing: landing_of(creature),
    pads: quest_plan_support.stored_pads(),
    legs: route_bot.door_legs(),
  )
}

pub fn each_door_has_its_way_in_and_its_way_back_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  let place = quest_plan_support.place_of
  let doors = quest_plan_support.lab_doors()
  assert doors.to(doors:, world: 1833)
    == Some(doors.Pressed(36_236, place(29_589)))
  assert doors.back(doors:, from: 1833)
    == Some(doors.Stepped(place(29_589), place(32_715)))
  assert doors.to(doors:, world: 1982)
    == Some(doors.Stepped(place(33_436), place(33_753)))
  assert doors.back(doors:, from: 1982)
    == Some(doors.Stepped(place(33_753), place(33_436)))
}

pub fn the_lab_opens_with_its_quest_and_stays_open_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // Prerequisite 16933 on Creature2 36236 (prerequisiteIdAnimState): 7375 or 8551 accepted,
  // achieved or completed. Quest state 1 is accepted, 3 completed.
  let through = fn(faction, told) {
    let sources = quest_plan_support.malgrave_sources(faction:, spawned: [])
    let log =
      quest_plan_support.heard_one_by_one(
        list.map(told, fn(quest: #(Int, Int)) {
          quest_plan_support.told(quest: quest.0, state: quest.1)
        }),
      )
      |> quest_plan.in_the_zone
      |> quest_plan.with_level(level: 45)
    doors.to(doors: quest_plan.opened(sources:, log:).doors, world: 1833)
    |> option.is_some
  }
  let rows = [
    #(quest_plan_support.exile, [], False, "no quest"),
    #(quest_plan_support.exile, [#(7375, 1)], True, "7375 accepted"),
    #(quest_plan_support.exile, [#(7375, 3)], True, "7375 completed"),
    #(quest_plan_support.dominion, [], False, "no quest"),
    #(quest_plan_support.dominion, [#(8551, 1)], True, "8551 accepted"),
    #(quest_plan_support.dominion, [#(8551, 3)], True, "8551 completed"),
  ]
  list.each(rows, fn(row) {
    let #(faction, told, open, why) = row
    assert through(faction, told) == open as why
  })
}

pub fn a_start_zones_exit_is_no_door_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  let exits =
    [route_bot.Exile, route_bot.Dominion]
    |> list.flat_map(fn(side) { route_bot.start_legs(side:) })
    |> list.filter_map(fn(leg) {
      leg.exit
      |> option.map(fn(exit) { exit.creature })
      |> option.to_result(Nil)
    })
  assert list.length(exits) == 4
  assert list.map(exits, exit_class) == list.repeat(doors.StartZonesExit, 4)
}

pub fn a_place_with_no_way_back_is_no_door_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // The ships of Creature2 67491 and 67480 land in World 2997, from which nothing stored
  // leads out.
  assert start_place.world_id(landing_of(67_491)) == 2997
  assert list.map([67_491, 67_480], exit_class)
    == [doors.NoWayBack, doors.NoWayBack]
  assert doors.to(doors: quest_plan_support.lab_doors(), world: 2997) == None
}

pub fn a_row_that_lands_in_a_legs_world_is_no_door_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // The ship of Creature2 51204 and the console 38482: each lands in a world a leg plays in.
  assert list.map([51_204, 38_482], exit_class)
    == [doors.IntoALegsWorld, doors.IntoALegsWorld]
}

pub fn each_stored_exit_and_pad_has_a_class_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  let exits = quest_plan_support.stored_exits()
  let pads = quest_plan_support.stored_pads()
  assert list.length(exits) == 45
  assert list.length(pads) == 97
  assert list.all(exits, fn(exit) {
    doors.class_of_exit(
      creature: exit.0,
      landing: exit.1,
      pads:,
      legs: route_bot.door_legs(),
    )
    != doors.Unclassed
  })
  assert list.all(pads, fn(pad: cave_pads.PlacePad) {
    doors.class_of_pad(pad:, pads:, legs: route_bot.door_legs())
    != doors.Unclassed
  })
  // The bot asks for the door into a world, so no world has two where it plays.
  let worlds =
    list.map(doors.into(doors: quest_plan_support.lab_doors()), fn(door) {
      start_place.world_id(door.landing)
    })
  assert set.from_list(worlds) == set.from_list([1833, 1982])
  assert list.length(worlds) == 2
}

pub fn each_side_has_the_portal_of_its_own_capital_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // Drusera's first story world: the portal Creature2 50377 stands in Thayd (World 51) and
  // 50402 in Illium (World 22); the pad at 38712 carries each side to its own capital.
  let place = quest_plan_support.place_of
  let story = place(38_712)
  let doors_of = fn(side, leg) {
    doors.of(
      side:,
      exits: quest_plan_support.stored_exits(),
      pads: quest_plan_support.stored_pads(),
      stands: dict.from_list([
        #(51, set.from_list([50_377])),
        #(22, set.from_list([50_402])),
      ]),
      legs: route_bot.door_legs(),
    )
    |> doors.standing_in(world: leg)
  }
  let rows = [
    #(quest_plan_support.exile, 51, 50_377, 40_023),
    #(quest_plan_support.dominion, 22, 50_402, 40_027),
  ]
  list.each(rows, fn(row) {
    let #(side, capital, portal, landing) = row
    let doors = doors_of(side, capital)
    let world = start_place.world_id(story)
    assert doors.to(doors:, world:) == Some(doors.Pressed(portal, story))
    assert doors.back(doors:, from: world)
      == Some(doors.Stepped(story, place(landing)))
    // No portal stands where a leg plays in another world.
    assert doors.to(doors: doors_of(side, 1061), world:) == None
    // The pad to The Core (WorldLocation2 33436) stands in World 1061: a door from a leg
    // there, and none from a leg in a capital.
    assert doors.to(doors: doors_of(side, 1061), world: 1982)
      == Some(doors.Stepped(place(33_436), place(33_753)))
    assert doors.to(doors:, world: 1982) == None
  })
}
