//// A decor's active prop, at the character's rule: the client reports by itself where the prop
//// stands (0x04E6), the character asks its map to stand it, tells the client which unit the map
//// made (0x053A) and takes it down when the decor goes. A report it refuses leaves one info line
//// for each reason in a stay. Expected values come from these places.
//// - `opcode.0x4e6`: the report's fields and its states, 0 loaded, 1 unloaded, 2 removed;
////   `opcode.0x4e6.door` and `opcode.0x4e6.decor_id_0`: the ids no decor has. A door's report
////   is the house's (test/character/character_house_door_test.gleam).
//// - The pairs of a stored and a reported place are those a real client reported for decor the
////   store held: off plot 0 the report is (1472 + z, -715 + y, 1440 - x), and on plot 0 the
////   building's map moves that origin by its own amount, so a report within 5 units is taken
////   (marked guess).
//// - `0x1404c7160`: a decor entry sent again destroys the client's object and builds a new one,
////   which is reported removed and then loaded.
//// - `opcode.0x53a`, `0x1405ae900`: the unit that stands for a decor's prop.
//// - `opcode.0x262.simple`, `0x1404c4560`: the unit claims the decor's model, filed under the
////   decor id and the house plot's WorldSocket, 1159; a decor whose HookAsset is an invisible
////   box has no model to claim.
//// - The decor rows: 49, 50, 168, 455, 457 and 461 are chairs (creatures 65812, 65813, 65830,
////   65821, 65823, 65811), 5380 a person (77118, its hook an invisible box), 476 a mailbox
////   (35185), 27 a table with no prop, 61 names creature -1, 726 a mannequin, 1894 a
////   path-locked prop, 26 a house door, 1819 a prop with an activate spell of its own and 1778
////   a target dummy.

import character/world_entry_support as support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/decor
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/data/message/housing_decor_crate_all.{HousingDecorCrateAll}
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport, HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_unit.{HousingDecorUnit}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/message/housing_edit_mode.{HousingEditMode}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  type HeldDecor, DecorPosition, DecorRotation, FreeDecor, HeldDecor, Placement,
}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/decor_entry_support
import support/decor_rule_support
import tools/owned_test

const residence_id = 9

const realm = 1

/// The first decor id the store makes.
const first_id = 1_099_511_627_776

/// HousingPlotInfo.worldSocketId of the house plot.
const house_socket = 1159

/// The plot index of a decor on no plot.
const no_plot = 0x7fffffff

const no_turn = #(0.0, 0.0, 0.0, 1.0)

/// The rotation the client reports for a decor stored with no turn.
const reported_no_turn = #(0.0, 0.7071065902709961, 0.0, 0.70710688829422)

/// A decor the store held and what the real client reported for it.
type Pair {
  Pair(
    n: Int,
    info: Int,
    creature: Int,
    plot: Int,
    stored: #(Float, Float, Float),
    turn: #(Float, Float, Float, Float),
    reported: #(Float, Float, Float),
    reported_turn: #(Float, Float, Float, Float),
  )
}

fn pairs() -> List(Pair) {
  [
    Pair(
      0,
      49,
      65_812,
      0,
      #(10.0, 0.5, 20.0),
      no_turn,
      #(1491.9940185546875, -715.3342895507812, 1429.9998779296875),
      reported_no_turn,
    ),
    Pair(
      1,
      50,
      65_813,
      0,
      #(-12.0, 1.0, 8.0),
      #(0.0, 0.25881904, 0.0, 0.9659258),
      #(1479.994, -714.834, 1451.9999),
      #(0.0, 0.866025447845459, 0.0, 0.5),
    ),
    Pair(
      2,
      5380,
      77_118,
      0,
      #(15.0, 0.25, -10.0),
      no_turn,
      #(1461.994, -715.584, 1424.9999),
      reported_no_turn,
    ),
    Pair(
      3,
      476,
      35_185,
      0,
      #(-20.0, 0.75, -15.0),
      no_turn,
      #(1456.994, -715.084, 1459.9999),
      reported_no_turn,
    ),
    Pair(
      4,
      455,
      65_821,
      0,
      #(5.0, 2.0, 30.0),
      #(0.17364818, 0.0, 0.0, 0.9848077),
      #(1501.994, -713.834, 1434.9999),
      #(
        0.12278782576322556,
        0.6963642239570618,
        -0.12278778105974197,
        0.6963642835617065,
      ),
    ),
    Pair(
      5,
      457,
      65_823,
      0,
      #(0.0, 1.5, 25.0),
      #(0.097278945, 0.41716388, 0.002583606, 0.90360636),
      #(1496.994, -714.334, 1439.9999),
      #(
        0.07061349600553513,
        0.9339255094528198,
        -0.06695970892906189,
        0.3439669609069824,
      ),
    ),
    Pair(
      6,
      461,
      65_811,
      no_plot,
      #(10.0, 0.5, 20.0),
      no_turn,
      #(1491.99988, -714.49994, 1429.99988),
      #(0.0, 0.7071067, 0.0, 0.7071068),
    ),
    Pair(
      7,
      168,
      65_830,
      1,
      #(10.0, 0.5, 20.0),
      #(0.0, 0.25881904, 0.0, 0.9659258),
      #(1491.99988, -714.49994, 1429.99988),
      #(0.0, 0.8660254, 0.0, 0.5),
    ),
  ]
}

