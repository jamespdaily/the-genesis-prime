//// The player's turn-in of a quest, the client's 0x035D: a feature of the game connection's rule
//// (genesis_prime/connection/connection) taken from inside 0x038C with the player in the world. The
//// sequence is this module's.
////
//// ```
//// 0x35D {quest, reward, by communicator} ─▶ take(message, asker, standing, facts, progress, currencies, standings, life, ...)
////                                           ├─ refused ─▶ Refused([Log])  or  Refused([Refuse(27)])  or  Refused([Log, Refuse(57)])   nothing asked, nothing changed
////                                           └─ accepted ─▶ Asks(turn_in) ─▶ the connection asks the store (request(..))
//// the store's answer ─▶ answered(turn_in, items, currencies, answer)
////                       TurnedIn(credits, made): the log has the quest Completed, the items, the credits, the
////                                                experience and the level are saved; 0x111, the count changes,
////                                                0x1ac, 0x938 with the Level news, 0x919 and 0xDD of the credits and
////                                                of each other currency, 0x1A5 for each faction gained, then
////                                                0x35C {quest, 3, 0}, then one 0xAF of the achievement
////                                                entries it changed (none: no 0xAF)
////                       ItemsNotSaved:           Warning, nothing sent, nothing changed (the quest stays Achieved)
////                       SaveRefused(c):          Error naming c, nothing sent, nothing changed
//// a quest Achieved that no creature receives ─▶ completed_by_server(quest, asker, progress, currencies, ...)
////                                               the same refusals and Asks(turn_in), and the same answer, as a 0x35D with reward 0
//// ```
////
//// - **The server's completion** (`completed_by_server`) is a turn-in the server makes of a quest
////   `communicator.completed_by_server` names, once it is Achieved, because the client offers no
////   turn-in for it. It takes steps 2 and 3 as they are, with the state exactly Achieved (2), no
////   death check, no receiver or communicator check and no reward chosen, then the rewards
////   below: a quest with a choice row gives its fixed rows only (nothing lets the player pick,
////   and the client's rows do not say which choice the server should give), and one with a full
////   bag is refused (0x106 code 27) and stays Achieved.
//// - **The checks, in the order of the client's turn-in** (`opcode.0x35d`), each a log line
////   once per reason on the connection, because the client sends the message only from a dialog
////   it built from the same tables, so a refusal is a modified or stale client or a case this
////   server does not read; the first that fails answers:
////   1. the player is dead, over the communicator or at a creature: 0x106 code 57
////      (Player_CantDoWhileDead), as a buy answers; the client's dialog closes on death
////      (`0x140554470.communicator_dialog`), so it never sends this
////   2. the quest has no Quest2 row, or a row the client's quest reader refuses
////   3. the log's state for it is not Achieved (2), unless the quest auto-completes (Quest2
////      flags bit 0): it is then taken as `quest.can_accept` takes an accept with the log-full
////      bit masked, and goes from no entry, or a Known one, straight to Completed
////   4. the receiver: a shown creature or static object alive, not Hostile to the player, within
////      reach, whose Creature2 row receives the quest (`creature_quest.received_quest_ids`, through `quest.in_reach`);
////      with the by-communicator bit set, the communicator's check instead, and no creature is
////      needed (genesis_prime/character/quest/communicator): the quest must be Achieved, with no
////      auto-complete, and the dialog the client opens must offer it, which is flags 0x10000 with a
////      CommunicatorMessages row delivering it, or flags 8 with a receiver whose faction is not
////      Hostile to the player's current faction
////   5. the reward id: 0 only when the quest has no choice rows, else the Quest2Reward id of a
////      choice row the player is offered (`equip_requirement.offered`)
////   6. the quest has a fixed TradeSkillXp row (Quest2Reward type 4) whose TradeskillTier row names
////      a tradeskill the player holds no active entry of: refused, as the client refuses it
////      (genesis_prime/character/tradeskill/tradeskill_book)
////   Then the rewards are computed and placed: a bag with no room for an item is the one refusal
////   the player sees, 0x106 code 27 (Item_InventoryFull).
//// - **The rewards** are the quest's Quest2Reward rows of type 1 (the fixed items and the
////   chosen one), type 3 (money), the experience and the credits. The experience is the
////   quest's override, else the XpPerLevel base at the quest's level times the difficulty's
////   multiplier times the quest's experience multiplier, truncated; the credits are the
////   override when above 0, else the quest's level raised to GameFormula 530's first value
////   times the cash multiplier, plus a half, truncated, at most the currency's cap
////   (`currency.cap`), plus the amount of each type 3 row of currency 1. The other currencies
////   are the type 3 rows of any other currency the client's CurrencyType table has a row for,
////   each added to the amount held and stopped at its cap
////   (`genesis_prime/character/quest/quest_currency_reward`); a currency with no row is logged
////   once and gives nothing. The reputation is the quest's type 2 rows and Quest2 reputation columns
////   (`genesis_prime/character/reputation_standing`), saved in the same transaction; a faction
////   with no Faction2 row is logged once and gives nothing. The account currencies are the type 7
////   rows of a currency the client's AccountCurrencyType table has a row for, each currency's
////   rows added into one amount to add to the account's total
////   (`genesis_prime/character/quest/quest_account_currency_reward`); the total is shared by every
////   character of the account, so the store adds the amount to the total it holds and answers
////   with the new total, which `answered` takes. A currency with no row is logged once and gives
////   nothing. A rotation essence reward (type 10) is its rows' amounts of the day's one essence,
////   joined to the account currencies as one more change
////   (`genesis_prime/character/quest/rotation_essence_reward`); the character's level after the
////   quest's experience says which essences are open, and a level with none logs the reward once
////   and gives nothing. Reward kinds the server does not build (tradeskill kinds, contracts)
////   are logged once per kind and the turn-in goes on.
//// - **Where the items go** is `inventory.placed`: the stacks below the limit first, then the
////   lowest empty usable slots, each Item2 against the items as the one before it left them.
//// - **The roll.** An item with random stat entries is made with a word rolled when the store
////   is asked (`entropy_needed`, `rolled`, `genesis_prime/character/item/random_stat`), one for each made
////   stack, in the order of the placed items.
//// - **The save** is the whole turn-in in the one transaction of the store's request: the
////   character's row lock, the place save carrying the log with the quest Completed, the
////   experience and the level, then the credits, the items and the standings, then each other
////   currency, then the account currencies, so storage holds the whole turn-in or none of it.
//// - **The frames, in this order** (a server choice; the client needs only 0x35C last of the
////   turn-in's): 0x111 (reason 8) for each stack made, a count change for each stack grown,
////   0x1ac of kind 3 when the gain is above 0, 0x938 of the level and the Level news when it
////   rose, 0x919 and the 0xDD of the credits gained when the credits changed (`currency.total_frames`),
////   the same pair for each other currency that changed, in the order of the quest's rows, a
////   0x967 with the new total for each account currency changed (no 0xDD: the client raises its
////   own gain line, `account_currency.total_frame`), in the order of the turn-in's account changes, a
////   0x1A5 for each faction gained, then 0x35C with state 3, then the frames of the
////   held-item objectives of other quests that the reward items advanced
////   (`connection_objective.settled`, as a pickup does).
////
//// | Point | What happens |
//// |---|---|
//// | the quest's Quest2, Quest2Reward or Item2 row a check reads is missing | a logged refusal |
//// | the store changes nothing or refuses a place | a warning, nothing sent, the quest stays Achieved |
//// | the connection ends while the store works | the store finishes or rolls back; the next login loads whichever |
//// | the same message while the store works | held, then taken against the new log |
//// | the server's completion of a quest not Achieved, or one a creature receives or the communicator turns in | a logged refusal |
//// | the server's completion of a quest with a reward choice | the fixed rewards only, the quest Completed |
//// | the server's completion with no room for a reward item | 0x106 code 27, the quest stays Achieved |

