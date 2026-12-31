//// The sign each 32-bit table column is read with. The client's loader copies
//// a type-3 field as its 4 bytes and gives it no sign (`0x1407c15c0`); each
//// reader of the client decides. The generator reads a type-3 column as a
//// signed number unless `all` lists it as `Unsigned`, and the generator's
//// check refuses a loaded table's type-3 column that holds a value with bit 31
//// set and is not listed, because only then does the sign change a value.

import genesis_prime/data/table/loader/tbl_file
import gleam/list
import gleam/result

/// How a listed column is read.
pub type Sign {
  /// The client's reader compares or uses the column as an unsigned number.
  Unsigned
  /// The client's reader uses the column as a signed number.
  Signed
  /// The client's readers are not read, or are read and give the same result
  /// under the signed reading, as the evidence shows, so the column keeps the
  /// signed reading, and the entry's evidence says why that is safe for the
  /// rows the server's rules read.
  Unread
}

/// A 32-bit column with the sign its client reader uses: the client's table
/// and column names as the table file holds them, and the evidence, which
/// names the client's reader by address for `Signed` and `Unsigned`.
pub type ColumnSign {
  ColumnSign(table: String, column: String, sign: Sign, evidence: String)
}

/// A loaded table's 32-bit column that holds a value with bit 31 set and has
/// no entry in the list: the client's table and column names.
pub type Unlisted {
  Unlisted(table: String, column: String)
}

