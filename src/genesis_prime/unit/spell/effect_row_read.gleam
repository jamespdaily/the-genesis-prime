//// Whether the plan reads a Spell4Effects row, which the effect measure counts rows by and
//// the use of an item's spell is judged by.
////
//// ```
//// Spell4Effects rows ─▶ spell_plan.read_row (the plan's own decision, in the place the
////                         row's spell is planned) ─▶ Applied: read
////                                                  ─▶ Held, LeftOut or an error: not read
////                       a damage row ─▶ spell_area.damage_row_of (the area load's own)
////                       a UnitStateSet row the plan applies ─▶ `unit_state_refuses`
//// a spell's tree ─▶ `first_unplayed`: the first row of it no item's cast plays
//// ```
////
//// - A row is read exactly when a list of the plan holds it and a go applies it, or, for a
////   damage row, when the area load builds it and it strikes a unit but its caster
////   (`spell_area.strikes_past_caster`); the callers use the functions the load calls and
////   restate none of their rules.
//// - A UnitStateSet row the plan applies is read only when what it holds can refuse a cast
////   or a strike: its state has a reading (`unit_state.reading_of`), it has a duration, and
////   its spell has a Spell4 row to be cast from. The other rows are held where they can be
////   and counted not read, each by the reason `spell_plan.LeftOutReason` names.
//// - A spell the plan refuses for a column of its own (a cost, a requirement, a cycle) is
////   not refused here: each of its rows is counted by its own columns. A row a Proxy or Proc
////   names is counted on the child's rows.
//// - The place of a row is worked out from the rows given: the spells a Proxy among them
////   starts on each struck unit, whether a spell's costs spend every point held, whether
////   a spell's own rows hit foes and whether its area finds the caster's allies.
//// - An item's cast plays a row when the plan reads it and it is no Activate row (the
////   right-click of a unit), holds no suspend prerequisite (a Prerequisite the server does
////   not read gates when the row works).

