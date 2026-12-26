//// The active prop of a placed decor and the two doors of the house: which class of creature a
//// prop is, whether the server stands a unit for it, and which units the character holds as
//// standing in its stay.
////
//// ```
//// 0x04E6 state 0 ─▶ reported ─▶ StandProp ─▶ the map ─▶ PropStood ─▶ attached ─▶ 0x053A
//// 0x04E6 state 2 ─▶ reported ─▶ RemoveProp
//// 0x04E6 refused ─▶ reported ─▶ one info line for each reason in a stay
//// a saved crate or destroy ─▶ saved ─▶ RemoveProp
//// a read of a visited home  ─▶ saved ─▶ the decor taken away is held no more, nothing is told
//// a saved change of the house ─▶ house_changed ─▶ RemoveProp of each door
//// ```
////
//// - The client reports by itself where each prop stands (`opcode.0x4e6`), and the unit stands
////   there. The server takes the report only where it agrees with the decor it holds: the
////   residence is the home the player stands on, the decor is placed, the info id is the
////   decor's in every state, and the place is the stored one seen from the plot, or on the
////   house plot from the standing house (`at_stored_place`).
//// - A house's doors report under ids no decor has (genesis_prime/character/residence/house_door)
////   and nothing of them is stored. Their info id is the standing house's door decor at states 0
////   and 2, and a loaded door's place is the table's one of that id's column. A removal of another
////   info id is the replaced house's late one, which finds its units already down. Two pairs of
////   designs share a door decor, so the place is what tells a loaded report of the house before.
////   A door's unit stands as a prop under its door id and claims the door's model; the client is
////   told nothing of it, since a door needs no 0x053A.
//// - A refused report of a loaded prop is logged, and so is one of a state above 2. One of
////   another residence than the home stood on is logged too, unless its state is 1 or 2, which
////   may come after the player left that home. One an ordinary client sends that changes
////   nothing is quiet.
//// - A state of 1 (unloaded) changes nothing, so the unit keeps its id while the client has no
////   model of the decor; a state of 2 (removed) takes it down.

