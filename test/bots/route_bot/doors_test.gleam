//// The route bot's doors (`bots/route_bot/doors`): which stored exits and pads lead from
//// one area to another, and the chains they make. Expected values are the migrations' rows
//// of `zone_exit` and `teleporter_pad`, the client's WorldLocation2, Creature2 and
//// Prerequisite rows, the world database's and the place files' stands, and the legs of the
//// route.
//// - World 1833, Exo-Lab XC42: Creature2 36236 lands at WorldLocation2 29589 (migration
////   0205), and the pad at 29589 leads back to 32715.
//// - World 1982, The Core: the pads 33436 and 33753 lead to each other (migration 0190).
//// - The rooms under Illium (World 22): Creature2 62188 lands in the reception, 62186 in the
////   Enigma Chamber, 62187 back in the reception and 62189 on the ground (migration 0208).
////   Under Thayd (World 51): 62142 lands in the Secret Ops Center and 62159 leaves it.

import bots/game_client
import bots/quest_plan
import bots/route_bot
import bots/route_bot/bot_state
import bots/route_bot/doors.{Area, Chamber, Door, OpsCenter, Reception}
import bots/route_bot/hearing
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_door.{UnitCreateDoor}
import genesis_prime/data/message/unit_create_portal.{UnitCreatePortal}
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import qcheck
import support/message_support
import support/quest_plan_support
import support/route_world_data
import support/tutorial_bot_support
import support/whole_data
import tools/owned_test
import unitest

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

const lab = doors.Area(world: 1833, room: None)

const malgrave = doors.Area(world: 1061, room: None)

const illium = doors.Area(world: 22, room: None)

const thayd = doors.Area(world: 51, room: None)

const reception = Area(world: 22, room: Some(Reception))

const chamber = Area(world: 22, room: Some(Chamber))

const ops_center = Area(world: 51, room: Some(OpsCenter))

/// The door pressed at the creature in `from`.
fn pressed(from: doors.Area, creature: Int, landing: Int) -> doors.Door {
  Door(
    from:,
    way: doors.Pressed(creature:),
    landing: quest_plan_support.place_of(location_id: landing),
  )
}

/// The door of the pad at a WorldLocation2.
fn stepped(from: doors.Area, pad: Int, landing: Int) -> doors.Door {
  Door(
    from:,
    way: doors.Stepped(pad: quest_plan_support.place_of(location_id: pad)),
    landing: quest_plan_support.place_of(location_id: landing),
  )
}

pub fn each_door_has_its_way_in_and_its_way_back_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  let doors = quest_plan_support.lab_doors()
  let core = doors.Area(world: 1982, room: None)
  assert doors.next_door(doors:, from: malgrave, to: lab)
    == Some(pressed(malgrave, 36_236, 29_589))
  assert doors.next_door(doors:, from: lab, to: malgrave)
    == Some(stepped(lab, 29_589, 32_715))
  assert doors.next_door(doors:, from: malgrave, to: core)
    == Some(stepped(malgrave, 33_436, 33_753))
  assert doors.next_door(doors:, from: core, to: malgrave)
    == Some(stepped(core, 33_753, 33_436))
  // From one world behind a door to another by way of the ground.
  assert doors.next_door(doors:, from: lab, to: core)
    == Some(stepped(lab, 29_589, 32_715))
  assert doors.next_door(doors:, from: lab, to: lab) == None
}

pub fn the_chamber_is_two_doors_from_the_ground_and_two_back_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  let doors = quest_plan_support.capital_doors(quest_plan_support.dominion)
  assert doors.next_door(doors:, from: illium, to: chamber)
    == Some(pressed(illium, 62_188, 45_956))
  assert doors.next_door(doors:, from: reception, to: chamber)
    == Some(pressed(reception, 62_186, 46_291))
  assert doors.next_door(doors:, from: chamber, to: illium)
    == Some(pressed(chamber, 62_187, 46_040))
  assert doors.next_door(doors:, from: reception, to: illium)
    == Some(pressed(reception, 62_189, 45_976))
}

/// The pad of world `from` that lands in world `to`, each world's places 1000 apart.
fn planted_pad(from: Int, to: Int) -> cave_pads.PlacePad {
  let at = fn(world_id) {
    let assert Ok(place) =
      start_place.place(
        world_id:,
        world_zone_id: 1,
        x: int.to_float(world_id) *. 1000.0,
        y: 0.0,
        z: 0.0,
        facing: start_place.unturned,
      )
      as "a world's id is not 0"
    place
  }
  cave_pads.PlacePad(pad: at(from), landing: at(to), side: None)
}

const planted_worlds = [1, 2, 3, 4, 5]

