//// What each engine declares: its name, the area that builds it, where the
//// client's data names the types it handles, how the types it handles are told,
//// and the types the client's code was read for that it does not handle. The
//// coverage measure reads these declarations.
////
//// A rule that decodes its type once for its dispatch (genesis_prime/shared/spell/effect_kind,
//// genesis_prime/shared/quest/prerequisite) hands the measure that decode: a type is
//// handled when the decode does not give its unread case, so a rule and the
//// measure cannot disagree. An engine with no such decode lists the ids its rules
//// name.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/map/public_event
import genesis_prime/platform/client_connection
import genesis_prime/platform/login/auth_connection
import genesis_prime/shared/quest/prerequisite as game_prerequisite
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spend
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import tools/coverage/effect_row
import tools/coverage/sent_message
import tools/coverage/starting_ability
import tools/coverage/type_count
import tools/message_generator
import tools/message_schema

/// Where the types an engine must handle are found in the client.
pub type Source {
  /// The columns of a client table that hold the engine's type. `values`
  /// gives each of the columns' values for every row.
  TableColumns(
    table: String,
    columns: List(String),
    evidence: String,
    values: fn(store.Tables) -> List(Int),
    zero: type_count.ZeroMeans,
  )
  /// The message ids a client sends, one entry for each use of an id.
  Cases(evidence: String, ids: List(Int))
  /// A set of ids the fact file does not record; `needed` says what must be
  /// recorded.
  CasesNotRecorded(evidence: String, needed: String)
}

/// How an engine tells the types it handles.
pub type Handling {
  /// The ids its rules name. Every one must be a type some row uses.
  Listed(ids: List(Int))
  /// The rule's own decode: `is_read` says whether the rule handles a type.
  Decoded(is_read: fn(Int) -> Bool)
}

/// A type the client's code was read for, with what the engine lacks to handle it: in
/// `missing` the engine does not handle the type; in `partial` it handles the type but
/// not every row of it or every part of a row.
pub type Missing {
  Missing(
    type_number: Int,
    /// What the engine lacks to handle it, in plain words.
    reason: String,
    /// The fact file's key of the client's reading of the type.
    fact_key: String,
  )
}