import genesis_prime/character/residence/decor
import genesis_prime/character/residence/house_design.{
  PropFrame, QuarterTurn, Unturned,
}
import genesis_prime/character/residence/house_door
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_plots
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/seat
import genesis_prime/data/kind/creation_type
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_unit.{HousingDecorUnit}
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/hook_asset
import genesis_prime/data/table/housing_decor_info.{type HousingDecorInfo}
import genesis_prime/data/table/id.{Creature2Id, HookAssetId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type HeldDecor, type HeldResidence, type Placement,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/activate
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string

/// What the client can do with a decor's active prop, from its Creature2 row.
pub type Class {
  LooksOnly
  InstantActivate
  Chair
  Mailbox
  HouseDoor
  PathLocked
  OtherActivateSpell
  Mannequin
  TargetDummy
}

/// The Creature2.activationFlags bits of a house door and of a mannequin
/// (`0x140479560.housing_kinds`).
const house_door_flag = 0x4

const mannequin_flag = 0x100000

/// Spell4 1817, "Generic Quest Spell - Instant Activate".
const instant_activate_spell = 1817

/// Faction2 1277, "Neutral to Players, Friendly to NPCs": of the props with no click, the
/// ones a player strikes for practice, the five target dummies a vendor sells
/// (`Faction2.1277`). A critter prop is neutral too and is looks alone.
const target_dummy_faction = 1277

/// The class of the decor's active prop, `Error(Nil)` for a decor whose row names no
/// creature.
pub fn class_of(
  tables tables: table_store.Tables,
  row row: HousingDecorInfo,
) -> Result(Class, Nil) {
  use <- bool.guard(when: row.creature2_id_active_prop <= 0, return: Error(Nil))
  creature2.get(tables:, id: Creature2Id(row.creature2_id_active_prop))
  |> result.map(class_of_creature)
}

fn class_of_creature(creature: Creature2) -> Class {
  let flagged = fn(flag) {
    int.bitwise_and(creature.activation_flags, flag) != 0
  }
  let spells =
    list.map(activate.creature_of(row: creature).columns, fn(column) {
      column.spell4_id
    })
  use <- bool.guard(when: flagged(mannequin_flag), return: Mannequin)
  use <- bool.guard(when: flagged(house_door_flag), return: HouseDoor)
  use <- bool.guard(when: activate.path_locked(creature), return: PathLocked)
  use <- bool.guard(when: seat.is_chair(creature), return: Chair)
  use <- bool.guard(
    when: creation_type.kind_of(creature.creation_type_enum)
      == creation_type.Mailbox,
    return: Mailbox,
  )
  use <- bool.guard(
    when: list.contains(spells, instant_activate_spell),
    return: InstantActivate,
  )
  use <- bool.guard(
    when: list.any(spells, fn(spell) { spell != 0 }),
    return: OtherActivateSpell,
  )
  use <- bool.guard(
    when: creature.faction_id == target_dummy_faction,
    return: TargetDummy,
  )
  LooksOnly
}

/// Whether the server stands a unit for a prop of the class. The others are listed as gaps
/// (`decor.gaps`); a house door comes with the house.
pub fn served(class class: Class) -> Bool {
  case class {
    LooksOnly | InstantActivate | Chair | Mailbox -> True
    HouseDoor | PathLocked | OtherActivateSpell | Mannequin | TargetDummy ->
      False
  }
}

/// The props and the doors of the home the player stands on, in a stay.
pub type Held {
  /// The stay is not on a plot, or has ended: a report is nothing.
  Away
  /// The stay is on the plot: each decor whose prop the map was asked to stand, by its decor
  /// id, at the place asked, each door's unit by its door id, and each reason a report was
  /// refused for that is logged.
  OnPlot(
    standing: Dict(Int, Place),
    doors: Dict(Int, Place),
    logged: set.Set(String),
  )
}

/// The props of a stay that begins at `place`.
pub fn entered(place place: Place) -> Held {
  case residence_map.on_a_plot(place:) {
    True -> OnPlot(standing: dict.new(), doors: dict.new(), logged: set.new())
    False -> Away
  }
}

/// Why a report of a prop is refused and logged. A report that changes nothing and that an
/// ordinary client sends is quiet instead.
type Refusal {
  AnotherResidence
  UnknownState
  UnknownDecor
  AnotherInfo
  Unserved(class: Class)
  NoPlaceOrTurn
  WrongPlace(off: Float, plot_index: Int)
  DoorWithNoHouse
  AnotherDoorInfo
  WrongDoorPlace(off: Float)
}

const wrong_place_words = "a place that is not the stored one"

const wrong_door_place_words = "a place that is not the door's"

/// What the log line says of a refusal.
fn words(refusal refusal: Refusal) -> String {
  case refusal {
    AnotherResidence -> "a residence that is not the home stood on"
    UnknownState -> "a state above 2"
    UnknownDecor -> "a decor the residence does not hold"
    AnotherInfo -> "an info id that is not the decor's"
    Unserved(class:) ->
      "a class the server does not stand: " <> class_words(class:)
    NoPlaceOrTurn -> "a place or turn that is no finite number or has no length"
    WrongPlace(off:, plot_index:) ->
      off_by(words: wrong_place_words, off:)
      <> " on plot index "
      <> int.to_string(plot_index)
    DoorWithNoHouse -> "a door of a house, where none stands"
    AnotherDoorInfo -> "an info id that is not the house door's"
    WrongDoorPlace(off:) -> off_by(words: wrong_door_place_words, off:)
  }
}

/// A wrong place's words with how far off it is, to two places.
fn off_by(words words: String, off off: Float) -> String {
  words <> ", " <> float.to_string(float.to_precision(off, 2)) <> " units off"
}

/// What a refusal is logged once under: its words, without how far off a wrong place is.
fn reason_key(refusal refusal: Refusal) -> String {
  case refusal {
    WrongPlace(..) -> wrong_place_words
    WrongDoorPlace(..) -> wrong_door_place_words
    DoorWithNoHouse
    | AnotherDoorInfo
    | AnotherResidence
    | UnknownState
    | UnknownDecor
    | AnotherInfo
    | Unserved(..)
    | NoPlaceOrTurn -> words(refusal:)
  }
}

fn class_words(class class: Class) -> String {
  case class {
    LooksOnly -> "looks alone"
    InstantActivate -> "instant activate"
    Chair -> "chair"
    Mailbox -> "mailbox"
    HouseDoor -> "house door"
    PathLocked -> "locked to a path"
    OtherActivateSpell -> "another activate spell"
    Mannequin -> "mannequin"
    TargetDummy -> "target dummy"
  }
}

/// A 0x04E6 of the player's client: what the map is asked, if anything, the props held after
/// it, and the line to log, if any.
pub fn reported(
  tables tables: table_store.Tables,
  held held: Held,
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  realm_id realm_id: Int,
  residence residence: Option(HeldResidence),
  decor held_decor: List(HeldDecor),
  visiting visiting: Bool,
) -> #(Held, List(map_message.CharacterTold), Option(String)) {
  case held {
    Away -> #(held, [], None)
    OnPlot(standing:, doors:, logged:) -> {
      // `Error(None)` is a quiet report.
      let asked = {
        use home <- result.try(
          decor.own_residence(
            held: residence,
            realm_id:,
            residence_realm: report.residence_realm,
            residence_id: report.residence_id,
          )
          // A removal may come after the player left the home it is of, and says nothing.
          |> result.replace_error(case report.state {
            1 | 2 -> None
            _ -> Some(AnotherResidence)
          }),
        )
        let is_door =
          house_door.is_door(
            residence_id: home.residence_id,
            decor_id: report.decor_id,
          )
        case report.state, is_door {
          0, True -> door_loaded(tables:, doors:, report:, unit:, home:)
          0, False ->
            loaded(tables:, standing:, report:, unit:, home:, held_decor:)
          1, _ -> Error(None)
          2, True -> door_removed(tables:, doors:, report:, unit:, home:)
          2, False -> removed(standing:, report:, unit:, held_decor:)
          _, _ -> Error(Some(UnknownState))
        }
        |> result.map(fn(taken) {
          let #(units, told) = taken
          // A visitor's client removing a prop says nothing of the decor itself, so the map is
          // told of no removal: the unit stands while the owner's decor does.
          let told = case visiting, report.state {
            True, 2 -> []
            _, _ -> told
          }
          case is_door {
            True -> #(OnPlot(standing:, doors: units, logged:), told)
            False -> #(OnPlot(standing: units, doors:, logged:), told)
          }
        })
      }
      case asked {
        Ok(#(held, told)) -> #(held, told, None)
        Error(None) -> #(held, [], None)
        Error(Some(refusal)) -> refused(standing:, doors:, logged:, refusal:)
      }
    }
  }
}

/// The stay's props after a refusal, with its line the first time for its reason.
fn refused(
  standing standing: Dict(Int, Place),
  doors doors: Dict(Int, Place),
  logged logged: set.Set(String),
  refusal refusal: Refusal,
) -> #(Held, List(map_message.CharacterTold), Option(String)) {
  let key = reason_key(refusal:)
  let line = case set.contains(logged, key) {
    True -> None
    False -> Some("a prop's report is refused: " <> words(refusal:))
  }
  #(OnPlot(standing:, doors:, logged: set.insert(logged, key)), [], line)
}

