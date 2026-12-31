//// A player's requests that change the quest log: to accept a quest, 0x035B, to retry a
//// botched one, 0x0365, to abandon one, 0x035A, to mention or withdraw one, 0x0360, to
//// track one, 0x0364, and to ignore or stop ignoring one, 0x035E: a feature of the game
//// connection's rule (genesis_prime/connection/connection) taken from inside 0x038C with the
//// player in the world. The client sends each only after its own check, and changes no
//// state until the server answers 0x035C (an accept, a retry, an abandon or an ignore) or,
//// for a mention and a track, at once.
////
//// ```
//// 0x35B {item, quest}, 0x365 {quest} ─▶ take(...) ─▶ a quest the client has, a source it
////                                                    would have started it from, and every
////                                                    check passing: the log gains the active
////                                                    entry and 0x35C {quest, 1, 0} is sent
//// 0x35A {quest}                      ─▶ a quest `CanAbandonQuest` lets go: the log holds it
////                                       Abandoned and 0x35C {quest, 6, 0} is sent
//// 0x360 {quest, bit}                 ─▶ the log holds the quest Mentioned, no answer
//// 0x364 {quest, bit}                 ─▶ the active entry's tracked flag is set, no answer
//// 0x35E {quest, bit}                 ─▶ bit 1: Ignored, 0x35C {quest, 7, 0}; bit 0: Mentioned,
////                                       0x35C {quest, 5, 0}
////                                    ─▶ any other: a log line, nothing written
//// ```
////
//// - **The source** is what the client starts a quest from. The dialog's accept sends
////   location 300 and bag index -1 (`opcode.0x35b`): it needs a shown, alive creature
////   or static object, not Hostile to the player, whose Creature2 row gives the quest,
////   within reach, or a quest of the communicator (Quest2 flags 4) the log holds a state of 4 to 7 for. Any other
////   place is a held item there whose Item2 `quest2IdActivation` is the quest. A retry
////   carries no place, so it takes any of the three.
//// - **The checks** are the client's, in its order, and the first that does not pass
////   decides: `can_accept` gives the code the client would show, or the `Gap` it names when
////   the server does not read what the check needs (an unread prerequisite type, a
////   contract). Check 16 is answered from the client's roll of the periodic offers
////   (`genesis_prime/shared/quest/periodic_offers`), which the server is fairly sure of
////   but no client run has confirmed.
////   A quest the server cannot decide is never accepted.
//// - **Abandon** follows `CanAbandonQuest` (`0x140552930`): a Botched quest (4) may always
////   be let go, otherwise Quest2 flags 0x4000 forbid it and an Achieved quest (2) with flags
////   0x8000 may not be, and past those only an Accepted, Achieved or Botched quest (1, 2, 4)
////   passes. The log keeps the quest in the client's second list as Abandoned (6), where
////   check 2 of `CanAcceptQuest` lets it be taken again (`0x140552490`).
//// - **Mention, track and ignore** are the client's own wishes (`opcode.0x360`,
////   `opcode.0x364`, `opcode.0x35e`): the client sends a mention (bit 1) for a quest it holds
////   no state of or holds Ignored, and a withdrawal (bit 0) for one held Botched, Mentioned
////   or Abandoned, and keeps the quest Mentioned either way; a track for a quest of its active
////   list; an ignore (bit 1) for an Abandoned or Mentioned quest and a stop (bit 0) for an
////   Ignored one, which the server answers with state 7 and state 5.
//// - **The log** reads each quest's stored state (`quest_log.stored_state`), which the
////   checks that compare it only against absent, 1 to 3 and 4 to 7 get the same from as
////   the state derived from the objectives.
//// - **A request the client would not send** is logged once on the connection for each
////   reason, a warning and then debug lines, and answered with nothing; the connection
////   goes on.

import genesis_prime/character/interaction
import genesis_prime/character/item/equip_requirement
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/work_order
import genesis_prime/character/reputation_standing
import genesis_prime/character/reward/good_contract
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/item_place
import genesis_prime/data/message/quest_abandon.{type QuestAbandon}
import genesis_prime/data/message/quest_accept.{type QuestAccept}
import genesis_prime/data/message/quest_ignore.{type QuestIgnore}
import genesis_prime/data/message/quest_mention.{type QuestMention}
import genesis_prime/data/message/quest_retry.{type QuestRetry}
import genesis_prime/data/message/quest_track.{type QuestTrack}
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/episode
import genesis_prime/data/table/episode_quest
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  type Item2Id, EpisodeId, GameFormulaId, Item2Id, PrerequisiteId, Quest2Id,
  QuestObjectiveId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest_objective
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store.{type HeldItem, type HeldMaterial}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/quest/contract_accept
import genesis_prime/shared/quest/periodic_offers
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/bool
import gleam/dict
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set.{type Set}

/// A quest message of the client, read.
pub type Asked {
  /// 0x035B, with the quest and the place of the item it came by.
  AcceptAsked(request: QuestAccept)
  /// 0x0365.
  RetryAsked(request: QuestRetry)
  /// 0x035A.
  AbandonAsked(request: QuestAbandon)
  /// 0x0360.
  MentionAsked(request: QuestMention)
  /// 0x0364.
  TrackAsked(request: QuestTrack)
  /// 0x035E.
  IgnoreAsked(request: QuestIgnore)
}

/// What the server does not read that a check of the client's needs.
pub type Gap {
  /// A prerequisite condition of this PrerequisiteType.
  PrerequisiteType(prerequisite_type: Int)
}

/// What the client's `CanAcceptQuest` gives.
pub type Verdict {
  /// Every check passes.
  Acceptable
  /// The first check that fails, with the code the client shows for it.
  Refused(code: Int)
  /// The first check the server cannot decide.
  NotRead(gap: Gap)
}

/// What the checks read of the player: the player the conditions read, the factions,
/// the log, the standings with factions (the reputation check reads them) and what the
/// player holds of its own: the checker's items (which the quest and item checks read
/// too), ability book and world difficulty.
pub type Asker {
  Asker(
    player: prerequisite.Player,
    factions: prerequisite.Factions,
    log: QuestLog,
    standings: reputation_standing.Standings,
    checker: prerequisite.Checker,
  )
}

/// The asker's quest log as the read-only snapshot the communicator's conditions read.
pub fn quests_of(asker asker: Asker) -> QuestView {
  quest_log.view(log: asker.log)
}

/// A table row a check needs and the client's tables lack.
pub type CheckError {
  /// The prerequisite the quest names cannot be loaded.
  PrerequisiteNotLoaded(id: Int, error: prerequisite.LoadError)
  /// The quest's episode has no Episode row.
  NoEpisodeRow(episode_id: Int)
  /// The quest's periodic group has no PeriodicQuestGroup row.
  NoPeriodicGroupRow(group_id: Int)
}

/// Why a check stops the walk.
type Stop {
  Refuse(code: Int)
  Unread(gap: Gap)
  Broken(error: CheckError)
}

/// The Quest2 flag of a quest that needs a mention (the communicator's), so that a
/// player without a state of 4 to 7 cannot accept it.
pub const needs_mention_flag = 0x400

/// The Quest2 flag of a quest that may not be abandoned unless it is Botched
/// (`0x140552930`).
const no_abandon_flag = 0x4000

/// The Quest2 flag of a quest that may not be abandoned once it is Achieved
/// (`0x140552930`).
const kept_when_achieved_flag = 0x8000

/// The Quest2 flag of a quest the creature that gives it starts with a click that
/// activates the unit, so it shows no dialog (`0x1405a8d40`, interaction kind 12).
const instant_flag = 0x800

/// The Quest2 flag of a quest its receiver shows once the player may accept it
/// (`0x1405a8d40`).
const receivable_flag = 0x1

/// The Quest2 flag of a quest that comes by the communicator.
pub const communicator_flag = 0x4

