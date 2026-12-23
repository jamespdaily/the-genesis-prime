//// How the server's answer to an item's use stands to what the client's rows allow: the first
//// refusal the rows name agrees, a cast agrees when no refusal is certain, and each other answer
//// is a stated class of gap or a difference. Every row read is the client's, by the item's id
//// (`gleam run -m tools/table_rows -- Item2 <ids>`).

import bots/item_sweep/agree.{Agrees, Differs, Gap}
import bots/item_sweep/answer.{type Answer, Gave, Kept, Removed, Used}
import bots/item_sweep/expect.{type Expected}
import bots/spell_sweep/answer as spell_answer
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/client_tables
import tools/owned_test
import unitest

const level = 50

fn all() -> List(Expected) {
  expect.of_tables(tables: client_tables.shared())
}

fn the_item(item item: Int) -> Expected {
  let assert Ok(row) = list.find(all(), fn(row) { row.item2_id == item })
    as "the list holds the item"
  row
}

fn refused(result result: Int) -> Answer {
  Used(cast: spell_answer.Refused(result:), item: Kept)
}

const cast =
  Used(
    cast: spell_answer.Cast(went_rows: Some(1), finished: True),
    item: Removed,
  )

fn agreement(item item: Int, answer answer: Answer) -> agree.Agreement {
  agree.agreement(row: the_item(item:), answer:, level:)
}

/// Item 12631's rows allow 17, 151 and 281 in that order; 4685's allow 151, 6003's 281 and 4268's
/// the quest's 28: the refusal that is the first of the rows' list agrees.
pub fn the_first_refusal_the_rows_name_agrees_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert agreement(item: 12_631, answer: refused(17)) == Agrees
    as "12631 refused 17"
  assert agreement(item: 4685, answer: refused(151)) == Agrees
    as "4685 refused 151"
  assert agreement(item: 6003, answer: refused(281)) == Agrees
    as "6003 refused 281"
  assert agreement(item: 4268, answer: refused(28)) == Agrees
    as "4268 refused 28"
}

/// A cast agrees where the rows hold no refusal and where they hold only a prerequisite, which
/// the bot may meet (4685's caster prerequisite). A cast where the rows hold a refusal that is
/// certain for the bot (4268's quest, which it does not hold) differs, as does an answer that
/// came not at all.
pub fn a_cast_agrees_unless_a_refusal_is_certain_and_no_answer_differs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert agreement(item: 446, answer: cast) == Agrees as "446 has no refusal"
  assert agreement(item: 4685, answer: cast) == Agrees
    as "a prerequisite the bot may meet"
  assert agreement(item: 4268, answer: cast) != Agrees
    as "a quest the bot does not hold refuses it"
  assert agreement(item: 4268, answer: cast)
    == Differs(why: "the client refuses 28 and the server answered cast")
    as "the difference names both"
  assert agreement(
      item: 446,
      answer: Used(cast: spell_answer.NoAnswer, item: Kept),
    )
    != Agrees
    as "no answer is not what the client's rows allow"
  assert agreement(
      item: 26_828,
      answer: Used(cast: spell_answer.NoAnswer, item: Kept),
    )
    == Gap(agree.ToolOutOfSlot)
    as "item 26828, a gathering tool with no equip slot, is used from a bag, which the server drops"
}

/// A 285 is the server's own not-built path. It is a gap of its own where the rows name no
/// refusal (item 92799) and a gap behind the first refusal the rows allow where they name one:
/// 17 (92777), 151 (93008) and 281 (50387). Where the rows hold a certain refusal it hides it,
/// and that differs (4268).
pub fn a_285_is_a_gap_class_by_the_refusal_the_rows_allow_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert agreement(item: 92_799, answer: refused(285)) == Gap(agree.NotBuilt)
    as "no refusal named"
  assert agreement(item: 92_777, answer: refused(285))
    == Gap(agree.NotBuiltBehind(first: 17))
    as "17 named"
  assert agreement(item: 93_008, answer: refused(285))
    == Gap(agree.NotBuiltBehind(first: 151))
    as "151 named"
  assert agreement(item: 50_387, answer: refused(285))
    == Gap(agree.NotBuiltBehind(first: 281))
    as "281 named"
  assert agreement(item: 4268, answer: refused(285)) != Gap(agree.NotBuilt)
    as "a certain refusal is not hidden by 285"
}

/// A refusal the rows do not name at all differs (446 refused 28).
pub fn a_later_refusal_of_the_rows_is_a_gap_and_one_the_rows_lack_differs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert agreement(item: 446, answer: refused(28))
    == Differs(
      why: "the server refused 28 and the client's rows name no such refusal",
    )
    as "446 holds no quest"
}