/// How far a door's report may be from the table's place of its column: a marked guess.
const door_margin = 2.0

/// A report of a loaded house door: its unit stands where the client has it, which must agree
/// with the table's place of its id's column.
fn door_loaded(
  tables tables: table_store.Tables,
  doors doors: Dict(Int, Place),
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  home home: HeldResidence,
) -> Result(
  #(Dict(Int, Place), List(map_message.CharacterTold)),
  Option(Refusal),
) {
  let design = house_design.standing(tables:, residence: home)
  use house <- result.try(option.to_result(design.doors, Some(DoorWithNoHouse)))
  use <- bool.guard(
    when: report.housing_decor_info_id != design.parts.door_decor_info_id,
    return: Error(Some(AnotherDoorInfo)),
  )
  use place <- result.try(
    reported_place(tables:, report:) |> result.map_error(Some),
  )
  let door_id = report.decor_id
  let column =
    house_door.column(doors: house, residence_id: home.residence_id, door_id:)
  let off = creature_path.distance(from: place, to: column)
  use <- bool.guard(
    when: off >. door_margin,
    return: Error(Some(WrongDoorPlace(off:))),
  )
  stood(
    units: doors,
    unit:,
    prop: map_message.Prop(
      decor_id: door_id,
      creature_id: house.creature_id,
      place:,
      link: Some(model_link(tables:, object_id: door_id)),
      stands_for: map_message.DoorOf(plug_item_id: design.plug_item_id),
    ),
  )
}