import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/experience
import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/random_stat
import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_account_currency_reward
import genesis_prime/character/quest/quest_currency_reward
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/rotation_essence_reward
import genesis_prime/character/reputation_standing.{type Standings}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_trade.{
  type Effect, Log, Refuse, Send,
}
import genesis_prime/data/gap
import genesis_prime/data/kind/currency_kind
import genesis_prime/data/message/quest_turn_in as quest_turn_in_message
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  type Item2Id, GameFormulaId, Item2Id, LevelDifferentialAttributeId, Quest2Id,
  XpPerLevelId,
}
import genesis_prime/data/table/level_differential_attribute.{
  type LevelDifferentialAttribute,
}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest2_difficulty
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/xp_per_level
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type ItemsAnswer,
  type SessionEpoch, HeldItem, ItemsNotSaved, SaveRefused,
}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/unit/unit_facts.{type Facts, type OwnLife}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The id of the message this rule takes.
pub const message_id = quest_turn_in_message.message_id

/// The GameFormula row whose first float is the exponent of a quest's credits
/// (`0x1405542b0`).
const credits_formula = 530

/// The Quest2Reward rows of each quest, in record order, but for the item rows of a stand-in
/// (an Item2 whose flags hold 0x4000, which the client calls deprecated and never equips,
/// `Item:IsDeprecated` 0x14041ca70): no turn-in hands one over and no choice offers one, so
/// a quest whose choices are all stand-ins offers none. The rows left out are kept by quest,
/// as the client's own window still lists them.
type Rewards {
  Rewards(
    by_quest: Dict(Int, List(Quest2Reward)),
    withheld: Dict(Int, List(Quest2Reward)),
  )
}

/// The key of the rewards in the tables' store.
const rewards_key: table_store.DerivedKey(Rewards) =
  table_store.DerivedKey("QuestRewards")

/// The rewards as a value the tables' load builds once, under the tables' key, so a turn-in
/// reads the quest's rows without a pass over the table.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: rewards_key, build: fn(tables) {
    let #(withheld, kept) =
      list.partition(quest2_reward.all(tables), fn(reward) {
        is_stand_in(tables:, reward:)
      })
    Ok(Rewards(by_quest: by_quest(kept), withheld: by_quest(withheld)))
  })
}

/// The rows grouped by quest, each quest's rows in the order they came.
fn by_quest(rows rows: List(Quest2Reward)) -> Dict(Int, List(Quest2Reward)) {
  list.fold(list.reverse(rows), dict.new(), fn(by_quest, reward) {
    dict.upsert(by_quest, reward.quest2_id, fn(found) {
      [reward, ..option.unwrap(found, [])]
    })
  })
}

/// Whether a reward row is an item row whose item is a stand-in.
fn is_stand_in(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
) -> Bool {
  case quest_reward_kind.given_item(quest_reward_kind.of_row(reward)) {
    Ok(item) -> item_property.stand_in(tables:, item:)
    Error(Nil) -> False
  }
}

/// The Quest2Reward rows of a quest, in record order, with no stand-in item.
pub fn rewards_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Quest2Reward) {
  let Rewards(by_quest:, ..) = table_store.derived(tables:, key: rewards_key)
  result.unwrap(dict.get(by_quest, quest_id), [])
}

/// The choice rows of a quest that are stand-ins and so left out of `rewards_of`.
fn withheld_choices(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Quest2Reward) {
  let Rewards(withheld:, ..) = table_store.derived(tables:, key: rewards_key)
  result.unwrap(dict.get(withheld, quest_id), [])
  |> list.filter(is_choice)
}

/// The Quest2Reward rows of a quest the player chooses among (the choice flag), in record
/// order: a turn-in names one of them by its id.
pub fn choices_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Quest2Reward) {
  list.filter(rewards_of(tables:, quest_id:), is_choice)
}

fn is_choice(reward reward: Quest2Reward) -> Bool {
  int.bitwise_and(reward.flags, choice_flag) != 0
}

/// What the tables must hold at load for the credits: GameFormula 530.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's quest credits",
      id: credits_formula,
    ),
  ]
}

/// The checks of the client's auto-complete turn-in (`0x140553030`: `mov edx, 0xffffdfff` at
/// `0x1405530d9`): every check of an accept but the one for a full log (bit 13).
const auto_complete_checks = 0xffff_dfff

/// Quest2 flags bit 0: the quest completes without being taken.
pub const auto_complete_flag = 1

/// Quest2 flags bit 3: the quest is one the communicator turns in.
const communicable_flag = 8

/// Quest2 flags bits 0 and 2: a quest the client completes through a call from the server.
const completes_by_call_flags = 5

/// Quest2Reward flags bit 0: the row is a choice.
const choice_flag = 1

/// The client's code for a turn-in the inventory has no room for (Item_InventoryFull).
const inventory_full = 27