/// The fewest pads from one world to another, by a walk of the pads one length at a time.
fn fewest(pads: List(#(Int, Int)), from: Int, to: Int) -> Result(Int, Nil) {
  let after = fn(reached: set.Set(Int)) {
    list.fold(pads, reached, fn(held, pad) {
      case set.contains(reached, pad.0) {
        True -> set.insert(held, pad.1)
        False -> held
      }
    })
  }
  list.index_fold(
    planted_worlds,
    #(set.from_list([from]), Error(Nil)),
    fn(walk, _, length) {
      let #(reached, found) = walk
      case found, set.contains(reached, to) {
        Error(Nil), True -> #(reached, Ok(length))
        _, _ -> #(after(reached), found)
      }
    },
  ).1
}

pub fn the_shortest_chain_is_taken_and_a_ring_of_doors_ends_test() -> Nil {
  // deadline: 20 s measured: 1000 small graphs
  use <- owned_test.run(60_000)
  // Over any pads between five worlds, World 1 a leg's ground: a door is given where a chain
  // leads to the world and, for another world than World 1, on back to it, and it is the
  // first pad of a shortest chain.
  let world = qcheck.bounded_int(from: 1, to: 5)
  qcheck.given(qcheck.list_from(qcheck.tuple2(world, world)), fn(drawn) {
    let pads = list.filter(drawn, fn(pad) { pad.0 != pad.1 })
    let doors =
      doors.of(
        side: quest_plan_support.exile,
        exits: [],
        pads: list.map(pads, fn(pad) { planted_pad(pad.0, pad.1) }),
        stands: dict.new(),
        rooms: doors.no_rooms(),
        legs: doors.Legs(worlds: set.from_list([1]), start_exits: set.new()),
      )
    use from <- list.each(planted_worlds)
    use to <- list.each(planted_worlds)
    let length = fewest(pads, from, to)
    let back = to == 1 || fewest(pads, to, 1) != Error(Nil)
    let door =
      doors.next_door(doors:, from: doors.ground(from), to: doors.ground(to))
    case from != to, length, back {
      True, Ok(length), True -> {
        let assert Some(door) = door as "a chain leads there"
        assert door.from == doors.ground(from)
        assert fewest(pads, start_place.world_id(door.landing), to)
          == Ok(length - 1)
      }
      _, _, _ -> {
        assert door == None
      }
    }
  })
}

pub fn each_receiver_is_in_its_room_test() -> Nil {
  // deadline: 20 s measured: four rows of the fixture tables
  use <- owned_test.run(60_000)
  let rooms = quest_plan_support.rooms()
  let area = fn(world, x, y, z) {
    doors.area_of(rooms:, world:, at: #(x, y, z))
  }
  // Takigurian (61415) is 31 m from the chamber's landing and 109 m from the reception's.
  assert area(22, -3251.606, -1026.71, -1827.412) == chamber
  // The Wellspring (61412), 89 m from the Ops Center's.
  assert area(51, 3757.754, -1108.519, -1251.891) == ops_center
  // The doors 62186, 62189, 62187 and 62159, each in its own room.
  assert area(22, -3153.83, -1034.367, -1781.568) == reception
  assert area(22, -3156.048, -1037.313, -1760.541) == reception
  assert area(22, -3253.91, -1026.505, -1791.011) == chamber
  assert area(51, 3769.559, -1104.244, -1346.852) == ops_center
  // The doors 62188 and 62142 and where 62189 and 62159 land: on the ground.
  assert area(22, -3458.512, -879.9229, -1054.016) == illium
  assert area(51, 3871.625, -892.5154, -3067.943) == thayd
  assert doors.area_at(rooms:, place: quest_plan_support.place_of(45_976))
    == illium
  assert doors.area_at(rooms:, place: quest_plan_support.place_of(46_290))
    == thayd
  // A room's position in another world is no room.
  assert area(51, -3251.606, -1026.71, -1827.412) == thayd
}

pub fn every_stand_within_150_m_of_a_room_is_at_its_height_test() -> Nil {
  // deadline: 20 s measured: the world database's spawn rows read once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.route_data()])
  let rooms = quest_plan_support.rooms()
  let spawns = dict.values(route_world_data.spawns())
  use #(landing, room) <- list.each([
    #(45_956, Reception),
    #(46_040, Reception),
    #(46_291, Chamber),
    #(46_297, OpsCenter),
  ])
  let place = quest_plan_support.place_of(location_id: landing)
  let world = start_place.world_id(place)
  let #(x, y, z) = quest_plan_support.position_of(location_id: landing)
  let near =
    list.filter(spawns, fn(spawn) {
      let #(in, #(a, b, c)) = spawn
      let squared =
        { a -. x }
        *. { a -. x }
        +. { b -. y }
        *. { b -. y }
        +. { c -. z }
        *. { c -. z }
      in == world && squared <=. 150.0 *. 150.0
    })
  list.each(near, fn(spawn) {
    let #(_, #(a, b, c)) = spawn
    // No stand of the open ground is near: each is within a storey of the landing.
    assert float.absolute_value(b -. y) <. 10.0
    assert doors.area_of(rooms:, world:, at: #(a, b, c)).room != None
  })
  // The Ops Center's stands are rows of the world database; the other rooms have none there.
  assert room != OpsCenter || near != []
}

pub fn a_pad_or_a_door_of_the_other_side_is_no_way_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // The story world 2173: Creature2 50377 in Thayd and 50402 in Illium lead in, and the pad
  // at WorldLocation2 38712 takes each side back to its own capital (40023, 40027).
  let story = doors.Area(world: 2173, room: None)
  use #(side, home, other, portal, back) <- list.each([
    #(quest_plan_support.exile, thayd, illium, 50_377, 40_023),
    #(quest_plan_support.dominion, illium, thayd, 50_402, 40_027),
  ])
  let doors = quest_plan_support.capital_doors(side)
  assert doors.next_door(doors:, from: home, to: story)
    == Some(pressed(home, portal, 38_712))
  assert doors.next_door(doors:, from: story, to: home)
    == Some(stepped(story, 38_712, back))
  assert doors.next_door(doors:, from: story, to: other) == None
  let leg = doors.standing_in(doors:, world: home.world)
  assert doors.next_door(doors: leg, from: home, to: other) == None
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
    doors.next_door(
      doors: quest_plan.opened(sources:, log:).doors,
      from: malgrave,
      to: lab,
    )
    != None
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
  assert list.map(exits, exit_class(_, malgrave))
    == list.repeat(doors.StartZonesExit, 4)
}

