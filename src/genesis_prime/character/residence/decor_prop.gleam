//// The active prop of a placed decor: which class of creature it is, whether the server stands
//// a unit for it, and which units the character holds as standing in its stay.
////
//// ```
//// 0x04E6 state 0 ─▶ reported ─▶ StandProp ─▶ the map ─▶ PropStood ─▶ attached ─▶ 0x053A
//// 0x04E6 state 2 ─▶ reported ─▶ RemoveProp
//// a saved crate or destroy ─▶ saved ─▶ RemoveProp
//// ```
////
//// - The client reports by itself where each prop stands (`opcode.0x4e6`), and the unit stands
////   there. The server takes the report only where it agrees with the decor it holds: the
////   residence is the player's, the decor is placed, the info id is the decor's in every state,
////   and the place is the stored one seen from the plot (`at_stored_place`). The house doors'
////   reports name no held decor (`opcode.0x4e6.door`), so they are nothing.
//// - A state of 1 (unloaded) changes nothing, so the unit keeps its id while the client has no
////   model of the decor; a state of 2 (removed) takes it down.

import genesis_prime/character/residence/decor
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
import genesis_prime/shared/spell/activate
import gleam/bool
import gleam/dict.{type Dict}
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
  NoClickOffered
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
  let spells = [
    creature.spell4_id_activate00,
    creature.spell4_id_activate01,
    creature.spell4_id_activate02,
    creature.spell4_id_activate03,
  ]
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
  use <- bool.guard(when: creature.gossip_set_id != 0, return: NoClickOffered)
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
    LooksOnly | InstantActivate | Chair | Mailbox | NoClickOffered -> True
    HouseDoor | PathLocked | OtherActivateSpell | Mannequin | TargetDummy ->
      False
  }
}

/// The props of the player's residence in a stay.
pub type Held {
  /// The stay is not on a plot, or has ended: a report is nothing.
  Away
  /// The stay is on the plot: each decor whose prop the map was asked to stand, by its decor
  /// id, at the place asked.
  OnPlot(standing: Dict(Int, Place))
}

/// The props of a stay that begins at `place`.
pub fn entered(place place: Place) -> Held {
  case residence_map.on_a_plot(place:) {
    True -> OnPlot(standing: dict.new())
    False -> Away
  }
}

/// A 0x04E6 of the player's client: what the map is asked, if anything, and the props held
/// after it.
pub fn reported(
  tables tables: table_store.Tables,
  held held: Held,
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  realm_id realm_id: Int,
  residence residence: Option(HeldResidence),
  decor held_decor: List(HeldDecor),
) -> #(Held, List(map_message.CharacterTold)) {
  let asked = {
    use standing <- result.try(case held {
      OnPlot(standing:) -> Ok(standing)
      Away -> Error(Nil)
    })
    use _ <- result.try(
      decor.own_residence(
        held: residence,
        realm_id:,
        residence_realm: report.residence_realm,
        residence_id: report.residence_id,
      )
      |> result.replace_error(Nil),
    )
    use one <- result.try(
      list.find(held_decor, fn(one) { one.decor_id == report.decor_id }),
    )
    use <- bool.guard(
      when: one.housing_decor_info_id.value != report.housing_decor_info_id,
      return: Error(Nil),
    )
    case report.state {
      0 -> loaded(tables:, standing:, report:, unit:, one:)
      2 -> removed(standing:, unit:, decor_id: one.decor_id)
      _ -> Error(Nil)
    }
  }
  result.unwrap(asked, #(held, []))
}