/// The client's code for a request a dead player makes (Player_CantDoWhileDead).
const cant_do_while_dead = 57

/// The reason the turn-in's items are shown for (Item.CodeEnumItemUpdateReason 8, Quest).
const quest_reason = 8

/// A turn-in the store is asked to save: the quest, the log with it Completed, the
/// experience and level after the gain, the credits held and the credits after the reward
/// (capped), where each item goes and the achievement entries the completion changes, with
/// their whole new words. The rule leaves the entries empty: they are made when the store is
/// asked, once the entropy that rolls the items is drawn.
pub type TurnIn {
  TurnIn(
    quest_id: Int,
    log: QuestLog,
    credited: experience.Credited,
    credits_held: Int,
    credits_after: Int,
    currencies: List(store.CurrencyChange),
    placed: List(store.Placed),
    gains: List(reputation_standing.Gain),
    account_currencies: List(store.AccountCurrencyChange),
    achievements: List(store.HeldAchievement),
  )
}

/// What the rule made of a turn-in.
pub type Taken {
  /// Refused: the effects to carry out and the log keys met so far.
  Refused(effects: List(Effect), logged: Set(String))
  /// Accepted: the turn-in to ask the store to save, the effects to carry out first (the
  /// log lines of the reward kinds left out) and the log keys met so far.
  Asks(turn_in: TurnIn, effects: List(Effect), logged: Set(String))
}

/// What the store's answer leaves.
pub type Answered {
  /// Saved: the items, currencies and account currencies after it, the effects before the
  /// experience's (the items) and after it (0x919, 0xDD, 0x35C and the 0xAF of the entries the
  /// turn-in changed).
  Saved(
    items: List(HeldItem),
    currencies: Currencies,
    account_currencies: AccountCurrencies,
    rewards: List(Effect),
    then: List(Effect),
  )
  /// Not saved: the effects (a log line), and nothing changed.
  NotSaved(effects: List(Effect))
}

/// Why a turn-in does not go on: a check broken, logged once for its `key`, or no room
/// for an item, the one refusal the player is told of.
type Stop {
  Declined(key: String, text: String)
  NoRoom
}

/// What the client's 0x035D is answered with: a refusal, or the turn-in to ask the store to
/// save. `facts` are the units as they stand now.
pub fn take(
  message message: quest_turn_in_message.QuestTurnIn,
  asker asker: quest.Asker,
  standing standing: quest.Standing,
  facts facts: Facts,
  progress progress: experience.Progress,
  currencies currencies: Currencies,
  standings standings: Standings,
  tradeskills tradeskills: List(store.HeldTradeskill),
  item_proficiencies item_proficiencies: Int,
  life life: OwnLife,
  tables tables: table_store.Tables,
  unix_seconds unix_seconds: Int,
  unix_ms unix_ms: Int,
  logged logged: Set(String),
) -> Taken {
  use <- refused_when_dead(message:, life:, logged:)
  taken_of(
    checked: checked(
      message:,
      asker:,
      standing:,
      facts:,
      progress:,
      currencies:,
      standings:,
      tradeskills:,
      item_proficiencies:,
      tables:,
      unix_seconds:,
      unix_ms:,
    ),
    logged:,
  )
}

/// What the checks' outcome is taken as: a logged refusal, the one refusal the player is
/// told of, or the turn-in to ask the store to save.
fn taken_of(
  checked checked: Result(#(TurnIn, List(#(String, String))), Stop),
  logged logged: Set(String),
) -> Taken {
  case checked {
    Error(Declined(key:, text:)) -> {
      let #(level, logged) = interaction.log_level(key:, logged:)
      Refused(effects: [Log(level:, text:)], logged:)
    }
    Error(NoRoom) -> Refused(effects: [Refuse(code: inventory_full)], logged:)
    Ok(#(turn_in, left_out)) -> {
      let #(lines, logged) =
        list.fold(left_out, #([], logged), fn(so_far, kind) {
          let #(lines, logged) = so_far
          let #(level, logged) = interaction.log_level(key: kind.0, logged:)
          #([Log(level:, text: kind.1), ..lines], logged)
        })
      Asks(turn_in:, effects: list.reverse(lines), logged:)
    }
  }
}

/// The server's completion of a quest no creature receives (`communicator.completed_by_server`),
/// taken as a turn-in of it with no reward chosen: the client's 0x035D is never sent for such a
/// quest, so the checks are the ones the server's own act needs. The quest must be in the log
/// Achieved (exactly 2: no auto-complete from another state), and the rewards are computed and
/// placed as a turn-in's. A quest with a reward choice gives its fixed rewards only: nothing
/// lets the player pick.
pub fn completed_by_server(
  quest_id quest_id: Int,
  asker asker: quest.Asker,
  progress progress: experience.Progress,
  currencies currencies: Currencies,
  standings standings: Standings,
  tradeskills tradeskills: List(store.HeldTradeskill),
  item_proficiencies item_proficiencies: Int,
  tables tables: table_store.Tables,
  unix_seconds unix_seconds: Int,
  unix_ms unix_ms: Int,
  logged logged: Set(String),
) -> Taken {
  let turning = "the server completes quest " <> int.to_string(quest_id)
  taken_of(
    checked: {
      use #(row, state) <- result.try(row_and_state(
        turning:,
        quest_id:,
        asker:,
        tables:,
      ))
      use <- bool.guard(
        when: state != 2,
        return: Error(Declined(
          key: "server state " <> int.to_string(state),
          text: turning
            <> ", whose state in the log is "
            <> int.to_string(state)
            <> " and not Achieved",
        )),
      )
      use <- bool.guard(
        when: !communicator.completed_by_server(tables:, quest: row),
        return: Error(Declined(
          key: "server completion",
          text: turning
            <> ", which a creature receives or the communicator turns in",
        )),
      )
      rewarded(
        turning:,
        row:,
        log: quest_log.complete(
          log: asker.log,
          quest_id:,
          at_seconds: unix_seconds,
        ),
        choosing: FixedRewardsOnly,
        asker:,
        progress:,
        currencies:,
        standings:,
        tradeskills:,
        item_proficiencies:,
        tables:,
        unix_ms:,
      )
    },
    logged:,
  )
}