/// The columns whose client readers are known, and the loaded columns that
/// hold a value with bit 31 set (measured with `gleam run -m
/// tools/table_rows -- <Table>` on each loaded table).
pub fn all() -> List(ColumnSign) {
  [
    ColumnSign(
      table: "ClientSideInteraction",
      column: "threshold",
      sign: Unread,
      evidence: "no server rule reads the column: the server loads the table for interactionType alone (genesis_prime/shared/player/zone_exit)",
    ),
    ColumnSign(
      table: "ClientSideInteraction",
      column: "duration",
      sign: Unread,
      evidence: "no server rule reads the column: the server loads the table for interactionType alone (genesis_prime/shared/player/zone_exit)",
    ),
    ColumnSign(
      table: "CharacterCustomizationSelection",
      column: "characterCustomizationLabelId",
      sign: Unsigned,
      evidence: "0x1400200e0 compares the label as unsigned",
    ),
    ColumnSign(
      table: "CharacterCustomizationSelection",
      column: "value",
      sign: Unsigned,
      evidence: "0x1400200e0 compares the value as unsigned",
    ),
    ColumnSign(
      table: "Challenge",
      column: "completionCount",
      sign: Signed,
      evidence: "GetCompletionTotal 0x140685740 returns the column and UI/Challenges/ChallengeLog.lua IsStartable 1607-1609 compares it to -1 for unlimited; 638 rows hold -1",
    ),
    ColumnSign(
      table: "LevelUpUnlock",
      column: "level",
      sign: Unsigned,
      evidence: "0x1404b0e70 compares the level as unsigned, so -1 is above every level",
    ),
    ColumnSign(
      table: "XpPerLevel",
      column: "minXpForLevel",
      sign: Signed,
      evidence: "0x140029820 compares the experience with the column as signed: cmp ebp, dword ptr [rbx+0x4] then jl, jg",
    ),
    ColumnSign(
      table: "LevelDifferentialAttribute",
      column: "levelDifferentialValue",
      sign: Signed,
      evidence: "0x1404cd1b0 clamps the level difference to the table's smallest and largest value and compares each row's value (the int at +0x20 of a node) with it as a signed int; the rows hold -4 to 4",
    ),
    ColumnSign(
      table: "WorldZone",
      column: "worldLocation2IdExit",
      sign: Unread,
      evidence: "the server reads only ID and parentZoneId of WorldZone (genesis_prime/shared/player/top_zone); two rows hold 0x86000000 here, which no rule of the server reads",
    ),
    ColumnSign(
      table: "GameFormula",
      column: "dataint0",
      sign: Unread,
      evidence: "each GameFormula row has its own reader; the one row a rule reads, 145, holds 50 (0x140029820); rows 780 and 857 hold -7 and -4",
    ),
    ColumnSign(
      table: "GameFormula",
      column: "dataint01",
      sign: Unread,
      evidence: "each GameFormula row has its own reader; no rule reads row 537, which holds -1800",
    ),
    ColumnSign(
      table: "GameFormula",
      column: "dataint02",
      sign: Unread,
      evidence: "each GameFormula row has its own reader; no rule reads row 1026, which holds -2",
    ),
    ColumnSign(
      table: "ResourceConversion",
      column: "targetCount",
      sign: Unread,
      evidence: "the one row with bit 31 set, 60 (0xffffffff), makes its own source and is refused whatever its count reads as (genesis_prime/character/item/conversion); the window's rows are those whose count is not 0, which either reading gives (Creature2.resourceConversionGroupId)",
    ),
    ColumnSign(
      table: "Creature2",
      column: "tradeSkillIdTrainer",
      sign: Signed,
      evidence: "0x14065efc0 (the client's list of a trainer's tradeskills) reads the column as a signed int: 0 gives nothing and -1 lists every tradeskill with neither the hobby nor the learned-at-once flag, and a positive value lists that one tradeskill (genesis_prime/character/tradeskill/tradeskill_trainer); the rows with bit 31 set hold -1",
    ),
    ColumnSign(
      table: "Creature2",
      column: "tradeSkillIdStation",
      sign: Unread,
      evidence: "the spawns read only a creature's level, faction, display group and the ids and multipliers of its Base Health (genesis_prime/shared/creature/spawn); no rule reads tradeSkillIdStation, which holds a value with bit 31 set in some rows",
    ),
    ColumnSign(
      table: "Creature2",
      column: "questAnimObjectiveIndex",
      sign: Unread,
      evidence: "the spawns read only a creature's level, faction, display group and the ids and multipliers of its Base Health (genesis_prime/shared/creature/spawn); no rule reads questAnimObjectiveIndex, which holds a value with bit 31 set in some rows",
    ),
    ColumnSign(
      table: "HousingDecorInfo",
      column: "prerequisiteIdUnlock",
      sign: Unread,
      evidence: "0x1406ad5f0 only tests the column against 0 and hands it to the prerequisite check; a row holding -1 names no Prerequisite under either reading, so genesis_prime/character/residence/decor refuses its decor",
    ),
    ColumnSign(
      table: "HousingDecorInfo",
      column: "creature2IdActiveProp",
      sign: Unread,
      evidence: "no rule of the server reads creature2IdActiveProp: no unit is made for a decor's prop; some rows hold a value with bit 31 set",
    ),
    ColumnSign(
      table: "HousingDecorInfo",
      column: "spell4IdInteriorBuff",
      sign: Unread,
      evidence: "no rule of the server reads spell4IdInteriorBuff: no decor gives a buff; some rows hold a value with bit 31 set",
    ),
    ColumnSign(
      table: "Creature2",
      column: "activationFlags",
      sign: Unread,
      evidence: "the spawns read only a creature's level, faction, display group and the ids and multipliers of its Base Health (genesis_prime/shared/creature/spawn); no rule reads activationFlags, which holds a value with bit 31 set in some rows",
    ),
    ColumnSign(
      table: "Creature2Difficulty",
      column: "rankValue",
      sign: Unread,
      evidence: "the spawns read only a creature's level, faction, display group and the ids and multipliers of its Base Health (genesis_prime/shared/creature/spawn); no rule reads rankValue, which holds a value with bit 31 set in some rows",
    ),
    ColumnSign(
      table: "Item2",
      column: "powerLevel",
      sign: Unread,
      evidence: "the server reads the power level of the 44 Novice items only (genesis_prime/shared/item/item_property, genesis_prime/shared/item/worn_visual), all 2 (Item2.novice_set); one Item2 row holds -1, which no rule reads",
    ),
    ColumnSign(
      table: "ItemDisplay",
      column: "componentRegionFlags",
      sign: Unread,
      evidence: "the server reads only the ID of ItemDisplay, to check that a worn item's display has a row (genesis_prime/shared/item/worn_visual); no rule reads componentRegionFlags, which holds a value with bit 31 set in some rows",
    ),
    ColumnSign(
      table: "Item2",
      column: "maxCharges",
      sign: Unread,
      evidence: "no rule reads maxCharges, which holds -1 in one row",
    ),
    ColumnSign(
      table: "Item2",
      column: "questObjectiveActivationRequired",
      sign: Unread,
      evidence: "no rule reads questObjectiveActivationRequired, which holds -1 in 316 rows",
    ),
    ColumnSign(
      table: "Prerequisite",
      column: "objectId1",
      sign: Unread,
      evidence: "no rule reads objectId1 (genesis_prime/shared/quest/prerequisite keeps no objectId, genesis_prime/shared/creature/creature_attack reads objectId0 only); one row holds -1",
    ),
    ColumnSign(
      table: "Prerequisite",
      column: "value0",
      sign: Unread,
      evidence: "genesis_prime/shared/quest/prerequisite reads a value only for type 15, compared for equality with a Spell4 id as 0x1404a4ec0 does (cmp eax, ebp), which the sign does not change; 81 rows hold -1, -2000, -30000 or -32000",
    ),
    ColumnSign(
      table: "Prerequisite",
      column: "value1",
      sign: Unread,
      evidence: "genesis_prime/shared/quest/prerequisite reads a value only for type 15, compared for equality with a Spell4 id as 0x1404a4ec0 does (cmp eax, ebp), which the sign does not change; 87 rows hold -1 or -32000",
    ),
    ColumnSign(
      table: "Prerequisite",
      column: "value2",
      sign: Unread,
      evidence: "genesis_prime/shared/quest/prerequisite reads a value only for type 15, compared for equality with a Spell4 id as 0x1404a4ec0 does (cmp eax, ebp), which the sign does not change; 63 rows hold -1",
    ),
    ColumnSign(
      table: "Quest2",
      column: "subMissionPathType",
      sign: Unsigned,
      evidence: "0x14055283d (CanAcceptQuest check 13) compares the path type with 4 as unsigned: cmp ecx, 4 then jnc passes, so -1 (5071 rows) passes",
    ),
    ColumnSign(
      table: "PeriodicQuestGroup",
      column: "periodicQuestsOffered",
      sign: Unsigned,
      evidence: "0x14048ae40 takes 0xffffffff as all the group's quests; 4294967295 in the rows that offer all",
    ),
    ColumnSign(
      table: "PeriodicQuestSet",
      column: "periodicGroupsOffered",
      sign: Unsigned,
      evidence: "0x14048a9e0 compares the node's count with its number of children as unsigned ((uint) casts) and takes every child when the count is the larger; 0xffffffff is all, as in the group's column",
    ),
    ColumnSign(
      table: "PeriodicQuestSetCategory",
      column: "periodicSetsOffered",
      sign: Unsigned,
      evidence: "0x14048a580 compares the node's count with its number of children as unsigned ((uint) casts) and takes every child when the count is the larger; 0xffffffff is all, as in the group's column",
    ),
    ColumnSign(
      table: "PeriodicQuestGroup",
      column: "maxPeriodicQuestsAllowed",
      sign: Unsigned,
      evidence: "0x140552e30 compares the held count with the column as unsigned (zero-extended to 64 bits against the count), and 0x1405a7c90 names group 1's 0xffffffff as all on offer, so 0xffffffff is no limit",
    ),
    ColumnSign(
      table: "Quest2",
      column: "virtualItemPushedObjectiveFlagsEnum00",
      sign: Unread,
      evidence: "the server reads only objective0 to objective05 and questRepeatPeriodEnum of Quest2 (genesis_prime/character/quest/quest_log); no rule reads virtualItemPushedObjectiveFlagsEnum00, which holds -1 in most rows and a mask with the top bit set in some others",
    ),
    ColumnSign(
      table: "Quest2",
      column: "virtualItemPushedObjectiveFlagsEnum01",
      sign: Unread,
      evidence: "the server reads only objective0 to objective05 and questRepeatPeriodEnum of Quest2 (genesis_prime/character/quest/quest_log); no rule reads virtualItemPushedObjectiveFlagsEnum01, which holds -1 in most rows and a mask with the top bit set in some others",
    ),
    ColumnSign(
      table: "Quest2",
      column: "virtualItemPushedObjectiveFlagsEnum02",
      sign: Unread,
      evidence: "the server reads only objective0 to objective05 and questRepeatPeriodEnum of Quest2 (genesis_prime/character/quest/quest_log); no rule reads virtualItemPushedObjectiveFlagsEnum02, which holds -1 in most rows and a mask with the top bit set in some others",
    ),
    ColumnSign(
      table: "Quest2",
      column: "virtualItemPushedObjectiveFlagsEnum03",
      sign: Unread,
      evidence: "the server reads only objective0 to objective05 and questRepeatPeriodEnum of Quest2 (genesis_prime/character/quest/quest_log); no rule reads virtualItemPushedObjectiveFlagsEnum03, which holds -1 in most rows and a mask with the top bit set in some others",
    ),
    ColumnSign(
      table: "Spell4",
      column: "spellDuration",
      sign: Unread,
      evidence: "the server reads spellDuration only for a castMethod 10 spell, as an aura's length when above 0 (genesis_prime/shared/spell/spell_plan, aura_of); the client's reader 0x1407180c0 adds it to the cast's start as an unsigned number, so -1 (858 rows) is a buff that never runs out, which the signed reading above 0 also takes as no end",
    ),
    ColumnSign(
      table: "Spell4",
      column: "channelMaxTime",
      sign: Unread,
      evidence: "no rule of the server reads channelMaxTime (genesis_prime/shared/spell/spell_plan reads castTime, spellCoolDown, the global cooldown and cost columns, genesis_prime/shared/item/loadout spell4BaseIdBaseSpell); it holds -1 in 6 rows",
    ),
    ColumnSign(
      table: "Spell4",
      column: "propertyFlags",
      sign: Unread,
      evidence: "genesis_prime/shared/spell/spell_plan tests bits 0x1, 0x10 and 0x40 of propertyFlags with a bitwise and, which gives the same answer for the signed and the unsigned reading of the 32 bits; 6 rows hold a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits00",
      sign: Unread,
      evidence: "the server reads dataBits00 of the Proxy effects only (genesis_prime/shared/spell/spell_plan), a Spell4 id that the load looks up, so a Proxy row with bit 31 set would fail the load and none does; a row of another effect type holds a value with bit 31 set, which no rule reads",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits01",
      sign: Unread,
      evidence: "no rule of the server reads dataBits01 of Spell4Effects (genesis_prime/shared/spell/spell_plan reads spellId, effectType, targetFlags, delayTime, tickTime, durationTime, phaseFlags, dataBits00, the apply prerequisites, dataBits02 of a VitalModifier and dataBits06 of a Proxy); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits02",
      sign: Unread,
      evidence: "the server reads dataBits02 only of the VitalModifier rows of the level-1 trees (genesis_prime/shared/spell/spell_plan), the amount, which is 1 to 200 in each (Spell4Effects.effectType.1); 139 VitalModifier rows elsewhere hold a negative amount such as -100, which the signed reading keeps a loss, as the tooltips' data02rawInt reads it, and rows of other effect types hold values with bit 31 set that no rule reads",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits03",
      sign: Unread,
      evidence: "no rule of the server reads dataBits03 of Spell4Effects (genesis_prime/shared/spell/spell_plan reads spellId, effectType, targetFlags, delayTime, tickTime, durationTime, phaseFlags, dataBits00, the apply prerequisites, dataBits02 of a VitalModifier and dataBits06 of a Proxy); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits04",
      sign: Unread,
      evidence: "no rule of the server reads dataBits04 of Spell4Effects (genesis_prime/shared/spell/spell_plan reads spellId, effectType, targetFlags, delayTime, tickTime, durationTime, phaseFlags, dataBits00, the apply prerequisites, dataBits02 of a VitalModifier and dataBits06 of a Proxy); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits05",
      sign: Unread,
      evidence: "no rule of the server reads dataBits05 of Spell4Effects (genesis_prime/shared/spell/spell_plan reads spellId, effectType, targetFlags, delayTime, tickTime, durationTime, phaseFlags, dataBits00, the apply prerequisites, dataBits02 of a VitalModifier and dataBits06 of a Proxy); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits06",
      sign: Unread,
      evidence: "the server reads dataBits06 only of the Proxy rows (genesis_prime/shared/spell/spell_plan), a Prerequisite id: of the 16,929 Proxy rows none holds a value with bit 31 set, and each of the 470 that are not 0 is a Prerequisite row's id (Spell4Effects.effectType.26.dataBits06); rows of other effect types hold values with bit 31 set that no rule reads",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits07",
      sign: Unread,
      evidence: "no rule of the server reads dataBits07 of Spell4Effects (genesis_prime/shared/spell/spell_plan reads spellId, effectType, targetFlags, delayTime, tickTime, durationTime, phaseFlags, dataBits00, the apply prerequisites, dataBits02 of a VitalModifier and dataBits06 of a Proxy); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "dataBits08",
      sign: Unread,
      evidence: "no rule of the server reads dataBits08 of Spell4Effects (genesis_prime/shared/spell/spell_plan reads spellId, effectType, targetFlags, delayTime, tickTime, durationTime, phaseFlags, dataBits00, the apply prerequisites, dataBits02 of a VitalModifier and dataBits06 of a Proxy); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "Spell4Effects",
      column: "phaseFlags",
      sign: Unread,
      evidence: "genesis_prime/shared/spell/spell_plan tests phaseFlags bit n of a phase with a bitwise and, which gives the same answer for the signed and the unsigned reading of the 32 bits (-1 and 0xffffffff both fire in every phase)",
    ),
    ColumnSign(
      table: "TelegraphDamage",
      column: "telegraphTimeEndMs",
      sign: Unread,
      evidence: "no rule of the server reads telegraphTimeEndMs of TelegraphDamage (genesis_prime/shared/spell/spell_area reads damageShapeEnum, param00 to param05, the position offsets, rotationDegrees, telegraphDamageFlags by bit and targetTypeFlags); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "TelegraphDamage",
      column: "phaseFlags",
      sign: Unread,
      evidence: "no rule of the server reads phaseFlags of TelegraphDamage (genesis_prime/shared/spell/spell_area reads damageShapeEnum, param00 to param05, the position offsets, rotationDegrees, telegraphDamageFlags by bit and targetTypeFlags); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "TelegraphDamage",
      column: "spellThresholdRestrictionFlags",
      sign: Unread,
      evidence: "no rule of the server reads spellThresholdRestrictionFlags of TelegraphDamage (genesis_prime/shared/spell/spell_area reads damageShapeEnum, param00 to param05, the position offsets, rotationDegrees, telegraphDamageFlags by bit and targetTypeFlags); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "TelegraphDamage",
      column: "opacityModifier",
      sign: Unread,
      evidence: "no rule of the server reads opacityModifier of TelegraphDamage (genesis_prime/shared/spell/spell_area reads damageShapeEnum, param00 to param05, the position offsets, rotationDegrees, telegraphDamageFlags by bit and targetTypeFlags); a row holds a value with bit 31 set",
    ),
    ColumnSign(
      table: "WorldLocation2",
      column: "phases",
      sign: Unread,
      evidence: "no rule reads phases, which holds -1 in 27,763 rows; the loader copies the 4 bytes (0x1407c15c0)",
    ),
    ColumnSign(
      table: "PublicEventObjective",
      column: "count",
      sign: Signed,
      evidence: "0x14068ef30 (Lua GetRequiredCount) pushes the required count, the row's own through 0x1405f7a10, as a signed int in its ordinary path; 8 rows of types 0 and 17 hold -1",
    ),
    ColumnSign(
      table: "PublicEventObjective",
      column: "failureTimeMs",
      sign: Signed,
      evidence: "0x14068e020 (Lua GetTotalTime) pushes the column, got by 0x1405f6c80, as a signed int; only the type 13 path of 0x14068ef30 reads it unsigned, and the 2 rows that hold -1 are of types 5 and 6",
    ),
  ]
}