import genesis_prime/data/table/id.{Spell4Id, TradeskillSchematic2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/unit_state
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// Where each spell of these rows is planned, by the spell's Spell4 id: whether a Proxy
/// among the rows starts it on each struck unit, whether its costs spend every point held, and
/// whether its own rows hit foes and whether they throw the units they strike.
pub fn places(
  tables tables: store.Tables,
  effects effects: List(Spell4Effects),
) -> fn(Int) -> spell_plan.RowPlace {
  let struck = spell_plan.struck_unit_children(tables:, effects:)
  let spends = spends_all_by_spell(tables:, effects:)
  let hitting = spell_plan.spells_that_hit_foes(effects:)
  let throwing = spell_plan.spells_that_throw_target(effects:)
  let by_spell = list.group(effects, fn(effect) { effect.spell_id })
  fn(spell4_id) {
    spell_plan.RowPlace(
      struck_by: option.from_result(dict.get(struck, spell4_id)),
      spends_all: result.unwrap(dict.get(spends, spell4_id), False),
      hits_foes: set.contains(hitting, spell4_id),
      throws_target: set.contains(throwing, spell4_id),
      finds_allies: case spell4.get(tables:, id: Spell4Id(spell4_id)) {
        Ok(row) ->
          spell_plan.spell_finds_allies(
            tables:,
            row:,
            effects: result.unwrap(dict.get(by_spell, spell4_id), []),
          )
        Error(Nil) -> False
      },
      ends_as_aura: case spell4.get(tables:, id: Spell4Id(spell4_id)) {
        Ok(row) -> spell_plan.spell_ends_as_aura(tables:, row:)
        Error(Nil) -> False
      },
    )
  }
}

/// `place_of` for the spells of one tree planned as `root`: the spell planned is struck by no
/// Proxy, and each spell below it is struck by the Proxy among the tree's `rows` that starts it
/// on each struck unit (`struck_unit_children`), not by one of another tree. The place a spell
/// has in `places` is the first Proxy of the whole table, so a spell that one tree starts on
/// the caster or on the allies of its area and another starts on struck units has the second
/// tree's strike in every tree (59631 is struck by 57412's Proxy and started on the caster by
/// 57410's).
pub fn places_in_tree(
  tables tables: store.Tables,
  place_of place_of: fn(Int) -> spell_plan.RowPlace,
  root root: Int,
  rows rows: List(Spell4Effects),
) -> fn(Int) -> spell_plan.RowPlace {
  let struck = spell_plan.struck_unit_children(tables:, effects: rows)
  fn(spell4_id) {
    spell_plan.RowPlace(
      ..place_of(spell4_id),
      struck_by: case spell4_id == root {
        True -> None
        False -> option.from_result(dict.get(struck, spell4_id))
      },
    )
  }
}

/// Whether the plan reads this row in this place: its list holds it and a go applies it,
/// or the area load builds it.
pub fn is_read(
  tables tables: store.Tables,
  sources sources: spell_plan.Sources,
  place place: spell_plan.RowPlace,
  effect effect: Spell4Effects,
) -> Bool {
  case spell_plan.read_row(tables:, sources:, place:, effect:) {
    Ok(spell_plan.Applied(..)) ->
      effect_kind.kind_of(effect_type: effect.effect_type)
      != effect_kind.UnitState
      || unit_state_refuses(tables:, effect:)
    Ok(spell_plan.ReadByActivation) -> True
    Ok(spell_plan.ReadByArea) ->
      case
        spell_area.damage_row_of(tables:, spell4_id: effect.spell_id, effect:)
      {
        Ok(row) -> spell_area.strikes_past_caster(row:)
        Error(..) -> False
      }
    Ok(spell_plan.Held(..)) | Ok(spell_plan.LeftOut(..)) | Error(..) -> False
  }
}

/// The reason an item's cast of `spell` does not play the first row of its tree that it
/// cannot, naming the row and its type, or `None` when it plays every row of it. `place_of`
/// is `places` of every row of the tables, read in the tree of `spell` (`places_in_tree`).
pub fn first_unplayed(
  tables tables: store.Tables,
  sources sources: spell_plan.Sources,
  place_of place_of: fn(Int) -> spell_plan.RowPlace,
  spell spell: spell_plan.Spell,
) -> Option(String) {
  first_unplayed_leaving_out(
    tables:,
    sources:,
    place_of:,
    spell:,
    pressed: set.new(),
  )
}

/// `first_unplayed` that leaves out the rows whose ids are `pressed`: the rows of an item's own
/// spell that the item's press carries out (`shortcut_spell`: the recipes it teaches and the
/// action sets it opens), not a go.
pub fn first_unplayed_leaving_out(
  tables tables: store.Tables,
  sources sources: spell_plan.Sources,
  place_of place_of: fn(Int) -> spell_plan.RowPlace,
  spell spell: spell_plan.Spell,
  pressed pressed: Set(Int),
) -> Option(String) {
  let rows =
    spell_plan.tree(spell:, started: fn(_) { True })
    |> list.flat_map(fn(below) {
      spell_plan.effects_of(sources:, spell4_id: below.spell4_id.value)
    })
  let place_of =
    places_in_tree(tables:, place_of:, root: spell.spell4_id.value, rows:)
  rows
  |> list.filter(fn(effect) { !set.contains(pressed, effect.id) })
  |> list.find_map(fn(effect) {
    case unplayed_why(tables:, sources:, place_of:, effect:) {
      Some(why) -> Ok(why)
      None -> Error(Nil)
    }
  })
  |> option.from_result
}

fn unplayed_why(
  tables tables: store.Tables,
  sources sources: spell_plan.Sources,
  place_of place_of: fn(Int) -> spell_plan.RowPlace,
  effect effect: Spell4Effects,
) -> Option(String) {
  let row =
    "the row "
    <> int.to_string(effect.id)
    <> " (type "
    <> int.to_string(effect.effect_type)
    <> ")"
  let suspend = effect.prerequisite_id_target_suspend
  let kind = effect_kind.kind_of(effect_type: effect.effect_type)
  let activation_kind = case
    kind == effect_kind.Activate,
    kind == effect_kind.Teleport
  {
    True, _ -> Some("an Activate")
    _, True -> Some("a Teleport")
    _, _ -> None
  }
  case
    kind == effect_kind.GiveSchematic,
    kind == effect_kind.UnlockActionBar,
    kind == effect_kind.UnlockMount || kind == effect_kind.UnlockVanityPet,
    kind == effect_kind.AddSpell
    && result.is_ok(spell_plan.licence_speed(
      tables:,
      spell4_id: effect.data_bits00,
    ))
  {
    True, _, _, _ -> Some(row <> " " <> recipe_why(tables:, effect:))
    _, True, _, _ -> Some(row <> " " <> unlock_why(effect:))
    _, _, True, _ -> Some(row <> " " <> collected_why(tables:, effect:))
    _, _, _, True -> Some(row <> " " <> licence_why(effect:))
    False, False, False, False ->
      unplayed_row(
        tables:,
        sources:,
        place_of:,
        effect:,
        row:,
        suspend:,
        activation_kind:,
      )
  }
}

/// Why a GiveSchematic row is not played where it is met: the schematic has no
/// TradeskillSchematic2 row, so the client ignores the message, or the spell is not an item's
/// own and nothing but the item's press teaches.
fn recipe_why(
  tables tables: store.Tables,
  effect effect: Spell4Effects,
) -> String {
  let schematic = int.to_string(effect.data_bits00)
  case
    tradeskill_schematic2.get(
      tables:,
      id: TradeskillSchematic2Id(effect.data_bits00),
    )
  {
    Error(Nil) ->
      "names the schematic "
      <> schematic
      <> ", which has no TradeskillSchematic2 row, so the client ignores the message"
    Ok(_) ->
      "teaches the TradeskillSchematic2 recipe "
      <> schematic
      <> ", which only the press of an item that casts its spell teaches"
  }
}

/// Why an UnlockActionBar row is not played where it is met: it names no action set, or the
/// spell is not an item's own and nothing but the item's press opens one.
fn unlock_why(effect effect: Spell4Effects) -> String {
  let named = int.to_string(effect.data_bits00)
  case effect_kind.names_action_set(data_bits00: effect.data_bits00) {
    False ->
      "names the action set " <> named <> ", which is not one of the four"
    True ->
      "opens the action set "
      <> named
      <> ", which only the press of an item that casts its spell opens"
  }
}

/// Why an UnlockMount or UnlockVanityPet row is not played where it is met: it rents a vanity
/// pet, the server does not plan the mount's ride or the pet, or the spell is not an item's own
/// and nothing but the item's press gives one.
fn collected_why(
  tables tables: store.Tables,
  effect effect: Spell4Effects,
) -> String {
  let named = int.to_string(effect.data_bits00)
  let #(gives, made) = case
    effect_kind.kind_of(effect_type: effect.effect_type)
    == effect_kind.UnlockVanityPet
  {
    True -> #("vanity pet", "pet")
    False -> #("mount", "ride")
  }
  let planned =
    spell_plan.plans_collected(
      tables:,
      effect_type: effect.effect_type,
      spell4_id: effect.data_bits00,
    )
  let kept =
    effect_kind.keeps_collected(
      effect_type: effect.effect_type,
      duration_time: effect.duration_time,
    )
  case kept, planned {
    True, True ->
      "gives the "
      <> gives
      <> " spell "
      <> named
      <> ", which only the press of an item that casts its spell gives"
    True, False ->
      "gives the "
      <> gives
      <> " spell "
      <> named
      <> ", whose "
      <> made
      <> " the server does not plan"
    False, _ ->
      "rents the "
      <> gives
      <> " for "
      <> int.to_string(effect.duration_time)
      <> " ms, and the server gives no rented one"
  }
}

/// Why the AddSpell row of a riding licence is not played where it is met: the spell is not an
/// item's own, and nothing but the item's press gives a licence.
fn licence_why(effect effect: Spell4Effects) -> String {
  "gives the riding licence "
  <> int.to_string(effect.data_bits00)
  <> ", which only the press of an item that casts its spell gives"
}

fn unplayed_row(
  tables tables: store.Tables,
  sources sources: spell_plan.Sources,
  place_of place_of: fn(Int) -> spell_plan.RowPlace,
  effect effect: Spell4Effects,
  row row: String,
  suspend suspend: Int,
  activation_kind activation_kind: Option(String),
) -> Option(String) {
  case
    is_read(tables:, sources:, place: place_of(effect.spell_id), effect:),
    activation_kind
  {
    False, _ -> Some(row <> " is not read by any rule")
    True, Some(kind) ->
      Some(row <> " is " <> kind <> " row, which an item does not play")
    True, None if suspend != 0 ->
      Some(
        row
        <> " holds the suspend prerequisite "
        <> int.to_string(suspend)
        <> ", which the server does not read",
      )
    True, None -> None
  }
}

/// Whether the state a UnitStateSet row holds can refuse anything: it has a reading
/// (`unit_state.reading_of`), a duration (a row with none is never held), and a spell with a
/// Spell4 row, which a cast needs.
fn unit_state_refuses(
  tables tables: store.Tables,
  effect effect: Spell4Effects,
) -> Bool {
  unit_state.reading_of(state: effect.data_bits00) != unit_state.NoReading
  && effect.duration_time > 0
  && result.is_ok(spell4.get(tables:, id: Spell4Id(effect.spell_id)))
}

/// Whether each spell of these rows spends every point held, by its Spell4 row's costs.
fn spends_all_by_spell(
  tables tables: store.Tables,
  effects effects: List(Spell4Effects),
) -> Dict(Int, Bool) {
  list.fold(effects, dict.new(), fn(found, effect) {
    case dict.has_key(found, effect.spell_id) {
      True -> found
      False ->
        case spell4.get(tables:, id: Spell4Id(effect.spell_id)) {
          Ok(row) ->
            dict.insert(found, effect.spell_id, spell_plan.spends_all(row:))
          Error(Nil) -> found
        }
    }
  })
}