/// The refusal of a dead player's turn-in, which the client never sends: its dialog closes
/// on death and AnswerCommunicatorQuest returns (`0x140554470.communicator_dialog`), so the
/// server answers 57 (Player_CantDoWhileDead) as it does a buy. Otherwise `next` decides.
fn refused_when_dead(
  message message: quest_turn_in_message.QuestTurnIn,
  life life: OwnLife,
  logged logged: Set(String),
  next next: fn() -> Taken,
) -> Taken {
  case
    vendor_trade.refused_when_dead(
      key: "dead player",
      text: "0x035D turns in quest "
        <> int.to_string(message.quest_id)
        <> " while the player is dead: the client sends nothing for a dead player, so the server answers "
        <> int.to_string(cant_do_while_dead),
      code: cant_do_while_dead,
      life:,
      logged:,
    )
  {
    Error(vendor_trade.Declined(effects:, logged:)) ->
      Refused(effects:, logged:)
    Ok(Nil) -> next()
  }
}

/// The turn-in the checks let through, with the reward kinds it leaves out (each a log key
/// and its line), or the first check that fails.
fn checked(
  message message: quest_turn_in_message.QuestTurnIn,
  asker asker: quest.Asker,
  standing standing: quest.Standing,
  facts facts: Facts,
  progress progress: experience.Progress,
  currencies currencies: Currencies,
  standings standings: Standings,
  tradeskills tradeskills: List(store.HeldTradeskill),
  item_proficiencies item_proficiencies: Int,
  tables tables: table_store.Tables,
  unix_seconds unix_seconds: Int,
  unix_ms unix_ms: Int,
) -> Result(#(TurnIn, List(#(String, String))), Stop) {
  let quest_id = message.quest_id
  let turning = "0x035D turns in quest " <> int.to_string(quest_id)
  use #(row, state) <- result.try(row_and_state(
    turning:,
    quest_id:,
    asker:,
    tables:,
  ))
  use log <- result.try(case message.by_communicator != 0 {
    True ->
      by_communicator_allows(
        turning:,
        row:,
        state:,
        asker:,
        tables:,
        unix_seconds:,
      )
    False ->
      state_allows(turning:, row:, state:, asker:, tables:, unix_seconds:)
  })
  use <- bool.guard(
    when: message.by_communicator == 0
      && !quest.in_reach(
      quest_id:,
      quest_ids: creature_quest.received_quest_ids,
      standing:,
      facts:,
      tables:,
    ),
    return: Error(Declined(
      key: "no receiver",
      text: turning
        <> " with no shown creature that receives it alive, not Hostile and within reach",
    )),
  )
  rewarded(
    turning:,
    row:,
    log:,
    choosing: Chosen(reward_id: message.reward_id),
    asker:,
    progress:,
    currencies:,
    standings:,
    tradeskills:,
    item_proficiencies:,
    tables:,
    unix_ms:,
  )
}

/// The quest's Quest2 row and the state the log holds for it, or the check of a quest the
/// client's reader refuses.
fn row_and_state(
  turning turning: String,
  quest_id quest_id: Int,
  asker asker: quest.Asker,
  tables tables: table_store.Tables,
) -> Result(#(Quest2, Int), Stop) {
  use known <- result.try(
    quest_row.quest_of(tables:, id: quest_id)
    |> result.map_error(fn(error) {
      case error {
        quest_row.NoQuestRow ->
          Declined(
            key: "unknown quest",
            text: turning <> ", which has no Quest2 row",
          )
        quest_row.NoObjectiveRow(objective_id:) ->
          Declined(
            key: "quest row",
            text: turning
              <> ", whose QuestObjective row "
              <> int.to_string(objective_id)
              <> " is missing",
          )
      }
    }),
  )
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
    as "a quest the client's rows read has its Quest2 row"
  Ok(#(
    row,
    quest_view.state(view: quest_log.view(log: asker.log), quest: known),
  ))
}

/// How a turn-in picks among a quest's reward choices: the player's 0x035D names a Quest2Reward
/// id (0 when the quest has no choice rows), and the server's own completion names none, so it
/// gives the fixed rows alone.
type Choosing {
  Chosen(reward_id: Int)
  FixedRewardsOnly
}

/// The turn-in of a quest whose state allows it, with the rewards computed and placed: the
/// reward `choosing` picks among the choice rows, the fixed rows, the items placed in the
/// bag, the credits and the experience; with the reward kinds it leaves out (each a log key
/// and its line), or the first check that fails.
fn rewarded(
  turning turning: String,
  row row: Quest2,
  log log: QuestLog,
  choosing choosing: Choosing,
  asker asker: quest.Asker,
  progress progress: experience.Progress,
  currencies currencies: Currencies,
  standings standings: Standings,
  tradeskills tradeskills: List(store.HeldTradeskill),
  item_proficiencies item_proficiencies: Int,
  tables tables: table_store.Tables,
  unix_ms unix_ms: Int,
) -> Result(#(TurnIn, List(#(String, String))), Stop) {
  let quest_id = row.id
  let rows = rewards_of(tables:, quest_id:)
  let #(choices, fixed) = list.partition(rows, is_choice)
  use chosen <- result.try(case choosing {
    FixedRewardsOnly -> Ok(None)
    Chosen(reward_id:) ->
      chosen_reward(
        turning:,
        reward_id:,
        choices:,
        withheld: withheld_choices(tables:, quest_id:),
        asker:,
        progress:,
        item_proficiencies:,
        tables:,
      )
  })
  use <- bool.guard(
    when: list.any(fixed, fn(reward) {
      case tradeskill_book.needed_by(tables:, reward:) {
        Ok(tradeskill_id) ->
          !tradeskill_book.holds(book: tradeskills, tradeskill_id:)
        Error(Nil) -> False
      }
    }),
    return: Error(Declined(
      key: "tradeskill reward",
      text: turning
        <> ", which has a fixed tradeskill experience reward of a tradeskill the player does not hold active, which the client refuses",
    )),
  )
  let given =
    list.append(fixed, option.unwrap(option.map(chosen, fn(row) { [row] }), []))
  use placed <- result.try(place_items(
    turning:,
    given:,
    asker:,
    tables:,
    unix_ms:,
  ))
  let credits_held =
    currency.held(currencies:, currency_type_id: currency.credits_type)
  let credits_after =
    currency.added(
      held: credits_held,
      paid: credits_paid(row:, given:, tables:),
      cap: currency.cap(tables:, currency_type_id: currency.credits_type),
    )
  let credited =
    experience.gained(
      progress:,
      gain: experience_paid(row:, level: progress.level, tables:),
      kind: experience.quest_kind,
      unit_id: 0,
      tables:,
    )
  let other_currencies =
    quest_currency_reward.rewarded(tables:, given:, held: currencies)
  let essence =
    rotation_essence_reward.rewarded(
      tables:,
      given:,
      level: credited.progress.level,
      reset_time: quest_log.told_reset(log:),
    )
  let account_currencies =
    quest_account_currency_reward.rewarded(tables:, given:)
    |> quest_account_currency_reward.joined(essence: essence.changes)
  let reputation =
    reputation_standing.rewarded(tables:, row:, given:, standings:)
  Ok(#(
    TurnIn(
      quest_id:,
      log:,
      credited:,
      credits_held:,
      credits_after:,
      currencies: other_currencies.changes,
      placed:,
      gains: reputation.gains,
      account_currencies: account_currencies.changes,
      achievements: [],
    ),
    list.append(
      left_out(
        quest_id:,
        row:,
        given:,
        currencies_left: list.append(
          other_currencies.left_out,
          account_currencies.left_out,
        ),
        essence_left: essence.left_out != [],
      ),
      list.map(reputation.without_row, fn(faction2_id) {
        #(
          "reputation faction",
          "quest "
            <> int.to_string(quest_id)
            <> " rewards reputation with faction "
            <> int.to_string(faction2_id)
            <> ", which has no Faction2 row; the turn-in goes on without it",
        )
      }),
    ),
  ))
}

