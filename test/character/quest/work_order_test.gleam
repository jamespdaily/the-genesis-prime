//// The Work Order quests (`genesis_prime/character/quest/work_order`, taken through
//// `genesis_prime/character/quest/quest`, `quest_log` and `objective`). Expected values come
//// from these places.
//// - `QuestObjective.type.31`: the slot is the only objective of a Work Order quest and the
////   client has no picker, so the server puts a type 38 row in it (SetQuestState, client
////   `0x1405fbdc0`, takes any row into the slot) and sends its id in the third word of 0x35C
////   and of the active entry of 0x35F.
//// - `QuestObjective.type.38.place_link`: the row is one of the type 38 rows of the schematics
////   the quest's reward tier and the title's kind word name, whose text links the place the
////   quest's text links. Among the rows that match the server takes the lowest id, a marked
////   guess. Holding the row's count of the schematic's output item achieves it, a marked
////   guess.
//// - Turn-in needs only the Achieved state; the rule refuses it when the player lacks the
////   tradeskill of the TradeSkillXp reward (client `0x140557000`).
//// - Scenario: `support/work_order_support`, which makes the fixture's quest 2417 a Work Order
////   quest with decoy rows for each leg of the join.

import character/quest/quest_turn_in_support as turn_in_support
import character/world_entry_support
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest.{type Taken, Asker, Log, SendState}
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/work_order
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/quest_active.{QuestActive}
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/table/id.{TradeskillSchematic2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogDebug, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{Some}
import gleam/set
import gleam/string
import support/fixture_tables
import support/place_support
import support/planted_table.{type Cell, Integer}
import support/quest_support
import support/settle_support
import support/tradeskill_learn_support
import support/vendor_support
import support/work_order_support as scenario
import tools/owned_test

const quest_id = 2417

/// The accept of the scenario's quest by a player with an empty log.
fn accepted(tables tables: table_store.Tables) -> Taken {
  scenario.accepted(tables:, asker: scenario.asker(log: []), logged: set.new())
}

/// The effects and the log of the accept, which must have been answered with the row.
fn accepted_log(tables tables: table_store.Tables) -> QuestLog {
  let taken = accepted(tables:)
  assert taken.effects
    == [SendState(quest_id:, state: 1, objective_id: scenario.picked_row)]
    as "the accept is answered with the picked row"
  quest_log.from_rows(rows: quest_log.rows(log: taken.log, now_ms: 0), tables:)
  |> result_of
}

fn result_of(result: Result(QuestLog, quest_log.Refused)) -> QuestLog {
  let assert Ok(log) = result
    as "the rows the accept stored are ones the client takes"
  log
}

/// A stack of an item in the bag.
fn held_item(item item: Int, stack stack: Int) -> store.HeldItem {
  vendor_support.in_bag(guid: item, item2_id: item, index: 0, count: stack)
}

fn settled(
  log log: QuestLog,
  tables tables: table_store.Tables,
  items items: List(store.HeldItem),
) -> objective.Advanced {
  settle_support.settled(
    log:,
    tables:,
    items:,
    place: place_support.live_character_place(),
    arrivals: set.new(),
    rows: objective.no_rows(),
    held: set.new(),
  )
}

pub fn the_pick_is_the_same_on_every_call_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- scenario.on_tables
  assert work_order.row(tables:, quest_id:) == Ok(scenario.picked_row)
    as "rows 991002 and 991003 match; the lowest id is the pick"
  assert work_order.row(tables:, quest_id:) == Ok(scenario.picked_row)
    as "a second call gives the same row"
  use again <- scenario.on_tables
  assert work_order.row(tables: again, quest_id:) == Ok(scenario.picked_row)
    as "a second load of the same rows gives the same row"
}