/// The server checks the spell's prerequisites before the quest, as the client does
/// (UseItem `0x1403998e0`, `CheckItemSpellCast` `0x14056a070`, then `StartItemUseCast`
/// `0x140398cc0`), so a 28 where the rows name 151 (6991) or 281 (12639) first is no longer
/// a gap the quest-first order explains: it differs. The caster prerequisite 390 of item 7227
/// asks only that the caster is out of combat, which the bot is, so its rows name 28 first and
/// the same 28 agrees.
pub fn a_28_where_the_rows_name_151_or_281_first_differs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert agreement(item: 6991, answer: refused(28))
    == Differs(why: "the server refused 28 and the client's rows put 151 first")
    as "6991"
  assert agreement(item: 12_639, answer: refused(28))
    == Differs(why: "the server refused 28 and the client's rows put 281 first")
    as "12639"
  assert agreement(item: 7227, answer: refused(28)) == Agrees
    as "7227's prerequisite 390 passes for a bot out of combat"
}

/// 105, 89 and 180 are the sweep's setup where the item's rows explain them: the spell's range
/// is under the character's distance (12402), its cast group names a group (12512), its effects
/// teach a schematic (18701). On an item whose rows do not, each differs.
pub fn a_105_89_or_180_is_a_setup_gap_only_where_the_rows_explain_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert agreement(item: 12_402, answer: refused(105)) == Gap(agree.OutOfRange)
    as "range"
  assert agreement(item: 12_512, answer: refused(89))
    == Gap(agree.OtherTargetGroup)
    as "group"
  assert agreement(item: 18_701, answer: refused(180))
    == Gap(agree.SchematicTaught)
    as "schematic"
  let far =
    list.find(all(), fn(row) {
      expect.casts(row:) && row.target_max_range >=. 12.0
    })
  let assert Ok(far) = far as "an item whose spell reaches 12 yards or more"
  assert agree.agreement(row: far, answer: refused(105), level:)
    != Gap(agree.OutOfRange)
    as "a spell that reaches the creature is not out of range"
  let assert Ok(ungrouped) =
    list.find(all(), fn(row) { expect.casts(row:) && row.cast_group_id == 0 })
    as "an item whose spell names no cast group"
  assert agree.agreement(row: ungrouped, answer: refused(89), level:)
    != Gap(agree.OtherTargetGroup)
    as "no group, no 89"
  assert agree.agreement(row: the_item(item: 446), answer: refused(180), level:)
    != Gap(agree.SchematicTaught)
    as "no schematic, no 180"
}

/// 167 is a Focus cost or a requirement the bot does not meet: item 12435's spell asks for a
/// resource, so 167 agrees with its rows; an item whose spell asks for none and is refused 167
/// differs.
pub fn a_resource_requirement_explains_167_and_without_one_it_differs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert the_item(item: 12_435).resource_gated
    as "Spell4 26636 holds casterInnateRequirement0 15"
  assert agreement(item: 12_435, answer: refused(167)) == Agrees
    as "the rows explain 167"
  assert agreement(item: 446, answer: refused(167)) != Agrees
    as "446's spell asks for no resource"
}

/// A "no target" answer hides what its spell does: a spell with a Proxy effect (type 26) a
/// buff, one with a GiveSchematic effect (type 38) a schematic, one with no effect row nothing
/// the sweep could see. Any other answer hides nothing.
pub fn a_no_target_answer_is_classed_by_the_effects_its_spell_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let none = Used(cast: spell_answer.NoTargetInReach, item: Removed)
  let find = fn(wanted: fn(Expected) -> Bool) {
    let assert Ok(row) =
      list.find(all(), fn(row) { expect.casts(row:) && wanted(row) })
      as "an item of the class"
    row
  }
  let proxy = find(fn(row) { list.contains(row.effect_types, 26) })
  assert agree.hidden(row: proxy, answer: none) == Some(agree.LostBuff)
    as "a proxy effect"
  let schematic =
    find(fn(row) {
      list.contains(row.effect_types, 38)
      && !list.contains(row.effect_types, 26)
    })
  assert agree.hidden(row: schematic, answer: none) == Some(agree.LostSchematic)
    as "a schematic effect"
  let bare = find(fn(row) { row.effect_types == [] })
  assert agree.hidden(row: bare, answer: none) == Some(agree.NoEffectRows)
    as "no effect row"
  assert agree.hidden(row: proxy, answer: cast) == None
    as "a cast hides nothing"
}