fn pair(n: Int) -> Pair {
  let assert Ok(found) = list.find(pairs(), fn(pair) { pair.n == n })
  found
}

fn crated(n n: Int, info info: Int) -> HeldDecor {
  decor_rule_support.held(decor_id: first_id + n, info:)
}

fn stored(pair: Pair) -> HeldDecor {
  let #(x, y, z) = pair.stored
  let #(rx, ry, rz, rw) = pair.turn
  HeldDecor(
    ..crated(n: pair.n, info: pair.info),
    placed: Some(
      Placement(
        ..decor_rule_support.placement(placed_type: FreeDecor, x: 0.0, y: 0.0),
        plot_index: pair.plot,
        position: DecorPosition(
          x: float32.rounded(x),
          y: float32.rounded(y),
          z: float32.rounded(z),
        ),
        rotation: DecorRotation(
          x: float32.rounded(rx),
          y: float32.rounded(ry),
          z: float32.rounded(rz),
          w: float32.rounded(rw),
        ),
      ),
    ),
  )
}

/// A character in the world on its plot, holding residence 9 with this decor.
fn on_plot(decor decor: List(HeldDecor)) -> #(State, Rules) {
  let #(_, rules) = driver.a_medic_at(level: 3)
  let #(_, state, _) =
    support.entry_holding_decor(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      place: support.skyplot_place(),
      residence: Some(store.HeldResidence(
        residence_id:,
        housing_property_info_id: 35,
      )),
      decor:,
      realm_id: realm,
    )
  #(state, rules)
}

/// The report of a prop of this decor in `status` at the pair's reported place.
fn report_of(pair: Pair, status status: Int) -> HousingDecorPropReport {
  let #(x, y, z) = pair.reported
  let #(rx, ry, rz, rw) = pair.reported_turn
  HousingDecorPropReport(
    ..decor_entry_support.prop_report(
      realm:,
      residence_id:,
      decor_id: first_id + pair.n,
      info: pair.info,
      state: status,
    ),
    position_x: float32.to_bits(x),
    position_y: float32.to_bits(y),
    position_z: float32.to_bits(z),
    rotation_x: float32.to_bits(rx),
    rotation_y: float32.to_bits(ry),
    rotation_z: float32.to_bits(rz),
    rotation_w: float32.to_bits(rw),
  )
}

fn changes(
  state state: State,
  rules rules: Rules,
  operation operation: Int,
  entry entry: DecorEntry,
) -> #(State, List(Out)) {
  decor_rule_support.asks(
    state:,
    rules:,
    asked: housing_decor_asked.HousingDecorUpdate(
      HousingDecorUpdate(operation:, entries: [entry], pay_with_tokens: [0]),
    ),
    place: support.skyplot_place(),
  )
}