/// The check of a quest the log holds in a state other than Achieved.
fn not_achieved(turning turning: String, state state: Int) -> Stop {
  Declined(
    key: "state " <> int.to_string(state),
    text: turning
      <> ", whose state in the log is "
      <> int.to_string(state)
      <> " and not Achieved",
  )
}

/// The log with the quest Completed, when its state allows a turn-in: Achieved (2), or, for
/// a quest that completes without being taken (Quest2 flags bit 0), no entry, a Known one or
/// a Completed one (the quest repeats) that passes the accept's checks but the one for a full
/// log.
fn state_allows(
  turning turning: String,
  row row: Quest2,
  state state: Int,
  asker asker: quest.Asker,
  tables tables: table_store.Tables,
  unix_seconds unix_seconds: Int,
) -> Result(QuestLog, Stop) {
  let completed =
    quest_log.complete(
      log: asker.log,
      quest_id: row.id,
      at_seconds: unix_seconds,
    )
  let declined = fn(why) {
    Declined(key: "auto-complete", text: turning <> ", which " <> why)
  }
  case state, int.bitwise_and(row.flags, auto_complete_flag) != 0 {
    2, _ -> Ok(completed)
    1, _ -> Error(not_achieved(turning:, state:))
    _, False -> Error(not_achieved(turning:, state:))
    _, True ->
      case
        quest.can_accept(
          tables:,
          quest: row,
          asker:,
          mask: auto_complete_checks,
        )
      {
        Ok(quest.Acceptable) -> Ok(completed)
        Ok(quest.Refused(code:)) ->
          Error(declined(
            "completes without being taken, but the accept's checks refuse it with code "
            <> int.to_string(code),
          ))
        Ok(quest.NotRead(gap:)) ->
          Error(declined(
            "completes without being taken, but its checks need "
            <> quest.describe_gap(gap:),
          ))
        Error(error) ->
          Error(declined(
            "completes without being taken, but its checks cannot be read: "
            <> quest.describe(error:),
          ))
      }
  }
}

/// The log with the quest Completed, when the communicator turns it in: the quest is
/// Achieved (2), as `0x14043c700` requires before it opens the dialog, and
/// `communicator.turn_in` allows it. The communicator does not complete a quest that
/// completes without being taken: the client's path for it needs a side-list entry only a
/// call from the server makes, and the server sends no call.
fn by_communicator_allows(
  turning turning: String,
  row row: Quest2,
  state state: Int,
  asker asker: quest.Asker,
  tables tables: table_store.Tables,
  unix_seconds unix_seconds: Int,
) -> Result(QuestLog, Stop) {
  use <- bool.guard(
    when: state != 2,
    return: Error(Declined(
      key: "state " <> int.to_string(state),
      text: turning
        <> " by the communicator, whose state in the log is "
        <> int.to_string(state)
        <> " and not Achieved"
        <> case
        int.bitwise_and(row.flags, communicable_flag) != 0
        && int.bitwise_and(row.flags, completes_by_call_flags) != 0
      {
        True ->
          ", and with flag 1 or 4 it completes over the communicator only through a side-list entry a call from the server makes, which the server does not send"
        False -> ""
      },
    )),
  )
  case communicator.turn_in(quest: row, asker:, tables:) {
    Ok(Nil) ->
      Ok(quest_log.complete(
        log: asker.log,
        quest_id: row.id,
        at_seconds: unix_seconds,
      ))
    Error(refusal) ->
      Error(Declined(
        key: communicator.key(refusal:),
        text: turning
          <> " by the communicator, "
          <> communicator.describe(refusal:),
      ))
  }
}

/// The choice rows the player is offered: the rows the wearer may equip, or the first row
/// when no row is offered (as the client's dialog shows it); none for no choice rows.
pub fn offered_choices(
  tables tables: table_store.Tables,
  choices choices: List(Quest2Reward),
  wearer wearer: Wearer,
) -> List(Quest2Reward) {
  case choices {
    [] -> []
    [first, ..] ->
      case
        list.filter(choices, fn(reward) {
          equip_requirement.offered(tables:, reward:, wearer:)
        })
      {
        [] -> [first]
        offered -> offered
      }
  }
}