fn find(
  signs signs: List(ColumnSign),
  table table: String,
  column column: String,
) -> Result(ColumnSign, Nil) {
  list.find(signs, fn(listed) {
    listed.table == table && listed.column == column
  })
}

/// Whether the column is listed `Unsigned`. A column listed any other way, or
/// not listed, is read as a signed number.
pub fn is_unsigned(
  signs signs: List(ColumnSign),
  table table: String,
  column column: String,
) -> Bool {
  case find(signs:, table:, column:) {
    Ok(ColumnSign(sign: Unsigned, ..)) -> True
    Ok(ColumnSign(sign: Signed, ..)) | Ok(ColumnSign(sign: Unread, ..)) -> False
    Error(Nil) -> False
  }
}

/// The 32-bit columns of the table file that hold a value with bit 31 set and
/// are not listed, in the file's column order. A column whose every value has
/// bit 31 clear reads the same signed or unsigned, so it needs no entry. The
/// file's records are read in one pass, only the bytes that hold bit 31 of a
/// column not yet found to hold one, and the pass stops when every unlisted
/// column has. An error when the file is not a table file, has no 32-bit
/// integer `id` as its first column, or has a record size the placement rule
/// does not give.
pub fn unlisted(
  signs signs: List(ColumnSign),
  bytes bytes: BitArray,
) -> Result(List(Unlisted), Nil) {
  use tbl_file.Records(description:, bytes: records) <- result.try(
    tbl_file.records(bytes) |> result.replace_error(Nil),
  )
  use fields <- result.map(
    tbl_file.fields(description) |> result.replace_error(Nil),
  )
  let table = description.table
  let candidates =
    list.filter(fields, fn(field) {
      field.column.column_type == tbl_file.Integer32
      && result.is_error(find(signs:, table:, column: field.column.name))
    })
  let held =
    holding_top_bit(
      records:,
      record_size: description.record_size,
      pending: list.map(candidates, fn(field) { field.offset }),
      held: [],
    )
  list.filter(candidates, fn(field) { list.contains(held, field.offset) })
  |> list.map(fn(field) { Unlisted(table:, column: field.column.name) })
}