/// The ask to stand the pair's prop: the reported place in the plot's world and area, facing
/// as the reported turn does at length 1, and the link to the decor's model.
fn stand(
  state state: State,
  pair pair: Pair,
  link link: Option(map_message.WorldLink),
) -> map_message.CharacterTold {
  let #(x, y, z) = pair.reported
  let #(rx, ry, rz, rw) = pair.reported_turn
  let assert Ok(turn) =
    decor.normalised(
      float32.rounded(rx),
      float32.rounded(ry),
      float32.rounded(rz),
      float32.rounded(rw),
    )
    as "the reported turn has a length"
  let assert Some(placement) = stored(pair).placed
  map_message.StandProp(
    unit: state.unit,
    prop: map_message.Prop(
      decor_id: first_id + pair.n,
      creature_id: Creature2Id(pair.creature),
      place: support.skyplot_place()
        |> start_place.moved(
          x: float32.rounded(x),
          y: float32.rounded(y),
          z: float32.rounded(z),
        )
        |> start_place.turned(start_place.facing_of_quaternion(
          x: turn.x,
          y: turn.y,
          z: turn.z,
          w: turn.w,
        )),
      link:,
      stands_for: map_message.StoredAt(placement:),
    ),
  )
}

fn linked_to(pair: Pair) -> Option(map_message.WorldLink) {
  Some(map_message.WorldLink(
    world_object_id: first_id + pair.n,
    world_socket_id: house_socket,
  ))
}

/// What the map is told of a saved change to the player's own plot.
fn changed(
  state state: State,
  placed placed: List(Int),
  gone gone: List(Int),
) -> map_message.CharacterTold {
  map_message.PlotChanged(
    unit: state.unit,
    change: map_answer.PlotChange(placed:, gone:, house: map_answer.SameHouse),
  )
}

fn removal(state state: State, n n: Int) -> map_message.CharacterTold {
  map_message.RemoveProp(unit: state.unit, decor_id: first_id + n)
}

/// The log lines of a refused report: one info line with `why`, or none for a quiet report.
fn refused(why why: Option(String)) -> List(#(step.LogLevel, String)) {
  option.values([why])
  |> list.map(fn(why) { #(step.LogInfo, "a prop's report is refused: " <> why) })
}

const another_residence = "a residence that is not the home stood on"

const unknown_state = "a state above 2"

const unknown_decor = "a decor the residence does not hold"

const another_info = "an info id that is not the decor's"

const unserved = "a class the server does not stand: "

const bad_numbers = "a place or turn that is no finite number or has no length"

/// A wrong place's line says how far it is from the stored one and the decor's plot index.
const wrong_place = "a place that is not the stored one, "

/// Whether the outs settle the intent with nothing asked of the map and nothing written.
fn quiet(outs: List(Out)) -> Bool {
  decor_rule_support.told(outs) == []
  && driver.all_frames(outs) == []
  && list.contains(
    outs,
    character_rule.ToLink(link_message.Settled(seq: 1, frames: [])),
  )
}

/// The character after the first pair's prop was asked of the map.
fn standing_first() -> #(State, Rules) {
  let #(state, rules) = on_plot(decor: [stored(pair(0))])
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(pair(0), status: 0),
    )
  assert decor_rule_support.told(outs)
    == [stand(state:, pair: pair(0), link: linked_to(pair(0)))]
    as "the first report stands the prop"
  #(state, rules)
}

pub fn a_report_of_a_placed_prop_decor_stands_its_unit_at_the_reported_place_test() {
  use <- owned_test.run(60_000)
  list.each(pairs(), fn(pair) {
    let #(state, rules) = on_plot(decor: [stored(pair)])
    let #(state, outs) =
      decor_rule_support.reports(
        state:,
        rules:,
        report: report_of(pair, status: 0),
      )
    // The hook of the person's decor is an invisible box.
    let link = case pair.info {
      5380 -> None
      _ -> linked_to(pair)
    }
    assert decor_rule_support.told(outs) == [stand(state:, pair:, link:)]
      as "the unit stands where the client reports its prop"
    assert driver.all_frames(outs) == []
      as "the unit's own frames are the map's"
  })
}