/// A report of a removed house door takes its unit down. One of the replaced house, or of a
/// door that does not stand, is quiet.
fn door_removed(
  tables tables: table_store.Tables,
  doors doors: Dict(Int, Place),
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  home home: HeldResidence,
) -> Result(
  #(Dict(Int, Place), List(map_message.CharacterTold)),
  Option(Refusal),
) {
  let design = house_design.standing(tables:, residence: home)
  use <- bool.guard(
    when: report.housing_decor_info_id != design.parts.door_decor_info_id
      || !dict.has_key(doors, report.decor_id),
    return: Error(None),
  )
  Ok(taken_down(units: doors, unit:, ids: [report.decor_id]))
}

/// The units after `prop` stands, and the ask that stands it. A unit already at the prop's
/// place is left as it is, quietly.
fn stood(
  units units: Dict(Int, Place),
  unit unit: UnitAddress,
  prop prop: map_message.Prop,
) -> Result(
  #(Dict(Int, Place), List(map_message.CharacterTold)),
  Option(Refusal),
) {
  use <- bool.guard(
    when: dict.get(units, prop.decor_id) == Ok(prop.place),
    return: Error(None),
  )
  Ok(
    #(dict.insert(units, prop.decor_id, prop.place), [
      map_message.StandProp(unit:, prop:),
    ]),
  )
}

/// The units without those of `ids`, and the asks that take them down in that order.
fn taken_down(
  units units: Dict(Int, Place),
  unit unit: UnitAddress,
  ids ids: List(Int),
) -> #(Dict(Int, Place), List(map_message.CharacterTold)) {
  #(
    dict.drop(units, ids),
    list.map(ids, fn(decor_id) { map_message.RemoveProp(unit:, decor_id:) }),
  )
}

/// The place the client reports, in the plot's world and area, facing as its turn does, or why
/// it is none.
fn reported_place(
  tables tables: table_store.Tables,
  report report: HousingDecorPropReport,
) -> Result(Place, Refusal) {
  let number = fn(bits) {
    decor.finite(bits) |> result.replace_error(NoPlaceOrTurn)
  }
  use x <- result.try(number(report.position_x))
  use y <- result.try(number(report.position_y))
  use z <- result.try(number(report.position_z))
  use turn_x <- result.try(number(report.rotation_x))
  use turn_y <- result.try(number(report.rotation_y))
  use turn_z <- result.try(number(report.rotation_z))
  use turn_w <- result.try(number(report.rotation_w))
  // A turn of no length faces no way.
  use turn <- result.map(
    decor.normalised(turn_x, turn_y, turn_z, turn_w)
    |> result.replace_error(NoPlaceOrTurn),
  )
  skyplot_property.skyplot(tables:).entry
  |> start_place.moved(x:, y:, z:)
  |> start_place.turned(start_place.facing_of_quaternion(
    x: turn.x,
    y: turn.y,
    z: turn.z,
    w: turn.w,
  ))
}

/// The doors' units that stand, by door id.
pub fn doors(held held: Held) -> Dict(Int, Place) {
  case held {
    Away -> dict.new()
    OnPlot(doors:, ..) -> doors
  }
}

