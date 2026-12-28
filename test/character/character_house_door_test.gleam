//// The two doors of a house at the character's rule: the client reports each by itself (0x04E6)
//// under a decor id no decor has, the character asks its map to stand a unit for it, and a press
//// of a door (0x052F) moves the player to the other side. Expected values come from these places.
//// - `opcode.0x4e6.door`, `0x1405b2450`: the two ids are the residence id cut to 60 bits, without
////   and with the top bit; a removal of both comes with an empty place.
//// - `0x1405b2b50`: the two places of a house (test/support/house_door_support).
//// - `0x14039d730`: the client sends 0x052F for a unit linked to the house's door model, which
////   is why each unit claims the pair of its door's id and the house plot's WorldSocket, 1159.
//// - `opcode.0x52f`: a press names the residence alone.
//// - `0x140c48300`: the client takes a press within 8.0 of the unit, edge to edge, and a request
////   may add 3.0. A player's hit radius is its Race row's, the door's is Creature2DisplayInfo
////   32614's 1.0 (the display of Creature2 72338).
//// - GameFormula 1099: a height more than 60 below the plot's ground, -715, is inside the house.
//// - The 2 units a report may be from the table's place are a marked guess.

import character/world_entry_support as support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/visit
import genesis_prime/data/message/client_request
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport, HousingDecorPropReport,
}
import genesis_prime/data/message/housing_door_use.{HousingDoorUse}
import genesis_prime/data/message/housing_plug_asked
import genesis_prime/data/table/id.{Creature2Id, RaceId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{type HeldResidence}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/decor_rule_support
import support/facts_support
import support/house_door_support.{type Door, type House}
import support/visit_support
import tools/owned_test

const residence_id = 9

const realm = 1

/// HousingPlotInfo.worldSocketId of the house plot.
const house_socket = 1159

/// Creature2 72338, "Housing Door", the active prop of every house's door decor.
const door_creature = 72_338

/// The hit radius of the unit of a door.
const door_radius = 1.0

/// How far apart, edge to edge, a press is taken.
const press_reach = 11.0

/// A character in the world on its plot, holding this residence and 100,000 credits.
fn holding(residence residence: HeldResidence) -> #(State, Rules) {
  let #(_, rules) = driver.a_medic_at(level: 3)
  let #(_, state, _) =
    support.entry_residing(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      place: support.skyplot_place(),
      residence: Some(residence),
      realm_id: realm,
    )
  #(
    State(
      ..state,
      currencies: currency.from_held(held: [
        store.HeldCurrency(currency_type_id: 1, amount: 100_000),
      ]),
    ),
    rules,
  )
}

fn living_in(house house: House) -> #(State, Rules) {
  holding(residence: decor_rule_support.housed(house.plug))
}

/// A loaded report of the door `decor_id` at `door`, with the house's door decor.
fn loaded(
  house house: House,
  decor_id decor_id: Int,
  door door: Door,
) -> HousingDecorPropReport {
  house_door_support.report(
    realm:,
    residence_id:,
    decor_id:,
    info: house.door_decor,
    state: 0,
    door:,
  )
}

/// The ask to stand the unit of the door `decor_id` at `door`, claiming the door's model.
fn stand(
  state state: State,
  house house: House,
  decor_id decor_id: Int,
  door door: Door,
) -> map_message.CharacterTold {
  map_message.StandProp(
    unit: state.unit,
    prop: map_message.Prop(
      decor_id:,
      creature_id: Creature2Id(door_creature),
      place: house_door_support.unit_place(plot: support.skyplot_place(), door:),
      link: Some(map_message.WorldLink(
        world_object_id: decor_id,
        world_socket_id: house_socket,
      )),
      stands_for: map_message.DoorOf(plug_item_id: house.plug),
    ),
  )
}

/// Both doors of the house reported and stood.
fn with_both_doors(house house: House) -> #(State, Rules) {
  let #(state, rules) = living_in(house:)
  let plain = house_door_support.plain_id(residence_id:)
  let top = house_door_support.top_bit_id(residence_id:)
  let #(state, first) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: loaded(house, plain, house.outside),
    )
  let #(state, second) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: loaded(house, top, house.inside),
    )
  assert decor_rule_support.told(first)
    == [stand(state:, house:, decor_id: plain, door: house.outside)]
    as "the door of the Outside column stands"
  assert decor_rule_support.told(second)
    == [stand(state:, house:, decor_id: top, door: house.inside)]
    as "the door of the Inside column stands"
  #(state, rules)
}