pub fn the_pick_follows_each_leg_of_the_join_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each case changes one leg of the join and names the row the decoys leave.
  let pick = fn(texts, edits) {
    scenario.on_scenario(texts:, edits:, body: fn(tables) {
      work_order.row(tables:, quest_id:)
    })
  }
  let base = scenario.texts()
  assert pick(base, []) == Ok(scenario.picked_row)
  assert pick(
      dict.insert(
        base,
        scenario.quest_text,
        "Bring it to " <> scenario.linked(place: 99_999),
      ),
      [],
    )
    == Ok(991_001)
    as "the quest's place link picks the row that links the same place"
  assert pick(
      dict.insert(
        base,
        scenario.quest_title_text,
        "Work Order: Novice Prototype Armor",
      ),
      [],
    )
    == Ok(991_005)
    as "the title's kind word picks the schematic of that kind"
  assert pick(base, [
      #("Quest2Reward", 992_001, [#("objectId", Integer(10))]),
    ])
    == Ok(991_007)
    as "the reward's tier picks the schematic of that tier (TradeskillTier 10 is tier 2)"
  assert pick(base, [
      #("Quest2Reward", 992_001, [#("objectId", Integer(15))]),
    ])
    == Ok(991_006)
    as "the reward's tradeskill picks the schematic of that tradeskill (TradeskillTier 15 is tradeskill 14)"
  assert pick(
      dict.insert(
        base,
        881_002,
        "Obtain "
          <> scenario.schematic_linked(schematic: 990_002, name: "a hauberk")
          <> " for "
          <> scenario.linked(place: scenario.place),
      ),
      [],
    )
    == Ok(scenario.other_matching_row)
    as "a row whose text links another schematic than its data counts is not picked"
  assert pick(base, [
      #("QuestObjective", 991_002, [#("type", Integer(33))]),
      #("QuestObjective", 991_003, [#("type", Integer(33))]),
    ])
    == Error(Nil)
    as "only a type 38 row can be the pick"
}

pub fn a_quest_whose_texts_give_no_row_refuses_accept_and_logs_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = scenario.texts()
  // The texts changed, and what leaves the quest with no row.
  refuse_accept_and_log_once([
    #(
      dict.insert(base, scenario.quest_title_text, "Work Order: Novice Armor"),
      [],
      "a title with no kind word",
    ),
    #(
      dict.insert(base, scenario.quest_text, "Bring it to the hold"),
      [],
      "a text with no place link",
    ),
    #(
      dict.insert(
        base,
        scenario.quest_text,
        scenario.linked(place: scenario.place) <> scenario.linked(place: 99_999),
      ),
      [],
      "a text that links two places",
    ),
    #(
      dict.insert(
        base,
        scenario.quest_text,
        "Bring it to " <> scenario.linked(place: 12_345),
      ),
      [],
      "a place no row links",
    ),
  ])
}

