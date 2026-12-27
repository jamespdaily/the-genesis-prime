//// The spells that stand on a player: for each equip spell root of the client's items, runes and
//// rune sets and each AMP spell, whether the plans hold it, and when not, or when its tree holds a row no cast
//// plays, why. The measure asks the plans themselves (`spell_plan.standing_plans`,
//// `spell_plan.standing_unplanned`, `spell_plan.amp_plans`, `spell_plan.unplanned_amps`,
//// `effect_row_read.first_unplayed`, `spell_area.areas`), so it cannot disagree with them.
////
//// ```
//// Item2 (takes a slot, or a rune) ─▶ spell4IdOnEquip ───┐
//// ItemSetBonus (a set names it) ─▶ spell4Id ─────────────┤
//// EldanAugmentation (playable class) ─▶ spell4IdAugment ─┴▶ planned, every row played
////                                                         ─▶ planned, stands only in part: the first row no cast plays,
////                                                              else an ally area that reaches nobody
////                                                         ─▶ left out: the error that names what the server does not build
//// ```
////
//// - A planned root whose tree holds a row no rule reads stands with the rows that are read,
////   as a later ability does, and is listed with that row.
//// - A planned root whose tree holds an area that finds allies and keeps a TargetGroup is
////   listed: every row of it may be read, and the area still finds no unit.
//// - The spell of an AMP that is the class ability it unlocks (a type 227 Prerequisite condition
////   names the AMP) stands for no AMP spell: it is no root and is not counted.

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/spell/effect_row_read
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// Where a standing spell comes from.
pub type Source {
  /// The equip spell of a worn item or of a rune in it, or the spell of a rune set's bonus.
  WornItems
  /// The spell of an AMP a player holds.
  PickedAmps
}

/// What the measure found.
pub type Report {
  Report(
    source: Source,
    /// How many equip spell roots the client's items name: the planned ones and the left-out ones.
    roots: Int,
    /// How many of them the plans hold.
    planned: Int,
    /// The roots the plans leave out, by Spell4 id, with the sentence that says why.
    left_out: List(#(Int, String)),
    /// The planned roots that stand only in part, by Spell4 id, with the first row no cast
    /// plays, or, for a root whose rows are all played, the area that reaches nobody.
    in_part: List(#(Int, String)),
  )
}

/// The measure of the equip spells over the loaded tables, or why the plans cannot be built.
pub fn measure(
  tables tables: store.Tables,
) -> Result(Report, spell_plan.PlanError) {
  use left_out <- result.map(spell_plan.standing_unplanned(
    tables:,
    area_checked: spell_area.checker,
  ))
  measured(
    tables:,
    source: WornItems,
    planned: spell_plan.standing_plans(tables:),
    left_out:,
  )
}

/// The measure of the AMP spells over the loaded tables.
pub fn measure_amps(tables tables: store.Tables) -> Report {
  measured(
    tables:,
    source: PickedAmps,
    planned: spell_plan.amp_plans(tables:),
    left_out: spell_plan.unplanned_amps(tables:),
  )
}

fn measured(
  tables tables: store.Tables,
  source source: Source,
  planned planned: dict.Dict(Int, spell_plan.Spell),
  left_out left_out: List(spell_plan.Unplanned),
) -> Report {
  let sources = spell_plan.sources_of(tables:)
  let place_of =
    effect_row_read.places(tables:, effects: spell4_effects.all(tables))
  let areas = spell_area.areas(tables:)
  Report(
    source:,
    roots: dict.size(planned) + list.length(left_out),
    planned: dict.size(planned),
    left_out: list.map(left_out, fn(one) {
      #(one.spell4_id, spell_plan.describe(error: one.error))
    }),
    in_part: dict.to_list(planned)
      |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
      |> list.filter_map(fn(entry) {
        case
          effect_row_read.first_unplayed(
            tables:,
            sources:,
            place_of:,
            spell: entry.1,
          )
          |> option.lazy_or(fn() { unreached_ally_area(areas:, spell: entry.1) })
        {
          Some(why) -> Ok(#(entry.0, why))
          None -> Error(Nil)
        }
      }),
  )
}

/// Why an area of the spell's tree reaches nobody, or none. An area that finds the caster's
/// allies finds players only (`shown.ally_candidates`), one whose Spell4Base names an AoE
/// group keeps only the units of that TargetGroup (`spell_area.SpellArea.aoe_group`), and
/// the server holds no player in one.
fn unreached_ally_area(
  areas areas: spell_area.Areas,
  spell spell: spell_plan.Spell,
) -> Option(String) {
  spell_plan.tree(spell:, started: fn(_) { True })
  |> list.find_map(fn(below) {
    case spell_area.of_spell(areas:, spell4_id: below.spell4_id) {
      Ok(spell_area.SpellArea(
        row: Some(_),
        finds_allies: True,
        aoe_group: Some(group),
        ..,
      )) ->
        Ok(
          "the area of Spell4 "
          <> int.to_string(below.spell4_id.value)
          <> " finds allies, who are players, and keeps only TargetGroup "
          <> int.to_string(group)
          <> ", in which the server holds no player, so it reaches nobody",
        )
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
  |> option.from_result
}

/// The measure's lines.
pub fn render(report report: Report) -> String {
  string.join(
    list.flatten([
      [
        case report.source {
          WornItems ->
            "Standing spells of worn items, their runes and rune sets: "
          PickedAmps -> "Standing spells of picked AMPs: "
        }
        <> int.to_string(report.roots)
        <> case report.source {
          WornItems -> " equip spells; "
          PickedAmps -> " AMP spells; "
        }
        <> int.to_string(report.planned)
        <> " are planned, "
        <> int.to_string(list.length(report.in_part))
        <> " of them standing only in part (a row no cast plays, or an ally area that reaches "
        <> "nobody), and "
        <> int.to_string(list.length(report.left_out))
        <> case report.source {
          WornItems ->
            " are left out, so a worn item, rune or set bonus with one puts nothing on its wearer:"
          PickedAmps ->
            " are left out, so a player who picks the AMP has no spell stand for it:"
        },
      ],
      list.map(report.in_part, fn(entry) {
        "- Spell4 "
        <> int.to_string(entry.0)
        <> " stands only in part: "
        <> entry.1
      }),
      list.map(report.left_out, fn(entry) {
        "- Spell4 " <> int.to_string(entry.0) <> " is left out: " <> entry.1
      }),
    ]),
    "\n",
  )
}

/// The measures of the equip spells and of the AMP spells, or the sentence for why the plans
/// cannot be built.
pub fn report_of(tables tables: store.Tables) -> String {
  let amps = render(report: measure_amps(tables:))
  case measure(tables:) {
    Ok(report) -> render(report:) <> "\n" <> amps
    Error(error) ->
      "Standing spells of worn items, their runes and rune sets: not listed, "
      <> spell_plan.describe(error:)
      <> "\n"
      <> amps
  }
}
