//// Prints the coverage measure: for each engine, the types the client's
//// tables use, heaviest first, against the types the engine handles.
////
//// `gleam run -m tools/coverage` loads the client's tables from
//// `GENESIS_TABLE_DIR` (else `GENESIS_HOME`/tables, else
//// `~/.genesis-prime/tables`) and prints a Markdown checklist per engine: each
//// type is handled, decoded and missing (with what it lacks and the fact file's
//// key), or not decoded, beside the rows it has in the whole game and in the
//// starting abilities' spells. It exits with 1 when the tables do not load, an
//// engine declares a type no row uses, an engine both handles a type and
//// lists it as missing, an engine handles a type with rows no rule reads and states no
//// reason for it, or a starting ability's tree names a Spell4 or Prerequisite row the tables
//// lack.
////
//// It then lists the parts of the starting abilities' trees the starting abilities'
//// column leaves out, each with why: a Prerequisite only a runner column names, and
//// a Proxy's child behind a gate a level-1 character cannot open
//// (tools/coverage/starting_ability).
////
//// It then counts the class abilities above level 1 that no plan is built for
//// (genesis_prime/shared/spell/spell_plan `unplanned`): the total, a count for each class, and a line
//// for each ability with its class, level, Spell4 and the sentence that says what the server
//// does not build. A character is granted each of them; a press of one is refused as an
//// unknown spell.
////
//// It then counts the tier 2 to 9 spells of the planned abilities (genesis_prime/shared/spell/spell_plan
//// `tier_plans`, `unplanned_tiers`): how many are planned and how many left out, a count for each
//// class, a line for each left out with its class, level, Spell4Base, tier, Spell4, the tier a
//// player who holds it casts and the sentence that says what the server does not build, and a
//// line for the Spell4Effects rows only the tier plans reach.
////
//// It then counts the equip spells of the worn items (genesis_prime/shared/spell/spell_plan
//// `standing_plans`, `standing_unplanned`; tools/coverage/standing_root): how many
//// are planned, which of those stand only in part, with the first row no cast plays or the
//// ally area that reaches nobody, and
//// which are left out, with the sentence that says what the server does not build.
////
//// It then counts, for each dungeon event the play database's dungeon rows store, the
//// objective rows that are not run (tools/coverage/dungeon_unrun).
////
//// It then lists what the server leaves undone that no other part prints, grouped by area, each
//// module's own entries (`tools/coverage/gaps`); an entry with no area or sentence, a
//// sentence with a change-log word, and an entry listed twice are breaches.
////
//// It then counts the press spells apart (tools/coverage/starting_ability.press_spells):
//// the threshold spells with no threshold time whose Proxies the caster's gate picks, which no
//// level tree holds, with the rows a press applies (its gated Proxies and the rows of the
//// spells they reach), a line for the press spells' other rows, which are never applied,
//// by effect type, and each press spell the plan refuses.
////
//// It then counts the Proxy rows by what their dataBits00 names (tools/coverage/proxy_child):
//// zero, a Spell4 id, a Spell4Base id only, neither, and lists the rows the plan refuses for
//// a number no Spell4 row holds.
////
//// It then counts the items' uses (tools/coverage/item_use): the Item2 rows whose spell
//// is played when the item is used and, for the rest, the reason with the row's id left
//// out, apart from the proxy items (Item2.flags 0x4000), which the client never sends a use for, and the spells the passed-in value (parameter type 18) opened to the plan.
////
//// It then counts the account inventory's takes (tools/coverage/account_item): the AccountItem
//// rows that give an item or a currency and, for the rest, why a take is refused.
////
//// It then counts the collect objectives of the quests by where their item comes from
//// (tools/coverage/collect_class): the creatures a row links and the reward panes the server
//// gives the item for, and, apart, the objectives whose item has no Item2 row, a harvest node,
//// a salvage result, another quest's reward, a retail record or no source at all.
////
//// It then counts the talk, use, choice and checklist objectives by what the placement does for
//// the creature of each (tools/coverage/step_class): placed at the circle, served by a stored
//// row, left out for a reason, or with no rule, and the quests whose every talk, use and choice
//// objective is closed.
////
//// It then counts the quests a creature gives that no stored spawn row serves by what the
//// retail quest giver import's rule does for each (tools/coverage/giver_class): the quests whose
//// giver stands at its page's first listed location (split by whether the page lists several, a
//// server guess), and the rest by the first reason that holds.
//// It is a dry run over the play database and Jabbithole's local record
//// (`GENESIS_JABBITHOLE_DIR`), and says what it lacks when either cannot be read.
////
//// It then lists the spells the reached spells' tooltips name that no row reaches, with the
//// server's Proxies (the play database's server_proxy table) planted into the trees, and a
//// count line under the totals (tools/coverage/named_unreached). A play database,
//// a Proxy row or the committed token list (test/fixture/tooltip_tokens/tokens.tsv) the
//// measure cannot take is said in place of the list and counts as a breach.
////
//// It then prints the coverage of the world's spawns, a line for each world: how
//// many start as fight creatures, how many NonPlayer rows are left out and why,
//// and how many rows each other entity type has (genesis_prime/shared/creature/spawn,
//// the same function the server's load logs). The spawns are those of the play
//// database (PGHOST, PGPORT, PGUSER, PGPASSWORD and PGDATABASE); when it cannot be
//// read the tool says so and goes on.
////
//// It ends with the row for loot (tools/coverage/loot), followed by the row for loot bags
//// (tools/coverage/loot_bag: how many of the items the client salvages on a right-click have a
//// recorded content, how many need a key, how many only a Salvage row allows and are salvaged, and
//// what of salvage is missing): how many of the play database's
//// fighting creatures with a solo rank have a drop list and how many have none, then the
//// gaps the lists leave, the row for routes (tools/coverage/route): how many of the play
//// database's spawns have a route, how many of those walk, and the gaps the walking leaves,
//// and the row for creature sets (tools/coverage/creature_set_reach): the kill objectives of
//// types 8 and 16 whose TargetGroup reaches a group of type 9, how many a creature of the
//// play database's creature_set table serves and how many no creature serves, with a line for
//// each naming the creatures that serve it or the set values it waits on.
////
//// The measure's own tests (`test/tools/coverage/coverage_*_test.gleam`) read the client's
//// tables and are not part of `./check`: whoever changes the measure runs them
//// with `gleam test -- --tag coverage`.