pub fn each_house_door_report_stands_a_door_linked_to_that_door_test() {
  use <- owned_test.run(60_000)
  let plain = house_door_support.plain_id(residence_id:)
  let top = house_door_support.top_bit_id(residence_id:)
  [
    #(
      house_door_support.house_295(),
      [#(plain, house_door_support.house_295().outside)],
      "the plain id",
    ),
    #(
      house_door_support.house_295(),
      [#(top, house_door_support.house_295().inside)],
      "the top-bit id",
    ),
    #(
      house_door_support.house_296(),
      [
        #(plain, house_door_support.house_296().outside),
        #(top, house_door_support.house_296().inside),
      ],
      "a design with swapped columns",
    ),
  ]
  |> list.each(fn(row) {
    let #(house, doors, reason) = row
    let #(state, rules) = living_in(house:)
    list.fold(doors, state, fn(state, door) {
      let #(decor_id, door) = door
      let #(state, outs) =
        decor_rule_support.reports(
          state:,
          rules:,
          report: loaded(house, decor_id, door),
        )
      assert decor_rule_support.told(outs)
        == [stand(state:, house:, decor_id:, door:)]
        as reason
      assert driver.all_frames(outs) == [] as reason
      // The map's answer is told the client by nothing: it needs no 0x053A for a door.
      let #(state, answered) =
        driver.steps(state:, rules:, messages: [
          decor_rule_support.prop_stood(state:, decor_id:, unit_id: 40),
        ])
      assert driver.all_frames(answered) == [] as reason
      state
    })
  })
}

/// Whether the lines are the one refusal that starts with `why`.
fn refused_as(lines: List(#(step.LogLevel, String)), why why: String) -> Bool {
  case lines {
    [#(step.LogInfo, line)] ->
      string.starts_with(line, "a prop's report is refused: " <> why)
    _ -> False
  }
}

pub fn a_door_report_the_house_does_not_back_stands_nothing_test() {
  use <- owned_test.run(60_000)
  let house = house_door_support.house_295()
  let plain = house_door_support.plain_id(residence_id:)
  let good = loaded(house, plain, house.outside)
  let other_home =
    HousingDecorPropReport(..good, residence_id: 10, decor_id: 10)
  let not_finite = HousingDecorPropReport(..good, position_x: 0x7FC00000)
  let moved = fn(door: Door, by: Float) {
    HousingDecorPropReport(..good, position_x: float32.to_bits(door.x +. by))
  }
  let yard = decor_rule_support.yard()
  let home = decor_rule_support.housed(house.plug)
  // Each row: the residence, the report and the start of the line it logs.
  [
    #(
      home,
      other_home,
      "a residence that is not the home stood on",
      "another home",
    ),
    #(yard, good, "a door of a house, where none stands", "no house"),
    #(
      home,
      HousingDecorPropReport(..good, housing_decor_info_id: 178),
      "an info id that is not the house door's",
      "another door decor",
    ),
    // Plug 296 shares the door decor, so the info id lets the report through and the place
    // does not.
    #(
      home,
      loaded(house, plain, house_door_support.house_296().outside),
      "a place that is not the door's, ",
      "the old house's place",
    ),
    #(
      home,
      loaded(house, plain, house.inside),
      "a place that is not the door's, ",
      "the plain id at the Inside column's place",
    ),
    #(
      home,
      moved(house.outside, 2.5),
      "a place that is not the door's, ",
      "2.5 units off",
    ),
    #(
      home,
      not_finite,
      "a place or turn that is no finite number or has no length",
      "no finite place",
    ),
  ]
  |> list.each(fn(row) {
    let #(residence, report, why, reason) = row
    let #(state, rules) = holding(residence:)
    let #(_, outs) = decor_rule_support.reports(state:, rules:, report:)
    assert decor_rule_support.told(outs) == [] as reason
    assert driver.all_frames(outs) == [] as reason
    assert refused_as(driver.logs(outs:), why:) as reason
  })
  // Decor id 0 is a part of the house: nothing, and no line.
  let #(state, rules) = holding(residence: home)
  let #(_, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: HousingDecorPropReport(..good, decor_id: 0),
    )
  assert decor_rule_support.told(outs) == [] && driver.logs(outs:) == []
    as "decor id 0 loaded"
  // With the door standing, these change nothing and log nothing.
  let #(state, rules) = living_in(house:)
  let #(state, first) = decor_rule_support.reports(state:, rules:, report: good)
  assert decor_rule_support.told(first)
    == [stand(state:, house:, decor_id: plain, door: house.outside)]
  let removal = fn(decor_id, info) {
    house_door_support.removal(realm:, residence_id:, decor_id:, info:)
  }
  [
    #(removal(0, house.door_decor), "decor id 0 removed"),
    #(removal(plain, 178), "the old house's removal"),
    #(
      removal(house_door_support.top_bit_id(residence_id:), house.door_decor),
      "a removal of a door that does not stand",
    ),
    #(good, "the door stands on"),
  ]
  |> list.fold(state, fn(state, row) {
    let #(report, reason) = row
    let #(state, outs) = decor_rule_support.reports(state:, rules:, report:)
    assert decor_rule_support.told(outs) == [] as reason
    assert driver.logs(outs:) == [] as reason
    state
  })
}