pub fn a_prop_links_to_the_decor_model_unless_its_hook_is_an_invisible_box_test() {
  use <- owned_test.run(60_000)
  [
    #(pair(0), linked_to(pair(0)), "a chair's model"),
    #(pair(3), linked_to(pair(3)), "a mailbox's model"),
    #(pair(2), None, "an invisible box"),
  ]
  |> list.each(fn(row) {
    let #(pair, link, reason) = row
    let #(state, rules) = on_plot(decor: [stored(pair)])
    let #(_, outs) =
      decor_rule_support.reports(
        state:,
        rules:,
        report: report_of(pair, status: 0),
      )
    let assert [map_message.StandProp(prop:, ..)] =
      decor_rule_support.told(outs)
      as { reason <> ": the prop stands" }
    assert prop.link == link as reason
  })
}

pub fn a_report_the_residence_does_not_back_stands_nothing_test() {
  use <- owned_test.run(60_000)
  let first = pair(0)
  let off_plot = pair(6)
  let others =
    [27, 61, 726, 1894, 26, 1819, 1778]
    |> list.index_map(fn(info, index) {
      stored(Pair(..first, n: 20 + index, info:))
    })
  let decor = [
    stored(first),
    stored(off_plot),
    crated(n: 10, info: 455),
    ..others
  ]
  let #(state, rules) = on_plot(decor:)
  let good = report_of(first, status: 0)
  let #(state, outs) = decor_rule_support.reports(state:, rules:, report: good)
  assert decor_rule_support.told(outs)
    == [stand(state:, pair: first, link: linked_to(first))]
    as "a report the residence backs stands the prop"
  let at = fn(n, info) {
    HousingDecorPropReport(
      ..good,
      decor_id: first_id + n,
      housing_decor_info_id: info,
    )
  }
  let of_off_plot = report_of(off_plot, status: 0)
  let nan = 0x7FC00000
  let infinite = 0x7F800000
  // The distance of the first, along x alone: 1497.5 less the yard's frame at 1471.994 and the
  // decor's stored z of 20.
  let off_on_plot_0 = Some(wrong_place <> "5.51 units off on plot index 0")
  let off_off_plot =
    Some(wrong_place <> "0.02 units off on plot index 2147483647")
  let mannequin = Some(unserved <> "mannequin")
  let locked = Some(unserved <> "locked to a path")
  let door = Some(unserved <> "house door")
  let another_spell = Some(unserved <> "another activate spell")
  let dummy = Some(unserved <> "target dummy")
  let no_house = Some("a door of a house, where none stands")
  let outside_door =
    HousingDecorPropReport(
      ..good,
      decor_id: residence_id,
      housing_decor_info_id: 0,
    )
  let inside_door =
    HousingDecorPropReport(..outside_door, decor_id: 0x8000000000000009)
  [
    #(
      HousingDecorPropReport(..good, residence_realm: 2),
      "another realm",
      Some(another_residence),
    ),
    #(
      HousingDecorPropReport(..good, residence_id: 10),
      "another residence",
      Some(another_residence),
    ),
    // An unload may come after the player left the home it is of, which the server keeps no
    // list of, and says nothing it acts on.
    #(
      HousingDecorPropReport(..good, residence_id: 10, state: 1),
      "another residence, unloaded",
      None,
    ),
    #(at(999, 49), "a decor the server does not know", Some(unknown_decor)),
    #(
      HousingDecorPropReport(..at(999, 49), state: 2),
      "an unknown decor, removed",
      None,
    ),
    #(at(10, 455), "a decor in the crate", None),
    #(at(20, 27), "a decor with no prop", None),
    #(at(21, 61), "a decor whose prop is creature -1", None),
    #(at(22, 726), "a mannequin", mannequin),
    #(at(23, 1894), "a path-locked prop", locked),
    #(at(24, 26), "a house door", door),
    #(at(25, 1819), "a prop with an activate spell of its own", another_spell),
    #(at(26, 1778), "a target dummy", dummy),
    #(HousingDecorPropReport(..good, decor_id: 0), "decor id 0", None),
    // The yard stands, which has no door.
    #(outside_door, "the outside door", no_house),
    #(inside_door, "the inside door", no_house),
    #(HousingDecorPropReport(..inside_door, state: 2), "a door removed", None),
    #(
      HousingDecorPropReport(..good, housing_decor_info_id: 50),
      "another info",
      Some(another_info),
    ),
    #(
      HousingDecorPropReport(..good, state: 2, housing_decor_info_id: 50),
      "another info, removed",
      None,
    ),
    #(HousingDecorPropReport(..good, state: 1), "unloaded", None),
    #(
      HousingDecorPropReport(..of_off_plot, state: 2),
      "removed, with no unit standing",
      None,
    ),
    #(HousingDecorPropReport(..good, state: 3), "state 3", Some(unknown_state)),
    #(HousingDecorPropReport(..good, state: 4), "state 4", Some(unknown_state)),
    #(HousingDecorPropReport(..good, state: 5), "state 5", Some(unknown_state)),
    #(HousingDecorPropReport(..good, state: 6), "state 6", Some(unknown_state)),
    #(HousingDecorPropReport(..good, state: 7), "state 7", Some(unknown_state)),
    #(
      HousingDecorPropReport(..of_off_plot, rotation_y: 0, rotation_w: 0),
      "a rotation of no length",
      Some(bad_numbers),
    ),
    #(
      HousingDecorPropReport(..of_off_plot, rotation_x: nan),
      "a rotation that is no number",
      Some(bad_numbers),
    ),
    #(
      HousingDecorPropReport(..of_off_plot, rotation_w: infinite),
      "an endless rotation",
      Some(bad_numbers),
    ),
    #(
      HousingDecorPropReport(..of_off_plot, position_x: nan),
      "a place that is no number",
      Some(bad_numbers),
    ),
    #(
      HousingDecorPropReport(..of_off_plot, position_y: infinite),
      "an endless place",
      Some(bad_numbers),
    ),
    #(
      HousingDecorPropReport(..good, position_x: float32.to_bits(1497.5)),
      "5.5 from the stored place on plot 0",
      off_on_plot_0,
    ),
    #(
      HousingDecorPropReport(
        ..of_off_plot,
        position_x: float32.to_bits(1492.02),
      ),
      "0.02 from the stored place off plot 0",
      off_off_plot,
    ),
  ]
  |> list.each(fn(row) {
    let #(report, reason, why) = row
    let #(_, outs) = decor_rule_support.reports(state:, rules:, report:)
    assert quiet(outs) as reason
    assert driver.logs(outs) == refused(why) as reason
  })
}