/// The choice row the reward id names: none when the quest has no choice rows (and the id
/// is 0), else one of the rows the player is offered, which are the rows the wearer may
/// equip, or the first row when no row is offered (as the client's dialog shows it). A quest
/// whose choice rows are all stand-ins offers none, yet the client's window lists them: the id
/// of one of those gives nothing and the turn-in goes on.
fn chosen_reward(
  turning turning: String,
  reward_id reward_id: Int,
  choices choices: List(Quest2Reward),
  withheld withheld: List(Quest2Reward),
  asker asker: quest.Asker,
  progress progress: experience.Progress,
  item_proficiencies item_proficiencies: Int,
  tables tables: table_store.Tables,
) -> Result(Option(Quest2Reward), Stop) {
  let refused = fn(why) {
    Error(Declined(
      key: "reward choice",
      text: turning
        <> " with reward id "
        <> int.to_string(reward_id)
        <> ", "
        <> why,
    ))
  }
  let wearer =
    Wearer(
      faction_id: asker.factions.current,
      level: progress.level,
      player: asker.player,
      item_proficiencies:,
      checker: asker.checker,
    )
  case choices {
    [] ->
      case reward_id {
        0 -> Ok(None)
        _ ->
          case list.any(withheld, fn(reward) { reward.id == reward_id }) {
            True -> Ok(None)
            False -> refused("which the quest has no choice for")
          }
      }
    _ -> {
      let offered = offered_choices(tables:, choices:, wearer:)
      case list.find(offered, fn(reward) { reward.id == reward_id }) {
        Ok(reward) -> Ok(Some(reward))
        Error(Nil) -> refused("which is not a choice the player is offered")
      }
    }
  }
}

/// The experience the quest gives (`0x1405534b0`): 0 when the XpPerLevel row of the quest's
/// level, the LevelDifferentialAttribute row of the difference to the player's level
/// (`level_differential`) or the Quest2Difficulty row is missing; else the quest's override
/// when it has one, else the base per level times the difficulty's multiplier times the
/// difference's, truncated.
fn experience_paid(
  row row: Quest2,
  level level: Int,
  tables tables: table_store.Tables,
) -> Int {
  case
    xp_per_level.get(tables:, id: XpPerLevelId(row.con_level)),
    level_differential(tables:, difference: row.con_level - level),
    quest2_difficulty.get(tables:, id: quest2.quest2_difficulty_id(row))
  {
    Ok(per_level), Ok(differential), Ok(difficulty) ->
      case row.reward_xp_override {
        0 ->
          float.truncate(
            int.to_float(per_level.base_quest_xp_per_level)
            *. difficulty.xp_multiplier
            *. differential.quest_xp_multiplier,
          )
        override -> override
      }
    _, _, _ -> 0
  }
}

/// The LevelDifferentialAttribute row of a level difference (`0x1404cd1b0`): the difference
/// kept between the table's smallest and largest `levelDifferentialValue` (compared as signed
/// numbers), the row with that value, else row 1.
fn level_differential(
  tables tables: table_store.Tables,
  difference difference: Int,
) -> Result(LevelDifferentialAttribute, Nil) {
  let rows = level_differential_attribute.all(tables)
  let values = list.map(rows, fn(row) { row.level_differential_value })
  let kept = case values {
    [] -> difference
    [first, ..rest] ->
      difference
      |> int.max(list.fold(rest, first, int.min))
      |> int.min(list.fold(rest, first, int.max))
  }
  case list.find(rows, fn(row) { row.level_differential_value == kept }) {
    Ok(row) -> Ok(row)
    Error(Nil) ->
      level_differential_attribute.get(
        tables:,
        id: LevelDifferentialAttributeId(1),
      )
  }
}

/// The credits the quest pays (`0x1405535d0`, `0x1405542b0`): the quest's override when above
/// 0, else its level raised to GameFormula 530's first float times the difficulty's cash
/// multiplier, plus a half, truncated (0 with no difficulty row); plus the amount of each
/// reward row of money in currency 1.
fn credits_paid(
  row row: Quest2,
  given given: List(Quest2Reward),
  tables tables: table_store.Tables,
) -> Int {
  let quest_paid = case row.reward_cash_override > 0 {
    True -> row.reward_cash_override
    False ->
      case
        quest2_difficulty.get(tables:, id: quest2.quest2_difficulty_id(row))
      {
        Ok(difficulty) -> {
          let assert Ok(formula) =
            game_formula.get(tables:, id: GameFormulaId(credits_formula))
            as "the load requires GameFormula row 530"
          let assert Ok(raised) =
            float.power(int.to_float(row.con_level), formula.datafloat0)
            as "no Quest2 row holds a conLevel with bit 31 set (the generator's column-sign check), so the base is not negative and its power is a number"
          float.truncate(raised *. difficulty.cash_reward_multiplier +. 0.5)
        }
        Error(Nil) -> 0
      }
  }
  list.fold(given, quest_paid, fn(total, reward) {
    case is_credits(reward) {
      True -> total + reward.object_amount
      False -> total
    }
  })
}

/// Whether the reward row is money of currency 1, the credits.
fn is_credits(reward: Quest2Reward) -> Bool {
  quest_reward_kind.of_row(reward)
  == quest_reward_kind.Money(currency: currency_kind.Credits)
}

/// Where each item the rewards give goes: the amounts of one Item2 added together, placed
/// in order of first appearance, each against the items as the one before it left them.
/// `NoRoom` when an Item2 does not fit.
fn place_items(
  turning turning: String,
  given given: List(Quest2Reward),
  asker asker: quest.Asker,
  tables tables: table_store.Tables,
  unix_ms unix_ms: Int,
) -> Result(List(store.Placed), Stop) {
  let wanted =
    list.fold(given, [], fn(wanted, reward) {
      case quest_reward_kind.given_item(quest_reward_kind.of_row(reward)) {
        Error(Nil) -> wanted
        Ok(item2_id) ->
          case list.key_find(wanted, item2_id.value) {
            Ok(amount) ->
              list.key_set(
                wanted,
                item2_id.value,
                amount + reward.object_amount,
              )
            Error(Nil) ->
              list.append(wanted, [#(item2_id.value, reward.object_amount)])
          }
      }
    })
  use size <- result.try(
    inventory.size(items: asker.checker.items, tables:)
    |> result.map_error(fn(refusal) {
      Declined(
        key: "bags",
        text: turning
          <> ", whose bags are not read: "
          <> inventory.describe(refusal:),
      )
    }),
  )
  list.try_fold(wanted, #(asker.checker.items, []), fn(so_far, want) {
    let #(working, placed) = so_far
    let #(item2_id, amount) = want
    use limit <- result.try(
      item_property.stack_limit(tables:, item2_id:)
      |> result.map(option.unwrap(_, 1))
      |> result.map_error(fn(error) {
        Declined(
          key: "item " <> int.to_string(item2_id),
          text: turning
            <> ", whose reward item is not read: "
            <> item_property.describe(error:),
        )
      }),
    )
    use charges <- result.try(
      item_property.max_charges(tables:, item2_id:)
      |> result.map_error(fn(error) {
        Declined(
          key: "item " <> int.to_string(item2_id),
          text: turning
            <> ", whose reward item is not read: "
            <> item_property.describe(error:),
        )
      }),
    )
    use expires_at_unix_ms <- result.try(
      item_expiry.made_at(
        tables:,
        item2_id: Item2Id(item2_id),
        kept: None,
        now_unix_ms: unix_ms,
      )
      |> result.map_error(fn(error) {
        Declined(
          key: "item " <> int.to_string(item2_id),
          text: turning
            <> ", whose reward item is not read: "
            <> item_property.describe(error:),
        )
      }),
    )
    case
      inventory.placed(
        items: working,
        item2_id: Item2Id(item2_id),
        size:,
        limit:,
        wanted: amount,
        words: store.ItemWords(
          ..store.plain_words,
          charges:,
          expires_at_unix_ms:,
        ),
      )
    {
      Error(Nil) -> Error(NoRoom)
      Ok(#(grow, make)) ->
        Ok(
          #(after(items: working, item2_id: Item2Id(item2_id), grow:, make:), [
            store.Placed(item2_id: Item2Id(item2_id), grow:, make:),
            ..placed
          ]),
        )
    }
  })
  |> result.map(fn(done) { list.reverse(done.1) })
}