pub fn a_later_door_report_at_another_place_replaces_the_door_test() {
  use <- owned_test.run(60_000)
  let house = house_door_support.house_295()
  let plain = house_door_support.plain_id(residence_id:)
  let #(state, rules) = living_in(house:)
  let good = loaded(house, plain, house.outside)
  let nearby =
    house_door_support.Door(..house.outside, x: house.outside.x +. 1.0)
  let #(state, first) = decor_rule_support.reports(state:, rules:, report: good)
  assert decor_rule_support.told(first)
    == [stand(state:, house:, decor_id: plain, door: house.outside)]
  [
    #(good, [], "the same place"),
    #(
      loaded(house, plain, nearby),
      [stand(state:, house:, decor_id: plain, door: nearby)],
      "another place",
    ),
    #(HousingDecorPropReport(..good, state: 1), [], "unloaded"),
    #(
      house_door_support.removal(
        realm:,
        residence_id:,
        decor_id: plain,
        info: house.door_decor,
      ),
      [map_message.RemoveProp(unit: state.unit, decor_id: plain)],
      "removed, with the place (0, 0, 0)",
    ),
    #(
      good,
      [stand(state:, house:, decor_id: plain, door: house.outside)],
      "loaded again",
    ),
  ]
  |> list.fold(state, fn(state, row) {
    let #(report, expected, reason) = row
    let #(state, outs) = decor_rule_support.reports(state:, rules:, report:)
    assert decor_rule_support.told(outs) == expected as reason
    assert driver.logs(outs:) == [] as reason
    state
  })
}

pub fn changing_the_house_takes_both_doors_down_test() {
  use <- owned_test.run(60_000)
  let house = house_door_support.house_295()
  let place =
    decor_rule_support.plug_placement(
      realm:,
      residence_id:,
      plug: 367,
      price: 2500,
    )
  let remove = decor_rule_support.removal(realm:, residence_id:)
  [#(place, "replaced"), #(remove, "removed")]
  |> list.each(fn(row) {
    let #(order, reason) = row
    let #(state, rules) = with_both_doors(house:)
    let #(asking, _) =
      decor_rule_support.intends(
        state:,
        rules:,
        intent: intent_character.AfterUnit(
          client_request.HousingPlug(
            asked: housing_plug_asked.HousingPlugUpdate(order),
          ),
        ),
        place: support.skyplot_place(),
      )
    let #(after, outs) =
      decor_rule_support.answered(
        state: asking,
        rules:,
        outcome: decor_rule_support.saved(),
      )
    let assert [changed, first, second, map_message.StandPlugs(..)] =
      decor_rule_support.told(outs)
      as { reason <> ": both doors go before the new building" }
    assert changed
      == map_message.PlotChanged(
        unit: state.unit,
        change: map_answer.PlotChange(
          placed: [],
          gone: [],
          house: map_answer.HouseNow(plug_item_id: case reason {
            "replaced" -> Some(367)
            _ -> None
          }),
        ),
      )
      as { reason <> ": and the map is told of the house first" }
    assert [first, second]
      == [
        map_message.RemoveProp(
          unit: state.unit,
          decor_id: house_door_support.plain_id(residence_id:),
        ),
        map_message.RemoveProp(
          unit: state.unit,
          decor_id: house_door_support.top_bit_id(residence_id:),
        ),
      ]
      as reason
    // The old house's late removal finds nothing to take.
    let #(_, late) =
      decor_rule_support.reports(
        state: after,
        rules:,
        report: house_door_support.removal(
          realm:,
          residence_id:,
          decor_id: house_door_support.plain_id(residence_id:),
          info: house.door_decor,
        ),
      )
    assert decor_rule_support.told(late) == [] as reason
  })
}

/// The player presses a door, standing at `place`, alive or dead.
fn presses(
  state state: State,
  rules rules: Rules,
  residence_id residence_id: Int,
  place place: Place,
  dead dead: Bool,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.AfterUnit(
        client_request.HousingPlug(
          asked: housing_plug_asked.HousingDoorUse(HousingDoorUse(
            residence_realm: realm,
            residence_id:,
          )),
        ),
      ),
      facts: unit_facts.Facts(
        ..facts_support.none(),
        life: unit_facts.OwnLife(dead:, in_combat: False, saved_health: 100),
        place:,
      ),
    ),
  ])
}