/// The store saved a change of the house plot's plug, so the doors of the house before go.
pub fn house_changed(
  held held: Held,
  unit unit: UnitAddress,
) -> #(Held, List(map_message.CharacterTold)) {
  case held {
    Away -> #(held, [])
    OnPlot(standing:, doors:, logged:) -> {
      let gone = dict.keys(doors) |> list.sort(int.compare)
      let #(doors, told) = taken_down(units: doors, unit:, ids: gone)
      #(OnPlot(standing:, doors:, logged:), told)
    }
  }
}

/// A report of a loaded prop: the unit stands where the client has it, unless it already
/// stands there.
fn loaded(
  tables tables: table_store.Tables,
  standing standing: Dict(Int, Place),
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  home home: HeldResidence,
  held_decor held_decor: List(HeldDecor),
) -> Result(
  #(Dict(Int, Place), List(map_message.CharacterTold)),
  Option(Refusal),
) {
  use one <- result.try(
    list.find(held_decor, fn(one) { one.decor_id == report.decor_id })
    // Decor id 0 is a part of the house itself (`opcode.0x4e6.decor_id_0`).
    |> result.replace_error(case report.decor_id == 0 {
      True -> None
      False -> Some(UnknownDecor)
    }),
  )
  use <- bool.guard(
    when: one.housing_decor_info_id.value != report.housing_decor_info_id,
    return: Error(Some(AnotherInfo)),
  )
  use placement <- result.try(option.to_result(one.placed, None))
  use row <- result.try(
    housing_decor_info.get(tables:, id: one.housing_decor_info_id)
    |> result.replace_error(None),
  )
  use class <- result.try(class_of(tables:, row:) |> result.replace_error(None))
  use <- bool.guard(
    when: !served(class:),
    return: Error(Some(Unserved(class:))),
  )
  use place <- result.try(
    reported_place(tables:, report:) |> result.map_error(Some),
  )
  use Nil <- result.try(
    at_stored_place(tables:, home:, placement:, place:)
    |> result.map_error(Some),
  )
  stood(
    units: standing,
    unit:,
    prop: map_message.Prop(
      decor_id: one.decor_id,
      creature_id: Creature2Id(row.creature2_id_active_prop),
      place:,
      link: link(tables:, row:, decor_id: one.decor_id),
      stands_for: map_message.StoredAt(placement:),
    ),
  )
}

/// The middle of the house plot, where the frame of another plot's decor starts (`0x1404c27a0`).
const plot_middle_x = 1472.0

const plot_middle_z = 1440.0

/// How far a report may be from the stored place off plot 0, where the frame is exact to
/// 0.001 (`opcode.0x4e6.frame`).
const exact_margin = 0.01

/// How far a report may be from the stored place on plot 0, where the client measures from the
/// standing house's foundation prop (`plug.foundation_prop`): the margin is a marked guess.
const house_margin = 5.0

/// Whether the reported position is the stored one seen from its frame: stored (x, y, z) is
/// reported at the frame's origin plus (z, y, -x) when the frame is turned a quarter, else
/// plus (x, y, z) (`opcode.0x4e6.frame`). Plot 0's frame is the standing house's, any other
/// plot's starts at the house plot's middle and is turned.
fn at_stored_place(
  tables tables: table_store.Tables,
  home home: HeldResidence,
  placement placement: Placement,
  place place: Place,
) -> Result(Nil, Refusal) {
  let #(frame, margin) = case placement.plot_index {
    0 -> #(house_design.standing(tables:, residence: home).frame, house_margin)
    _ -> #(
      PropFrame(
        x: plot_middle_x,
        y: decor.plot_height,
        z: plot_middle_z,
        turn: QuarterTurn,
      ),
      exact_margin,
    )
  }
  let stored = placement.position
  let #(along_x, along_z) = case frame.turn {
    QuarterTurn -> #(stored.z, 0.0 -. stored.x)
    Unturned -> #(stored.x, stored.z)
  }
  let off_x = start_place.x(place) -. { frame.x +. along_x }
  let off_y = start_place.y(place) -. { frame.y +. stored.y }
  let off_z = start_place.z(place) -. { frame.z +. along_z }
  let squared = off_x *. off_x +. off_y *. off_y +. off_z *. off_z
  case squared <=. margin *. margin {
    True -> Ok(Nil)
    False ->
      Error(WrongPlace(
        // A sum of squares is never negative, so it has a root.
        off: result.unwrap(float.square_root(squared), 0.0),
        plot_index: placement.plot_index,
      ))
  }
}