/// The Quest2 flag of a quest that repeats.
const repeats_flag = 0x20

/// The Creature2 activationFlags bit that makes the client offer interaction kind 85 (Protostar
/// Contract Dispenser) on a unit: only Creature2 69721 has it (`0x140479560.contract_mark`).
const contract_mark = 0x8000000

/// How far a unit of interaction kind 85 may stand for the client to count it near: 6.0 metres
/// from the player's edge to its own (`0x140c49938`).
const contract_dispenser_range = 6.0

/// Whether the creature is a Protostar Contract Dispenser: the one that receives contracts.
pub fn is_contract_dispenser(creature creature: Creature2) -> Bool {
  int.bitwise_and(creature.activation_flags, contract_mark) != 0
}

/// The Episode flag that lets any of its quests be taken.
const episode_open_flag = 0x10

/// The EpisodeQuest flag that leaves the quest out of the episode's order.
const episode_left_out_flag = 0x1

/// The `can_accept` mask bit of the level check.
const level_bit = 0x2

/// The `can_accept` mask bit of the prerequisite-quests check.
const prerequisite_quests_bit = 0x40

/// The prerequisite-quest flag that needs only one of the quests, not all.
pub const any_quest_flag = 0x1

/// The prerequisite-quest flag that joins the level and the quests in one check.
const joined_flag = 0x2

/// The prerequisite flag that refuses an exclusion only when every one is taken.
pub const all_excluded_flag = 0x20

/// The GameFormula row of the most active quests a player may hold.
const quest_limit_formula = 655

/// The limit when the row is missing, as the client's own default is.
const default_quest_limit = 40

/// The PeriodicQuestGroup value of a group that offers every quest, and of one with no
/// limit on how many a player holds.
const all_offered = 0xffffffff

/// The Faction2 ids of the player factions.
const exile = 167

const dominion = 166

/// The client's refusal codes of `CanAcceptQuest`.
const already_has = 2

const level_low = 3

const wrong_race = 4

const wrong_class = 5

const reputation_wrong = 6

const item_missing = 7

const prerequisite_quests_missing = 8

const excluded = 9

const episode_holds_back = 10

pub const not_mentioned = 11

const prerequisite_unmet = 12

const wrong_path = 13

const wrong_faction = 14

const log_full = 15

const periodic_refused = 16

/// The code of check 17, a contract the contracts manager does not accept.
const contract_refused = 17

/// The mask that asks every check of `CanAcceptQuest` (`0x140552550`).
pub const every_check = 0xffff_ffff

/// The mask the client's marking of a creature's quests passes (`0x1405a8d40`, `mov edx,
/// 0xffffdfff` at `0x1405a8e26`): every check but the one for a full log (bit 13).
const giver_checks = 0xffff_dfff

/// Whether the player may accept the quest, with the checks the mask asks for, in the
/// client's order (`0x140552550`): the first that fails or is not read decides. The
/// mask has a bit for each check: 0 already held, 1 level, 2 race, 3 class, 4
/// reputation, 5 prerequisite item, 6 prerequisite quests, 7 exclusions, 8 episode, 9
/// mentioned, 10 prerequisite, 11 path, 12 faction, 13 log full, 14 periodic, 15
/// contract. The level (bit 1) and the prerequisite quests (bit 6) are separate checks,
/// each run on its own bit; a quest with the joined flag, asked for both, refuses only
/// when both fail. A table row a check needs that the
/// tables lack is an error.
pub fn can_accept(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
  mask mask: Int,
) -> Result(Verdict, CheckError) {
  let checks = [
    #(0x200, fn() { mentioned(quest:, asker:) }),
    #(0x1, fn() { not_held(quest:, asker:) }),
    #(0x1000, fn() { faction(quest:, asker:) }),
    #(0x4, fn() { race(quest:, asker:) }),
    #(0x8, fn() { class(quest:, asker:) }),
    #(0x100, fn() { episode_allows(tables:, quest:, asker:) }),
    #(0x42, fn() { level_and_quests(quest:, asker:, mask:) }),
    #(0x80, fn() { exclusions(quest:, asker:) }),
    #(0x10, fn() { reputation(tables:, quest:, asker:) }),
    #(0x20, fn() { prerequisite_item(tables:, quest:, asker:) }),
    #(0x400, fn() { prerequisite_met(tables:, quest:, asker:) }),
    #(0x800, fn() { path(quest:, asker:) }),
    #(0x2000, fn() { log_has_room(tables:, quest:, asker:) }),
    #(0x4000, fn() { periodic(tables:, quest:, asker:) }),
    #(0x8000, fn() { contract(tables:, quest:, asker:) }),
  ]
  case
    list.try_each(checks, fn(check) {
      case int.bitwise_and(mask, check.0) != 0 {
        True -> check.1()
        False -> Ok(Nil)
      }
    })
  {
    Ok(Nil) -> Ok(Acceptable)
    Error(Refuse(code:)) -> Ok(Refused(code:))
    Error(Unread(gap:)) -> Ok(NotRead(gap:))
    Error(Broken(error:)) -> Error(error)
  }
}

/// Every `Gap` the quest's own columns reach, for any player: each unread type of its
/// prerequisite and the rows that prerequisite nests. A check stops on the first of these
/// a player meets; this is the whole of what the quest needs the server to read. A
/// prerequisite row the table lacks is the error.
pub fn unread_gaps(
  tables tables: table_store.Tables,
  quest quest: Quest2,
) -> Result(List(Gap), CheckError) {
  case quest.prerequisite_id {
    0 -> Ok([])
    _ ->
      case
        loaded_prerequisite(tables:, prerequisite_id: quest.prerequisite_id)
      {
        Ok(loaded) ->
          Ok(
            list.map(
              prerequisite.unread_types(prerequisite: loaded),
              fn(type_id) { PrerequisiteType(prerequisite_type: type_id) },
            ),
          )
        Error(error) ->
          Error(PrerequisiteNotLoaded(id: quest.prerequisite_id, error:))
      }
  }
}