pub fn a_place_with_no_way_back_is_no_door_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // The ships of Creature2 67491 and 67480 land in World 2997, from which nothing stored
  // leads out.
  assert start_place.world_id(landing_of(67_491)) == 2997
  assert list.map([67_491, 67_480], exit_class(_, malgrave))
    == list.repeat(doors.NotUsed(doors.NoWayBack), 2)
  assert doors.next_door(
      doors: quest_plan_support.lab_doors(),
      from: malgrave,
      to: doors.Area(world: 2997, room: None),
    )
    == None
}

pub fn a_row_that_lands_in_a_legs_world_is_no_door_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // The ships of Creature2 51204 (Malgrave to Illium) and 47605 (Illium to Thayd) each go
  // from one leg's ground to another's. The console 38482 lands in the World it stands in.
  // A room's door lands in a leg's world too, and is a door.
  assert [exit_class(51_204, malgrave), exit_class(47_605, illium)]
    == list.repeat(doors.NotUsed(doors.BetweenLegsGrounds), 2)
  assert exit_class(38_482, malgrave) == doors.Inside
  assert exit_class(62_188, illium) == doors.Usable
  assert exit_class(62_189, reception) == doors.Usable
}

/// The class of the stored exit of a creature that stands in `from`.
fn exit_class(creature: Int, from: doors.Area) -> doors.Class {
  doors.class_of_exit(
    creature:,
    landing: landing_of(creature),
    from:,
    pads: quest_plan_support.stored_pads(),
    rooms: quest_plan_support.rooms(),
    legs: route_bot.door_legs(),
  )
}

