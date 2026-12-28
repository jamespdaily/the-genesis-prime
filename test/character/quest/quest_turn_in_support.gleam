//// What the quest turn-in tests share: the quest of the client's rows a turn-in is taken
//// for, Dorian Walker (Creature2 74812) in reach as its receiver, and the rule's inputs.
//// The expected values are in the tests, each from the client's rows and code.
////
//// - Quest 10520 is the quest Dorian Walker receives (his `questIdReceive00`): five
////   objectives (QuestObjective 21294 to 21298), no Quest2Reward row, difficulty 6 and
////   an experience override of 1055.
//// - Another quest is turned in at him once a row of his `questIdReceive01` names it.

import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/experience.{Progress}
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/character/quest/quest.{type Asker, Asker}
import genesis_prime/character/quest/quest_turn_in.{type Taken}
import genesis_prime/character/reputation_standing
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_trade.{type Effect}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn} as quest_turn_in_message
import genesis_prime/data/table/id.{Quest2Id, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward.{type Quest2Reward, Quest2Reward}
import genesis_prime/platform/store/store.{type HeldItem, type QuestRow}
import genesis_prime/shared/quest/prerequisite.{type Factions, Factions}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/life/player_life.{type Life}
import genesis_prime/unit/sight/shown
import gleam/int
import gleam/list
import gleam/set.{type Set}
import shared/quest/prerequisite_support
import support/character_intent_support
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{type Cell, Integer}
import support/quest_entry_support
import support/quest_support
import support/quest_walker_support
import support/tradeskill_learn_support
import support/vendor_support
import unit/life/player_life_support

/// The Unix seconds a turn-in is taken at.
pub const unix_seconds = 1_700_000_000

/// The unit of Dorian Walker in `quest_walker_support.walker`'s picture.
pub const walker_unit = 40

/// Everything a turn-in reads, with Dorian Walker in reach, the player at level 1 with no
/// experience and no rested pool, no credits and no tradeskill, a race 3, class 5 Exile in World 870 and zone
/// 1411 under 1305 under 1304, alive, and quest 10520 Achieved; each test changes what it is
/// about.
pub type Scene {
  Scene(
    quest_id: Int,
    reward_id: Int,
    by_communicator: Int,
    log: List(QuestRow),
    items: List(HeldItem),
    level: Int,
    experience: Int,
    rest_experience: Int,
    credits: Int,
    other_currencies: List(store.HeldCurrency),
    reputations: List(store.HeldReputation),
    tradeskills: List(store.HeldTradeskill),
    reward_tracks: List(store.HeldRewardTrack),
    entry_tables: table_store.Tables,
    picture: shown.Picture,
    proficiencies: Int,
    logged: Set(String),
    world_id: Int,
    zones: List(Int),
    class_id: Int,
    race_id: Int,
    factions: Factions,
    life: Life,
    /// The active perks of the player's guild.
    perks: List(Int),
  )
}

/// A turn-in of quest `quest_id` that the log holds Achieved, with reward id 0, the player holding
/// no reward track row and the log read on the fixture tables (`entry_tables`).
pub fn scene(quest_id quest_id: Int) -> Scene {
  scene_holding(quest_id:, log: [achieved(quest_id:)])
}

/// `scene` with this log, for a quest the fixture's own `achieved` row cannot be built for.
fn scene_holding(quest_id quest_id: Int, log log: List(QuestRow)) -> Scene {
  Scene(
    quest_id:,
    reward_id: 0,
    by_communicator: 0,
    log:,
    items: [],
    level: 1,
    experience: 0,
    rest_experience: 0,
    credits: 0,
    other_currencies: [],
    reputations: [],
    tradeskills: [],
    reward_tracks: [],
    entry_tables: character_tables.shared(),
    picture: quest_walker_support.walker(gap: 1.0, alive: True, hostile: False),
    proficiencies: 0,
    logged: set.new(),
    world_id: 870,
    zones: [1411, 1305, 1304],
    class_id: 5,
    race_id: 3,
    factions: Factions(current: 167, base: 167),
    life: player_life_support.alive(),
    perks: [],
  )
}

/// A turn-in of the contract `quest_id` with the Protostar Contract Dispenser (Creature2 69721)
/// `gap` meters from the player's edge, alive and not Hostile.
pub fn at_dispenser(quest_id quest_id: Int, gap gap: Float) -> Scene {
  at_the_dispenser(scene: scene(quest_id:), gap:)
}

fn at_the_dispenser(scene scene: Scene, gap gap: Float) -> Scene {
  Scene(
    ..scene,
    picture: quest_walker_support.creature(
      creature_id: 69_721,
      gap:,
      alive: True,
      hostile: False,
    ),
  )
}

/// The same turn-in on these tables, which hold the quest the fixture may lack: the log row is
/// Achieved with every objective of the table's Quest2 row done, and the log is read on them.
pub fn at_dispenser_in(
  quest_id quest_id: Int,
  tables tables: table_store.Tables,
) -> Scene {
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
    as "the tables hold the quest"
  let objectives =
    list.count(
      [
        row.objective0,
        row.objective01,
        row.objective02,
        row.objective03,
        row.objective04,
        row.objective05,
      ],
      fn(objective) { objective != 0 },
    )
  let held =
    quest_support.active(
      quest_id:,
      state: 2,
      placeholder: 0,
      tracked: False,
      done_mask: int.bitwise_shift_left(1, objectives) - 1,
      progress: list.repeat(1, objectives),
    )
  Scene(
    ..at_the_dispenser(scene: scene_holding(quest_id:, log: [held]), gap: 1.0),
    entry_tables: tables,
  )
}

/// The saved row of a quest the player holds Achieved (state 2) with every objective done.
pub fn achieved(quest_id quest_id: Int) -> QuestRow {
  let objectives = quest_support.objective_count(quest_id:)
  quest_support.active(
    quest_id:,
    state: 2,
    placeholder: 0,
    tracked: False,
    done_mask: int.bitwise_shift_left(1, objectives) - 1,
    progress: list.repeat(1, objectives),
  )
}

/// A stack of Item2 `item2_id` in the inventory (location 1).
pub fn in_bag(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
  count count: Int,
) -> HeldItem {
  vendor_support.in_bag(guid:, item2_id:, index:, count:)
}

/// The credits held as the currencies the rule reads.
pub fn credits(total total: Int) -> Currencies {
  vendor_support.credits(total:)
}

/// The account currency totals of a player whose account holds none.
pub fn no_account_currencies() -> AccountCurrencies {
  account_currency.from_held(held: [])
}

/// The currencies the scene's player holds: the credits and the other currencies.
pub fn held_currencies(scene scene: Scene) -> Currencies {
  list.fold(
    scene.other_currencies,
    credits(total: scene.credits),
    fn(held, row) {
      currency.with_amount(
        currencies: held,
        currency_type_id: row.currency_type_id,
        total: row.amount,
      )
    },
  )
}

/// The 0x35D the scene's player sends.
pub fn body(scene scene: Scene) -> BitArray {
  let assert Ok(body) =
    quest_turn_in_message.encode(QuestTurnIn(
      quest_id: scene.quest_id,
      reward_id: scene.reward_id,
      by_communicator: scene.by_communicator,
    ))
    as "a quest and a reward of 15 bits and one bit fit the message"
  body
}

/// What the scene's turn-in is taken as, with the shared tables.
pub fn taken(scene scene: Scene, tables tables: table_store.Tables) -> Taken {
  taken_by(scene:, asker: asker(scene:), tables:)
}

/// The same for a player whose log the test made (of rows the shared tables do not hold).
pub fn taken_by(
  scene scene: Scene,
  asker asker: Asker,
  tables tables: table_store.Tables,
) -> Taken {
  quest_turn_in.take(
    message: character_intent_support.turn_in(body: body(scene:)),
    asker:,
    standing: interaction_player.Player(
      race_id: RaceId(3),
      faction: player_faction.Exile,
      place: connection_support.entry_place(),
      level: 1,
    ),
    facts: facts_support.at(picture: scene.picture, now_ms: 0),
    progress: Progress(
      experience: scene.experience,
      level: scene.level,
      rest_experience: scene.rest_experience,
    ),
    currencies: held_currencies(scene:),
    standings: reputation_standing.from_held(held: scene.reputations),
    tradeskills: scene.tradeskills,
    reward_tracks: scene.reward_tracks,
    bonus: guild_perk_bonus.of(tables:, perks: scene.perks),
    wearer: wearer(scene:),
    tables:,
    unix_seconds:,
    logged: scene.logged,
    life: player_life.own(life: scene.life),
    unix_ms: 0,
  )
}

/// The player: a level of the scene, race 3, class 5, an Exile, with the scene's log and items.
pub fn asker(scene scene: Scene) -> Asker {
  Asker(
    player: prerequisite.Player(
      ..prerequisite_support.player(),
      level: scene.level,
      world_id: scene.world_id,
      zones: scene.zones,
      class_id: scene.class_id,
      race_id: scene.race_id,
    ),
    factions: scene.factions,
    log: quest_entry_support.log_at_entry_on(
      rows: scene.log,
      tables: scene.entry_tables,
    ),
    standings: reputation_standing.from_held(held: scene.reputations),
    checker: prerequisite.Checker(
      ..prerequisite_support.empty_checker(),
      items: scene.items,
    ),
  )
}

/// The player the turn-in's reward choice reads, as the connection's wearer is made from the
/// same player: the asker's own player and checker, its current faction, the scene's level and
/// the scene's item proficiencies.
pub fn wearer(scene scene: Scene) -> Wearer {
  let asker = asker(scene:)
  Wearer(
    faction_id: asker.factions.current,
    level: scene.level,
    player: asker.player,
    item_proficiencies: scene.proficiencies,
    checker: asker.checker,
  )
}

/// The turn-in the rule asks the store to save, which it must have accepted.
pub fn asked(
  scene scene: Scene,
  tables tables: table_store.Tables,
) -> #(quest_turn_in.TurnIn, List(Effect)) {
  let assert quest_turn_in.Asks(turn_in:, effects:, ..) = taken(scene:, tables:)
    as "the turn-in passes every check, so the store is asked"
  #(turn_in, effects)
}