/// The items after stacks grow and new stacks are made (a made stack has no guid yet, 0).
fn after(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> List(HeldItem) {
  list.append(
    inventory.grown(items:, grow:),
    list.map(make, fn(stack) {
      HeldItem(
        item_guid: 0,
        item2_id:,
        location: stack.location,
        bag_index: stack.bag_index,
        stack_count: stack.stack_count,
        words: stack.words,
      )
    }),
  )
}

/// The reward kinds the quest has that the server does not build, one line for each kind (its
/// log key and text), in the order of `kinds`.
fn left_out(
  quest_id quest_id: Int,
  row row: Quest2,
  given given: List(Quest2Reward),
  currencies_left currencies_left: List(Int),
  essence_left essence_left: Bool,
) -> List(#(String, String)) {
  let kinds_given = list.map(given, quest_reward_kind.of_row)
  let has = fn(left: Left) {
    list.any(kinds_given, fn(kind) { left_of(kind) == left })
  }
  let line = fn(kind: String) {
    "quest "
    <> int.to_string(quest_id)
    <> " has "
    <> kind
    <> " the server does not give; the turn-in goes on without it"
  }
  let kinds = [
    #(
      currencies_left != [],
      #("currency reward", line("a reward of a currency but credits")),
    ),
    #(
      essence_left,
      #("rotation essence reward", line("a rotation essence reward")),
    ),
    #(
      has(TradeskillLeft),
      #("tradeskill reward kind", line("a tradeskill reward")),
    ),
    #(
      int.bitwise_and(row.flags, quest.contract_flag) != 0,
      #("contract reward", line("a contract reward")),
    ),
  ]
  let unknown = list.filter_map(kinds_given, quest_reward_kind.unread_type)
  let known =
    list.filter_map(kinds, fn(kind) {
      case kind.0 {
        True -> Ok(kind.1)
        False -> Error(Nil)
      }
    })
  case unknown {
    [] -> known
    [type_number, ..] ->
      list.append(known, [
        #(
          "unknown reward type",
          "quest "
            <> int.to_string(quest_id)
            <> " has a reward of type "
            <> int.to_string(type_number)
            <> ", which the client's tables do not name for the server; the turn-in goes on without it",
        ),
      ])
  }
}

/// The reward kinds the server leaves out, one for each line `left_out` gives.
type Left {
  TradeskillLeft
  NotLeft
}

/// Which left-out line a reward kind belongs to: money, account currency, rotation essence,
/// items, reputation and the unread types have none (an unread type has its own line; money of
/// a currency but credits is left out only when `quest_currency_reward` leaves it out, an
/// account currency only when `quest_account_currency_reward` leaves it out, and rotation
/// essence only when `rotation_essence_reward` leaves it out, which `left_out` is told).
fn left_of(kind: quest_reward_kind.Kind) -> Left {
  case kind {
    quest_reward_kind.Money(_) -> NotLeft
    quest_reward_kind.AccountCurrency -> NotLeft
    quest_reward_kind.RotationEssence -> NotLeft
    quest_reward_kind.TradeskillExperience
    | quest_reward_kind.TradeskillGrant -> TradeskillLeft
    quest_reward_kind.Item(_)
    | quest_reward_kind.Reputation
    | quest_reward_kind.Unread(_) -> NotLeft
  }
}

/// The bytes of entropy the turn-in needs to roll the stats of the items it makes: the roll
/// of each made stack, in the order of the placed items.
pub fn entropy_needed(
  turn_in turn_in: TurnIn,
  tables tables: table_store.Tables,
) -> Int {
  list.fold(turn_in.placed, 0, fn(sum, one) {
    sum
    + random_stat.stacks_bytes(
      tables:,
      item2_id: one.item2_id.value,
      stacks: one.make,
    )
  })
}

/// The turn-in with each made stack rolled from `entropy`, which is `entropy_needed` long.
pub fn rolled(
  turn_in turn_in: TurnIn,
  tables tables: table_store.Tables,
  entropy entropy: BitArray,
) -> TurnIn {
  let #(_, placed) =
    list.map_fold(turn_in.placed, entropy, fn(left, one) {
      let #(make, left) =
        random_stat.roll_stacks(
          tables:,
          item2_id: one.item2_id.value,
          stacks: one.make,
          entropy: left,
        )
      #(left, store.Placed(..one, make:))
    })
  TurnIn(..turn_in, placed:)
}

/// The request that asks the store to save the turn-in with the place save. The account
/// currencies go in ascending order of their AccountCurrencyType id, so every turn-in locks the
/// account's rows in the same order.
pub fn request(
  turn_in turn_in: TurnIn,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
  save_sequence save_sequence: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
  place place: Place,
  health health: Option(Int),
  path_experience path_experience: store.PathExperience,
  quests quests: List(store.QuestRow),
  action_sets action_sets: store.ActionSets,
) -> store.Request {
  store.Items(store.TurnInQuest(
    account_id:,
    character_id:,
    session_epoch:,
    save_sequence:,
    saved_at_unix_ms:,
    place:,
    health:,
    experience: turn_in.credited.progress.experience,
    rest_experience: turn_in.credited.progress.rest_experience,
    path_experience:,
    level: turn_in.credited.progress.level,
    quests:,
    action_sets:,
    credits_held: turn_in.credits_held,
    credits_after: turn_in.credits_after,
    currencies: turn_in.currencies,
    placed: turn_in.placed,
    reputations: reputation_standing.saved(gains: turn_in.gains),
    account_currencies: list.sort(turn_in.account_currencies, fn(a, b) {
      int.compare(a.account_currency_type_id, b.account_currency_type_id)
    }),
    achievements: turn_in.achievements,
  ))
}