/// Whether the client marks the creature with a quest dialog for this player
/// (`0x1405a8d40`): a quest it receives that the player has achieved, or may accept and
/// the quest shows to its receiver, or holds; or a quest it gives that the player holds,
/// or may accept. A quest whose dialog the client does not open is not counted: one that
/// starts with a click that activates the unit, one that needs a mention the player has
/// not had, one the player may not accept yet, and one whose Quest2 row the tables lack.
/// A quest that starts with a click that activates the unit (kind 12) shows no dialog
/// though the creature is marked for another of its quests. Only a refusal hides a quest:
/// one the server cannot decide for a `Gap` in what it reads counts as shown, so that no
/// giver is hidden, and one a table row it needs is missing from is `Undecided`, which
/// the caller logs, unless another quest of the creature shows.
pub fn offers(
  tables tables: table_store.Tables,
  asker asker: Asker,
  creature creature: Creature2,
) -> interaction.Offer {
  let received =
    list.map(
      named(ids: creature_quest.received_quest_ids(creature)),
      fn(quest_id) { #(quest_id, receive_shown(tables:, asker:, quest_id:)) },
    )
  let given =
    list.map(named(ids: creature_quest.given_quest_ids(creature)), fn(quest_id) {
      #(quest_id, give_shown(tables:, asker:, quest_id:))
    })
  let decided = list.append(received, given)
  case list.any(decided, fn(quest) { quest.1 == Ok(True) }) {
    True -> interaction.Offered
    False ->
      case
        list.find_map(decided, fn(quest) {
          case quest.1 {
            Error(error) -> Ok(#(quest.0, describe(error:)))
            Ok(_) -> Error(Nil)
          }
        })
      {
        Ok(#(quest_id, cause)) -> interaction.Undecided(quest_id:, cause:)
        Error(Nil) -> interaction.NothingToOffer
      }
  }
}

/// Whether the client shows a quest the creature receives (`0x1405a8d40`): the player
/// has achieved it, or it is flagged 1 and the player may accept it, or the player holds
/// it. A quest with no Quest2 row is not marked.
fn receive_shown(
  tables tables: table_store.Tables,
  asker asker: Asker,
  quest_id quest_id: Int,
) -> Result(Bool, CheckError) {
  case quest2.get(tables:, id: Quest2Id(quest_id)) {
    Error(Nil) -> Ok(False)
    Ok(row) -> {
      let state = derived_state(tables:, asker:, quest_id:)
      use <- bool.guard(when: state == 1 || state == 2, return: Ok(True))
      case quest_row.has_flag(flags: row.flags, flag: receivable_flag) {
        True -> refused(tables:, asker:, row:) |> result.map(bool.negate)
        False -> Ok(False)
      }
    }
  }
}

/// Whether the client shows a quest the creature gives with a dialog (`0x1405a8d40`). A
/// quest with no Quest2 row is not marked.
fn give_shown(
  tables tables: table_store.Tables,
  asker asker: Asker,
  quest_id quest_id: Int,
) -> Result(Bool, CheckError) {
  case quest2.get(tables:, id: Quest2Id(quest_id)) {
    Error(Nil) -> Ok(False)
    Ok(row) -> gives_dialog(tables:, asker:, quest_id:, row:)
  }
}

/// No Quest2 row has a repeat period above 4, so the client's skip of a quest of that
/// kind (`0x1405a8d40`) is not built.
fn gives_dialog(
  tables tables: table_store.Tables,
  asker asker: Asker,
  quest_id quest_id: Int,
  row row: Quest2,
) -> Result(Bool, CheckError) {
  use <- bool.guard(
    when: quest_row.has_flag(flags: row.flags, flag: instant_flag),
    return: Ok(False),
  )
  use waits <- result.try(waits_for_mention(tables:, asker:, quest_id:, row:))
  use <- bool.guard(when: waits, return: Ok(False))
  let state = derived_state(tables:, asker:, quest_id:)
  use <- bool.guard(when: state == 1 || state == 2, return: Ok(True))
  refused(tables:, asker:, row:) |> result.map(bool.negate)
}

/// Whether a quest that needs a mention is acceptable without one, which the client's
/// marking leaves out (`0x1405a8d40`).
fn waits_for_mention(
  tables tables: table_store.Tables,
  asker asker: Asker,
  quest_id quest_id: Int,
  row row: Quest2,
) -> Result(Bool, CheckError) {
  use <- bool.guard(
    when: !quest_row.has_flag(flags: row.flags, flag: needs_mention_flag)
      || in_second_list(state: state_of(asker:, quest_id:)),
    return: Ok(False),
  )
  can_accept(tables:, quest: row, asker:, mask: giver_checks)
  |> result.map(fn(verdict) { verdict == Acceptable })
}

/// Whether the client's check with the giver's mask refuses the quest. A `Gap` the server
/// does not read is not a refusal.
fn refused(
  tables tables: table_store.Tables,
  asker asker: Asker,
  row row: Quest2,
) -> Result(Bool, CheckError) {
  can_accept(tables:, quest: row, asker:, mask: giver_checks)
  |> result.map(fn(verdict) {
    case verdict {
      Refused(..) -> True
      Acceptable | NotRead(..) -> False
    }
  })
}

/// The state the client derives for a quest of the log, or the stored one when the
/// quest has no readable rows.
fn derived_state(
  tables tables: table_store.Tables,
  asker asker: Asker,
  quest_id quest_id: Int,
) -> Int {
  quest_row.quest_of(tables:, id: quest_id)
  |> result.map(fn(quest) { quest_view.state(view: quests_of(asker:), quest:) })
  |> result.unwrap(state_of(asker:, quest_id:))
}

fn refuse_when(when when: Bool, code code: Int) -> Result(Nil, Stop) {
  use <- bool.guard(when:, return: Error(Refuse(code:)))
  Ok(Nil)
}

fn state_of(asker asker: Asker, quest_id quest_id: Int) -> Int {
  quest_log.stored_state(log: asker.log, quest_id:)
}

/// Whether the log holds a state of 4 to 7 of the quest.
fn in_second_list(state state: Int) -> Bool {
  state >= 4 && state <= 7
}

/// Whether a completed quest may be taken again: it repeats or has a period.
pub fn takes_again(quest quest: Quest2) -> Bool {
  quest_row.has_flag(flags: quest.flags, flag: repeats_flag)
  || quest.quest_repeat_period_enum != 0
}

/// Check 11: a quest that needs a mention is taken only once the log holds a state
/// of 4 to 7 for it, or while a completed repeat.
fn mentioned(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  let state = state_of(asker:, quest_id: quest.id)
  refuse_when(
    when: quest_row.has_flag(flags: quest.flags, flag: needs_mention_flag)
      && !in_second_list(state:)
      && !{ state == 3 && takes_again(quest:) },
    code: not_mentioned,
  )
}

/// Check 2: a quest accepted, achieved, or completed with no repeat is not taken.
fn not_held(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  let state = state_of(asker:, quest_id: quest.id)
  refuse_when(
    when: state == 1 || state == 2 || { state == 3 && !takes_again(quest:) },
    code: already_has,
  )
}

/// The player factions the quest lets take it by its questPlayerFactionEnum: 0 Exile,
/// 1 Dominion, 2 either; any other value lets none.
pub fn allowed_factions(quest quest: Quest2) -> List(Int) {
  case quest.quest_player_faction_enum {
    0 -> [exile]
    1 -> [dominion]
    2 -> [exile, dominion]
    _ -> []
  }
}

/// Whether a player of the faction may take the quest by its questPlayerFactionEnum (the client's
/// faction check, 0x1405529c0): a quest for either (2) is taken by factions 166 and 167 only.
pub fn allows_faction(quest quest: Quest2, faction faction_id: Int) -> Bool {
  list.contains(allowed_factions(quest:), faction_id)
}

/// Check 14: the quest's faction (`allows_faction`).
fn faction(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  refuse_when(
    when: !allows_faction(quest:, faction: asker.factions.current),
    code: wrong_faction,
  )
}

/// Check 4: the race the quest needs, 0 for none.
fn race(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  refuse_when(
    when: quest.preq_race != 0 && quest.preq_race != asker.player.race_id,
    code: wrong_race,
  )
}

/// Check 5: the class the quest needs, 0 for none.
fn class(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  refuse_when(
    when: quest.preq_class != 0 && quest.preq_class != asker.player.class_id,
    code: wrong_class,
  )
}

/// Check 10: only the lowest-id episode of the quest is asked. It lets the quest
/// through when it is open, or when the quest or any quest of its order that is not
/// Completed is still to take.
fn episode_allows(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  let rows = episode_quest.all(tables)
  let episodes =
    list.filter_map(rows, fn(row) {
      case row.quest_id == quest.id {
        True -> Ok(row.episode_id)
        False -> Error(Nil)
      }
    })
    |> list.sort(int.compare)
  case episodes {
    [] -> Ok(Nil)
    [first, ..] ->
      case episode.get(tables, EpisodeId(first)) {
        Error(Nil) -> Error(Broken(NoEpisodeRow(episode_id: first)))
        Ok(row) ->
          refuse_when(
            when: !quest_row.has_flag(flags: row.flags, flag: episode_open_flag)
              && !list.any(rows, fn(member) {
              member.episode_id == first
              && !quest_row.has_flag(
                flags: member.flags,
                flag: episode_left_out_flag,
              )
              && {
                member.quest_id == quest.id
                || state_of(asker:, quest_id: member.quest_id) != 3
              }
            }),
            code: episode_holds_back,
          )
      }
  }
}

fn named(ids ids: List(Int)) -> List(Int) {
  list.filter(ids, fn(id) { id != 0 })
}

/// Checks 3 and 8: the level (mask bit 1), and the quests that must be completed, all or
/// any one (mask bit 6), each run on its own bit. With the joined flag and both bits
/// asked they are one check, which refuses only when both fail.
fn level_and_quests(
  quest quest: Quest2,
  asker asker: Asker,
  mask mask: Int,
) -> Result(Nil, Stop) {
  let level_asked = int.bitwise_and(mask, level_bit) != 0
  let quests_asked = int.bitwise_and(mask, prerequisite_quests_bit) != 0
  let too_low = asker.player.level < quest.preq_level
  let required =
    named(ids: [quest.preq_quest0, quest.preq_quest01, quest.preq_quest02])
  let completed = fn(id) { state_of(asker:, quest_id: id) == 3 }
  let met = case required {
    [] -> True
    _ ->
      case quest_row.has_flag(flags: quest.preq_flags, flag: any_quest_flag) {
        True -> list.any(required, completed)
        False -> list.all(required, completed)
      }
  }
  case
    quest_row.has_flag(flags: quest.preq_flags, flag: joined_flag)
    && level_asked
    && quests_asked
  {
    True -> refuse_when(when: too_low && !met, code: level_low)
    False -> {
      use Nil <- result.try(refuse_when(
        when: level_asked && too_low,
        code: level_low,
      ))
      refuse_when(when: quests_asked && !met, code: prerequisite_quests_missing)
    }
  }
}

/// Check 9: the quests named as exclusions that the log holds as accepted, achieved
/// or completed. Any one refuses, or all of them with the all-excluded flag.
fn exclusions(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  let named_ids =
    named(ids: [
      quest.quest_id_exclusion_preq0,
      quest.quest_id_exclusion_preq1,
      quest.quest_id_exclusion_preq2,
    ])
  let taken = fn(id) {
    let state = state_of(asker:, quest_id: id)
    state >= 1 && state <= 3
  }
  case named_ids {
    [] -> Ok(Nil)
    _ ->
      refuse_when(
        when: case
          quest_row.has_flag(flags: quest.preq_flags, flag: all_excluded_flag)
        {
          True -> list.all(named_ids, taken)
          False -> list.any(named_ids, taken)
        },
        code: excluded,
      )
  }
}

/// Check 6: the reputation the quest needs (`0x140552eb0`). Each named faction (Quest2
/// `factionIdPreq0` to `02`) is read on its own: the player's faction's level toward it, as
/// the standings the character holds make it (`faction_level.level_with`), against the level the
/// slot needs. The faction read from is the player's base faction (unit word 0x110 of
/// `0x140552eb0`), not the current one. Comparison 0 refuses a level below the need, and any
/// other comparison refuses a level above it.
fn reputation(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  let levels = faction_level.of(tables:)
  let held = fn(faction) {
    reputation_standing.held(standings: asker.standings, faction2_id: faction)
  }
  let slots = [
    #(
      quest.faction_id_preq0,
      quest.faction_level_preq0,
      quest.faction_level_comp_preq0,
    ),
    #(
      quest.faction_id_preq01,
      quest.faction_level_preq01,
      quest.faction_level_comp_preq01,
    ),
    #(
      quest.faction_id_preq02,
      quest.faction_level_preq02,
      quest.faction_level_comp_preq02,
    ),
  ]
  refuse_when(
    when: list.any(slots, fn(slot) {
      let #(faction, needed, refuses_above) = slot
      use <- bool.guard(when: faction == 0, return: False)
      let level =
        faction_level.level_with(
          levels:,
          held:,
          from: asker.factions.base,
          to: faction,
        )
      case refuses_above {
        False -> level < needed
        True -> level > needed
      }
    }),
    code: reputation_wrong,
  )
}