import envoy
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/standing_creature
import genesis_prime/character/quest/virtual_pane
import genesis_prime/data/client_folder
import genesis_prime/data/content/refusal
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, Spell4BaseId, Spell4Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell_level
import genesis_prime/data/world/combatant
import genesis_prime/data/world/dungeon_rows
import genesis_prime/data/world/touch_goal
import genesis_prime/platform/store/worker
import genesis_prime/root/content/cave_entrance as content_cave_entrance
import genesis_prime/root/content/creature_auto_attack as content_creature_auto_attack
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/creature_names
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/server_proxy as content_server_proxy
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/standing_creature as content_standing_creature
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/root/table_loader/table
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/bind_creature
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/held_tier
import genesis_prime/shared/spell/server_proxy
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog
import simplifile
import tools/coverage/account_item
import tools/coverage/boss_fight
import tools/coverage/checklist
import tools/coverage/collect_class
import tools/coverage/creature_set_reach
import tools/coverage/dungeon_unrun
import tools/coverage/engine
import tools/coverage/gaps
import tools/coverage/giver_class
import tools/coverage/item_use
import tools/coverage/loot
import tools/coverage/loot_bag
import tools/coverage/measurement.{type Measurement, Measured}
import tools/coverage/named_unreached
import tools/coverage/play_row
import tools/coverage/proxy_child
import tools/coverage/receiver_class
import tools/coverage/route
import tools/coverage/standing_root
import tools/coverage/starting_ability
import tools/coverage/step_class
import tools/coverage/virtual_class
import tools/dev_database
import tools/dev_exit
import tools/play_creature_kinds
import tools/retail_giver_import.{DryRun}
import tools/table_folder
import tools/tooltip_token