/// What the store's answer leaves. Only the three answers to a turn-in come: the others are
/// answers to other requests, and the connection takes them as an answer it did not ask for.
/// A saved turn-in sets each account total it changed to the total the store answers with, not
/// to the sum the rule computed: the account's row is shared and the store is its arbiter. An
/// account currency the turn-in did not change keeps the total held. Each account currency
/// changed is told to the client as one 0x967 with that total (`account_currency.total_frame`),
/// in the order of the turn-in's rows.
pub fn answered(
  turn_in turn_in: TurnIn,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  account_currencies account_currencies: AccountCurrencies,
  answer answer: ItemsAnswer,
  now_unix_ms now_unix_ms: Int,
) -> Answered {
  case answer {
    store.TurnedIn(credits:, made:, account_currencies: totals) -> {
      let grow = list.flat_map(turn_in.placed, fn(one) { one.grow })
      let credits_held =
        currency.held(currencies:, currency_type_id: currency.credits_type)
      let changes = case credits != credits_held {
        True -> [
          store.CurrencyChange(
            currency_type_id: currency.credits_type,
            held: credits_held,
            after: credits,
          ),
          ..turn_in.currencies
        ]
        False -> turn_in.currencies
      }
      let account_currencies =
        account_currency.saved(account_currencies:, totals:)
      Saved(
        items: list.append(inventory.grown(items:, grow:), made),
        currencies: list.fold(changes, currencies, fn(held, change) {
          currency.with_amount(
            currencies: held,
            currency_type_id: change.currency_type_id,
            total: change.after,
          )
        }),
        account_currencies:,
        rewards: list.map(
          list.append(
            list.map(made, fn(stack) {
              item_frame.held_item_frame(
                item: stack,
                now_unix_ms:,
                reason: quest_reason,
              )
            }),
            list.map(grow, fn(growth) {
              item_frame.count_changed_frame(
                guid: growth.item_guid,
                count: growth.new_count,
                reason: quest_reason,
              )
            }),
          ),
          Send,
        ),
        then: list.map(
          list.flat_map(changes, fn(change) {
            currency.total_frames(
              currency_type_id: change.currency_type_id,
              before: change.held,
              total: change.after,
            )
          })
            |> list.append(
              list.map(turn_in.account_currencies, fn(change) {
                account_currency.total_frame(
                  account_currency_type_id: change.account_currency_type_id,
                  total: account_currency.held(
                    account_currencies:,
                    account_currency_type_id: change.account_currency_type_id,
                  ),
                )
              }),
            )
            |> list.append(reputation_standing.frames(gains: turn_in.gains))
            |> list.append([
              quest_log.quest_state_frame(
                quest_id: turn_in.quest_id,
                state: 3,
                objective_id: 0,
              ),
            ])
            |> list.append(achievement_book.update_frames(
              changes: turn_in.achievements,
            )),
          Send,
        ),
      )
    }
    ItemsNotSaved ->
      NotSaved([
        Log(
          level: LogWarning,
          text: not_turned_in(turn_in:)
            <> " was not saved: the character's rows were not as the turn-in held them, or a later login took its place; nothing changed",
        ),
      ])
    SaveRefused(constraint:) ->
      NotSaved([
        Log(
          level: LogError,
          text: not_turned_in(turn_in:)
            <> " was not saved: the store refused the change by the constraint "
            <> constraint
            <> "; nothing changed",
        ),
      ])
    store.ItemsSaved
    | store.ItemMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.CurrencySet(..) ->
      panic as "the store answers a turn-in with TurnedIn, ItemsNotSaved or SaveRefused"
  }
}

/// Which turn-in a log line is about.
pub fn not_turned_in(turn_in turn_in: TurnIn) -> String {
  "the turn-in of quest " <> int.to_string(turn_in.quest_id)
}

/// What the turn-in does not do that the client does, apart from the reward kinds
/// `left_out` logs.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest turn-in",
      missing: "a communicator quest of flag 1 or 4 that completes without being taken: the client's path needs a side-list entry a call from the server makes, and the server sends no call",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the standing a faction starts at before any change: the client's value comes from a call no decode has read, so the server starts it at 0",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the client's check of the faction before it gives a Quest2 column's reputation (an unread call on the player's reputation object, `0x140665c80`), which can hide the reward: the server gives the column for every faction",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "a limit on a standing and the levels it passes (ReputationLevel, ReputationBoundryWarning): the client's levels are not read, so the server keeps no limit; and a change for the faction of the player's own unit, which the client ignores, is sent as any other",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "a quest reward of a currency the client's currency table has no row for (types 0, 8 and 15 or more): the client keeps only types 1 to 14, so the server logs the reward once and gives nothing",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the Signature and essence parts of an account currency gain: the 0x967 carries 0 in both bonus words, which the client reads as none, so its \"You receive\" line never names a Signature or an essence part; and the second bonus word's meaning on its own is unread",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the arguments of the first-OmniBits message the client raises for the first gain of account currency 6 are untraced, so the first live gain of it may show a message the server cannot vouch for",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "a cap on an account currency: the client's AccountCurrencyType table has no cap column, so the server sets none; a total past the 64-bit range fails inside the database, the whole turn-in rolls back, the store's worker ends and is not restarted, the turn-in's answer is lost and the player's connection ends (reason 8); the next login opens a new worker. The largest type 7 amount in the client's table is 5000",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the account totals a login holds are a snapshot: a turn-in still in flight on a connection a new login of the account took over can be saved after the new login loaded, and the new login holds a total too low for that currency until its own turn-in of it or its next login; the storage is exact and nothing is decided from the held total",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "no retail capture of an account currency reward was checked: the amounts are the client's Quest2Reward rows, and the order of the rows of one currency is the server's own choice",
    ),
  ]
}