pub fn a_refusal_is_logged_once_for_each_reason_in_a_stay_test() {
  use <- owned_test.run(60_000)
  let first = pair(0)
  let decor = [
    stored(first),
    stored(Pair(..first, n: 22, info: 726)),
    stored(Pair(..first, n: 23, info: 1894)),
  ]
  let good = report_of(first, status: 0)
  let off = fn(x) {
    HousingDecorPropReport(..good, position_x: float32.to_bits(x))
  }
  let of = fn(n, info) {
    HousingDecorPropReport(
      ..good,
      decor_id: first_id + n,
      housing_decor_info_id: info,
    )
  }
  let off_first = Some(wrong_place <> "5.51 units off on plot index 0")
  let #(state, rules) = on_plot(decor:)
  let state =
    [
      #(off(1497.5), "a wrong place", off_first),
      #(off(1497.5), "the same report again", None),
      #(off(1600.0), "another wrong place", None),
      #(of(22, 726), "a mannequin", Some(unserved <> "mannequin")),
      #(of(23, 1894), "another class", Some(unserved <> "locked to a path")),
      #(of(22, 726), "the mannequin again", None),
      #(of(999, 49), "an unknown decor", Some(unknown_decor)),
      #(of(998, 49), "another unknown decor", None),
    ]
    |> list.fold(state, fn(state, row) {
      let #(report, reason, why) = row
      let #(state, outs) = decor_rule_support.reports(state:, rules:, report:)
      assert driver.logs(outs) == refused(why) as reason
      state
    })
  let #(_, outs) = decor_rule_support.reports(state:, rules:, report: good)
  assert decor_rule_support.told(outs)
    == [stand(state:, pair: first, link: linked_to(first))]
    as "a refusal leaves the stay's props as they were"
  let #(state, rules) = on_plot(decor:)
  let #(_, outs) =
    decor_rule_support.reports(state:, rules:, report: off(1497.5))
  assert driver.logs(outs) == refused(off_first) as "a new stay logs again"
}