/// The effects and log keys of a turn-in the rule refused.
pub fn refused(
  scene scene: Scene,
  tables tables: table_store.Tables,
) -> #(List(Effect), Set(String)) {
  let assert quest_turn_in.Refused(effects:, logged:) = taken(scene:, tables:)
    as "the turn-in breaks a check, so it is answered and nothing is asked"
  #(effects, logged)
}

/// The codes of the 0x106s among the effects.
pub fn codes(effects effects: List(Effect)) -> List(Int) {
  vendor_support.codes(effects:)
}

/// Runs the body on the tables with these rows changed, each a table, an id and the cells
/// to replace, built on the body's heap; the shared tables are not touched.
pub fn with_changes(
  changes changes: List(#(String, Int, List(#(String, Cell)))),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let rows =
    list.fold(changes, fixture_tables.rows(), fn(rows, change) {
      case
        fixture_tables.change(
          rows:,
          table: change.0,
          id: change.1,
          with: change.2,
        )
      {
        Ok(changed) -> changed
        Error(refusal) -> panic as fixture_tables.describe(refusal)
      }
    })
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// The change that has Dorian Walker receive this quest as well (his `questIdReceive01`).
pub fn receiving(
  quest_id quest_id: Int,
) -> #(String, Int, List(#(String, Cell))) {
  receiving_in(quest_id:, slot: 1)
}

/// The same for his `questIdReceive0` slot, so a test can have him receive two more.
pub fn receiving_in(
  quest_id quest_id: Int,
  slot slot: Int,
) -> #(String, Int, List(#(String, Cell))) {
  #("Creature2", 74_812, [
    #("questIdReceive0" <> int.to_string(slot), Integer(quest_id)),
  ])
}