/// The rows of an engine's table that the client never reaches, found from the tables. They
/// leave the counted rows and are named in one line of the checklist.
pub type Unreachable {
  Unreachable(
    /// Why the client never reaches them, in plain words.
    reason: String,
    /// The fact file's key of the client's reading.
    fact_key: String,
    /// How many of the rows each type holds, by ascending type.
    by_type: List(#(Int, Int)),
    /// The ids of the rows' owners (for a quest's rewards, the quest ids), ascending.
    owner_ids: List(Int),
    /// What the owner ids are, plural, for the checklist's line (for a quest's rewards,
    /// "quest ids").
    owner_noun: String,
  )
}

/// One engine's declaration.
pub type EngineDeclaration {
  EngineDeclaration(
    /// What the engine owns, as a heading.
    name: String,
    source: Source,
    handled: Handling,
    /// The types handled with a stated reason. A type is never both partial and missing,
    /// and each is one the engine handles. A handled type with rows no rule reads and no
    /// entry here stops the measure.
    partial: List(Missing),
    /// How many rows of each type no rule of the engine reads, from the tables: those rows
    /// are counted as not handled. `no_unread_rows` for an engine whose types leave no row
    /// out whole.
    unread_rows: fn(store.Tables) -> Dict(Int, Int),
    /// The rows of the engine's table the client never reaches, which the counted rows leave
    /// out; `no_unreachable_rows` for an engine whose every row is reached.
    unreachable_rows: fn(store.Tables) -> Option(Unreachable),
    /// The same for the starting abilities' rows, which the starting abilities' column
    /// counts as not handled.
    unread_starting_rows: fn(store.Tables) ->
      Result(Dict(Int, Int), List(starting_ability.MissingRow)),
    /// The types read from the client and not handled. A type is never both.
    missing: List(Missing),
    /// The type values the level-1 abilities' trees use, when the engine's
    /// types are those of spells, or the rows the trees name that the tables lack.
    starting_abilities: Option(
      fn(store.Tables) -> Result(List(Int), List(starting_ability.MissingRow)),
    ),
  )
}

/// No row of a type is left out whole.
fn no_unread_rows(_tables: store.Tables) -> Dict(Int, Int) {
  dict.new()
}

/// Every row of the engine's table is one the client reaches.
fn no_unreachable_rows(_tables: store.Tables) -> Option(Unreachable) {
  None
}

/// No row of the starting abilities is left out of a handled type.
fn no_unread_starting_rows(
  _tables: store.Tables,
) -> Result(Dict(Int, Int), List(starting_ability.MissingRow)) {
  Ok(dict.new())
}

/// Whether the engine handles the type.
pub fn handles(
  engine engine: EngineDeclaration,
  type_number type_number: Int,
) -> Bool {
  case engine.handled {
    Listed(ids:) -> list.contains(ids, type_number)
    Decoded(is_read:) -> is_read(type_number)
  }
}

/// The prerequisite engine. A Prerequisite row holds up to three conditions,
/// each with its type in `prerequisiteTypeId0` to `2`, so every non-zero value
/// of the three columns is one use of a type. The column names are the client's
/// (`game_table.schema`); each names a PrerequisiteType row, and the client's
/// handler of type 71 is fact 0x1404a4e48. No fact records the code that reads
/// the three columns. A type is handled when the prerequisite rule's decode reads
/// it (genesis_prime/shared/quest/prerequisite `is_read`).
fn prerequisites() -> EngineDeclaration {
  EngineDeclaration(
    name: "Prerequisites",
    source: TableColumns(
      table: "Prerequisite",
      columns: [
        "prerequisiteTypeId0",
        "prerequisiteTypeId1",
        "prerequisiteTypeId2",
      ],
      evidence: "the client's column names in Prerequisite.tbl (game_table.schema); each value names a PrerequisiteType row, and fact 0x1404a4e48 is the client's handler of type 71",
      values: fn(tables) {
        list.flat_map(prerequisite.all(tables), fn(row) {
          [
            row.prerequisite_type_id0,
            row.prerequisite_type_id1,
            row.prerequisite_type_id2,
          ]
        })
      },
      zero: type_count.EmptySlot,
    ),
    handled: Decoded(is_read: game_prerequisite.is_read),
    partial: [],
    unread_rows: no_unread_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: [],
    starting_abilities: Some(starting_ability.prerequisite_types),
  )
}

/// The quest objective engine: the `type` column of QuestObjective, the
/// client's own column name (`game_table.schema`). No fact records the code that
/// reads the column.
fn quest_objectives() -> EngineDeclaration {
  EngineDeclaration(
    name: "Quest objectives",
    source: TableColumns(
      table: "QuestObjective",
      columns: ["type"],
      evidence: "the client's column name in QuestObjective.tbl (game_table.schema)",
      values: fn(tables) {
        list.map(quest_objective.all(tables), fn(row) { row.type_ })
      },
      zero: type_count.EmptySlot,
    ),
    // The handled types are genesis_prime/data/kind/objective_kind `is_counted`, the types a
    // rule advances; the comment below names each rule.
    // Talk (type 3) and use (type 12) objectives count a talk to a creature or a use of
    // one, and kill objectives count a kill: type 2 by the creature, types 8 and 16 by a
    // TargetGroup, and type 46 by the unit's rank when it is Hostile to the player
    // (genesis_prime/character/quest/objective). Type 15 needs a unit's cluster the server
    // does not hold, so no kill advances it. Collect
    // (types 4, 33 and 38) objectives take the held count and visit (type 17) objectives the
    // player's zone chain, both after every change of either. A use of a creature whose
    // row names the objective counts a scripted objective (type 5) or a collectible
    // (type 32), which the partial list states the reasons of. Checklist objectives (types
    // 14 and 18 by a TargetGroup, types 27 and 28 by a PathSoldierActivate row) count a talk to or
    // an activate of a target as the target's bit of the objective's 32-bit mask, and the
    // objective is done at its count of bits
    // (genesis_prime/character/quest/objective; the index of each target is
    // genesis_prime/data/world/checklist_index). A finish (type 24) objective takes the
    // completion of the quest its data names, now or earlier in its repeat period. A cast
    // of the spell of a type 11 objective completes it (objective_test
    // a_cast_of_the_objective_spell_completes_it_test), which the partial list states the
    // reasons of; a cast of the spell of a type 35 or 36 objective counts the same way. A
    // use or a kill of a unit of the TargetGroup of a type 10 objective sets
    // the unit's bit like a checklist's, and type 13 is not counted. A use of a unit of the
    // TargetGroup of a type 23 objective counts one for each unit, once (the once is the
    // server's choice),
    // and a departures choice objective counts only its own terminal
    // (genesis_prime/character/quest/objective). A learn tradeskills (type 37) objective
    // takes the number of tradeskills the character holds, the server's choice.
    handled: Decoded(is_read: objective_kind.is_counted),
    partial: [
      Missing(
        type_number: 10,
        reason: "the client does not name the world event that counts a unit of a type 10 objective, so a use or a kill of a unit of the TargetGroup its data names sets the unit's bit as a guess (10 rows); of the 37 rows with data 0, the two whose reward pane lists a Flank Point (14042, 14573) count a unit that stands at a place; the other 35, which name no unit, and the 5 rows whose data names no TargetGroup row count nothing, since only the server sets their progress: 6 of them, hidden and with no marker, no reward pane and no creature link (7805, 10516, 13432, 14169, 14170, 14311), are completed by the server once their quest's other required objectives are done, which is a server choice; "
          <> objective.short_group_gap(),
        fact_key: "QuestObjective.type.10",
      ),
      Missing(
        type_number: 11,
        reason: "a cast of the objective's spell completes it, but the client never ties the spell to the objective's data, so that link is a guess until a retail recording of quest 3915, 4832 or 7618 shows it; 6 rows cannot finish, since the client refuses the press of a spell with no Spell4 row (data 0 in 7378, 8042, 9882, 16525 and 16577; Spell4 46171 in 15816); Spell4 43461 cannot be planned, so its press is refused, behind a target gate whose prerequisite condition of type 12 the server does not read; 11 rows (8389, 9399, 9401, 9768, 9770, 9771, 14966, 15332, 15363, 17880, 17933) have a cast condition the server cannot judge: a caster cast of prerequisite type 16 or 102, or a target cast of type 4, 71 or 102 that needs the struck creature's own facts",
        fact_key: "QuestObjective.type.11",
      ),
      Missing(
        type_number: 35,
        reason: "the client has no rule for a type 35 objective (use a spell until a kill), so a cast of the spell its data names counts one at the cast's go like a type 11 objective, which is a guess, as is the choice not to wait for a kill; the cast counts when aimed at a unit of the reward pane, at any unit when the pane is 0, and with no target for a spell aimed at the caster, all taken from type 11; rows 13649 and 13680 (Spell4 39797) are gate-blocked: the cast gate of that spell holds Prerequisite 31553 of type 84, a cast condition the server cannot judge",
        fact_key: "QuestObjective.type.35",
      ),
      Missing(
        type_number: 36,
        reason: "the client has no rule for a type 36 objective, so a cast of the spell its data names counts one at the cast's go like a type 11 objective, which is a guess, as is the choice not to wait for a hit; the cast counts when aimed at a unit of the reward pane (a type 11 TargetGroup counts the creatures of its sub-groups), at any unit when the pane is 0",
        fact_key: "QuestObjective.type.36",
      ),
      Missing(
        type_number: 22,
        reason: "an arrival at a marker completes a place objective of count 1; the 43 with no marker and the 2 with a count above 1 (14205, 14577) are not counted, which nothing completes",
        fact_key: "QuestObjective.type.22",
      ),
      Missing(
        type_number: 5,
        reason: "a use of a creature linked to the objective by its row (a finished activate cast, or a use with no activate spell) counts one, which is a guess; 250 of the 1556 rows have a linked creature, and the rest have no source; the 12 linked creatures whose Collect click sends 0x14f are not counted, and a linked creature with no stored spawn is not placed; a hidden row (flag 8) with data 0 that no creature links, 91 hidden data 0 rows less the 8 whose slot a creature links, is completed by the server once its quest's other required objectives are done, which is a server choice",
        fact_key: "QuestObjective.type.5",
      ),
      Missing(
        type_number: 32,
        reason: "a use of a creature linked to the objective by its row (a finished activate cast, or a use with no activate spell) counts one, which is a guess; 293 of the 709 rows have a linked creature, and the 416 others have no source: 15 of them, hidden and with no marker and no reward pane, are completed by the server once their quest's other required objectives are done, which is a server choice; the 12 linked creatures whose Collect click sends 0x14f are not counted, and a linked creature with no stored spawn is not placed",
        fact_key: "QuestObjective.type.32.sources",
      ),
      Missing(
        type_number: 38,
        reason: "the client does not say what raises a work-order objective, so the held count of its schematic's output item counts, which is a guess (Jabbithole's \"Creates\" item equals the table's output for each schematic a row names); 108 rows are named by a quest and count that way; 1440 rows with a TradeskillSchematic2 row are named by no quest slot, and the place link of the quest's text picks the row of a type 31 slot (see type 31), so the rows no pick reaches are held by no quest; 972 rows with no TradeskillSchematic2 row are named by no quest either and count nothing",
        fact_key: "QuestObjective.type.38",
      ),
      Missing(
        type_number: 31,
        reason: "the server gives the one slot of a Work Order quest a type 38 row and counts the row's schematic output item held, which is a guess; the row is the one whose Location link in its text is the quest's, of a schematic of the tier the quest's TradeSkillXp reward names whose name holds the quest title's kind word (Training, Prototype, Capstone, Complex, Datascape or Genetic), and the lowest row id among the matching rows is the pick, which is a guess; the slot is done at the count of the row's output item held, a guess the client does not state; type 31's data is not used, as the client reads no meaning in it; 238 of the 260 quests with a type 31 slot take a row and 22 have none the join derives (10245, 10255, 6292, 6293, 6294, 6216, 6217, 6218, 6383, 7236, 7237, 7238, 7270, 7292, 7293, 7294, 8426, 8427, 9224, 6252, 10081, 10082), so an accept of one is refused and logged",
        fact_key: "QuestObjective.type.31",
      ),
      Missing(
        type_number: 46,
        reason: "a unit counts when it is Hostile to the player and of the objective's rank or higher; the server reads hostility from the faction level and the standings the character holds, and does not compute the threat list branch of GetUnitDispositionTo (a unit that holds the player on its threat list is Hostile whatever its faction), so a Neutral unit of the rank that the player kills counts nothing; the only row is QuestObjective 18972 of quest 9940",
        fact_key: "QuestObjective.type.46",
      ),
      Missing(
        type_number: 8,
        reason: kill_set_gap,
        fact_key: "QuestObjective.type.8",
      ),
      Missing(
        type_number: 16,
        reason: kill_set_gap,
        fact_key: "QuestObjective.type.16",
      ),
    ],
    unread_rows: no_unread_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: [],
    starting_abilities: None,
  )
}

/// What types 8 and 16 lack where their TargetGroup reaches a group of type 9, which holds a
/// unit by the creature-set value of its 0x262 (`TargetGroup.type.9`). The client keeps no
/// table of sets, so the creature_set table is the server's own choice of a value for each
/// creature it names.
const kill_set_gap =
  "a kill counts for an objective whose TargetGroup reaches a group of type 9 only when the creature's creature_set row gives it a set value that group holds, and every set value is a server guess; an objective no creature of the table serves is not finished by a kill, and the creature set section of the measure names each, with the set values it waits on; a quest's talk objective, its checklist and a virtual-item objective whose group or reward pane is of type 9 count by the same rows, and any other non-kill objective whose reward pane reaches one is not served, and a unit a use, a standing, a departure or a public event's talk goal is built for carries no set value"

/// The quest reward engine: the `quest2RewardTypeId` column of Quest2Reward, the client's
/// own column name (`game_table.schema`). The client reads the type when it splits a quest's
/// rewards (`0x140551ac0`). A type is handled when `quest_reward_kind.is_read` says the turn-in
/// reads it. Only the rows the client reaches are counted: it attaches each row to the quest
/// object of its quest2Id and skips a row whose quest2Id has no Quest2 row with no error
/// (`0x1405a7c90.rewards`), so those rows are named in one line of the checklist and left
/// out of every count. Items (type 1), reputation (type 2) and money (type 3, every
/// currency the CurrencyType table has a row for) are given by the turn-in
/// (genesis_prime/character/quest/quest_turn_in), as are tradeskill experience (type 4) and a new
/// tradeskill (type 5) (genesis_prime/character/quest/quest_tradeskill_reward). The turn-in saves an account currency (type 7,
/// every currency the client keeps: its AccountCurrencyType row names an AccountItem row) and does not tell the client, and
/// a rotation essence (type 10) as the amount of the day's one essence of the server's pick, which the rotation of
/// genesis_prime/character/reward/reward_rotation lists in the reward window.
fn quest_rewards() -> EngineDeclaration {
  let reward_type = fn(type_number, reason) {
    Missing(type_number:, reason:, fact_key: "Quest2Reward.quest2RewardTypeId")
  }
  EngineDeclaration(
    name: "Quest rewards",
    source: TableColumns(
      table: "Quest2Reward",
      columns: ["quest2RewardTypeId"],
      evidence: "the client's column name in Quest2Reward.tbl (game_table.schema); the client reads the type in the reward split of 0x140551ac0",
      values: fn(tables) {
        let #(reached, _) = split_by_quest_row(tables)
        list.map(reached, fn(row) { row.quest2_reward_type_id })
      },
      zero: type_count.EmptySlot,
    ),
    handled: Decoded(is_read: quest_reward_kind.is_read),
    partial: [
      Missing(
        type_number: 4,
        reason: "the experience of a tradeskill experience reward is added to the held entry with no cap, since no client code or table limits it (a marked guess); the turn-in is refused when a fixed row names a tradeskill the character holds no active entry of (0x140557000), and a choice row is left out, since the client never tests it and nothing says what choosing it gives",
        fact_key: "Quest2Reward.quest2RewardTypeId.4",
      ),
      Missing(
        type_number: 5,
        reason: "a new tradeskill is learned as a trainer's window teaches it, naming no tradeskill to drop (a marked guess), so a tradeskill the book does not learn is left out with a log and the turn-in goes on; a choice row is left out",
        fact_key: "Quest2Reward.quest2RewardTypeId.5",
      ),
      reward_type(
        7,
        "an account currency reward is told to the client as the new total with 0 in both bonus words (0x967, and 0x966 on each list reply): 0 is right while the server does not send the player's reward property 39 (AccountCurrency), the only source of an essence bonus, and the Signature word changes only the client's chat line, so the client names no part. The client's RewardPropertyPremiumModifier rows 227 to 230 (system 1, tier 1, the tier the server tells every player) give property 39 a 0.5 bonus for currencies 15 to 18, a 50% essence bonus the server neither pays nor tells.",
      ),
      reward_type(
        10,
        "the pick of the essence is the server's guess; worldDifficultyFlags is ignored; the reward window lists the essence of the rotation the server tells (genesis_prime/character/reward/reward_rotation), whose entry id, days and pick are the server's guesses",
      ),
    ],
    unread_rows: no_unread_rows,
    unreachable_rows: unreachable_reward_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: [],
    starting_abilities: None,
  )
}

/// The rows of Quest2Reward the client reaches and the rows it does not: the client skips a
/// row whose quest2Id has no quest object (`0x1405a7c90.rewards`), and a quest object exists
/// for each Quest2 row (which Quest2 rows the client refuses to build is not read).
fn split_by_quest_row(
  tables: store.Tables,
) -> #(List(Quest2Reward), List(Quest2Reward)) {
  list.partition(quest2_reward.all(tables), fn(row) {
    result.is_ok(quest2.get(tables:, id: Quest2Id(row.quest2_id)))
  })
}