pub fn a_quest_whose_rewards_give_no_row_refuses_accept_and_logs_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = scenario.texts()
  let reward = fn(id, cells) { #("Quest2Reward", id, cells) }
  // The rows changed, and what leaves the quest with no row.
  refuse_accept_and_log_once([
    #(
      base,
      [reward(992_001, [#("quest2Id", Integer(1))])],
      "no TradeSkillXp reward",
    ),
    #(
      base,
      [
        reward(992_002, [
          #("quest2RewardTypeId", Integer(4)),
          #("objectId", Integer(9)),
        ]),
      ],
      "two TradeSkillXp rewards",
    ),
    #(
      base,
      [reward(992_001, [#("objectId", Integer(8))])],
      "a tier with no schematic of the kind",
    ),
  ])
  // The fixture's quest 6216 has a slot and no TradeSkillXp reward.
  use tables <- scenario.on_tables
  assert work_order.row(tables:, quest_id: 6216) == Error(Nil)
  assert list.contains(work_order.refused(tables:), 6216)
    as "the refused list names it"
  assert !list.contains(work_order.refused(tables:), quest_id)
    as "a quest with a row is not refused"
}

/// Holds each case (the texts, the row edits and why the quest then has no row) to a refused
/// accept that is logged as a warning once. A case loads every table, so the cases of one test
/// are few.
fn refuse_accept_and_log_once(
  cases: List(
    #(Dict(Int, String), List(#(String, Int, List(#(String, Cell)))), String),
  ),
) -> Nil {
  list.each(cases, fn(entry) {
    let #(texts, edits, why) = entry
    use tables <- scenario.on_scenario(texts:, edits:)
    assert work_order.row(tables:, quest_id:) == Error(Nil) as why
    let taken = accepted(tables:)
    let assert [Log(level: LogWarning, text:)] = taken.effects
      as { why <> ": the accept is answered with a warning and nothing sent" }
    assert string.contains(text, "quest 2417") as why
    assert quest_log.stored_state(log: taken.log, quest_id:) == 0
      as { why <> ": the quest is not in the log" }
    let again =
      scenario.accepted(
        tables:,
        asker: scenario.asker(log: []),
        logged: taken.logged,
      )
    let assert [Log(level: LogDebug, ..)] = again.effects
      as { why <> ": the same refusal is logged once, then at debug" }
    Nil
  })
}

pub fn accept_stores_the_row_and_the_state_message_carries_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- scenario.on_tables
  let log = accepted_log(tables:)
  let rows = quest_log.rows(log:, now_ms: 0)
  let assert [row] = rows as "the accept stores one row"
  let assert Some(store.ActiveQuest(placeholder_objective_id:, progress:, ..)) =
    quest_support.active_of(row:)
    as "an active row"
  assert placeholder_objective_id == scenario.picked_row
    as "the stored placeholder is the picked row"
  assert progress == [0]
  assert quest_log.stored_state(log:, quest_id:) == 1
  let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
  let logged = quest_view.as_logged(view: quest_log.view(log:), quest:)
  let assert [slot] = logged.objectives as "the quest has the one slot"
  assert slot.objective_id == scenario.picked_row
  assert slot.count == scenario.picked_count
  assert slot.kind
    == objective_kind.ObtainSchematic(TradeskillSchematic2Id(990_001))
    as "the slot is the row's type 38 kind"
  let assert Ok(_) = quest_log.from_rows(rows:, tables:)
    as "the stored row is one the client takes"
  Nil
}

pub fn holding_the_output_item_achieves_the_slot_and_losing_it_reverts_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_receiving
  let log = accepted_log(tables:)
  let held = fn(item, stack) { [held_item(item:, stack:)] }
  let five = settled(log:, tables:, items: held(scenario.picked_item, 5))
  assert five.effects
    == [objective.SendProgress(quest_id:, objective_index: 0, progress: 5)]
    as "5 of the output item moves the progress and no state"
  let six =
    settled(log: five.log, tables:, items: held(scenario.picked_item, 6))
  assert six.effects
    == [
      objective.SendProgress(quest_id:, objective_index: 0, progress: 6),
      objective.SendState(quest_id:, state: 2),
    ]
    as "6 of it achieves the quest"
  assert quest_log.stored_state(log: six.log, quest_id:) == 2
  let other = settled(log:, tables:, items: held(14_700, 6))
  assert other.effects == []
    as "the output of the other matching schematic counts for nothing"
  let fallen =
    settled(log: six.log, tables:, items: held(scenario.picked_item, 5))
  assert fallen.effects
    == [
      objective.SendProgress(quest_id:, objective_index: 0, progress: 5),
      objective.SendState(quest_id:, state: 1),
    ]
    as "a fall below the count reverts the quest to Accepted"
}

pub fn a_relogin_sends_the_same_row_in_the_login_mask_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- scenario.on_tables
  let log = accepted_log(tables:)
  let #(effects, _, _) =
    world_entry_support.entry_at_played(
      tables:,
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
      items: [],
      quests: quest_log.rows(log:, now_ms: 0),
      now: world_entry_support.now(),
    )
  let frame =
    world_entry_support.only_frame(
      frames: world_entry_support.frames_of(effects:),
      message_id: quest_message.message_id,
    )
  let assert Ok(message) = quest_message.decode(frame.body) as "0x35F decodes"
  let assert [QuestActive(quest_id: 2417, placeholder_objective_id:, ..)] =
    message.active
    as "the log holds the one quest"
  assert placeholder_objective_id == scenario.picked_row
    as "the third word of the active entry is the stored row"
}