/// The change that leaves no creature receiving quest 5859. The client's Creature2 26071
/// receives it in `questIdReceive00` (and the quest it needs, 6789, in `questIdReceive04`),
/// so this is a quest the server would not complete as the client holds it: a test that has
/// the server complete 5859 states this edit, and takes the quest's rewards from its rows.
pub fn unreceived_5859() -> #(String, Int, List(#(String, Cell))) {
  #("Creature2", 26_071, [#("questIdReceive00", Integer(0))])
}

/// What the server's completion of the scene's quest is taken as, with the shared tables.
pub fn server_taken(
  scene scene: Scene,
  tables tables: table_store.Tables,
) -> Taken {
  quest_turn_in.completed_by_server(
    quest_id: scene.quest_id,
    asker: asker(scene:),
    progress: Progress(
      experience: scene.experience,
      level: scene.level,
      rest_experience: scene.rest_experience,
    ),
    currencies: held_currencies(scene:),
    standings: reputation_standing.from_held(held: scene.reputations),
    tradeskills: scene.tradeskills,
    bonus: guild_perk_bonus.of(tables:, perks: scene.perks),
    wearer: wearer(scene:),
    tables:,
    unix_seconds:,
    logged: scene.logged,
    unix_ms: 0,
  )
}

/// The turn-in the rule asks the store to save for the server's completion, which it must
/// have accepted.
pub fn server_asked(
  scene scene: Scene,
  tables tables: table_store.Tables,
) -> #(quest_turn_in.TurnIn, List(Effect)) {
  let assert quest_turn_in.Asks(turn_in:, effects:, ..) =
    server_taken(scene:, tables:)
    as "the completion passes every check, so the store is asked"
  #(turn_in, effects)
}