/// The locations check 7 counts: equipped, the bags, and 8 and 9 (mask 0x303 of
/// `0x140552550`).
const counted_locations = [0, 1, 8, 9]

/// The mask check 7 passes to `0x1403ac840`; it holds bit 1, so the supply satchel's count counts.
const counted_mask = 0x303

/// How many of the Item2 the player holds in the counted locations: the sum of the
/// stacks there (a stack's `stack_count`), which a collect objective takes as its
/// progress, plus the supply satchel's count of the Item2's material, which the client adds
/// when the mask holds bit 1 (`0x1403ac840`, `genesis_prime/character/item/supply_satchel`).
/// Locations 8 and 9 are counted as the client counts them. The server places no item there
/// and refuses a move there (the inventory's 3 to 99 guard), so the count is 0 there on both
/// sides; no client text names what 8 and 9 are (InventoryConstructor `0x1403faa60` builds
/// them): a gap, listed in `gaps()`.
pub fn held_count(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  item2_id item2_id: Item2Id,
) -> Int {
  let in_items =
    list.fold(items, 0, fn(total, item) {
      case
        item.item2_id == item2_id
        && list.contains(counted_locations, item.location)
      {
        True -> total + item.stack_count
        False -> total
      }
    })
  in_items
  + supply_satchel.counted(
    tables:,
    held: materials,
    item2_id:,
    mask: counted_mask,
  )
}

/// Check 7: the item the quest needs, 0 for none, held in one of the counted locations
/// (`0x140552550` refuses a count of 0, and a stack holds at least one).
fn prerequisite_item(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  refuse_when(
    when: quest.preq_item != 0
      && held_count(
      tables:,
      items: asker.checker.items,
      materials: asker.checker.materials,
      item2_id: Item2Id(quest.preq_item),
    )
      == 0,
    code: item_missing,
  )
}

/// The prerequisite an id names, loaded with the rows it nests.
pub fn loaded_prerequisite(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
) -> Result(prerequisite.Prerequisite, prerequisite.LoadError) {
  prerequisite.load(
    id: PrerequisiteId(prerequisite_id),
    lookups: prerequisite.lookups_of(tables:),
  )
}

/// Why a prerequisite does not hold.
pub type PrerequisiteFailure {
  /// The prerequisite is not met, or its id has no row.
  PrerequisiteUnmet
  /// The prerequisite has a condition the server cannot read yet.
  PrerequisiteUnread(gap: Gap)
  /// The prerequisite cannot be loaded.
  PrerequisiteBroken(error: CheckError)
}

/// Whether the prerequisite of an id holds for the player with its log: 0 names none. An
/// id with no row fails (EvaluatePrerequisite `0x1404a1ca0`, reached through slot 0x18,
/// CheckPrerequisiteForUnits `0x14049bf10`): 2 quests of the game name one, so the check
/// refuses them as the client does. The quest's own prerequisite and the prerequisite of a
/// communicator row (`0x14043d3d0`) are judged by it alike.
pub fn prerequisite_holds(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  asker asker: Asker,
) -> Result(Nil, PrerequisiteFailure) {
  case prerequisite_read(tables:, prerequisite_id:, asker:) {
    Error(PrerequisiteBroken(error: PrerequisiteNotLoaded(
      error: prerequisite.NoPrerequisiteRow(..),
      ..,
    ))) -> Error(PrerequisiteUnmet)
    held -> held
  }
}

/// Whether the prerequisite of an id holds as `prerequisite_holds` says, except that an id with
/// no row is `PrerequisiteBroken`: for a caller whose id the client does not evaluate itself, so
/// a row that is not there is a gap in the tables and not a refusal.
pub fn prerequisite_read(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  asker asker: Asker,
) -> Result(Nil, PrerequisiteFailure) {
  prerequisite_told(tables:, prerequisite_id:, asker:, told: function.identity)
}