/// Where the outs ask the unit to put the player.
fn placed_at(outs: List(Out)) -> List(Place) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Place(place:, ..)) -> Ok(place)
      _ -> Error(Nil)
    }
  })
}

/// The plot's place at `x`, `y` and `z`.
fn standing_at(x: Float, y: Float, z: Float) -> Place {
  support.skyplot_place() |> start_place.moved(x:, y:, z:)
}

fn beside(door: Door) -> Place {
  standing_at(door.x +. 2.0, door.y, door.z)
}

pub fn using_the_door_moves_the_player_to_the_other_side_test() {
  use <- owned_test.run(60_000)
  let low = house_door_support.house_295()
  let swapped = house_door_support.house_296()
  // Each row: the house, where the player stands and the door on the other side.
  [
    #(low, beside(low.outside), low.inside, "in"),
    #(low, beside(low.inside), low.outside, "out"),
    #(swapped, beside(swapped.inside), swapped.outside, "in, columns swapped"),
    #(swapped, beside(swapped.outside), swapped.inside, "out, columns swapped"),
    #(
      low,
      standing_at(low.outside.x +. 2.0, -715.0, low.outside.z),
      low.inside,
      "at the plot's ground",
    ),
  ]
  |> list.each(fn(row) {
    let #(house, from, other, reason) = row
    let #(state, rules) = with_both_doors(house:)
    let #(_, outs) =
      presses(state:, rules:, residence_id:, place: from, dead: False)
    let assert [place] = placed_at(outs) as reason
    assert house_door_support.at_door(
      place:,
      plot: support.skyplot_place(),
      door: other,
    )
      as reason
    assert driver.all_frames(outs) == [] as "the move's frames are the unit's"
  })
  // A visitor, who holds no home, presses a door of the house it visits.
  let #(state, rules) = with_both_doors(house: low)
  let assert Some(visited) = state.residence
  let visitor =
    State(
      ..state,
      residence: None,
      visiting: visit.Entering(home: visit_support.home(visited)),
    )
  let #(_, outs) =
    presses(
      state: visitor,
      rules:,
      residence_id:,
      place: beside(low.outside),
      dead: False,
    )
  let assert [place] = placed_at(outs) as "a visited house's door"
  assert house_door_support.at_door(
    place:,
    plot: support.skyplot_place(),
    door: low.inside,
  )
    as "a visited house's door"
}

pub fn a_door_press_the_client_could_not_send_moves_nobody_test() {
  use <- owned_test.run(60_000)
  let house = house_door_support.house_295()
  let race =
    hit_radius.of_playing(tables: character_tables.shared(), race_id: RaceId(1))
  let #(state, rules) = with_both_doors(house:)
  assert state.loaded.race_id == RaceId(1) as "the medic is a Human"
  // Edge to edge: the two radii and the reach.
  let at = fn(gap: Float) {
    standing_at(
      house.outside.x +. race +. door_radius +. gap,
      house.outside.y,
      house.outside.z,
    )
  }
  let near = beside(house.outside)
  let #(_, taken) =
    presses(
      state:,
      rules:,
      residence_id:,
      place: at(press_reach -. 0.1),
      dead: False,
    )
  assert list.length(placed_at(taken)) == 1 as "within reach"
  let #(yard, yard_rules) = holding(residence: decor_rule_support.yard())
  let #(unreported, unreported_rules) =
    holding(residence: decor_rule_support.housed(295))
  [
    #(state, rules, 10, near, False, "another residence"),
    #(yard, yard_rules, residence_id, near, False, "no house"),
    #(
      unreported,
      unreported_rules,
      residence_id,
      near,
      False,
      "a door the client has not reported",
    ),
    #(state, rules, residence_id, near, True, "a dead player"),
    #(state, rules, residence_id, at(press_reach +. 0.1), False, "beyond 11.0"),
  ]
  |> list.each(fn(row) {
    let #(state, rules, named, place, dead, reason) = row
    let #(_, outs) = presses(state:, rules:, residence_id: named, place:, dead:)
    assert placed_at(outs) == [] as reason
    let assert [#(step.LogWarning, line)] = driver.logs(outs:) as reason
    assert string.starts_with(line, "a house door's press was refused: ")
      as reason
  })
}