/// The effects and log keys of a server completion the rule refused.
pub fn server_refused(
  scene scene: Scene,
  tables tables: table_store.Tables,
) -> #(List(Effect), Set(String)) {
  let assert quest_turn_in.Refused(effects:, logged:) =
    server_taken(scene:, tables:)
    as "the completion breaks a check, so nothing is asked"
  #(effects, logged)
}

/// The Quest2Reward rows of a quest, in record order.
pub fn reward_rows_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Quest2Reward) {
  list.filter(quest2_reward.all(tables), fn(row) { row.quest2_id == quest_id })
}

/// A row of a quest no table holds, fixed (flags 0).
pub fn reward_row(
  type_number type_number: Int,
  object_id object_id: Int,
  amount amount: Int,
) -> Quest2Reward {
  Quest2Reward(
    id: 1,
    quest2_id: 1,
    quest2_reward_type_id: type_number,
    object_id:,
    object_amount: amount,
    flags: 0,
  )
}

/// The client's 0x035D for quest `quest_id` and no reward choice, read inside the world carrier.
pub fn turn_in_of(quest_id quest_id: Int) -> BitArray {
  connection_support.world_message(
    message_id: 0x035D,
    body: body(scene: scene(quest_id:)),
  )
}

/// The changes that give quest 7415 two fixed tradeskill rows (Weaponsmith and tradeskill 17),
/// with Dorian receiving it.
pub fn two_tradeskill_rows() -> List(
  #(String, Int, List(#(String, planted_table.Cell))),
) {
  [receiving(7415), #("Quest2Reward", 2471, [#("quest2Id", Integer(7415))])]
}

/// What `quest_turn_in.answered` takes for a saved turn-in.
pub type Answering {
  Answering(
    tables: table_store.Tables,
    turn_in: quest_turn_in.TurnIn,
    items: List(HeldItem),
    currencies: Currencies,
    account_currencies: AccountCurrencies,
    tradeskills: List(store.HeldTradeskill),
    talents: tradeskill_book.Talents,
    answer: store.ItemsAnswer,
    now_unix_ms: Int,
  )
}

/// The store's `answer` to `turn_in` for a player with no item, credit, currency, tradeskill or
/// talent: a test names over it (`Answering(..answering(..), ...)`) only what its player holds.
pub fn answering(
  turn_in turn_in: quest_turn_in.TurnIn,
  answer answer: store.ItemsAnswer,
) -> Answering {
  Answering(
    tables: character_tables.shared(),
    turn_in:,
    items: [],
    currencies: credits(total: 0),
    account_currencies: no_account_currencies(),
    tradeskills: [],
    talents: tradeskill_learn_support.no_talents(),
    answer:,
    now_unix_ms: 0,
  )
}

/// What the turn-in rule makes of the store's answer.
pub fn answered(answering: Answering) -> quest_turn_in.Answered {
  quest_turn_in.answered(
    tables: answering.tables,
    turn_in: answering.turn_in,
    items: answering.items,
    currencies: answering.currencies,
    account_currencies: answering.account_currencies,
    tradeskills: answering.tradeskills,
    talents: answering.talents,
    answer: answering.answer,
    now_unix_ms: answering.now_unix_ms,
  )
}