/// What a "no target" use gave is held to the rows of its spell: a Proxy row (type 26) must show
/// a child cast, a GiveSchematic row (type 38) a recipe, and a row with neither gave nothing. A
/// gave the rows do not hold differs, a Proxy row with no child cast differs, and item 74063's
/// row (Spell4 79959, one Proxy effect and no child cast on this server) is the one counted
/// exception; item 73584's row (Spell4 79520, a periodic Proxy) gave its child 79521 on the real
/// server, so a use of it with no child cast differs. An answer other than "no target" gave nothing to hold.
pub fn a_proxy_row_with_no_child_cast_and_a_schematic_row_naming_a_schematic_it_lacks_differ_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let none = Used(cast: spell_answer.NoTargetInReach, item: Removed)
  let judged = fn(item: Int, buffs: List(Int), schematics: List(Int)) {
    agree.gave_agreement(
      row: the_item(item:),
      answer: none,
      gave: Gave(buffs:, schematics:),
    )
  }
  let differs = fn(judged: agree.Agreement, words: List(String)) {
    let assert Differs(why:) = judged as "the gave differs from the rows"
    list.all(words, fn(word) { string.contains(why, word) })
  }
  assert the_item(item: 12_912).effect_types |> list.contains(26)
    as "item 12912's spell holds a Proxy effect"
  assert judged(12_912, [79_960], []) == Agrees
    as "a Proxy row with a child cast"
  assert differs(judged(12_912, [], []), ["Proxy", "no child cast"])
    as "a Proxy row with no child cast differs"
  assert differs(judged(12_912, [], [4417]), ["Proxy"])
    as "a Proxy row that taught a recipe and cast no child differs"
  let schematic = the_item(item: 13_025)
  assert list.contains(schematic.effect_types, 38)
    && !list.contains(schematic.effect_types, 26)
    as "item 13025's spell holds a GiveSchematic effect and no Proxy"
  assert judged(13_025, [], [4417]) == Agrees as "a schematic row with a recipe"
  assert differs(judged(13_025, [], []), ["GiveSchematic", "no recipe"])
    as "a schematic row that taught nothing differs"
  assert differs(judged(13_025, [79_960], [4417]), ["buff", "no Proxy"])
    as "a schematic row that also gave a buff its rows do not hold differs"
  assert the_item(item: 665).effect_types == []
    as "item 665's spell holds no effect row"
  assert judged(665, [], []) == Agrees
    as "no effect row and nothing given agrees"
  assert differs(judged(665, [79_960], []), ["buff", "no Proxy"])
    as "a buff where the rows hold no Proxy effect differs"
  assert differs(judged(665, [], [4417]), ["recipe", "no GiveSchematic"])
    as "a recipe where the rows hold no GiveSchematic effect differs"
  assert judged(74_063, [], []) == Gap(agree.NoChildCast)
    as "item 74063 is a Proxy row with no child cast, counted"
  assert differs(judged(73_584, [], []), ["Proxy", "no child cast"])
    as "item 73584's periodic child 79521 starts on the server, so none read is no exception"
  assert judged(73_584, [79_521], []) == Agrees
    as "item 73584 with its periodic child cast"
  assert agree.gap_count(gap: agree.NoChildCast) == 1 as "one exception counted"
  assert the_item(item: 61_514).proxy_gate_types == Some([115, 115])
    as "item 61514's Proxy rows (Spell4 83602) each sit behind a type 115 prerequisite (rows 39856, 39857)"
  assert the_item(item: 85_663).proxy_gate_types
    == Some([71, 71, 71, 71, 71, 71, 71, 71])
    as "item 85663's Proxy rows (Spell4 83563) each sit behind a type 71 prerequisite (rows 39896 to 39903)"
  assert the_item(item: 73_584).proxy_gate_types == None
    as "item 73584's Proxy row sits behind no apply prerequisite"
  assert judged(61_514, [], []) == Gap(agree.NoChildCastBehindUnreadGate)
    as "item 61514's Proxy rows sit behind a type the server reads for no character, counted"
  assert judged(85_663, [], []) == Gap(agree.NoChildCastBehindGate)
    as "item 85663's Proxy rows sit behind a type 71 gate, counted as an open question"
  assert agree.gap_count(gap: agree.NoChildCastBehindUnreadGate) == 6
    as "six items behind a type 115 gate counted"
  assert agree.gap_count(gap: agree.NoChildCastBehindGate) == 5
    as "five items behind a type 71 gate counted"
  assert agree.gave_agreement(
      row: the_item(item: 12_912),
      answer: cast,
      gave: Gave(buffs: [], schematics: []),
    )
    == Agrees
    as "an answer other than no target gave nothing to hold"
}