pub fn a_turn_longer_than_one_faces_as_the_turn_at_length_one_test() {
  use <- owned_test.run(60_000)
  let facing = fn(turn) {
    let pair = Pair(..pair(0), reported_turn: turn)
    let #(state, rules) = on_plot(decor: [stored(pair)])
    let #(_, outs) =
      decor_rule_support.reports(
        state:,
        rules:,
        report: report_of(pair, status: 0),
      )
    let assert [map_message.StandProp(prop:, ..)] =
      decor_rule_support.told(outs)
      as "the prop stands"
    start_place.facing(prop.place)
  }
  assert facing(#(0.0, 1.414, 0.0, 1.414))
    == facing(#(0.0, 0.7071, 0.0, 0.7071))
}

pub fn a_report_at_the_same_place_sends_nothing_while_the_unit_stands_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) = standing_first()
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(pair(0), status: 0),
    )
  assert quiet(outs) as "the same place again"
  // Edit mode opened and closed reports each prop again.
  let edit = fn(state, enabled) {
    decor_rule_support.asks(
      state:,
      rules:,
      asked: housing_decor_asked.HousingEditMode(HousingEditMode(
        residence_realm: realm,
        residence_id:,
        enabled:,
      )),
      place: support.skyplot_place(),
    ).0
  }
  let state = state |> edit(1) |> edit(0)
  let #(_, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(pair(0), status: 0),
    )
  assert quiet(outs) as "after edit mode"
}

pub fn a_removed_then_loaded_decor_gets_a_new_unit_test() {
  use <- owned_test.run(60_000)
  let first = pair(0)
  let #(state, rules) = standing_first()
  // A move: the save, then the removal and the report of the new place.
  let moved =
    Pair(..first, stored: #(12.0, 0.5, 20.0), reported: #(
      1491.994,
      -715.334,
      1428.0,
    ))
  let entry =
    decor_entry_support.held_entry(realm:, residence_id:, held: stored(moved))
  let #(asking, _) = changes(state:, rules:, operation: 1, entry:)
  let #(after_save, outs) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: decor_rule_support.saved(),
    )
  assert decor_rule_support.told(outs)
    == [changed(state:, placed: [first_id], gone: [])]
    as "a move takes nothing down by itself: the map is told what changed"
  [
    #(state, first, "the same place after a resize"),
    #(state, first, "a recolour"),
    #(state, first, "a refusal's resend"),
    #(after_save, moved, "a new place"),
  ]
  |> list.each(fn(row) {
    let #(state, pair, reason) = row
    let #(removed, outs) =
      decor_rule_support.reports(
        state:,
        rules:,
        report: report_of(first, status: 2),
      )
    assert decor_rule_support.told(outs) == [removal(state:, n: 0)]
      as { reason <> ": removed" }
    let #(_, outs) =
      decor_rule_support.reports(
        state: removed,
        rules:,
        report: report_of(pair, status: 0),
      )
    assert decor_rule_support.told(outs)
      == [stand(state: removed, pair:, link: linked_to(pair))]
      as { reason <> ": a new unit" }
  })
}

pub fn only_a_removed_report_takes_a_prop_down_test() {
  use <- owned_test.run(60_000)
  let first = pair(0)
  let crate = crated(n: 10, info: 455)
  let #(state, rules) = on_plot(decor: [stored(first), crate])
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(first, status: 0),
    )
  assert decor_rule_support.told(outs)
    == [stand(state:, pair: first, link: linked_to(first))]
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(first, status: 1),
    )
  assert quiet(outs) as "an unload keeps the unit"
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(first, status: 0),
    )
  assert quiet(outs) as "and it still stands"
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(first, status: 2),
    )
  assert decor_rule_support.told(outs) == [removal(state:, n: 0)]
    as "a removal takes it down"
  let #(state, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(first, status: 2),
    )
  assert quiet(outs) as "once"
  let #(_, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(Pair(..first, n: 10, info: 455), status: 2),
    )
  assert quiet(outs) as "a decor already in the crate"
}