/// The decor's model, which the unit claims, filed under the decor id and the house plot's
/// WorldSocket (`0x1404c4560`), or none for a decor whose HookAsset is an invisible box, which
/// has no model to claim.
fn link(
  tables tables: table_store.Tables,
  row row: HousingDecorInfo,
  decor_id decor_id: Int,
) -> Option(map_message.WorldLink) {
  let invisible =
    hook_asset.get(tables:, id: HookAssetId(row.hook_asset_id))
    |> result.map(fn(asset) { string.contains(asset.asset, "InvisBox") })
    |> result.unwrap(False)
  case invisible {
    True -> None
    False -> Some(model_link(tables:, object_id: decor_id))
  }
}

/// The claim of the model the client files under `object_id` and the house plot's WorldSocket.
fn model_link(
  tables tables: table_store.Tables,
  object_id object_id: Int,
) -> map_message.WorldLink {
  map_message.WorldLink(
    world_object_id: object_id,
    world_socket_id: skyplot_plots.house_socket(tables:),
  )
}

/// A report of a removed prop takes down the unit that stands for it. The client sends it
/// after a crate or a destroy is saved too, so one that takes nothing down is quiet.
fn removed(
  standing standing: Dict(Int, Place),
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  held_decor held_decor: List(HeldDecor),
) -> Result(
  #(Dict(Int, Place), List(map_message.CharacterTold)),
  Option(Refusal),
) {
  let decor_id = report.decor_id
  let backed =
    list.any(held_decor, fn(one) {
      one.decor_id == decor_id
      && one.housing_decor_info_id.value == report.housing_decor_info_id
    })
  use <- bool.guard(
    when: !backed || !dict.has_key(standing, decor_id),
    return: Error(None),
  )
  Ok(taken_down(units: standing, unit:, ids: [decor_id]))
}

/// The decor of the home stood on is `decor_after`, by a saved change or by a read of a visited
/// home: each unit that stands for a decor not placed there is taken down. A visitor's character
/// drops the asks, since it takes no unit down.
pub fn saved(
  held held: Held,
  unit unit: UnitAddress,
  decor_after decor_after: List(HeldDecor),
) -> #(Held, List(map_message.CharacterTold)) {
  case held {
    Away -> #(held, [])
    OnPlot(standing:, doors:, logged:) -> {
      let placed =
        list.filter(decor_after, fn(one) { option.is_some(one.placed) })
        |> list.map(fn(one) { one.decor_id })
        |> set.from_list
      let gone =
        dict.keys(standing)
        |> list.filter(fn(decor_id) { !set.contains(placed, decor_id) })
        |> list.sort(int.compare)
      let #(standing, told) = taken_down(units: standing, unit:, ids: gone)
      #(OnPlot(standing:, doors:, logged:), told)
    }
  }
}

/// The 0x053A that gives the decor the unit the map made for its prop (`opcode.0x53a`), or
/// none for a prop taken down, or a stay ended, before the map's answer.
pub fn attached(
  held held: Held,
  realm_id realm_id: Int,
  residence residence: Option(HeldResidence),
  decor_id decor_id: Int,
  unit_id unit_id: Int,
) -> List(Frame) {
  case held, residence {
    OnPlot(standing:, ..), Some(home) ->
      case dict.has_key(standing, decor_id) {
        True -> [
          Frame(
            message_id: housing_decor_unit.message_id,
            body: bit_stream.must(
              HousingDecorUnit(
                residence_realm: realm_id,
                residence_id: home.residence_id,
                decor_id:,
                unit_id:,
              ),
              housing_decor_unit.encode,
            ),
          ),
        ]
        False -> []
      }
    OnPlot(..), None | Away, _ -> []
  }
}