/// A turn-in of the quest the player held Achieved by the output item, taken by a player with
/// these tradeskills.
fn turned_in(
  tables tables: table_store.Tables,
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> quest_turn_in.Taken {
  let log = accepted_log(tables:)
  let achieved =
    settled(log:, tables:, items: [
      held_item(item: scenario.picked_item, stack: scenario.picked_count),
    ])
  let rows = quest_log.rows(log: achieved.log, now_ms: 0)
  let scene =
    turn_in_support.Scene(
      ..turn_in_support.scene(quest_id:),
      log: [],
      tradeskills:,
    )
  let assert Ok(held) = quest_log.from_rows(rows:, tables:)
  turn_in_support.taken_by(
    scene:,
    asker: Asker(..turn_in_support.asker(scene:), log: held),
    tables:,
  )
}

/// The scenario's tables with Dorian Walker receiving the quest.
fn on_receiving(body body: fn(table_store.Tables) -> a) -> a {
  let #(table, id, cells) = turn_in_support.receiving(quest_id)
  scenario.on_scenario(
    texts: scenario.texts(),
    edits: [#(table, id, cells)],
    body:,
  )
}

pub fn turn_in_at_the_receiver_pays_vouchers_and_tradeskill_xp_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_receiving
  let assert quest_turn_in.Asks(turn_in:, ..) =
    turned_in(tables:, tradeskills: [
      tradeskill_learn_support.held_active(12, 0),
    ])
    as "the player holds tradeskill 12, so the store is asked"
  assert turn_in.tradeskills == [tradeskill_learn_support.held_active(12, 18)]
    as "the TradeSkillXp reward of tier 1 of tradeskill 12 gives its questXp 18"
  assert turn_in.currencies
    == [store.CurrencyChange(currency_type_id: 4, held: 0, after: 10)]
    as "the Vouchers reward of 10"
}

pub fn turn_in_without_the_tradeskill_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_receiving
  let assert quest_turn_in.Refused(effects:, ..) =
    turned_in(tables:, tradeskills: [])
    as "the player holds no tradeskill, so the turn-in is refused"
  let assert [vendor_trade.Log(level: LogWarning, text:)] = effects
    as "a warning and nothing sent"
  assert string.contains(text, "tradeskill 12,")
    as "the line names the tradeskill the reward needs"
  assert string.contains(text, "quest 2417")
}

pub fn a_failed_read_of_the_texts_fails_the_load_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  assert fixture_tables.load_deriving(rows: scenario.rows(), derivations: [
      work_order.derivation(texts: fn(_ids) { Error("the text file is gone") }),
    ])
    == Error(table_store.DerivationFailed(
      name: "WorkOrderRows",
      reason: "the text file is gone",
    ))
    as "CLAUDE.md: a table the server cannot read fails the load; the rows of the quests are joined by the texts"
}

pub fn a_retry_of_a_botched_work_order_places_the_row_like_an_accept_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- scenario.on_tables
  let taken =
    scenario.retried(
      tables:,
      asker: scenario.asker(log: [quest_support.known(quest_id:, state: 4)]),
    )
  assert taken.effects
    == [SendState(quest_id:, state: 1, objective_id: scenario.picked_row)]
    as "the retry is answered with the picked row, as the accept is"
  let assert [row] = quest_log.rows(log: taken.log, now_ms: 0)
    as "the retry stores the one row"
  let assert Some(store.ActiveQuest(placeholder_objective_id:, ..)) =
    quest_support.active_of(row:)
    as "the quest is active again"
  assert placeholder_objective_id == scenario.picked_row
    as "the stored placeholder is the picked row"
}