/// `prerequisite_read` for a caller that knows more of the player than the asker holds: `told`
/// adds it to the subject before the check.
pub fn prerequisite_told(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  asker asker: Asker,
  told told: fn(prerequisite.Subject) -> prerequisite.Subject,
) -> Result(Nil, PrerequisiteFailure) {
  use <- bool.guard(when: prerequisite_id == 0, return: Ok(Nil))
  case loaded_prerequisite(tables:, prerequisite_id:) {
    Error(error) ->
      Error(
        PrerequisiteBroken(error: PrerequisiteNotLoaded(
          id: prerequisite_id,
          error:,
        )),
      )
    Ok(loaded) -> {
      let subject =
        prerequisite.Subject(
          ..prerequisite.of_wearer(
            factions: asker.factions,
            player: asker.player,
            checker: asker.checker,
          ),
          quests: Some(quests_of(asker:)),
        )
      case prerequisite.check(prerequisite: loaded, subject: told(subject)) {
        prerequisite.Passes -> Ok(Nil)
        prerequisite.Fails -> Error(PrerequisiteUnmet)
        prerequisite.NotRead(prerequisite_type:) ->
          Error(PrerequisiteUnread(gap: PrerequisiteType(prerequisite_type:)))
      }
    }
  }
}

/// Check 12: the prerequisite the quest names, for the player with its log.
fn prerequisite_met(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  case
    prerequisite_holds(tables:, prerequisite_id: quest.prerequisite_id, asker:)
  {
    Ok(Nil) -> Ok(Nil)
    Error(PrerequisiteUnmet) -> Error(Refuse(prerequisite_unmet))
    Error(PrerequisiteUnread(gap:)) -> Error(Unread(gap))
    Error(PrerequisiteBroken(error:)) -> Error(Broken(error))
  }
}

/// Check 13: the path of a quest of one (0 to 3), which is the player's; any other
/// value of the unsigned column (-1 is 4294967295) means no path.
fn path(quest quest: Quest2, asker asker: Asker) -> Result(Nil, Stop) {
  let wanted = quest.sub_mission_path_type
  refuse_when(when: wanted < 4 && asker.player.path != wanted, code: wrong_path)
}

/// Check 15: a quest that is not a contract needs a place in the active list, which
/// holds GameFormula 655's dataint0 quests that are not contracts.
fn log_has_room(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  let limit = case
    game_formula.get(tables:, id: GameFormulaId(quest_limit_formula))
  {
    Ok(row) -> row.dataint0
    Error(Nil) -> default_quest_limit
  }
  refuse_when(
    when: !quest_row.is_contract(quest:)
      && quest_log.active_count(log: asker.log, tables:) >= limit,
    code: log_full,
  )
}

/// Check 16 (`0x140552e30`): a quest with no repeat period passes. One with weight 0 joins
/// no group and is refused. Any other is refused unless the client's roll at the reset
/// time the player was told offers it from its group, and the group's quests the player
/// holds accepted (state 1 or 2) or has done in the current period number less than the
/// group's `maxPeriodicQuestsAllowed` (0xffffffff for no limit). A quest the player holds or
/// has done is out of the offers (`0x140488640`, `0x1404886f0`).
///
/// The roll is the client's by its code (`genesis_prime/shared/quest/periodic_offers`) and
/// the server is fairly sure of it, but no run of the whole accept against a client has
/// confirmed it, so a quest the client offers may be refused here or the other way round.
fn periodic(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  case quest.quest_repeat_period_enum {
    0 -> Ok(Nil)
    _ if quest.periodic_quest_weight == 0 -> Error(Refuse(periodic_refused))
    _ ->
      case periodic_group(tables:, quest:) {
        Error(error) -> Error(Broken(error))
        Ok(group) -> {
          let id = quest2.id(quest).value
          let held =
            list.contains(
              [1, 2],
              quest_log.stored_state(log: asker.log, quest_id: id),
            )
            || quest_log.done_in_period(log: asker.log, quest_id: id, tables:)
          refuse_unless(
            allowed: !held
            && has_room(
              group:,
              offers: offers_of(tables:, group_id: group.id, asker:),
              quest_id: id,
            ),
          )
        }
      }
  }
}

fn refuse_unless(allowed allowed: Bool) -> Result(Nil, Stop) {
  case allowed {
    True -> Ok(Nil)
    False -> Error(Refuse(periodic_refused))
  }
}

/// What the roll and the log say of one periodic group: the quests it offers at the reset
/// time the player was told, how many of them the log holds accepted (state 1 or 2) and
/// how many of them are done in the current period.
type Offers {
  Offers(offered: List(Int), accepted: Int, done: Int)
}

fn offers_of(
  tables tables: table_store.Tables,
  group_id group_id: Int,
  asker asker: Asker,
) -> Offers {
  let offered =
    periodic_offers.offered_in_group(
      tree: periodic_offers.tree(tables:),
      group: group_id,
      reset_time: quest_log.told_reset(log: asker.log),
    )
  Offers(
    offered:,
    accepted: list.count(offered, fn(id) {
      list.contains(
        [1, 2],
        quest_log.stored_state(log: asker.log, quest_id: id),
      )
    }),
    done: list.count(offered, fn(id) {
      quest_log.done_in_period(log: asker.log, quest_id: id, tables:)
    }),
  )
}

/// Whether the group offers the quest and has room: the offers hold it and the accepted
/// and done quests number less than the group's `maxPeriodicQuestsAllowed`.
fn has_room(
  group group: periodic_quest_group.PeriodicQuestGroup,
  offers offers: Offers,
  quest_id quest_id: Int,
) -> Bool {
  list.contains(offers.offered, quest_id)
  && {
    group.max_periodic_quests_allowed == all_offered
    || offers.accepted + offers.done < group.max_periodic_quests_allowed
  }
}

/// The group a periodic quest joins (`periodic_offers.group_of`), or the error when the
/// table has no group from id 1 up.
fn periodic_group(
  tables tables: table_store.Tables,
  quest quest: Quest2,
) -> Result(periodic_quest_group.PeriodicQuestGroup, CheckError) {
  periodic_offers.group_of(groups: periodic_quest_group.all(tables), quest:)
  |> result.replace_error(NoPeriodicGroupRow(
    group_id: quest.periodic_quest_group_id,
  ))
}

/// Check 17 (inline in `0x140552550`): a contract is refused with code 17 unless the contracts
/// manager accepts it, which is the client's `ContractCanAccept` (`0x14048a2b0`)
/// (`genesis_prime/shared/quest/contract_accept`). A quest with no repeat period or
/// weight joins no group, and the client's manager has no entry for it. The server is fairly
/// sure of two readings, which no live run has confirmed: the limit is reward property 37
/// at the tier the server sends, and the first group the manager lists for a type is the
/// lowest id of that type, the Good group.
fn contract(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  asker asker: Asker,
) -> Result(Nil, Stop) {
  use <- bool.guard(when: !quest_row.is_contract(quest:), return: Ok(Nil))
  use <- bool.guard(
    when: quest.quest_repeat_period_enum == 0
      || quest.periodic_quest_weight == 0,
    return: Error(Refuse(contract_refused)),
  )
  use group <- result.try(
    periodic_group(tables:, quest:) |> result.map_error(Broken),
  )
  let id = quest2.id(quest).value
  let here = offers_of(tables:, group_id: group.id, asker:)
  let good =
    good_contract.good_contracts(
      tables:,
      reset_time: quest_log.told_reset(log: asker.log),
    )
  let first_group =
    list.find(periodic_quest_group.all(tables), fn(other) {
      other.contract_type_enum == group.contract_type_enum
    })
  case
    contract_accept.can_accept(contract_accept.Inputs(
      contract_type: group.contract_type_enum,
      quality: group.contract_quality_enum,
      has_room: has_room(group:, offers: here, quest_id: id),
      quest_id: id,
      good_id: good_contract.of_type(
        good:,
        contract_type: group.contract_type_enum,
      ),
      group_accepted: here.accepted,
      held: quest_log.held_contracts(
        log: asker.log,
        tables:,
        contract_type: group.contract_type_enum,
      ),
      first_group_accepted: first_group
        |> result.map(fn(first) {
          offers_of(tables:, group_id: first.id, asker:).accepted
        })
        |> option.from_result,
      slots: reward_property.contract_slots(
        tables:,
        system: reward_property.hybrid_system,
        tier: reward_property.signature_tier,
      ),
    ))
  {
    True -> Ok(Nil)
    False -> Error(Refuse(contract_refused))
  }
}