pub fn a_saved_crate_or_destroy_takes_the_prop_down_test() {
  use <- owned_test.run(60_000)
  let first = pair(0)
  let #(state, rules) = standing_first()
  let held = stored(first)
  let crate_entry =
    decor_entry_support.held_entry(
      realm:,
      residence_id:,
      held: HeldDecor(..held, placed: None),
    )
  let destroy_entry =
    decor_entry_support.held_entry(realm:, residence_id:, held:)
  let crate_all =
    housing_decor_asked.HousingDecorCrateAll(HousingDecorCrateAll(
      residence_realm: realm,
      residence_id:,
    ))
  [
    #(changes(state:, rules:, operation: 1, entry: crate_entry), "a crate"),
    #(
      decor_rule_support.asks(
        state:,
        rules:,
        asked: crate_all,
        place: support.skyplot_place(),
      ),
      "crate all",
    ),
    #(changes(state:, rules:, operation: 2, entry: destroy_entry), "a destroy"),
  ]
  |> list.each(fn(row) {
    let #(#(asking, outs), reason) = row
    assert decor_rule_support.told(outs) == []
      as { reason <> ": the unit stands while the save is out" }
    let #(_, outs) =
      decor_rule_support.reports(
        state: asking,
        rules:,
        report: report_of(first, status: 0),
      )
    assert decor_rule_support.told(outs) == []
      as { reason <> ": a report while the save is out" }
    let #(after, outs) =
      decor_rule_support.answered(
        state: asking,
        rules:,
        outcome: decor_rule_support.saved(),
      )
    assert decor_rule_support.told(outs)
      == [
        changed(state: after, placed: [], gone: [first_id]),
        removal(state: after, n: 0),
      ]
      as { reason <> ": saved" }
    let #(kept, outs) =
      decor_rule_support.answered(
        state: asking,
        rules:,
        outcome: character_ask.Answered(store.ForDecor(store.DecorNotSaved)),
      )
    assert decor_rule_support.told(outs) == []
      as { reason <> ": a failed save keeps it" }
    let #(_, outs) =
      decor_rule_support.reports(
        state: kept,
        rules:,
        report: report_of(first, status: 0),
      )
    assert quiet(outs) as { reason <> ": and it still stands" }
  })
}

fn attach_frame() -> Frame {
  Frame(
    message_id: housing_decor_unit.message_id,
    body: bit_stream.must(
      HousingDecorUnit(
        residence_realm: realm,
        residence_id:,
        decor_id: first_id,
        unit_id: 77,
      ),
      housing_decor_unit.encode,
    ),
  )
}

pub fn the_character_attaches_the_unit_the_map_made_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) = standing_first()
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      decor_rule_support.prop_stood(
        state: state,
        decor_id: first_id,
        unit_id: 77,
      ),
    ])
  assert driver.all_frames(outs) == [attach_frame()]
    as "the decor and its unit, in the player's residence"
  // The decor was removed before the map answered.
  let #(removed, _) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: report_of(pair(0), status: 2),
    )
  let #(_, outs) =
    driver.steps(state: removed, rules:, messages: [
      decor_rule_support.prop_stood(
        state: removed,
        decor_id: first_id,
        unit_id: 77,
      ),
    ])
  assert driver.all_frames(outs) == [] as "a unit of a prop that is gone"
}

pub fn a_lost_map_clears_the_held_props_and_late_reports_are_quiet_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) = standing_first()
  let #(lost, _) =
    driver.steps(state:, rules:, messages: [
      character_message.MapLost(
        from: state.unit,
        carried: unit_carried.Carried(
          move_seq: 0,
          report_seq: 5,
          unrelayed_logged: set.new(),
          sprint_setting: sprint_rule.sprint_setting,
          charges: ability_charges.new(),
          camping: False,
          moving: False,
        ),
        report: unit_report.Report(
          revision: 5,
          place: support.skyplot_place(),
          health: Some(70),
        ),
      ),
    ])
  let #(_, outs) =
    driver.steps(state: lost, rules:, messages: [
      decor_rule_support.prop_stood(
        state: lost,
        decor_id: first_id,
        unit_id: 77,
      ),
    ])
  assert driver.all_frames(outs) == [] as "no unit of the lost map is attached"
  [0, 2]
  |> list.each(fn(status) {
    let #(_, outs) =
      decor_rule_support.reports(
        state: lost,
        rules:,
        report: report_of(pair(0), status:),
      )
    assert decor_rule_support.told(outs) == []
      as "a report that was on its way is quiet"
  })
}