/// The rows of Quest2Reward whose quest2Id no Quest2 row has, by type and by quest id. A type
/// of 0 names no type (an empty slot, as in `measurement`'s own count), so it is left out of
/// the counts by type.
fn unreachable_reward_rows(tables: store.Tables) -> Option(Unreachable) {
  let #(_, skipped) = split_by_quest_row(tables)
  case skipped {
    [] -> None
    _ ->
      Some(Unreachable(
        reason: "no Quest2 row",
        fact_key: "0x1405a7c90.rewards",
        by_type: type_count.count(
          values: list.map(skipped, fn(row) { row.quest2_reward_type_id }),
          zero: type_count.EmptySlot,
        ).types
          |> list.map(fn(line) { #(line.type_number, line.rows) })
          |> list.sort(fn(a, b) { int.compare(a.0, b.0) }),
        owner_ids: list.map(skipped, fn(row) { row.quest2_id })
          |> list.unique
          |> list.sort(int.compare),
        owner_noun: "quest ids",
      ))
  }
}

/// How many rows of each effect type the plan does not read, by the plan's own decision
/// (tools/coverage/effect_row).
fn unread_effect_rows(tables: store.Tables) -> Dict(Int, Int) {
  effect_row.unread_by_type(tables:, effects: spell4_effects.all(tables))
}

/// What a type 17, 18 or 71 row the plan does not read leaves out: its go lists no row aimed
/// by flags the plan refuses, and none behind a target apply prerequisite the plan cannot
/// check.
const lasting_gap =
  "rows aimed by a flag with bit 8 or by 3, 5 or 7 in a spell that hits no foes or behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses"

/// The same for type 76, whose rows with a delayTime the client does not apply from the
/// go: the server lists them with their delay and the measure counts them not read.
const item_visual_swap_gap =
  "rows aimed by flags the plan refuses or behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses; rows with a delayTime, which the go lists and the measure counts not read: an effect with a start delay shows on the client when its delay ends (0x1405d6880.delayed_apply)"

/// The same for type 80, whose rows the plan also refuses where the two columns that hold
/// the count of stacks differ or a selector names no row.
const force_remove_gap =
  "rows aimed by a flag with bit 8 or by 3, 5 or 7 in a spell that hits no foes, behind an apply prerequisite whose conditions the plan cannot check, with differing stack counts (dataBits03 and dataBits04) or a selector that names no spell group, Spell4 or Spell4Base, which the plan refuses"

/// The same for type 81, whose script the client does not hold either.
const signal_gap =
  "rows aimed by a flag with bit 8 or by 3, 5 or 7 in a spell that hits no foes or behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses; the script a signal stands for is not in the client"

/// What type 145 reads of a row, whose computation is the server's choice.
const conversion_gap =
  "the share is added to the source's value after the type 11 changes, in start order; whether the source is its base or its total and when the share is recomputed are not read"

/// The spell effect engine: the `effectType` column of Spell4Effects, the
/// client's own column name (`game_table.schema`). No fact records the code that
/// reads the column. A type is handled when the effect rule's decode reads it
/// (genesis_prime/shared/spell/effect_kind `is_read`). A row is read when the plan applies it
/// (tools/coverage/effect_row); a spell the plan refuses for a column of its own
/// (a cost, a requirement, a cycle) is left out of the counts, and each of its rows is
/// counted by its own columns.
fn spell_effects() -> EngineDeclaration {
  EngineDeclaration(
    name: "Spell effects",
    source: TableColumns(
      table: "Spell4Effects",
      columns: ["effectType"],
      evidence: "the client's column name in Spell4Effects.tbl (game_table.schema)",
      values: fn(tables) {
        list.map(spell4_effects.all(tables), fn(row) { row.effect_type })
      },
      zero: type_count.EmptySlot,
    ),
    handled: Decoded(is_read: effect_kind.is_read),
    unread_rows: unread_effect_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: starting_ability.unread_effect_rows,
    partial: [
      Missing(
        type_number: 1,
        reason: "rows aimed at another unit, changing a vital other than 5, 6, 8, 15 and a class's 4, 12, 13, 14, 18 and 19, holding a share of Focus above 1.0 or a share of a class vital, behind a target apply prerequisite, or periodic (tickTime) other than a gain of vital 5 behind no prerequisite (the sprint energy's drain and refill, which the go applies), which the plan refuses or holds and no go applies",
        fact_key: "Spell4Effects.effectType.1",
      ),
      Missing(
        type_number: 3,
        reason: "rows aimed at another unit behind a target apply prerequisite, which the plan refuses; rows behind a prerequisite whose conditions the plan cannot check",
        fact_key: "Spell4Effects.effectType.3",
      ),
      Missing(
        type_number: 4,
        reason: "rows behind an apply prerequisite; rows aimed at another unit that last until removed or hold a persistence prerequisite; rows aimed by 9, 10 or 12, which hold bit 8; rows with a phaseFlags of 0, which no phase selects",
        fact_key: "Spell4Effects.effectType.4",
      ),
      Missing(
        type_number: 5,
        reason: "rows aimed by 10, which holds bit 8, and rows with a formula parameter a player's value does not read (the weapon type 9, the passed-in value 18), each left out of its spell, which keeps its other rows; the drains the equip spells 81833, 82334, 82723 and 82724 start are among them; no row's dataBits04 or dataBits07 is read, whose meaning is not known",
        fact_key: "Spell4Effects.effectType.5",
      ),
      Missing(
        type_number: 8,
        reason: "rows with a formula parameter a player's value does not read (the weapon types 6 and 9, the passed-in value 18), aimed by a flag the area load refuses, or with a multiplier that is not a finite number, which the area load refuses; periodic rows that last until removed (flags bit 2), which the area load leaves out; rows aimed at their caster alone, which load and strike nobody",
        fact_key: "0x140566ad0",
      ),
      Missing(
        type_number: 10,
        reason: "rows aimed only at other units or behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses; periodic rows that last until removed (flags bit 2), which the plan leaves out; rows with a formula parameter the plan refuses; rows of a spell a Proxy starts on each struck unit, whose heal on that unit is not built",
        fact_key: "spell.heal_result_log",
      ),
      Missing(
        type_number: 11,
        reason: "rows aimed at another player, which the cast applies to creatures only; rows behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses; rows with a factor on a parameter that names the weapon or a unit's vital, or with a factor and a multiplier of 0, which the plan refuses (`ParameterNotRead`, `ModifierFactorOnZeroMultiplier`) because the client does not say what those add to the amount",
        fact_key: "Spell4Effects.effectType.11",
      ),
      Missing(
        type_number: 14,
        reason: "kinds other than entering and leaving stealth, leaving combat, dying, the hits, criticals, kills, heals, physical, tech and magic damage and spells the holder lands, and using an ability, spending or changing the class resource, a fall of the holder's Focus, receiving a heal, a deflect, a finisher critical, a taunt landed, starting to move, and the damage, critical, deflect and depleted shield a creature's blow deals the holder (the other kinds the texts name are not raised), and rows held by another unit, behind a persistence or target apply prerequisite, with an aim of 32 or above, with no life or naming a Spell4 or Spell4Base the tables lack, which the plan leaves out",
        fact_key: "Spell4Effects.effectType.14",
      ),
      Missing(
        type_number: 15,
        reason: "rows aimed at the caster alone, which need a creature that casts, or a creature's strike on a player, to read; rows that last until removed (flags bit 2); rows behind a persistence prerequisite and rows with a dataBits01 to dataBits09 that is not 0, which no client code reads; rows behind a target apply prerequisite that reads the casts a struck creature holds, which the plan refuses; and the rows the plan applies that refuse nothing: those of a state with no reading (0, 1, 2, 10 and 23), which a creature holds and which refuse nothing since the client does not say what they do, those with a durationTime of 0, which a creature never holds, and those of a spell with no Spell4 row, which no cast reaches",
        fact_key: "Spell4Effects.effectType.15",
      ),
      Missing(
        type_number: 17,
        reason: lasting_gap
          <> "; the guild influence perk's row (Spell4Effects 107061) counts by the guild influence rule alone, for a guild with the perk active: no rule casts its spell",
        fact_key: "Spell4Effects.effectType.17",
      ),
      Missing(
        type_number: 18,
        reason: lasting_gap,
        fact_key: "Spell4Effects.effectType.18",
      ),
      Missing(
        type_number: 21,
        reason: "every row but those of the guild perks' summons (Spell4 52770 and 52787), which the map stands for the member who activates the perk: no other rule makes the creature a row names",
        fact_key: "Spell4Effects.effectType.21",
      ),
      Missing(
        type_number: 26,
        reason: "rows with a tickTime aimed at the area that cast a beneficial spell on the allies in the area (the plan refuses them, since the server does not find allies), rows whose dataBits00 and dataBits01 name no Spell4 row, rows aimed by a flag with bit 8, or that start a spell holding Proxies to several tiers of one ability with nothing that chooses the tier",
        fact_key: "Spell4Effects.effectType.26",
      ),
      Missing(
        type_number: 29,
        reason: "rows aimed only at other units, periodic (tickTime), with no lifetime, with a formula parameter the plan refuses, whose amount is 0 for every caster (which of dataBits00 and dataBits01 is the amount when the other is 0 is not read), behind an apply prerequisite whose conditions the plan cannot check, or aimed at the primary target of a spell a Proxy starts on each struck unit, whose pool the server does not hold",
        fact_key: "Spell4Effects.effectType.29",
      ),
      Missing(
        type_number: 35,
        reason: "rows aimed at another unit (19 at the target, 5 at the area), which no creature rule holds still; rows with no durationTime, which hold their caster for nothing; rows with a phaseFlags of 0, which no phase selects; rows behind a prerequisite, which the plan does not read for a delay and the creature special load refuses; what a row does is the server's reading, since the client has no case for the type",
        fact_key: "Spell4Effects.effectType.35",
      ),
      Missing(
        type_number: 36,
        reason: "rows not aimed at the caster alone, rows with neither a durationTime nor flags bit 2, which give the ride no life, periodic rows, rows behind a caster persistence or a target apply prerequisite, and rows that name no UnitVehicle for a creature that names none either, which the plan leaves out",
        fact_key: "Spell4Effects.effectType.36",
      ),
      Missing(
        type_number: 42,
        reason: "rows aimed at the area (4, 6) or with no aim (0, 8 and above without bit 1), which reach no quest log; rows with a column the client does not read that is not 0 (a tick, a duration, a damage type, flags, dataBits03 to dataBits09, a parameter, a persistence or suspend prerequisite) or an amount below 1, which the plan leaves out; rows aimed at the primary target alone in a spell the activate cast names (a creature's activate column, the default spell or an item's use), which the activate cast drops since the unit it activates holds no quest log; rows behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses",
        fact_key: "Spell4Effects.effectType.42",
      ),
      Missing(
        type_number: 50,
        reason: "every row but those of the guild perks' bonus spells, which a member has by its guild's standing: no other rule raises what a row names",
        fact_key: "Spell4Effects.effectType.50",
      ),
      Missing(
        type_number: 52,
        reason: "rows aimed at the units a go strikes, or at the primary target of a spell started on each struck unit, whose armor the server does not hold",
        fact_key: "Spell4Effects.effectType.52",
      ),
      Missing(
        type_number: 57,
        reason: "rows whose spell is no riding licence (none of its rows changes property 191), which stay unread; a licence row of a spell that is no item's own, which gives nothing",
        fact_key: "Spell4Effects.effectType.57",
      ),
      Missing(
        type_number: 64,
        reason: "rows aimed at the caster or its target, whose shield the server does not hold at 0",
        fact_key: "Spell4Effects.effectType.64",
      ),
      Missing(
        type_number: 65,
        reason: "every Teleport row but the one of the Stuck window's bind recall spell (GameFormula 971's Spell4 49881), which the recall cast plays by moving the player to the held bind point: each other row names a WorldLocation2 place (381 of 389) that no server rule moves a unit to",
        fact_key: "Spell4Effects.effectType.65",
      ),
      Missing(
        type_number: 71,
        reason: lasting_gap,
        fact_key: "Spell4Effects.effectType.71",
      ),
      Missing(
        type_number: 73,
        reason: "rows, or parts of rows, aimed at another unit, whose cooldowns no server rule keeps; rows behind a target apply prerequisite whose conditions the plan cannot check, which the plan refuses",
        fact_key: "Spell4Effects.effectType.73",
      ),
      Missing(
        type_number: 76,
        reason: item_visual_swap_gap,
        fact_key: "Spell4Effects.effectType.76",
      ),
      Missing(
        type_number: 80,
        reason: force_remove_gap,
        fact_key: "Spell4Effects.effectType.80",
      ),
      Missing(
        type_number: 81,
        reason: signal_gap,
        fact_key: "Spell4Effects.effectType.81",
      ),
      Missing(
        type_number: 83,
        reason: "rows aimed at another unit, behind a target prerequisite whose conditions the plan cannot check or timed (a delayTime or durationTime: timed stealth), which the plan refuses",
        fact_key: "Spell4Effects.effectType.83",
      ),
      Missing(
        type_number: 84,
        reason: "rows aimed at another unit or behind a target prerequisite whose conditions the plan cannot check, which the plan refuses",
        fact_key: "Spell4Effects.effectType.84",
      ),
      Missing(
        type_number: 90,
        reason: "a row with dataBits02 not 0 raises the most only when it is listed in the caster's own go, and the client lowers it when the effect ends; the server lists none and keeps no bonus, since both such rows (147810, 147837) name a base with no charge data at any tier, where the client's readers ignore a bonus; a row with a delayTime (151687) gives nothing, since the client applies an effect from the go only when its delay is 0 and its own handling of the delay for this type is not read",
        fact_key: "Spell4Effects.effectType.90",
      ),
      Missing(
        type_number: 95,
        reason: "rows aimed only at another unit or at the area (targetFlags 2 and 4), which the client draws no full-screen effect for: it draws one for the player's own unit alone",
        fact_key: "Spell4Effects.effectType.95",
      ),
      Missing(
        type_number: 97,
        reason: "rows aimed at the caster alone, which only a creature caster could remove; rows with a dataBits00 or dataBits01 that is not 0, which no client code reads; rows in a spell the activate cast names (a creature's activate column, the default spell or an item's use) that no Proxy or Proc names as its child, which the activate cast drops since it strikes no unit; rows behind a target apply prerequisite whose conditions the plan cannot check, which the plan refuses",
        fact_key: "Spell4Effects.effectType.97",
      ),
      Missing(
        type_number: 112,
        reason: "rows with an outfit (0x905), no display, aimed at another unit, behind a target prerequisite or with no life, which the plan refuses or no go applies",
        fact_key: "Spell4Effects.effectType.112",
      ),
      Missing(
        type_number: 118,
        reason: "rows aimed at another unit, periodic rows that last until removed (flags bit 2), rows behind an apply prerequisite whose conditions the plan cannot check or with a formula parameter the plan refuses",
        fact_key: "Spell4Effects.effectType.118",
      ),
      Missing(
        type_number: 125,
        reason: "a row whose mount spell has no Spell4 row; rows of an item spell with a further row or a condition no rule reads, whose whole use is refused",
        fact_key: "Spell4Effects.effectType.125",
      ),
      Missing(
        type_number: 132,
        reason: "rows aimed at another unit, which take nobody off a ride, and a row another unit's cast aims at the player; dataBits00 is not read; rows behind an apply prerequisite whose conditions the plan cannot check, which the plan refuses",
        fact_key: "Spell4Effects.effectType.132",
      ),
      Missing(
        type_number: 136,
        reason: "rows with a durationTime, which give no pet; a row whose pet spell has no Spell4 row or whose pet the plan leaves out; rows of an item spell with a further row or a condition no rule reads, whose whole use is refused",
        fact_key: "Spell4Effects.effectType.136",
      ),
      Missing(
        type_number: 137,
        reason: "the one row aimed past the caster, which lasts 26,000 ms",
        fact_key: "Spell4Effects.effectType.137",
      ),
      Missing(
        type_number: 145,
        reason: conversion_gap,
        fact_key: "Spell4Effects.effectType.145",
      ),
    ],
    missing: [],
    starting_abilities: Some(starting_ability.effect_types),
  )
}

/// The spend-scaled cost engine: the `innateCostEMMId0` and `innateCostEMMId1`
/// columns of Spell4, the client's own column names (`game_table.schema`). Each
/// column holds the EMM id of the cost beside it, so every non-zero value of the two
/// is one use of an id, except one beside no cost. The client reads neither column (`Spell4.innateCostEMMId0`),
/// so the id's meaning is the server's. An id is handled when the spend rule's decode
/// reads it (genesis_prime/shared/spell/spend `is_read`).
fn spend_scaled_costs() -> EngineDeclaration {
  let unread = fn(type_number) {
    Missing(
      type_number:,
      reason: "the id's meaning is not in the client; only 4 and 7 have the Psi Point layout",
      fact_key: "Spell4.innateCostEMMId0",
    )
  }
  EngineDeclaration(
    name: "Spend-scaled costs",
    source: TableColumns(
      table: "Spell4",
      columns: ["innateCostEMMId0", "innateCostEMMId1"],
      evidence: "the client's column names in Spell4.tbl (game_table.schema); the client reads neither column (fact Spell4.innateCostEMMId0). An id beside no cost (Spell4 45155 and 48782 with id 4, 42075 with id 7) is no use of an id: every press of those spells is refused 285, so each is counted as an empty slot",
      values: fn(tables) {
        list.flat_map(spell4.all(tables), fn(row) {
          spell_plan.spent_emm_ids(row:)
        })
      },
      zero: type_count.EmptySlot,
    ),
    handled: Decoded(is_read: spend.is_read),
    partial: [],
    unread_rows: no_unread_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: list.map([2, 5, 9, 10, 11], unread),
    starting_abilities: Some(starting_ability.spend_ids),
  )
}

/// The unit type engine: the `CreationTypeEnum` column of Creature2, the
/// client's own column name (`game_table.schema`). The client keys a unit's
/// interaction kind on it (Door for 4, Collect for 8, Mail for 12,
/// `0x140479560`), with the numbers message 0x262 gives the unit types
/// (`opcode.0x262.type_data`). The two enums are not one: the bind points' rows
/// hold 18 where the unit type is 19, and the rows spawned as type 32
/// (SimpleCollidable) hold 20 (`Creature2.CreationTypeEnum`, from the world
/// database). So only the types whose two numbers agree are handled, those the
/// server creates and sends (genesis_prime/shared/creature/static_object): 4, 8, 10,
/// 11, 12, 13 and 14. Type 32's rows are counted under 20, which no rule
/// names, so 20 stays unhandled until the client's own code pairs the two.
fn unit_types() -> EngineDeclaration {
  EngineDeclaration(
    name: "Unit types",
    source: TableColumns(
      table: "Creature2",
      columns: ["CreationTypeEnum"],
      evidence: "the client's column name in Creature2.tbl (game_table.schema); that its values are the unit types is shown for 4, 8 and 12 by the chooser 0x140479560, which keys Door (creature word 1 == 4), Collect (8) and Mail (12) on it, and is a guess for the others (Creature2.CreationTypeEnum)",
      values: fn(tables) {
        list.map(creature2.all(tables), fn(row) { row.creation_type_enum })
      },
      zero: type_count.EmptySlot,
    ),
    handled: Listed(ids: [4, 8, 10, 11, 12, 13, 14]),
    partial: [],
    unread_rows: no_unread_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: [],
    starting_abilities: None,
  )
}

/// The message routing table: the ids of the messages the client sends, which
/// the server must route. An id is one row. The fact file gives each send
/// path's ids and its number of send sites, not the sites of each id, so the
/// ids weigh the same; an id listed once for each of its sites would weigh by
/// sites. The messages the client only receives are not this engine's.
///
/// An id is handled when a rule names it: the auth rule
/// (genesis_prime/platform/login/auth_connection), the game rule
/// (genesis_prime/connection/connection), or the shared connection code, for the
/// network layer's ids and the wrapper 0x244 (genesis_prime/platform/client_connection).
/// Each names its ids in the one table its dispatch reads. The STS rule names
/// no id: its requests are text paths (genesis_prime/platform/login/sts_connection).
fn messages() -> EngineDeclaration {
  EngineDeclaration(
    name: "Client message routing",
    source: Cases(
      evidence: "the messages the client sends, from the facts of its send paths: SendWorldMessage 0x1403f4900 (245 ids), 0x1403f4740 (58), 0x140016010 (7), 0x1400161d0 (23), the 14 ids serialised directly (0x140332920), 0x244, 0x38c and the network layer's ids 0, 1 and 2 (0x140332580): 352 ids (RegisterMessage 0x1403309a0). Each id is one row: the facts give each path's ids and send sites, not the sites of each id",
      ids: sent_message.all(),
    ),
    handled: Listed(ids: handled_client_message_ids()),
    partial: [
      Missing(
        type_number: 0x012B,
        reason: "type 1, the shared-challenge preference, is not kept, so the server does not know it",
        fact_key: "opcode.0x12b",
      ),
      Missing(
        type_number: 0x015E,
        reason: "an item the client's SalvageException row opens on a right-click gives one item of the retail record of its contents, the record's drop chance as the weight; a bag with no record is refused and kept (the loot bag line counts them), and the 3 key items (91285, 91286, 92775) are refused with 0x20 since the keys 74335 and 74313 are not modelled; gear a Salvage row allows gives one salvage result of its type, level and quality, the recorded retail shares as the weights, and an item only a SalvageException row of flags 0 allows has no effect (the loot bag line counts both and lists what of salvage is missing); an item's level value for the Salvage rows is its Item2 power level, as the client holds it unless a held item carries its own level, which the server does not keep",
        fact_key: "opcode.0x15e",
      ),
      Missing(
        type_number: 0x078F,
        reason: "the claim gives the waiting days: a plain day goes to the bags, one item for each day, and a milestone day is kept for the account, which the player cannot see or take because the account inventory's messages (0x96D, 0x975) are not built; a day that has a prerequisite is kept without the check, the premium lockbox key (0x79E) is not handled, and the update always tells the key status Disabled",
        fact_key: "opcode.0x78f",
      ),
      Missing(
        type_number: 0x0180,
        reason: "the scanbot unit is not made, so no scanbot appears",
        fact_key: "opcode.0x180",
      ),
      Missing(
        type_number: 0x0192,
        reason: "whether either side rides is not read, since no player of this server rides",
        fact_key: "opcode.0x192",
      ),
      Missing(
        type_number: 0x0248,
        reason: "the flag the client sends when the player changes the option to hide other players is kept on the unit, but hide other players is not applied: the client's filter reads it with the unit field +0xd50, which the server does not model, so the server writes the entries of other players and the client hides them",
        fact_key: "opcode.0xd5.combat_log_options",
      ),
      Missing(
        type_number: 0x0249,
        reason: "the kind word is applied to every combat log entry the server writes, but hide other players is not applied: the flag in 0xD5 and 0x248 is kept and hides nothing, since the client's filter reads it with the unit field +0xd50, which the server does not model",
        fact_key: "opcode.0xd5.combat_log_options",
      ),
      Missing(
        type_number: 0x03BC,
        reason: "the answers 1 and 3 to an invite are logged and not carried out, so the invite stays in the player's list",
        fact_key: "opcode.0x3bc",
      ),
      Missing(
        type_number: 0x0400,
        reason: "a dye's unlock is built for the sets the client's tables hold, each of one account entry: a set with several entries or a character scope is refused when the tables load; a use of a dye that unlocks only part of its set is not asked about, since 0x985 with 3 and the lists 0x983 and 0x984 are not sent; the one item the use takes from the stack is a guess",
        fact_key: "opcode.0x400",
      ),
      Missing(
        type_number: 0x00FF,
        reason: "a flight inside a world arrives at once, with no taxi made and no route flown; the map's block in a tutorial zone is not checked, and a chain of routes is charged at its own sum without a check that it is the cheapest the client's search finds; a flight over a route with no path in the client's files is refused",
        fact_key: "opcode.0xff",
      ),
      Missing(
        type_number: 0x071B,
        reason: "the result is written to the roller only: the members of the roller's group are not told, since groups are not built, and the client also prints a roll of a member of its current group under the member's name",
        fact_key: "0x14040aa40",
      ),
    ],
    unread_rows: no_unread_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: never_asked(server_to_client_ids()),
    starting_abilities: None,
  )
}

/// The answers the client sends only after a message of the server, and the
/// message each waits for: 0x33f after the survey offer 0x33e, 0x7b6 after the
/// add-on list request 0x78c (the facts `opcode.0x33f` and `opcode.0x7b6`).
const asked_answers = [
  #(0x033F, 0x033E, "a survey offer", "opcode.0x33f"),
  #(0x07B6, 0x078C, "an add-on list request", "opcode.0x7b6"),
]

/// The answers the client sends only after a message the server does not send:
/// one line for each answer whose asking message is not among `server_ids`, the
/// ids of the messages the server sends.
pub fn never_asked(server_ids server_ids: List(Int)) -> List(Missing) {
  list.filter_map(asked_answers, fn(answer) {
    let #(answer_id, asking_id, asking, fact_key) = answer
    case list.contains(server_ids, asking_id) {
      True -> Error(Nil)
      False ->
        Ok(Missing(
          type_number: answer_id,
          reason: "the client sends it only after message 0x"
            <> string.lowercase(int.to_base16(asking_id))
            <> ", "
            <> asking
            <> ", which the server never sends",
          fact_key:,
        ))
    }
  })
}

/// The ids of the messages the schema says the server sends to the client.
pub fn server_to_client_ids() -> List(Int) {
  let schema = case
    simplifile.read(message_generator.schema_path)
    |> result.replace_error(Nil)
    |> result.try(fn(text) {
      message_schema.parse(text) |> result.replace_error(Nil)
    })
  {
    Ok(schema) -> schema
    Error(Nil) -> panic as "the schema file is read and parses"
  }
  list.filter_map(schema.messages, fn(message) {
    case message.direction {
      message_schema.ClientToServer -> Error(Nil)
      message_schema.ServerToClient | message_schema.Both -> Ok(message.id)
    }
  })
}

/// The ids of the client's messages a rule names: the shared connection code's
/// (the network layer's and the wrapper 0x244), the auth rule's and the game
/// rule's. A message of any other id is logged as unhandled.
pub fn handled_client_message_ids() -> List(Int) {
  list.flatten([
    client_connection.shared_message_ids(),
    auth_connection.taken_message_ids(),
    game_connection.taken_message_ids(),
  ])
}

/// The public event objective engine: the `publicEventObjectiveTypeEnum` column
/// of PublicEventObjective, whose values the client registers under the names
/// below (`PublicEventObjective.publicEventObjectiveTypeEnum`). Type 0 is a type
/// like any other. A type is handled when the event rule runs it
/// (genesis_prime/map/public_event `handled_types`).
fn public_event_objectives() -> EngineDeclaration {
  let fact_key = "PublicEventObjective.publicEventObjectiveTypeEnum"
  EngineDeclaration(
    name: "Public event objectives",
    source: TableColumns(
      table: "PublicEventObjective",
      columns: ["publicEventObjectiveTypeEnum"],
      evidence: "the client's column name in PublicEventObjective.tbl (game_table.schema); the client registers the kind's names (PublicEventObjective.publicEventObjectiveTypeEnum)",
      values: fn(tables) {
        list.map(public_event_objective.all(tables), fn(row) {
          row.public_event_objective_type_enum
        })
      },
      zero: type_count.ATypeLikeAnyOther,
    ),
    handled: Listed(ids: public_event.handled_types()),
    partial: list.map(public_event.handled_types(), fn(type_number) {
      let reason = case type_number {
        9 | 25 -> "only as a step or the timer bonus a dungeon's record names"
        _ -> "only in an event that has a record"
      }
      Missing(type_number:, reason:, fact_key:)
    }),
    unread_rows: no_unread_rows,
    unreachable_rows: no_unreachable_rows,
    unread_starting_rows: no_unread_starting_rows,
    missing: list.map(public_event.unrun_types(), fn(type_of) {
      let #(type_number, name, why) = type_of
      Missing(
        type_number:,
        reason: "an objective of type "
          <> int.to_string(type_number)
          <> " ("
          <> name
          <> ") is not run: "
          <> why,
        fact_key:,
      )
    }),
    starting_abilities: None,
  )
}

/// Every engine's declaration, in the order they print.
pub fn all() -> List(EngineDeclaration) {
  [
    prerequisites(),
    quest_objectives(),
    quest_rewards(),
    spell_effects(),
    unit_types(),
    messages(),
    spend_scaled_costs(),
    public_event_objectives(),
  ]
}