/// A sentence that says which row a check could not read, for the log.
pub fn describe(error error: CheckError) -> String {
  case error {
    PrerequisiteNotLoaded(id:, error:) ->
      equip_requirement.describe(error: equip_requirement.PrerequisiteNotLoaded(
        id:,
        error:,
      ))
    NoEpisodeRow(episode_id:) ->
      "the table Episode has no row " <> int.to_string(episode_id)
    NoPeriodicGroupRow(group_id:) ->
      "the table PeriodicQuestGroup has no row " <> int.to_string(group_id)
  }
}

/// What the server does not read, of one kind of `Gap` and with no row's id in it.
pub fn gap_kind(gap gap: Gap) -> String {
  let PrerequisiteType(..) = gap
  "a prerequisite condition of a type the server does not read"
}

/// A sentence that says what the server does not read, for the log: the kind of `Gap` and
/// the type or group it met.
pub fn describe_gap(gap gap: Gap) -> String {
  let PrerequisiteType(prerequisite_type:) = gap
  gap_kind(gap:) <> ", type " <> int.to_string(prerequisite_type)
}

/// What the server is not sure of in check 16, which has no `Gap` of its own: the roll is
/// the client's by its code, and no run of the accept against a client has confirmed it.
const periodic_roll_gap =
  "the periodic quest roll follows the client's code and is fairly sure, but no client run has confirmed that the quests it offers are the ones the client offers"

/// The kinds of `Gap` in a quest's checks: a quest that needs one is not accepted.
pub fn gaps() -> List(gap.Entry) {
  [
    PrerequisiteType(prerequisite_type: 0),
  ]
  |> list.map(fn(kind) {
    gap.Entry(area: "Quest acceptance", missing: gap_kind(gap: kind))
  })
  |> list.append([
    gap.Entry(area: "Quest acceptance", missing: periodic_roll_gap),
    gap.Entry(
      area: "Quest acceptance",
      missing: "item locations 8 and 9, which the client counts for a quest's prerequisite item, are not named by any client text: the server places no item there and refuses a move there (the inventory's 3 to 99 guard), so its count there is 0 as the client's is",
    ),
  ])
}

/// What the rule asks the connection to do.
pub type Effect {
  /// Write a log line.
  Log(level: LogLevel, text: String)
  /// Write 0x035C: the quest's new state and the objective it is told of (0 for none).
  SendState(quest_id: Int, state: Int, objective_id: Int)
}

/// The effects of a message, the log after it and the reasons now logged on the
/// connection.
pub type Taken {
  Taken(effects: List(Effect), log: QuestLog, logged: Set(String))
}

/// Why a request is answered with nothing.
type Declined {
  UnknownQuest(quest_id: Int)
  BadQuestRow(quest_id: Int, error: quest_row.QuestRowError)
  NotBotched(quest_id: Int, state: Int)
  BotchedAccepted(quest_id: Int)
  NoSource(quest_id: Int)
  NotAccepted(quest_id: Int, code: Int)
  GapUnread(quest_id: Int, gap: Gap)
  Unchecked(quest_id: Int, error: CheckError)
  NotAbandonable(quest_id: Int, state: Int)
  CannotMention(quest_id: Int, state: Int, mentioned: Bool)
  NotInActiveList(quest_id: Int, state: Int)
  CannotIgnore(quest_id: Int, state: Int, ignored: Bool)
  NoWorkOrderRow(quest_id: Int)
}

/// The two requests that start a quest.
type Start {
  Accepting
  Retrying
}

/// The lua QuestState of a quest held Mentioned, Abandoned and Ignored.
const mentioned_state = 5

const abandoned_state = 6

const ignored_state = 7

/// The place the dialog's accept sends (`opcode.0x35b`).
const dialog_location = 300

const dialog_bag_index = 0xFFFF_FFFF

/// What the player is at the moment of the request, which the rule reads.
pub type Standing =
  interaction_player.Player

/// What a message is answered with: 0x035C and the log changed, for a request the client
/// would send (a mention and a track send no answer); a log line, for one it would not.
/// `facts` are the units as they stand now.
pub fn take(
  asked asked: Asked,
  asker asker: Asker,
  standing standing: Standing,
  facts facts: Facts,
  tables tables: table_store.Tables,
  now_ms now_ms: Int,
  logged logged: Set(String),
) -> Taken {
  let answered = fn(outcome) { answer(asked:, outcome:, asker:, logged:) }
  // Both requests that start a quest answer 0x035C with state 1 and the log it left.
  let start_answered = fn(start, quest_id, place) {
    answered(
      started(
        start:,
        quest_id:,
        place:,
        asker:,
        standing:,
        facts:,
        tables:,
        now_ms:,
      )
      |> result.map(fn(started) {
        let #(log, objective_id) = started
        #([SendState(quest_id:, state: 1, objective_id:)], log)
      }),
    )
  }
  case asked {
    AcceptAsked(request:) ->
      start_answered(Accepting, request.quest_id, Some(request.item))
    RetryAsked(request:) ->
      start_answered(Retrying, request.quest_id, option.None)
    AbandonAsked(request:) ->
      answered(abandoned(quest_id: request.quest_id, asker:, tables:))
    MentionAsked(request:) ->
      answered(mentioned_by(
        quest_id: request.quest_id,
        wish: request.mentioned == 1,
        asker:,
        tables:,
      ))
    TrackAsked(request:) ->
      answered(tracked_by(
        quest_id: request.quest_id,
        wish: request.tracked == 1,
        asker:,
      ))
    IgnoreAsked(request:) ->
      answered(ignored_by(
        quest_id: request.quest_id,
        wish: request.ignored == 1,
        asker:,
      ))
  }
}