pub fn each_stored_door_has_a_class_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  let exits = quest_plan_support.stored_exits()
  let pads = quest_plan_support.stored_pads()
  assert list.length(exits) == 45
  assert list.length(pads) == 97
  // Every stored exit is named here by what it is, so a new one fails until it is classed.
  let by_class = [
    #(doors.StartZonesExit, [27_196, 32_269, 39_962, 46_980]),
    #(doors.Usable, [
      36_236,
      50_377,
      50_402,
      50_431,
      50_439,
      50_853,
      50_854,
      56_258,
      56_259,
      56_260,
      56_261,
      62_142,
      62_159,
      62_186,
      62_187,
      62_188,
      62_189,
    ]),
    // The consoles of Malgrave and the ships that go from one place of a World to another.
    #(doors.Inside, [
      38_466,
      38_467,
      38_481,
      38_482,
      46_791,
      46_792,
      46_796,
      46_797,
      47_505,
      47_606,
      67_490,
    ]),
    // The ships from one World to another.
    #(doors.NotUsed(doors.BetweenLegsGrounds), [
      47_459,
      47_605,
      51_202,
      51_204,
      51_207,
      51_208,
      67_487,
      67_488,
      67_492,
      67_493,
      67_494,
    ]),
    #(doors.NotUsed(doors.NoWayBack), [67_480, 67_491]),
  ]
  let named = list.flat_map(by_class, fn(row) { row.1 })
  assert list.sort(named, int.compare)
    == list.sort(list.map(exits, fn(exit) { exit.0 }), int.compare)
  // Where each stands: the room doors in their rooms, the others on the open ground of the
  // World their place file or the world database has them in. Northern Wilds (World 426) is
  // one no stored exit lands in.
  let stands_in = fn(creature) {
    case creature {
      62_186 | 62_189 -> reception
      62_187 -> chamber
      62_159 -> ops_center
      62_142 | 47_459 | 51_207 | 67_487 | 67_488 | 67_490 -> thayd
      47_505 | 47_605 | 47_606 | 51_202 | 67_492 | 67_493 | 67_494 -> illium
      38_466
      | 38_467
      | 38_481
      | 38_482
      | 46_791
      | 46_792
      | 46_796
      | 46_797
      | 51_204
      | 51_208 -> malgrave
      _ -> doors.Area(world: 426, room: None)
    }
  }
  list.each(by_class, fn(row) {
    let #(class, creatures) = row
    list.each(creatures, fn(creature) {
      assert exit_class(creature, stands_in(creature)) == class
        as int.to_string(creature)
    })
  })
  list.each([doors.BetweenLegsGrounds, doors.NoWayBack], fn(why) {
    assert string.starts_with(doors.why_unused(why:), "not used yet: ")
  })
  list.each(pads, fn(pad: cave_pads.PlacePad) {
    let class =
      doors.class_of_pad(
        pad:,
        pads:,
        rooms: quest_plan_support.rooms(),
        legs: route_bot.door_legs(),
      )
    assert class != doors.StartZonesExit
  })
  // The bot asks for the door into a world, so no world has two where it plays.
  let worlds =
    list.map(doors.into(doors: quest_plan_support.lab_doors()), fn(door) {
      start_place.world_id(door.landing)
    })
  assert set.from_list(worlds) == set.from_list([1833, 1982])
}

pub fn each_side_has_the_portal_of_its_own_capital_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // Drusera's first story world: the portal Creature2 50377 stands in Thayd (World 51) and
  // 50402 in Illium (World 22); the pad at 38712 carries each side to its own capital.
  let story = doors.Area(world: 2173, room: None)
  let core = doors.Area(world: 1982, room: None)
  use #(side, capital, portal) <- list.each([
    #(quest_plan_support.exile, thayd, 50_377),
    #(quest_plan_support.dominion, illium, 50_402),
  ])
  let every = quest_plan_support.capital_doors(side)
  let doors_of = fn(world) { doors.standing_in(doors: every, world:) }
  assert doors.next_door(
      doors: doors_of(capital.world),
      from: capital,
      to: story,
    )
    == Some(pressed(capital, portal, 38_712))
  // No portal stands where a leg plays in another world.
  assert doors.next_door(doors: doors_of(1061), from: malgrave, to: story)
    == None
  // The pad to The Core (WorldLocation2 33436) stands in World 1061: a door from a leg
  // there, and none from a leg in a capital.
  assert doors.next_door(doors: doors_of(1061), from: malgrave, to: core)
    == Some(stepped(malgrave, 33_436, 33_753))
  assert doors.next_door(
      doors: doors_of(capital.world),
      from: capital,
      to: core,
    )
    == None
}

pub fn a_move_is_in_the_zone_of_a_door_that_lands_there_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // The landings under Illium (WorldLocation2 45956, 46291 and 46040) and the one of the way
  // out (45976). 1402 stands for the leg's zone, that of Wilderrun.
  let doors = quest_plan_support.capital_doors(quest_plan_support.dominion)
  let zone = fn(location_id) {
    Some(start_place.world_zone_id(quest_plan_support.place_of(location_id:)))
  }
  let leg_zone = 1402
  let ground = doors.ground(22)
  let reception = Area(22, Some(Reception))
  let chamber = Area(22, Some(Chamber))
  let arrived = fn(from, to) {
    doors.zone_on_arrival(doors:, from:, to:, leg_zone:)
  }
  assert arrived(ground, reception) == zone(45_956) as "in by the door"
  assert arrived(reception, ground) == zone(45_976) as "out by the door"
  assert arrived(ground, chamber) == zone(46_291)
    as "no one door from the ground: the zone of a door into the chamber"
  assert arrived(chamber, ground) == Some(leg_zone)
    as "no one door from the chamber to the ground, as a Holocrypt's move"
  assert arrived(chamber, chamber) == None as "the zone is kept in one area"
}