/// Runs the measure.
pub fn main() -> Nil {
  let folder = table_folder.path()
  case table.read(from: folder) {
    Error(error) -> {
      io.println(
        "the client's tables did not load from "
        <> folder
        <> ": "
        <> describe(error)
        <> "; run python3.13 -I scripts/setup/extract_tables.py",
      )
      dev_exit.halt(1)
    }
    Ok(tables) -> {
      // One pool for every section that reads the play database: each pool holds
      // its connections open for as long as the run lives, so a pool for each
      // section went past Postgres's connection limit.
      let pool = dev_database.connect()
      // The measure runs no content load, and the spawns it selects read the built dungeons,
      // so the dungeon rows are read and put under a key of this run's own.
      let dungeons = dungeon_records(tables:, pool:)
      let tables =
        content_dungeon.beside(
          tables:,
          selected: result.unwrap(dungeons, or: dungeon_rows.none),
        )
      let measurements =
        list.map(engine.all(), fn(declared) {
          measurement.measure(declared, tables)
        })
      let left_out = left_out_report(tables:)
      io.println(play_database_line(pool:))
      io.println("")
      let named = named_by_tooltips(tables:, pool:)
      let spawns = spawn_coverage(tables:, pool:)
      let collect_placement = collect_placement_coverage(tables:, pool:)
      let receiver_placement = receiver_placement_coverage(tables:, pool:)
      let step_placement = step_placement_coverage(tables:, pool:)
      let virtual_coverage = virtual_pane_coverage(tables:, pool:)
      let giver_standing =
        giver_standing_coverage(pool:, record: fn() { giver_record(tables:) })
      io.println(checklist.totals(measurements))
      io.println("")
      io.println(case named {
        Ok(#(count, _)) -> count
        Error(why) -> describe_named_failure(why)
      })
      io.println("")
      io.println(checklist.legend)
      io.println("")
      io.println(checklist.render(measurements))
      io.println("")
      io.println(left_out)
      io.println("")
      io.println(later_abilities_report(tables:))
      io.println("")
      io.println(tier_abilities_report(tables:))
      io.println("")
      io.println(standing_root.report_of(tables:))
      io.println("")
      io.println(case dungeons {
        Ok(records) ->
          dungeon_unrun.report(counts: dungeon_unrun.counts(
            events: records.events,
            tables:,
          ))
        Error(why) -> describe_no_dungeons(why)
      })
      io.println("")
      io.println(gaps.report())
      io.println("")
      io.println(press_report(tables:))
      io.println("")
      io.println(proxy_child.report(tables:))
      io.println("")
      io.println(item_use.render(report: item_use.measure(tables:)))
      io.println("")
      io.println(account_item.report(tables:))
      io.println("")
      io.println(collect_class.render(report: collect_class.measure(tables:)))
      io.println("")
      io.println(collect_placement)
      io.println("")
      io.println(receiver_placement)
      io.println("")
      io.println(step_placement)
      io.println("")
      io.println(giver_standing)
      io.println("")
      io.println(virtual_coverage)
      io.println("")
      io.println(case named {
        Ok(#(_, named_list)) -> named_list
        Error(why) -> describe_named_failure(why)
      })
      io.println("")
      io.println(spawns)
      io.println("")
      io.println(loot.report(tables:, pool:))
      io.println("")
      io.println(loot_bag.report(tables:, pool:))
      io.println("")
      io.println(route.report(pool:))
      io.println("")
      io.println(creature_set_reach.measure(tables:, pool:))
      io.println("")
      io.println(boss_fight.measure(tables:, pool:))
      let found = case named {
        Ok(_) -> breaches(measurements)
        Error(why) ->
          list.append(breaches(measurements), [describe_named_failure(why)])
      }
      let found = case dungeons {
        Ok(_) -> found
        Error(why) -> list.append(found, [describe_no_dungeons(why)])
      }
      let found = list.append(found, gaps.breaches(entries: gaps.registry()))
      case found {
        [] -> Nil
        _ -> {
          list.each(found, io.println)
          dev_exit.halt(1)
        }
      }
    }
  }
}

/// Why the measure has no dungeons.
type NoDungeons {
  NoDatabase(failure: dev_database.Failure)
  NotLoaded(failure: content_dungeon.LoadFailure)
}

/// The dungeons of the play database's dungeon rows.
fn dungeon_records(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> Result(dungeon_rows.Selected, NoDungeons) {
  case pool {
    Ok(db) -> content_dungeon.load(db:, tables:) |> result.map_error(NotLoaded)
    Error(failure) -> Error(NoDatabase(failure))
  }
}

fn describe_no_dungeons(why: NoDungeons) -> String {
  "The dungeons need the play database with the migrations run: "
  <> case why {
    NoDatabase(failure:) ->
      dev_database.describe(failure, "read the dungeon tables")
    NotLoaded(failure:) -> content_dungeon.describe(failure:)
  }
}

/// A line for each part of the starting abilities' trees the counts leave out, with
/// why, so a reader can audit the starting abilities' column.
pub fn left_out_report(tables tables: store.Tables) -> String {
  case starting_ability.left_out(tables:) {
    Error(missing) ->
      "Starting abilities, left out of the counts above: not listed, "
      <> string.join(list.map(missing, starting_ability.describe), "; ")
    Ok(parts) ->
      string.join(
        [
          "Starting abilities, left out of the counts above:",
          ..list.map(parts, fn(part) {
            "- " <> starting_ability.describe_left_out(left_out: part)
          })
        ],
        "\n",
      )
  }
}

/// A class ability above level 1 that no plan is built for, with the SpellLevel row that
/// gives it and the sentence that says what the server does not build.
type LaterAbility {
  LaterAbility(class_id: Int, character_level: Int, spell4_id: Int, why: String)
}

/// The class abilities above level 1 no plan is built for: how many, how many for each
/// class, and each with its class, level, Spell4 and why, so the difference between the abilities
/// a character is granted and the ones it can cast is read here.
pub fn later_abilities_report(tables tables: store.Tables) -> String {
  case spell_plan.unplanned(tables:, area_checked: spell_area.checker) {
    Error(error) ->
      "Later abilities, not planned: not listed, "
      <> spell_plan.describe(error:)
    Ok(left_out) -> {
      let found = later_abilities_of(tables:, left_out:)
      let classes = list.unique(list.map(found, fn(one) { one.class_id }))
      let by_class =
        list.map(classes, fn(class_id) {
          "class "
          <> int.to_string(class_id)
          <> " "
          <> int.to_string(
            list.count(found, fn(one) { one.class_id == class_id }),
          )
        })
      string.join(
        [
          "Later abilities, not planned (granted at their level, a press refused as an unknown spell): "
            <> int.to_string(list.length(found))
            <> " (by class: "
            <> string.join(by_class, ", ")
            <> ")",
          ..list.map(found, fn(one) {
            "- class "
            <> int.to_string(one.class_id)
            <> ", level "
            <> int.to_string(one.character_level)
            <> ", Spell4 "
            <> int.to_string(one.spell4_id)
            <> ": "
            <> one.why
          })
        ],
        "\n",
      )
    }
  }
}

/// A tier 2 to 9 spell of a planned ability that no plan is built for, with the class and level
/// of the SpellLevel row that gives the ability when it has one (an innate has none), its
/// Spell4Base, tier and Spell4, the tier a player who holds it casts, and the sentence that says
/// what the server does not build.
type LeftOutTier {
  LeftOutTier(
    class_id: Option(Int),
    character_level: Option(Int),
    spell4_base_id: Int,
    tier: Int,
    spell4_id: Int,
    plays: Int,
    why: String,
  )
}

/// The tier 2 to 9 spells of the planned abilities: how many, how many are planned and how many
/// left out, the abilities they are of and the class of each, and a line for each left out
/// with the tier a held one plays (genesis_prime/shared/spell/held_tier), so what a player who buys it
/// gets is read here. A line counts the Spell4Effects rows only the tier plans reach and how
/// many of them the plan reads.
pub fn tier_abilities_report(tables tables: store.Tables) -> String {
  let tiers = spell_tier.tiers(tables)
  let tier_plans = spell_plan.tier_plans(tables)
  let left_out = spell_plan.unplanned_tiers(tables)
  let found = left_out_tiers_of(tables:, tiers:, tier_plans:, left_out:)
  let planned = dict.size(tier_plans)
  let abilities =
    list.append(
      list.map(dict.values(tier_plans), fn(spell) { spell.spell4_base_id.value }),
      list.map(found, fn(one) { one.spell4_base_id }),
    )
    |> list.unique
  let left_out_abilities =
    list.map(found, fn(one) { one.spell4_base_id }) |> list.unique
  let classes =
    list.filter_map(found, fn(one) { option.to_result(one.class_id, Nil) })
    |> list.unique
    |> list.sort(int.compare)
  let by_class =
    list.map(classes, fn(class_id) {
      "class "
      <> int.to_string(class_id)
      <> " "
      <> int.to_string(
        list.count(found, fn(one) { one.class_id == Some(class_id) }),
      )
    })
  let rows = case starting_ability.tier_rows(tables:) {
    Ok(#(reached, unread)) ->
      "Ability tiers, Spell4Effects rows only the tier plans reach: "
      <> int.to_string(reached)
      <> " ("
      <> int.to_string(reached - unread)
      <> " read by the plan, "
      <> int.to_string(unread)
      <> " not)"
    Error(missing) ->
      "Ability tiers, Spell4Effects rows only the tier plans reach: not counted, "
      <> string.join(list.map(missing, starting_ability.describe), "; ")
  }
  string.join(
    [
      "Ability tiers, not cast (a held tier plays the best lower tier the plans can): "
        <> int.to_string(planned + list.length(found))
        <> " tier 2 to 9 spells of "
        <> int.to_string(list.length(abilities))
        <> " planned abilities, "
        <> int.to_string(planned)
        <> " planned, "
        <> int.to_string(list.length(found))
        <> " left out in "
        <> int.to_string(list.length(left_out_abilities))
        <> " abilities (by class: "
        <> string.join(by_class, ", ")
        <> ")",
      rows,
      ..list.map(found, fn(one) {
        "- "
        <> case one.class_id, one.character_level {
          Some(class_id), Some(level) ->
            "class "
            <> int.to_string(class_id)
            <> ", level "
            <> int.to_string(level)
          _, _ -> "an innate"
        }
        <> ", Spell4Base "
        <> int.to_string(one.spell4_base_id)
        <> ", tier "
        <> int.to_string(one.tier)
        <> ", Spell4 "
        <> int.to_string(one.spell4_id)
        <> ", plays tier "
        <> int.to_string(one.plays)
        <> ": "
        <> one.why
      })
    ],
    "\n",
  )
}

/// The left-out tier spells with their ability's SpellLevel row, in Spell4Base then tier order.
fn left_out_tiers_of(
  tables tables: store.Tables,
  tiers tiers: spell_tier.SpellTiers,
  tier_plans tier_plans: spell_plan.TierPlans,
  left_out left_out: List(spell_plan.Unplanned),
) -> List(LeftOutTier) {
  let levels =
    list.filter_map(spell_level.all(tables), fn(row) {
      spell4.get(tables:, id: Spell4Id(row.spell4_id))
      |> result.map(fn(spell) { #(spell.spell4_base_id_base_spell, row) })
    })
  list.filter_map(left_out, fn(one) {
    use row <- result.map(
      spell4.get(tables:, id: Spell4Id(one.spell4_id))
      |> result.replace_error(Nil),
    )
    let base = Spell4BaseId(row.spell4_base_id_base_spell)
    let level =
      list.find(levels, fn(entry) { entry.0 == base.value })
      |> result.map(fn(entry) { entry.1 })
    LeftOutTier(
      class_id: result.map(level, fn(found) { found.class_id })
        |> option.from_result,
      character_level: result.map(level, fn(found) { found.character_level })
        |> option.from_result,
      spell4_base_id: base.value,
      tier: row.tier_index,
      spell4_id: one.spell4_id,
      plays: held_tier.tier_played(
        tier_plans:,
        tiers:,
        base:,
        held_tier: row.tier_index,
      ),
      why: spell_plan.describe(error: one.error),
    )
  })
  |> list.sort(by: fn(left, right) {
    int.compare(left.spell4_base_id, right.spell4_base_id)
    |> order.break_tie(int.compare(left.tier, right.tier))
  })
}

/// The unplanned abilities with the SpellLevel row above level 1 that gives each, in class,
/// level and Spell4 order.
fn later_abilities_of(
  tables tables: store.Tables,
  left_out left_out: List(spell_plan.Unplanned),
) -> List(LaterAbility) {
  let rows = spell_level.all(tables)
  list.filter_map(left_out, fn(one) {
    use row <- result.map(
      list.find(rows, fn(row) {
        row.spell4_id == one.spell4_id && row.character_level > 1
      }),
    )
    LaterAbility(
      class_id: row.class_id,
      character_level: row.character_level,
      spell4_id: one.spell4_id,
      why: spell_plan.describe(error: one.error),
    )
  })
  |> list.sort(by: fn(left, right) {
    int.compare(left.class_id, right.class_id)
    |> order.break_tie(int.compare(left.character_level, right.character_level))
    |> order.break_tie(int.compare(left.spell4_id, right.spell4_id))
  })
}

/// The press spells (threshold spells with no threshold time that press a Proxy by the
/// caster's gate), which no level tree holds and the starting abilities' column does not
/// count: how many the tables hold, how many the plan takes, the spells their Proxies
/// reach, the Spell4Effects rows a press applies (its gated Proxies and the rows of the
/// reached spells) and how many of those the plan does not read, the press spells' other
/// rows, which are never applied, by effect type, and each press spell the plan refuses
/// with why.
fn press_report(tables tables: store.Tables) -> String {
  let sources = spell_plan.sources_of(tables:)
  let held = list.length(spell_plan.press_spell_ids(tables:, sources:))
  let spells = starting_ability.press_spells(tables:)
  let rows = starting_ability.press_rows_of(tables:, spells:)
  let reached_ids =
    list.map(spells.reached, fn(spell) { spell.spell4_id.value })
  let started_by_press =
    list.count(spells.presses, fn(press) {
      list.contains(reached_ids, press.spell4_id.value)
    })
  let never_applied =
    list.fold(rows.never_applied, 0, fn(sum, entry) { sum + entry.1 })
  string.join(
    [
      "Press spells, counted apart from the starting abilities: "
        <> int.to_string(held)
        <> " hold a gated Proxy, "
        <> int.to_string(list.length(spells.presses))
        <> " are planned, reaching "
        <> int.to_string(list.length(spells.reached))
        <> " spells; "
        <> int.to_string(rows.applied)
        <> " Spell4Effects rows apply (the gated Proxies and the reached spells' rows; "
        <> int.to_string(rows.unread)
        <> " not read)",
      "Press spells, on a press spell, never applied: "
        <> int.to_string(never_applied)
        <> " rows of the "
        <> int.to_string(list.length(spells.presses) - started_by_press)
        <> " planned press spells no other press starts ("
        <> string.join(
        list.map(rows.never_applied, fn(entry) {
          "type " <> int.to_string(entry.0) <> ": " <> int.to_string(entry.1)
        }),
        ", ",
      )
        <> ")",
      ..list.map(spells.refused, fn(refusal) {
        "- Spell4 " <> int.to_string(refusal.0) <> " is refused: " <> refusal.1
      })
    ],
    "\n",
  )
}

/// Why the list of tooltip-named spells cannot be made.
pub type NamedFailure {
  TokenListRefused(tooltip_token.ListError)
  DatabaseUnavailable(dev_database.Failure)
  ProxyTableUnreadable(pog.QueryError)
  ProxiesRefused(List(refusal.Refusal))
  RowsMissing(List(starting_ability.MissingRow))
}

pub fn describe_named_failure(failure: NamedFailure) -> String {
  case failure {
    TokenListRefused(error) -> tooltip_token.describe_error(error)
    DatabaseUnavailable(failure) ->
      "The tooltip list needs the play database: "
      <> dev_database.describe(failure, "read the server's Proxies")
    ProxyTableUnreadable(error) ->
      "The tooltip list needs the server_proxy table (run the migrations on the play database): "
      <> worker.describe_query_error(error)
    ProxiesRefused(refusals) ->
      "The tooltip list needs Proxies the load takes: "
      <> string.join(list.map(refusals, refusal.describe), "; ")
    RowsMissing(missing) ->
      "The tooltip list needs rows the tables lack: "
      <> string.join(list.map(missing, starting_ability.describe), "; ")
  }
}

/// The count line and the list of the spells the reached spells' tooltips name that no row
/// reaches, or why they cannot be made: the play database, its Proxy rows, the token list
/// or the walk. The reached spells are those of the trees with the server's Proxies
/// planted, as the server's load plants them.
pub fn named_by_tooltips(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> Result(#(String, String), NamedFailure) {
  named_find(tables:, pool:)
  |> result.map(fn(named) {
    #(
      named_unreached.count_line(named:),
      named_unreached.report(tables:, named:),
    )
  })
}

fn named_find(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> Result(named_unreached.Named, NamedFailure) {
  use tokens <- result.try(
    tooltip_token.load() |> result.map_error(TokenListRefused),
  )
  use db <- result.try(
    pool
    |> result.map_error(DatabaseUnavailable),
  )
  use rows <- result.try(
    content_server_proxy.rows(db) |> result.map_error(ProxyTableUnreadable),
  )
  use selected <- result.try(
    server_proxy.select(
      rows:,
      tables:,
      plans: spell_plan.plans_with_later(tables:),
    )
    |> result.map_error(ProxiesRefused),
  )
  let plans =
    server_proxy.planted_into(
      plans: spell_plan.plans(tables:),
      proxies: selected,
    )
  use reached <- result.try(
    starting_ability.spells_in(tables:, plans:)
    |> result.map_error(RowsMissing),
  )
  use left_out <- result.map(
    starting_ability.left_out(tables:) |> result.map_error(RowsMissing),
  )
  named_unreached.find(
    tables:,
    tokens:,
    reached: list.map(reached, fn(spell) { spell.spell4_id.value }),
    left_out:,
  )
}

/// The creature kinds the load selects from the play database's creature_kind, creature_special
/// and creature_auto_attack rows, with the held-weapon guesses it adds for the spawn rows and
/// factions, or why a query failed.
fn kinds_selected(
  db db: pog.Connection,
  tables tables: store.Tables,
  spawn_rows spawn_rows: List(spawn.Row),
  objectives objectives: objective_set.Checked,
  factions factions: creature_faction.Factions,
  names names: Dict(Int, String),
) -> Result(
  #(
    Result(creature_kind.Kinds, List(refusal.Refusal)),
    creature_attack_guess.Derived,
    List(String),
    Set(Int),
  ),
  pog.QueryError,
) {
  case play_creature_kinds.rows(db) {
    Error(reason) -> Error(reason)
    Ok(Error(refusals)) ->
      Ok(#(
        Error(refusals),
        creature_attack_guess.Derived(guesses: [], punching: [], no_strike: []),
        [],
        set.new(),
      ))
    Ok(Ok(play_creature_kinds.Rows(
      kind: kind_rows,
      special: special_rows,
      auto_attack: auto_attack_rows,
      boss: boss_rows,
      retail: retail_rows,
    ))) -> {
      use by_name_rows <- result.try(content_creature_auto_attack.by_name_rows(
        db,
      ))
      let kills =
        objective_set.accepted(checked: objectives, table: kill_objective.table)
      let #(selected, guessed) =
        play_creature_kinds.kinds_of_rows(
          tables:,
          kind_rows:,
          special_rows:,
          auto_attack_rows:,
          retail_rows:,
          boss_rows:,
          spawn_rows:,
          kills:,
          clicks: objective_set.accepted(
            checked: objectives,
            table: click_objective.table,
          ),
          factions:,
          names:,
        )
      Ok(#(
        selected,
        guessed,
        creature_attack_guess.strikers_report(
          tables:,
          kills:,
          kind_rows:,
          special_rows: boss_ability.with_armed(special_rows:, boss_rows:),
          auto_attack_rows:,
          rows: spawn_rows,
          factions:,
        ),
        set.from_list(list.map(by_name_rows, fn(row) { row.creature_id })),
      ))
    }
  }
}

/// The text `render` makes of the play database's stored spawn rows, or why `what` cannot be
/// measured.
fn over_stored_spawns(
  pool pool: play_row.Pool,
  what what: String,
  render render: fn(List(spawn.Row)) -> String,
) -> String {
  case pool {
    Error(failure) ->
      "The "
      <> what
      <> " needs the play database: "
      <> dev_database.describe(failure, "read the spawns")
    Ok(db) ->
      case content_spawn.rows(db) {
        Error(failure) ->
          "The "
          <> what
          <> " needs the spawn table: "
          <> content_spawn.describe_failure(failure)
        Ok(rows) -> render(rows)
      }
  }
}

/// What the placement does for the receivers of the quests, over the play database's spawns,
/// or why it cannot be measured.
pub fn receiver_placement_coverage(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  use rows <- over_stored_spawns(pool:, what: "receiver placement")
  receiver_class.render_placement(placement: receiver_class.placement(
    tables:,
    stored: rows,
  ))
}

/// What the placement does for the creatures of the talk, use, choice and checklist objectives,
/// over the play database's spawns, or why it cannot be measured.
pub fn step_placement_coverage(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  use rows <- over_stored_spawns(pool:, what: "step placement")
  step_class.render_placement(placement: step_class.placement(
    tables:,
    stored: rows,
  ))
}

/// What the placement does for the collect objectives a creature row links, over the play
/// database's spawns, or why it cannot be measured.
pub fn collect_placement_coverage(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  use rows <- over_stored_spawns(pool:, what: "collect placement")
  collect_class.render_placement(placement: collect_class.placement(
    tables:,
    stored: rows,
  ))
}

/// The database the sections read: the name Postgres reports for the connection (so a `PGDATABASE`
/// the environment leaves out still names the default's database), with the host, port and user the
/// environment names for `genesis_prime.pool`, or why the connection is missing.
fn play_database_line(pool pool: play_row.Pool) -> String {
  let setting = fn(name) {
    envoy.get(name) |> result.unwrap("(not set: the default)")
  }
  let database = case pool {
    Error(failure) ->
      "(no connection: "
      <> dev_database.describe(failure, "name the database")
      <> ")"
    Ok(db) ->
      case
        pog.query("select current_database()")
        |> pog.returning(decode.at([0], decode.string))
        |> pog.execute(db)
      {
        Ok(pog.Returned(rows: [name], ..)) -> name
        Ok(_) -> "(the connection did not name it)"
        Error(failure) ->
          "(the query for the name failed: " <> string.inspect(failure) <> ")"
      }
  }
  "The play database the sections read: "
  <> database
  <> " at "
  <> setting("PGHOST")
  <> ":"
  <> setting("PGPORT")
  <> " as "
  <> setting("PGUSER")
}

/// What the giver measure reads besides the play database: the text and name of Jabbithole's
/// `npcs.jsonl`, the reader of its size and the client's context for the import's rule.
pub type GiverRecord {
  GiverRecord(
    text: String,
    file: String,
    file_size: fn(String) -> Result(Int, simplifile.FileError),
    context: retail_giver_import.Context,
  )
}

/// Why the giver measure's record could not be read.
pub type GiverRecordFailure {
  NoJabbitholeDir
  RecordUnreadable(file: String, error: simplifile.FileError)
  ContextUnreadable(reason: String)
}

fn describe_record_failure(failure: GiverRecordFailure) -> String {
  case failure {
    NoJabbitholeDir ->
      "needs GENESIS_JABBITHOLE_DIR, the folder of Jabbithole's npcs.jsonl"
    RecordUnreadable(file:, error:) ->
      "could not read " <> file <> ": " <> simplifile.describe_error(error)
    ContextUnreadable(reason:) -> "could not run: " <> reason
  }
}

/// The record in `$GENESIS_JABBITHOLE_DIR` and the context over the client's tables, or what could
/// not be read.
pub fn giver_record(
  tables tables: store.Tables,
) -> Result(GiverRecord, GiverRecordFailure) {
  use folder <- result.try(
    envoy.get("GENESIS_JABBITHOLE_DIR")
    |> result.replace_error(NoJabbitholeDir),
  )
  let file = folder <> "/npcs.jsonl"
  use text <- result.try(
    simplifile.read(file)
    |> result.map_error(RecordUnreadable(file:, error: _)),
  )
  use context <- result.map(
    retail_giver_import.read_context(
      tables:,
      language_file: client_folder.language_path(),
      folder: table_folder.terrain_path(),
    )
    |> result.map_error(fn(failure) { ContextUnreadable(failure.reason) }),
  )
  GiverRecord(text:, file:, file_size: retail_giver_import.size_of, context:)
}

/// What the retail giver import's rule does for each quest a creature gives that no stored spawn
/// row serves: the counts of a dry run over the play database and the record `record` reads, or
/// why it cannot be measured. The record is read only when the pool is there.
pub fn giver_standing_coverage(
  pool pool: play_row.Pool,
  record record: fn() -> Result(GiverRecord, GiverRecordFailure),
) -> String {
  let measured = {
    use db <- result.try(
      pool
      |> result.map_error(fn(failure) {
        "needs the play database: "
        <> dev_database.describe(failure, "read the spawns")
      }),
    )
    use record <- result.try(
      record() |> result.map_error(describe_record_failure),
    )
    let GiverRecord(text:, file:, file_size:, context:) = record
    use done <- result.map(
      retail_giver_import.run(
        db:,
        text:,
        file:,
        file_size:,
        context:,
        mode: DryRun,
      )
      |> result.map_error(fn(failure) {
        "could not run: " <> retail_giver_import.describe(failure:)
      }),
    )
    string.join(
      [
        giver_class.render(plan: done.plan),
        giver_class.render_namesakes(namesakes: done.namesakes, list_all: False),
      ],
      "\n",
    )
  }
  case measured {
    Ok(rendered) -> rendered
    Error(why) -> "The quest giver measure " <> why
  }
}

/// `render` over the creature sets of the play database's creature_set rows, as the load takes
/// them, or why the rows cannot be read.
fn over_stored_sets(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
  what what: String,
  render render: fn(creature_set.Sets) -> String,
) -> String {
  play_row.report(
    pool:,
    what:,
    reads: "read the creature sets",
    tables: "creature_set table",
    row: fn(db) {
      content_creature_set.rows(db)
      |> result.map(fn(rows) { render(creature_set.taken_of(rows:, tables:)) })
    },
  )
}

/// What the server counts of the type 32 objectives no creature links, over the creatures that
/// have a stored spawn row in the play database, or why it cannot be measured.
pub fn virtual_pane_coverage(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  use rows <- over_stored_spawns(pool:, what: "virtual-item measure")
  use sets <- over_stored_sets(tables:, pool:, what: "virtual-item")
  use touched <- over_stored_touches(tables:, pool:)
  virtual_class.render(slots: virtual_pane.counted(
    tables:,
    standing: content_spawn.standing(rows),
    sets:,
    touched:,
  ))
}

/// `render` over the touch goals of the play database's standing_creature rows, or why the
/// rows cannot be read.
fn over_stored_touches(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
  render render: fn(Set(Int)) -> String,
) -> String {
  play_row.report(
    pool:,
    what: "virtual-item",
    reads: "read the standing creatures",
    tables: "standing_creature table",
    row: fn(db) {
      content_standing_creature.rows(db)
      |> result.map(fn(rows) { render(touched_goals(rows:, tables:)) })
    },
  )
}

/// The QuestObjective ids of the touch goals of the rows.
fn touched_goals(
  rows rows: List(standing_creature.Row),
  tables tables: store.Tables,
) -> Set(Int) {
  touch_goal.objectives(goals: standing_creature.touch_goals(rows:, tables:))
}

/// The coverage of the play database's spawns, a line for each world, or why it
/// cannot be measured, from the client's tables, which hold every table the
/// selection reads.
pub fn spawn_coverage(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  case pool {
    Error(failure) ->
      "The spawn coverage needs the play database: "
      <> dev_database.describe(failure, "read the spawns")
    Ok(db) ->
      case content_spawn.rows(db) {
        Error(failure) ->
          "The spawn coverage needs the spawn table (run the migrations and the import on the play database): "
          <> content_spawn.describe_failure(failure)
        Ok(rows) -> {
          use sets <- over_stored_sets(tables:, pool:, what: "spawn")
          case
            rating.build(tables:),
            content_creature_faction.rows(db)
            |> result.map(fn(faction_rows) {
              creature_faction.select(rows: faction_rows, tables:)
            })
          {
            Error(error), _ -> rating.describe(error:)
            Ok(_), Error(error) ->
              "The spawn coverage needs the creature_faction table: "
              <> worker.describe_query_error(error)
            Ok(_), Ok(Error(refusals)) ->
              "The spawn coverage needs creature factions the load takes: "
              <> string.join(list.map(refusals, refusal.describe), "; ")
            Ok(formulas), Ok(Ok(factions)) ->
              case
                objective_set.rows(db),
                content_vendor.vendor_rows(db),
                content_standing_creature.rows(db)
                |> result.try(fn(standing_rows) {
                  use step_ons <- result.map(content_cave_entrance.step_on_rows(
                    db,
                  ))
                  #(
                    standing_creature.select(rows: standing_rows, tables:)
                      |> result.map(content_standing_creature.that_must_stand(
                        standing: _,
                        step_ons:,
                      )),
                    touched_goals(rows: standing_rows, tables:),
                  )
                })
              {
                Error(error), _, _ ->
                  "The spawn coverage needs the objective tables: "
                  <> worker.describe_query_error(error)
                _, Error(error), _ ->
                  "The spawn coverage needs the vendor table: "
                  <> worker.describe_query_error(error)
                _, _, Error(error) ->
                  "The spawn coverage needs the standing_creature and step_on_spell tables: "
                  <> worker.describe_query_error(error)
                _, _, Ok(#(Error(refusals), _)) ->
                  "The spawn coverage needs standing creatures the load takes: "
                  <> string.join(list.map(refusals, refusal.describe), "; ")
                Ok(objective_rows),
                  Ok(vendor_rows),
                  Ok(#(Ok(standing_creatures), touched))
                -> {
                  let objectives =
                    objective_set.check(rows: objective_rows, tables:)
                  spawn_coverage_kinds(
                    db:,
                    tables:,
                    rows:,
                    sets:,
                    objectives:,
                    factions:,
                    formulas:,
                    standing_creatures:,
                    touched:,
                    vendor_creatures: set.from_list(
                      list.map(vendor_rows, fn(row) {
                        Creature2Id(row.creature_id)
                      }),
                    ),
                  )
                }
              }
          }
        }
      }
  }
}

/// The coverage text over the creature kinds the load selects and the attack guesses it adds,
/// with the creature names the load reads (`creature_names.read`), or why they cannot be made.
fn spawn_coverage_kinds(
  db db: pog.Connection,
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
  sets sets: creature_set.Sets,
  objectives objectives: objective_set.Checked,
  factions factions: creature_faction.Factions,
  formulas formulas: rating.Formulas,
  standing_creatures standing_creatures: Set(Int),
  touched touched: Set(Int),
  vendor_creatures vendor_creatures: Set(Creature2Id),
) -> String {
  let kills =
    objective_set.accepted(checked: objectives, table: kill_objective.table)
  let named =
    objective_set.named_creatures(checked: objectives, tables:, stored: rows)
  case
    creature_names.read(
      file: client_folder.language_path(),
      tables:,
      named:,
      spawn_rows: rows,
    )
  {
    Error(failure) ->
      "The spawn coverage needs the client's creature names: "
      <> creature_names.describe(failure:)
    Ok(names) ->
      case
        kinds_selected(
          db:,
          tables:,
          spawn_rows: rows,
          objectives:,
          factions:,
          names: names.named,
        )
      {
        Error(error) ->
          "The spawn coverage needs the creature_kind and creature_special tables: "
          <> worker.describe_query_error(error)
        Ok(#(Error(refusals), _, _, _)) ->
          "The spawn coverage needs creature kinds the load takes: "
          <> string.join(list.map(refusals, refusal.describe), "; ")
        Ok(#(Ok(kinds), guessed, strikers, by_name)) ->
          spawn_coverage_text(
            tables:,
            rows:,
            sets:,
            kills:,
            formulas:,
            kinds:,
            factions:,
            guessed:,
            strikers:,
            by_name:,
            lacking: names.lacking,
            standing_creatures:,
            touched:,
            vendor_creatures:,
          )
      }
  }
}

/// The coverage run's lines for the station creatures: the Creature2 rows with a station
/// (`tradeSkillIdStation` not 0), how many name a tradeskill, how many are -1, how many of them
/// no player faction may attack with no quest (each by its own faction), the stored spawn rows
/// of those creatures, how many of them are NonPlayer rows, and the gap.
pub fn station_creature_lines(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
) -> List(String) {
  let measured = spawn.station_rows(tables:)
  let stored =
    list.filter(rows, fn(row) {
      case creature2.get(tables, Creature2Id(row.creature_id)) {
        Ok(creature) -> creature.trade_skill_id_station != 0
        Error(Nil) -> False
      }
    })
  [
    "station creatures: "
      <> int.to_string(measured.named + measured.any)
      <> " Creature2 rows with a station ("
      <> int.to_string(measured.named)
      <> " name a tradeskill, "
      <> int.to_string(measured.any)
      <> " are -1), "
      <> int.to_string(measured.friendly_to_both)
      <> " of them no player faction may attack by its own faction's levels, with no quest and no objective link",
    "stored spawn rows of station creatures: "
      <> int.to_string(list.length(stored))
      <> ", of them "
      <> int.to_string(list.count(stored, fn(row) { row.entity_type == 0 }))
      <> " NonPlayer rows",
    "left out as Friendly to both: " <> spawn.station_gap,
  ]
}

/// The coverage run's lines for the bind creatures: how many have a spawn row and how many
/// have none, each one without, the gap the service-link left-out reason states and each row
/// an activate cast leaves out by its Spell4Effects id (the bind spell holds one).
pub fn bind_creature_lines(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
) -> List(String) {
  list.flatten([
    bind_creature.report(bind_creature.listed(tables:, rows:)),
    ["left out as a service link: " <> spawn.service_link_gap],
    list.map(activate.left_out_rows, fn(row) {
      "left out of an activate cast: Spell4Effects "
      <> int.to_string(row.effect_id.value)
      <> ", "
      <> row.why
    }),
  ])
}

/// The spawns that start by world, then the attack guesses by creature.
fn spawn_coverage_text(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
  sets sets: creature_set.Sets,
  kills kills: Set(Int),
  formulas formulas: rating.Formulas,
  kinds kinds: creature_kind.Kinds,
  factions factions: creature_faction.Factions,
  guessed guessed: creature_attack_guess.Derived,
  strikers strikers: List(String),
  by_name by_name: Set(Int),
  lacking lacking: List(#(Int, Int)),
  standing_creatures standing_creatures: Set(Int),
  touched touched: Set(Int),
  vendor_creatures vendor_creatures: Set(Creature2Id),
) -> String {
  let selection =
    spawn.select_routed(
      rows:,
      tables:,
      kills:,
      formulas:,
      kinds:,
      factions:,
      sets:,
      standing_creatures:,
      vendor_creatures:,
      bound_of: spawn.no_bound,
      grounds: dict.new(),
    )
  let started = selection.coverage
  string.join(
    list.flatten([
      ["Spawns that start, by world:"],
      list.map(started, fn(coverage) {
        "- " <> spawn.describe_coverage(coverage:)
      }),
      [
        "",
        virtual_class.render_difference(
          tables:,
          stored: content_spawn.standing(rows),
          started: spawn.started_creatures(selection:),
          sets:,
          touched:,
        ),
      ],
      ["", "Bind creatures and the service-link gap:"],
      list.map(bind_creature_lines(tables:, rows:), fn(line) { "- " <> line }),
      ["", "Station creatures:"],
      list.map(station_creature_lines(tables:, rows:), fn(line) { "- " <> line }),
      ["", "Creatures that fight on sight:"],
      list.map(
        creature_attack_guess.fights_on_sight_report(
          tables:,
          kills:,
          rows:,
          factions:,
        ),
        fn(line) { "- " <> line },
      ),
      list.map(strikers, fn(line) { "- " <> line }),
      [
        "- "
        <> creature_attack_guess.untargetable_ui_report(
          tables:,
          kills:,
          has_attack_row: fn(creature2_id) {
            creature_kind.has_row(kinds:, creature2_id:)
          },
          rows:,
        ),
      ],
      ["", "Attack guesses, by creature:"],
      list.map(
        creature_attack_guess.report(
          derived: guessed,
          kill_named: combatant.kill_named(tables:, kills:),
          class_of: creature_attack_guess.punch_class_reader(
            tables:,
            spawns: creature_attack_guess.nonplayer_spawns(rows:),
            factions:,
          ),
        ),
        fn(line) { "- " <> line },
      ),
      list.map(
        creature_attack_guess.by_name_report(derived: guessed, by_name:),
        fn(line) { "- " <> line },
      ),
      [
        "- "
        <> creature_attack_guess.lacking_name_line(
          lacking:,
          spawns: creature_attack_guess.nonplayer_spawns(rows:),
        ),
      ],
    ]),
    "\n",
  )
}

/// A line for each engine that declares a type no row uses, one for each that
/// both handles a type and lists it as missing or lists as partial a type it does not
/// handle, one for each type it handles with rows no rule reads and no reason stated, and one
/// for each that names a row of a starting ability's tree the client's tables lack.
pub fn breaches(measurements: List(Measurement)) -> List(String) {
  list.flat_map(measurements, fn(measured) {
    case measured {
      Measured(engine:, breaches:, conflicts:, missing_rows:, types:, ..) ->
        list.flatten([
          list.filter_map(types, fn(line) {
            case line.status {
              measurement.HandledWithUnstatedGap(unread_rows:) ->
                Ok(
                  engine.name
                  <> " handles type "
                  <> int.to_string(line.type_number)
                  <> " with "
                  <> int.to_string(unread_rows)
                  <> " of its "
                  <> int.to_string(line.rows)
                  <> " rows not read and states no gap for it",
                )
              measurement.Handled
              | measurement.HandledWithGap(..)
              | measurement.DecodedMissing(..)
              | measurement.NotDecoded -> Error(Nil)
            }
          }),
          case breaches {
            [] -> []
            unused -> [
              engine.name
              <> " declares types no row uses: "
              <> string.join(list.map(unused, int.to_string), ", "),
            ]
          },
          case conflicts {
            [] -> []
            both -> [
              engine.name
              <> " lists as missing a type it handles, or as partial a type it does not handle: "
              <> string.join(list.map(both, int.to_string), ", "),
            ]
          },
          case missing_rows {
            [] -> []
            lacking -> [
              engine.name
              <> " reaches rows the client's tables lack: "
              <> string.join(
                list.map(lacking, fn(row) { starting_ability.describe(row) }),
                "; ",
              ),
            ]
          },
        ])
      measurement.Unmeasured(..) -> []
    }
  })
}

fn describe(error: store.LoadError) -> String {
  case error {
    store.TableFileUnreadable(file:, reason:) ->
      file <> ".tbl cannot be read: " <> simplifile.describe_error(reason)
    store.TableFolderUnreadable(folder:, reason:) ->
      folder <> " cannot be listed: " <> simplifile.describe_error(reason)
    store.TableFileInvalid(table:, ..) ->
      table <> ".tbl is not accepted as the " <> table <> " table"
    store.RowMissing(from_table:, column:, to_table:, id:) ->
      from_table
      <> "."
      <> column
      <> " names "
      <> to_table
      <> " id "
      <> int.to_string(id)
      <> ", which has no row"
    store.DerivationFailed(name:, reason:) ->
      name <> " cannot be built: " <> reason
  }
}