/// The offsets, among the pending ones, of the 32-bit fields that hold bit 31
/// in some record, walking the records one after another.
fn holding_top_bit(
  records records: BitArray,
  record_size record_size: Int,
  pending pending: List(Int),
  held held: List(Int),
) -> List(Int) {
  case pending, records {
    [], _ -> held
    _, <<record:bytes-size(record_size), rest:bits>> if record_size > 0 -> {
      let #(found, still_pending) =
        list.partition(pending, holds_top_bit(record, _))
      holding_top_bit(
        records: rest,
        record_size:,
        pending: still_pending,
        held: list.append(found, held),
      )
    }
    _, _ -> held
  }
}

/// Whether the 32-bit field at the offset has bit 31 set: the first bit of the
/// field's last byte, which is its highest as the bytes are little-endian.
fn holds_top_bit(record: BitArray, offset: Int) -> Bool {
  let last_byte = offset + 3
  case record {
    <<_:bytes-size(last_byte), top:size(1), _:bits>> -> top == 1
    _ ->
      panic as "a placed 32-bit field ends inside its record, because the record size is the placed fields' end rounded up (tbl_file.layout), and a record is read whole"
  }
}

/// The sentence the check prints for a column it refuses.
pub fn describe(unlisted: Unlisted) -> String {
  unlisted.table
  <> "."
  <> unlisted.column
  <> " holds a value with bit 31 set and has no entry in the sign list: add one"
  <> " with the client reader that reads it, or Unread with why a signed"
  <> " reading is safe"
}
