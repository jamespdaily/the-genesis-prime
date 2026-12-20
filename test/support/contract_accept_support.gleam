//// What the tests of a contract's accept share: the committed rows edited so that each
//// contract group offers all it holds, the asker who holds some quests, and the request
//// of the accept, the retry and the abandon.

import genesis_prime/character/quest/quest.{type Taken, type Verdict, Asker}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/quest_retry.{QuestRetry}
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/prerequisite.{Player}
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/list
import gleam/set
import shared/quest/prerequisite_support
import support/character_intent_support
import support/facts_support
import support/planted_table.{type Cell, Integer}
import support/quest_entry_support
import support/quest_request_support
import support/quest_support
import support/quest_walker_support

/// The mask that asks check 17 alone (bit 15, `0x8000`).
pub const contract_check = 0x8000

/// The Protostar Contract Dispenser (Creature2 69721).
pub const dispenser = 69_721

/// One edit of the committed rows: a table, a row id and the cells to replace.
pub type Edit =
  #(String, Int, List(#(String, Cell)))

/// The edit that sets how many quests a PeriodicQuestGroup offers.
pub fn offers(group group: Int, offered offered: Int) -> Edit {
  #("PeriodicQuestGroup", group, [
    #("periodicQuestsOffered", Integer(offered)),
  ])
}

/// The edit that names the group a quest belongs to.
pub fn into_group(quest quest_id: Int, group group: Int) -> Edit {
  #("Quest2", quest_id, [#("periodicQuestGroupId", Integer(group))])
}

/// The edits that make the committed contracts a full set. Groups 50, 51, 53 and 54 (PvP
/// and PvE Excellent and Superb) offer all they hold, so the roll offers no contract out
/// by its count, and the quests 9936, 9937 and 9947, which the committed rows put in the
/// Good group 52, move to the PvE groups 53, 53 and 54: the PvE Excellent group then holds
/// 9894, 9936 and 9947, the Superb group 9910, 9929 and 9937. Groups 49 to 54 are of
/// quest sets that offer all they hold.
pub fn full_set() -> List(Edit) {
  [
    offers(group: 50, offered: -1),
    offers(group: 51, offered: -1),
    offers(group: 53, offered: -1),
    offers(group: 54, offered: -1),
    into_group(quest: 9936, group: 53),
    into_group(quest: 9937, group: 54),
    into_group(quest: 9947, group: 53),
  ]
}

/// The PvE contracts that are not Good, each of a group that offers all it holds in
/// `full_set`: three of the Excellent group 53 and three of the Superb group 54.
pub const pve_not_good = [9894, 9936, 9947, 9910, 9929, 9937]

/// The PvP contracts that are not Good in `full_set`: Excellent (group 50), Superb (51).
pub const pvp_not_good = [9886, 9887, 9888, 9889, 9896, 9897, 9907]

/// The Good contracts of the groups 49 (PvP) and 52 (PvE).
pub const pvp_good = [9884, 9901, 9906]

pub const pve_good = [9880, 9881, 9883, 9885, 9950, 9952, 10_102, 10_103]

/// The quests held accepted, as rows with no objective done.
pub fn held(quests quests: List(Int)) -> List(QuestRow) {
  list.map(quests, fn(quest_id) { quest_support.untouched(quest_id:) })
}

/// The asker who entered the world this many days after the tests' entry holding these
/// rows, read on these tables.
pub fn asker(
  tables tables: table_store.Tables,
  holding rows: List(QuestRow),
  days days: Int,
) -> quest.Asker {
  Asker(
    ..quest_request_support.asker(log: []),
    player: Player(..prerequisite_support.player(), level: 50, true_level: 50),
    log: quest_entry_support.log_after_entry_on(rows:, days:, tables:),
  )
}

/// What check 17 alone answers for the quest.
pub fn verdict(
  tables tables: table_store.Tables,
  quest quest_id: Int,
  holding rows: List(QuestRow),
  days days: Int,
) -> Verdict {
  let assert Ok(target) = quest2.get(tables:, id: Quest2Id(quest_id))
    as "the tables hold the quest"
  let assert Ok(verdict) =
    quest.can_accept(
      tables:,
      quest: target,
      asker: asker(tables:, holding: rows, days:),
      mask: contract_check,
    )
    as "the tables hold every row check 17 reads"
  verdict
}

/// The units of a picture with the dispenser this many meters from the player's edge.
pub fn dispenser_at(gap gap: Float) -> Facts {
  facts_support.at(
    picture: quest_walker_support.creature(
      creature_id: dispenser,
      gap:,
      alive: True,
      hostile: False,
    ),
    now_ms: 0,
  )
}

/// The client's 0x35B accept of a contract, as the Contracts window sends it.
pub fn accepting(
  asker asker: quest.Asker,
  quest quest_id: Int,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Taken {
  quest.take(
    asked: character_intent_support.quest(
      message_id: quest_accept.message_id,
      body: quest_request_support.accept_body(
        location: 300,
        bag_index: 4_294_967_295,
        quest_id:,
      ),
    ),
    asker:,
    standing: quest_request_support.standing(),
    facts:,
    tables:,
    now_ms: 0,
    logged: set.new(),
  )
}

/// The client's 0x365 retry of a botched contract.
pub fn retrying(
  asker asker: quest.Asker,
  quest quest_id: Int,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Taken {
  let assert Ok(body) = quest_retry.encode(QuestRetry(quest_id:))
    as "the request fits its fields"
  quest.take(
    asked: character_intent_support.quest(
      message_id: quest_retry.message_id,
      body:,
    ),
    asker:,
    standing: quest_request_support.standing(),
    facts:,
    tables:,
    now_ms: 0,
    logged: set.new(),
  )
}

/// The client's 0x35A abandon of a held quest.
pub fn abandoning(
  asker asker: quest.Asker,
  quest quest_id: Int,
  tables tables: table_store.Tables,
) -> Taken {
  let assert Ok(body) = quest_abandon.encode(QuestAbandon(quest_id:))
    as "the request fits its fields"
  quest.take(
    asked: character_intent_support.quest(
      message_id: quest_abandon.message_id,
      body:,
    ),
    asker:,
    standing: quest_request_support.standing(),
    facts: facts_support.none(),
    tables:,
    now_ms: 0,
    logged: set.new(),
  )
}