/// The effects and log of a request the client would send, or the log line of one it
/// would not.
fn answer(
  asked asked: Asked,
  outcome outcome: Result(#(List(Effect), QuestLog), Declined),
  asker asker: Asker,
  logged logged: Set(String),
) -> Taken {
  case outcome {
    Ok(#(effects, log)) -> Taken(effects:, log:, logged:)
    Error(declined) -> {
      let #(line, logged) =
        log_once(
          key: reason_of(declined:),
          text: describe_declined(asked:, declined:),
          logged:,
        )
      Taken(effects: [line], log: asker.log, logged:)
    }
  }
}

/// The quest as the client keeps it and its Quest2 row, or why the client has none.
fn read_quest(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Result(#(quest_row.Quest, Quest2), Declined) {
  use quest <- result.try(
    quest_row.quest_of(tables:, id: quest_id)
    |> result.map_error(fn(error) {
      case error {
        quest_row.NoQuestRow -> UnknownQuest(quest_id:)
        quest_row.NoObjectiveRow(..) -> BadQuestRow(quest_id:, error:)
      }
    }),
  )
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
    as "a quest the client's rows read has its Quest2 row"
  Ok(#(quest, row))
}

/// Whether `CanAbandonQuest` (`0x140552930`) lets a quest in this state, with these
/// Quest2 flags, be abandoned.
fn can_abandon(state state: Int, flags flags: Int) -> Bool {
  case state, quest_row.has_flag(flags: flags, flag: no_abandon_flag) {
    4, _ -> True
    _, True -> False
    2, False -> !quest_row.has_flag(flags: flags, flag: kept_when_achieved_flag)
    1, False -> True
    _, False -> False
  }
}

/// The log with the quest abandoned and the answer, or why the client would not send it.
fn abandoned(
  quest_id quest_id: Int,
  asker asker: Asker,
  tables tables: table_store.Tables,
) -> Result(#(List(Effect), QuestLog), Declined) {
  use #(quest, row) <- result.try(read_quest(tables:, quest_id:))
  let state = quest_view.state(view: quests_of(asker:), quest:)
  case can_abandon(state:, flags: row.flags) {
    False -> Error(NotAbandonable(quest_id:, state:))
    True ->
      Ok(#(
        [SendState(quest_id:, state: abandoned_state, objective_id: 0)],
        quest_log.hold(log: asker.log, quest_id:, state: store.Abandoned),
      ))
  }
}

/// The log with the quest held Mentioned, which the client keeps for a mention and a
/// withdrawal alike, or why the client would not send it. The client sends a mention
/// only for a quest it has no state for (`0x14043c1a0`), and a withdrawal only from the
/// communicator's refresh, which walks the quests with the communicator flag
/// (`0x1405fccb0`).
fn mentioned_by(
  quest_id quest_id: Int,
  wish wish: Bool,
  asker asker: Asker,
  tables tables: table_store.Tables,
) -> Result(#(List(Effect), QuestLog), Declined) {
  use #(_, row) <- result.try(read_quest(tables:, quest_id:))
  let state = state_of(asker:, quest_id:)
  let sent = case wish, state {
    True, 0 -> True
    False, 4 | False, 5 | False, 6 ->
      quest_row.has_flag(flags: row.flags, flag: communicator_flag)
    _, _ -> False
  }
  case sent {
    True ->
      Ok(#(
        [],
        quest_log.hold(log: asker.log, quest_id:, state: store.Mentioned),
      ))
    False -> Error(CannotMention(quest_id:, state:, mentioned: wish))
  }
}

/// The log with the tracked flag of a quest of the active list set, or why the client
/// would not send it.
fn tracked_by(
  quest_id quest_id: Int,
  wish wish: Bool,
  asker asker: Asker,
) -> Result(#(List(Effect), QuestLog), Declined) {
  let state = state_of(asker:, quest_id:)
  case state {
    1 | 2 ->
      Ok(#([], quest_log.track(log: asker.log, quest_id:, tracked: wish)))
    _ -> Error(NotInActiveList(quest_id:, state:))
  }
}

/// The log with the quest ignored, answered with state 7, or with it taken back to
/// Mentioned, answered with state 5, or why the client would not send it.
fn ignored_by(
  quest_id quest_id: Int,
  wish wish: Bool,
  asker asker: Asker,
) -> Result(#(List(Effect), QuestLog), Declined) {
  let state = state_of(asker:, quest_id:)
  case wish, state {
    True, 5 | True, 6 ->
      Ok(#(
        [SendState(quest_id:, state: ignored_state, objective_id: 0)],
        quest_log.hold(log: asker.log, quest_id:, state: store.Ignored),
      ))
    False, 7 ->
      Ok(#(
        [SendState(quest_id:, state: mentioned_state, objective_id: 0)],
        quest_log.hold(log: asker.log, quest_id:, state: store.Mentioned),
      ))
    _, _ -> Error(CannotIgnore(quest_id:, state:, ignored: wish))
  }
}

/// The log with the quest started, or why the request is answered with nothing.
fn started(
  start start: Start,
  quest_id quest_id: Int,
  place place: option.Option(item_place.ItemPlace),
  asker asker: Asker,
  standing standing: Standing,
  facts facts: Facts,
  tables tables: table_store.Tables,
  now_ms now_ms: Int,
) -> Result(#(QuestLog, Int), Declined) {
  use #(quest, row) <- result.try(read_quest(tables:, quest_id:))
  let state = state_of(asker:, quest_id:)
  use Nil <- result.try(case start, state {
    Accepting, 4 -> Error(BotchedAccepted(quest_id:))
    Retrying, 4 | Accepting, _ -> Ok(Nil)
    Retrying, _ -> Error(NotBotched(quest_id:, state:))
  })
  use Nil <- result.try(
    bool.guard(
      when: !has_source(place:, quest: row, asker:, standing:, facts:, tables:),
      return: Error(NoSource(quest_id:)),
      otherwise: fn() { Ok(Nil) },
    ),
  )
  case can_accept(tables:, quest: row, asker:, mask: every_check) {
    Error(error) -> Error(Unchecked(quest_id:, error:))
    Ok(Refused(code:)) -> Error(NotAccepted(quest_id:, code:))
    Ok(NotRead(gap:)) -> Error(GapUnread(quest_id:, gap:))
    Ok(Acceptable) ->
      case start {
        Accepting ->
          quest_log.accept(
            log: asker.log,
            quest:,
            max_time_ms: row.max_time_allowed_ms,
            now_ms:,
          )
        Retrying ->
          quest_log.retry(
            log: asker.log,
            quest:,
            max_time_ms: row.max_time_allowed_ms,
            now_ms:,
          )
      }
      |> with_work_order_row(quest:, tables:)
  }
}

/// The log of a quest just accepted or retried, with the row the server picks for its type 31 slot
/// held as the slot, and that row's id (0 for a quest with no such slot). A quest whose
/// slot the join gives no row is declined.
fn with_work_order_row(
  log log: QuestLog,
  quest quest: quest_row.Quest,
  tables tables: table_store.Tables,
) -> Result(#(QuestLog, Int), Declined) {
  let has_slot =
    list.any(quest.objectives, fn(objective) {
      objective.kind == objective_kind.Placeholder
    })
  use <- bool.guard(when: !has_slot, return: Ok(#(log, 0)))
  use row <- result.map(
    work_order.row(tables:, quest_id: quest.id)
    |> result.try(fn(row_id) {
      quest_objective.get(tables:, id: QuestObjectiveId(row_id))
    })
    |> result.replace_error(NoWorkOrderRow(quest_id: quest.id)),
  )
  #(
    quest_log.place(
      log:,
      quest_id: quest.id,
      placeholder: quest_row.objective_of(tables:, row:),
    ),
    row.id,
  )
}

/// Whether the client could have started the quest from this place: a giver in reach
/// or a communicator call for the dialog, a held item for any other place, any of the
/// three for a retry, which carries no place. A contract comes only from the contracts
/// manager: `Contract:Accept` (`0x1406a3760`) sends the accept and the retry of one after
/// it finds a unit of kind 85, the dispenser, in reach, so a giver, a call or an item
/// is no source of one.
fn has_source(
  place place: option.Option(item_place.ItemPlace),
  quest quest: Quest2,
  asker asker: Asker,
  standing standing: Standing,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  let contract = quest_row.is_contract(quest:)
  let dialog = fn() {
    case contract {
      True -> dispenser_in_reach(standing:, facts:, tables:)
      False ->
        in_reach(
          quest_id: quest.id,
          quest_ids: creature_quest.given_quest_ids,
          standing:,
          facts:,
          tables:,
        )
        || called(quest:, asker:)
    }
  }
  let item = fn(held: HeldItem) {
    !contract && starts(item: held, quest:, tables:)
  }
  case place {
    option.None -> dialog() || list.any(asker.checker.items, item)
    Some(item_place.ItemPlace(location:, bag_index:)) ->
      case location == dialog_location && bag_index == dialog_bag_index {
        True -> dialog()
        False ->
          list.any(asker.checker.items, fn(held) {
            held.location == location
            && held.bag_index == bag_index
            && item(held)
          })
      }
  }
}

/// Whether the quest comes by the communicator and the log holds a state of 4 to 7
/// for it.
fn called(quest quest: Quest2, asker asker: Asker) -> Bool {
  quest_row.has_flag(flags: quest.flags, flag: communicator_flag)
  && in_second_list(state: state_of(asker:, quest_id: quest.id))
}

/// Whether the held item starts the quest (Item2 `quest2IdActivation`).
fn starts(
  item item: HeldItem,
  quest quest: Quest2,
  tables tables: table_store.Tables,
) -> Bool {
  case item2.get(tables:, id: item.item2_id) {
    Ok(row) -> row.quest2_id_activation == quest.id
    Error(Nil) -> False
  }
}

/// Whether a shown creature or static object the client would open a dialog with names the
/// quest in `quest_ids` (the quests it gives, or the quests it receives): alive, not
/// Hostile to the player, within reach.
pub fn in_reach(
  quest_id quest_id: Int,
  quest_ids quest_ids: fn(Creature2) -> List(Int),
  standing standing: Standing,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  any_talkable(facts:, where: fn(talkable) {
    talkable_in_reach(talkable:, quest_id:, quest_ids:, standing:, tables:)
  })
}

/// Whether the test holds for a shown creature or static object, the units a dialog opens with.
fn any_talkable(
  facts facts: Facts,
  where holds: fn(unit_facts.Talkable) -> Bool,
) -> Bool {
  list.any(dict.values(facts.units), fn(fact) {
    case fact {
      unit_facts.Creature(talkable:) | unit_facts.Object(talkable:) ->
        holds(talkable)
      unit_facts.AnotherPlayer(..) -> False
    }
  })
}

/// Whether a shown creature or static object that is a Protostar Contract Dispenser
/// (`is_contract_dispenser`) is within 6.0 metres of the player, edge to edge. The client's
/// near test of kind 85 (`0x14045a640`) reads the range only, so the unit's life and its
/// Hostile state are not tested here: the dispenser receives every contract, as no row names
/// a contract in its quests.
pub fn dispenser_in_reach(
  standing standing: Standing,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  any_talkable(facts:, where: fn(talkable) {
    case creature2.get(tables, talkable.creature_id) {
      Ok(row) ->
        is_contract_dispenser(creature: row)
        && interaction.within(
          player: standing,
          tables:,
          place: talkable.place,
          unit_radius: talkable.hit_radius,
          range: contract_dispenser_range,
        )
      Error(Nil) -> False
    }
  })
}

/// Whether the unit, if alive, is not Hostile to the player and within reach and names the
/// quest in `quest_ids`.
fn talkable_in_reach(
  talkable talkable: unit_facts.Talkable,
  quest_id quest_id: Int,
  quest_ids quest_ids: fn(Creature2) -> List(Int),
  standing standing: Standing,
  tables tables: table_store.Tables,
) -> Bool {
  case talkable {
    unit_facts.Talkable(alive: False, ..) -> False
    unit_facts.Talkable(
      creature_id:,
      place:,
      hit_radius: unit_radius,
      hostile_to:,
      ..,
    ) ->
      !interaction_player.hostile_to(player: standing, hostile_to:)
      && case creature2.get(tables, creature_id) {
        Ok(row) ->
          list.contains(quest_ids(row), quest_id)
          && interaction.within_reach(
            player: standing,
            tables:,
            place:,
            unit_radius:,
          )
        Error(Nil) -> False
      }
  }
}

/// The reason of a declined request, one for each kind of reason.
fn reason_of(declined declined: Declined) -> String {
  case declined {
    UnknownQuest(..) -> "unknown quest"
    BadQuestRow(..) -> "quest row"
    NotBotched(..) -> "not botched"
    BotchedAccepted(..) -> "botched sent as an accept"
    NoSource(..) -> "no source"
    NotAccepted(code:, ..) -> "refused " <> int.to_string(code)
    GapUnread(gap:, ..) -> "not read " <> describe_gap(gap:)
    Unchecked(..) -> "unchecked"
    NotAbandonable(..) -> "not abandonable"
    CannotMention(mentioned: True, ..) -> "cannot be mentioned"
    CannotMention(mentioned: False, ..) -> "no mention to withdraw"
    NotInActiveList(..) -> "not in the active list"
    CannotIgnore(ignored: True, ..) -> "cannot be ignored"
    CannotIgnore(ignored: False, ..) -> "not ignored"
    NoWorkOrderRow(quest_id:) -> "no work order row " <> int.to_string(quest_id)
  }
}

/// A sentence that says why the request is answered with nothing, for the log.
fn describe_declined(
  asked asked: Asked,
  declined declined: Declined,
) -> String {
  let request = case asked {
    AcceptAsked(..) -> "0x035B"
    RetryAsked(..) -> "0x0365"
    AbandonAsked(..) -> "0x035A"
    MentionAsked(..) -> "0x0360"
    TrackAsked(..) -> "0x0364"
    IgnoreAsked(..) -> "0x035E"
  }
  let of = fn(quest_id) { " names quest " <> int.to_string(quest_id) }
  let held = fn(state) {
    ", which the log holds in state " <> int.to_string(state)
  }
  case declined {
    NotAbandonable(quest_id:, state:) ->
      request
      <> of(quest_id)
      <> held(state)
      <> ", which the client's CanAbandonQuest refuses: the client would not have sent it"
    CannotMention(quest_id:, state:, mentioned:) ->
      request
      <> of(quest_id)
      <> held(state)
      <> case mentioned {
        True ->
          ", which the client mentions only for a quest it holds no state of: it would not have sent it"
        False ->
          ", which the client withdraws a mention of only for a quest with the communicator flag held botched, mentioned or abandoned: it would not have sent it"
      }
    NotInActiveList(quest_id:, state:) ->
      request
      <> of(quest_id)
      <> held(state)
      <> ", which is not in the active list the client tracks: it would not have sent it"
    CannotIgnore(quest_id:, state:, ignored:) ->
      request
      <> of(quest_id)
      <> held(state)
      <> case ignored {
        True ->
          ", which the client ignores only for an abandoned or mentioned quest: it would not have sent it"
        False ->
          ", which is not ignored: the client stops ignoring only an ignored quest, so it would not have sent it"
      }
    UnknownQuest(quest_id:) ->
      request
      <> of(quest_id)
      <> ", which the client has no Quest2 row for: nothing is answered"
    BadQuestRow(quest_id:, error:) ->
      request
      <> of(quest_id)
      <> ", whose rows are not whole: "
      <> case error {
        quest_row.NoQuestRow -> "no Quest2 row"
        quest_row.NoObjectiveRow(objective_id:) ->
          "the table QuestObjective has no row " <> int.to_string(objective_id)
      }
    NotBotched(quest_id:, state:) ->
      request
      <> of(quest_id)
      <> ", which the log holds in state "
      <> int.to_string(state)
      <> ", not botched: the client sends a retry only for a botched quest"
    BotchedAccepted(quest_id:) ->
      request
      <> of(quest_id)
      <> ", which the log holds botched: the client sends a botched quest only as 0x0365"
    NoSource(quest_id:) ->
      request
      <> of(quest_id)
      <> ", which no giver in reach, communicator call or held item starts (a contract starts only at the dispenser in reach): the client would not have sent it"
    NotAccepted(quest_id:, code:) ->
      request
      <> of(quest_id)
      <> ", which the client's check refuses with code "
      <> int.to_string(code)
      <> ": the client would not have sent it"
    GapUnread(quest_id:, gap:) ->
      request
      <> of(quest_id)
      <> ", which needs "
      <> describe_gap(gap:)
      <> ": nothing is answered"
    Unchecked(quest_id:, error:) ->
      request
      <> of(quest_id)
      <> ", which cannot be checked: "
      <> describe(error:)
    NoWorkOrderRow(quest_id:) ->
      request
      <> of(quest_id)
      <> ", whose type 31 slot the Work Order join gives no type 38 row: nothing is answered"
  }
}

/// The log line for a reason: a warning the first time the key is met on the
/// connection and a debug line after, with the keys met so far.
fn log_once(
  key key: String,
  text text: String,
  logged logged: Set(String),
) -> #(Effect, Set(String)) {
  let #(level, logged) = interaction.log_level(key:, logged:)
  #(Log(level:, text:), logged)
}