/// A report of a loaded prop: the unit stands where the client has it, unless it already
/// stands there.
fn loaded(
  tables tables: table_store.Tables,
  standing standing: Dict(Int, Place),
  report report: HousingDecorPropReport,
  unit unit: UnitAddress,
  one one: HeldDecor,
) -> Result(#(Held, List(map_message.CharacterTold)), Nil) {
  use placement <- result.try(option.to_result(one.placed, Nil))
  use row <- result.try(housing_decor_info.get(
    tables:,
    id: one.housing_decor_info_id,
  ))
  use class <- result.try(class_of(tables:, row:))
  use <- bool.guard(when: !served(class:), return: Error(Nil))
  let number = fn(bits) { decor.finite(bits) |> result.replace_error(Nil) }
  use x <- result.try(number(report.position_x))
  use y <- result.try(number(report.position_y))
  use z <- result.try(number(report.position_z))
  use turn_x <- result.try(number(report.rotation_x))
  use turn_y <- result.try(number(report.rotation_y))
  use turn_z <- result.try(number(report.rotation_z))
  use turn_w <- result.try(number(report.rotation_w))
  // A turn of no length faces no way.
  use _ <- result.try(
    decor.normalised(turn_x, turn_y, turn_z, turn_w)
    |> result.replace_error(Nil),
  )
  use <- bool.guard(
    when: !at_stored_place(placement:, x:, y:, z:),
    return: Error(Nil),
  )
  let place =
    skyplot_property.skyplot(tables:).entry
    |> start_place.moved(x:, y:, z:)
    |> start_place.turned(start_place.facing_of_quaternion(
      x: turn_x,
      y: turn_y,
      z: turn_z,
      w: turn_w,
    ))
  use <- bool.guard(
    when: dict.get(standing, one.decor_id) == Ok(place),
    return: Error(Nil),
  )
  Ok(
    #(OnPlot(standing: dict.insert(standing, one.decor_id, place)), [
      map_message.StandProp(
        unit:,
        prop: map_message.Prop(
          decor_id: one.decor_id,
          creature_id: Creature2Id(row.creature2_id_active_prop),
          place:,
          link: link(tables:, row:, decor_id: one.decor_id),
        ),
      ),
    ]),
  )
}

/// The middle of the house plot and the height its frame is measured from (`0x1404c27a0`).
const plot_middle_x = 1472.0

const plot_height = -715.0

const plot_middle_z = 1440.0

/// How far a report may be from the stored place off plot 0, where the frame is exact to
/// 0.001 (`opcode.0x4e6.frame`).
const exact_margin = 0.01

/// How far a report may be from the stored place on plot 0, where the house plot's building
/// moves the frame by its own map (for plug 531 by 0.83 m): a marked guess.
const house_margin = 5.0

/// Whether the reported position is the stored one seen from the plot: stored (x, y, z) is
/// reported at (1472 + z, -715 + y, 1440 - x) (`opcode.0x4e6.frame`).
fn at_stored_place(
  placement placement: Placement,
  x x: Float,
  y y: Float,
  z z: Float,
) -> Bool {
  let off_x = x -. { plot_middle_x +. placement.position.z }
  let off_y = y -. { plot_height +. placement.position.y }
  let off_z = z -. { plot_middle_z -. placement.position.x }
  let margin = case placement.plot_index {
    0 -> house_margin
    _ -> exact_margin
  }
  off_x *. off_x +. off_y *. off_y +. off_z *. off_z <=. margin *. margin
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
    False ->
      Some(map_message.WorldLink(
        world_object_id: decor_id,
        world_socket_id: skyplot_plots.building(tables:).world_socket_id,
      ))
  }
}

/// A report of a removed prop takes down the unit that stands for it.
fn removed(
  standing standing: Dict(Int, Place),
  unit unit: UnitAddress,
  decor_id decor_id: Int,
) -> Result(#(Held, List(map_message.CharacterTold)), Nil) {
  use <- bool.guard(when: !dict.has_key(standing, decor_id), return: Error(Nil))
  Ok(
    #(OnPlot(standing: dict.delete(standing, decor_id)), [
      map_message.RemoveProp(unit:, decor_id:),
    ]),
  )
}

/// The store saved a change of the decor, which leaves `decor_after`: each unit that stands for
/// a decor no longer placed is taken down.
pub fn saved(
  held held: Held,
  unit unit: UnitAddress,
  decor_after decor_after: List(HeldDecor),
) -> #(Held, List(map_message.CharacterTold)) {
  case held {
    Away -> #(held, [])
    OnPlot(standing:) -> {
      let placed =
        list.filter(decor_after, fn(one) { option.is_some(one.placed) })
        |> list.map(fn(one) { one.decor_id })
        |> set.from_list
      let gone =
        dict.keys(standing)
        |> list.filter(fn(decor_id) { !set.contains(placed, decor_id) })
        |> list.sort(int.compare)
      #(
        OnPlot(standing: dict.drop(standing, gone)),
        list.map(gone, fn(decor_id) { map_message.RemoveProp(unit:, decor_id:) }),
      )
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
    OnPlot(standing:), Some(home) ->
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
