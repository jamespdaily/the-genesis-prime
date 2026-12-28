//// Rows of the decisions that tests of the combined connection rule in `experience_test`,
//// `interaction_test` and the item tests made, each at the rule that decides it: the
//// experience of a credit (`genesis_prime/character/experience`). Expected values come from these
//// places.
//// - `opcode.0x1ac` and `opcode.0x1ac.fields`: the gain is the amount the client adds to its
////   experience, the kind is 2 for a kill (`CombatFloater.CodeEnumExpReason`, KillCreature) and
////   the source is the creature's unit.
//// - The amount is the server's choice: `round(XpPerLevel.baseQuestXpPerLevel[creature level,
////   at most 50] x 0.25 x Creature2Difficulty.clusterContributionValueDifficulty x the
////   multiplier of the creature's level minus the player's, clamped to -4..4)`, the multipliers
////   being 0, 0.25, 0.5, 0.75, 1, 1.1, 1.2, 1.3 and 1.4. The client's rows: XpPerLevel
////   baseQuestXpPerLevel 100 for levels 1 and 2, 152 for 3 to 5, 245 for 6 to 8, 537 for 9 and
////   10, 75000 for 50; Creature2 73464 has Creature2Difficulty 1
////   (clusterContributionValueDifficulty 0.2), Creature2 11467 has Creature2Difficulty 2 (0.3),
////   and Creature2 12909 names Creature2Difficulty 0, which has no row.
//// - XpPerLevel.minXpForLevel: level 2 from 655 experience, level 50 from 26,360,090; GameFormula
////   145 makes 50 the highest level, and a gain stops at its minimum.

import character/experience_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, Draw, ToLink, ToUnit,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/experience.{
  type Credited, Credited, LevelRose, Progress,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/connection/intent
import genesis_prime/data/message/buyback_list.{BuybackList}
import genesis_prime/data/message/buyback_removed
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/generic_error.{GenericError}
import genesis_prime/data/message/interaction_request.{InteractionRequest} as interaction_request_message
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_delete
import genesis_prime/data/message/item_place
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/item_split
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn} as quest_turn_in_message
import genesis_prime/data/message/unit_dialog_open.{UnitDialogOpen}
import genesis_prime/data/message/vendor_buyback.{VendorBuyback}
import genesis_prime/data/message/vendor_item.{type VendorItem, VendorItem}
import genesis_prime/data/message/vendor_items.{VendorItems}
import genesis_prime/data/message/vendor_price_slot.{VendorPriceSlot}
import genesis_prime/data/message/vendor_purchase.{VendorPurchase}
import genesis_prime/data/message/vendor_sale.{VendorSale}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  type HeldItem, type QuestRow, ForItems, TurnInQuest, TurnedIn,
}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/place_save
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import shared/item/item_charge_support
import shared/item/item_expiry_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_support
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/item_builder
import support/kill_credit_support
import support/message_support
import support/place_support
import support/planted_table.{Integer}
import support/player_state_support
import support/quest_support
import support/quest_walker_support
import support/simple_unit_support
import support/vendor_support
import tools/owned_test
import unit/cast/cast_support

/// The credit of a kill of this Creature2 row and level, told to a player at `level` holding
/// `experience`.
fn credited(
  level level: Int,
  experience experience: Int,
  creature_id creature_id: Int,
  creature_level creature_level: Int,
) -> Credited {
  experience_support.credited_by_rule(
    progress: Progress(experience:, level:, rest_experience: 0),
    creature_id:,
    creature_level:,
  )
}

fn kill_of(gain gain: Int) -> experience.Effect {
  experience_support.kill_effect(gain:, rest: 0)
}

pub fn the_experience_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each case: the player's level, the creature's Creature2 row and level, and the gain,
  // worked by hand from the rows in the module's doc; 0 gives nothing and sends nothing.
  let cases = [
    // gap -4 and below: multiplier 0
    #(5, 73_464, 1, 0),
    #(10, 73_464, 1, 0),
    // the same level: 100 x 0.25 x 0.2 x 1 = 5
    #(1, 73_464, 1, 5),
    // 152 x 0.25 x 0.2 = 7.6 at gap 0; the gap's multiplier of it:
    // gap -3, 7.6 x 0.25 = 1.9
    #(6, 73_464, 3, 2),
    // gap -2, 7.6 x 0.5 = 3.8
    #(5, 73_464, 3, 4),
    // gap -1, 7.6 x 0.75 = 5.7
    #(4, 73_464, 3, 6),
    // gap 0, 7.6 x 1
    #(3, 73_464, 3, 8),
    // gap 1, 7.6 x 1.1 = 8.36
    #(3, 73_464, 4, 8),
    // gap 2, 7.6 x 1.2 = 9.12
    #(3, 73_464, 5, 9),
    // gap 2 from level 1: 152 x 0.25 x 0.2 x 1.2 = 9.12
    #(1, 73_464, 3, 9),
    // gap 3, 245 x 0.25 x 0.2 x 1.3 = 15.925
    #(3, 73_464, 6, 16),
    // gap 4, 7.6 x 1.4 = 10.64
    #(1, 73_464, 5, 11),
    // gap 9 weighs as 4, 537 x 0.25 x 0.2 x 1.4 = 37.59
    #(1, 73_464, 10, 38),
    // Creature2Difficulty 2 at gap 0: 152 x 0.25 x 0.3 = 11.4
    #(3, 11_467, 3, 11),
    // Creature2 12909 names Creature2Difficulty 0, which has no row (the ids are 1 to 24)
    #(1, 12_909, 1, 0),
  ]
  list.each(cases, fn(case_) {
    let #(player_level, creature_id, creature_level, expected) = case_
    let held = 100
    let described =
      "a level "
      <> int.to_string(player_level)
      <> " player's credit for Creature2 "
      <> int.to_string(creature_id)
      <> " of level "
      <> int.to_string(creature_level)
    let taken =
      credited(
        level: player_level,
        experience: held,
        creature_id:,
        creature_level:,
      )
    case expected {
      0 -> {
        assert taken
          == Credited(
            progress: Progress(
              experience: held,
              level: player_level,
              rest_experience: 0,
            ),
            effects: [],
          )
          as {
            described
            <> " gives nothing, sends nothing and keeps the experience"
          }
      }
      _ -> {
        assert taken.effects == [kill_of(gain: expected)]
          as { described <> " gives " <> int.to_string(expected) }
        assert taken.progress.experience == held + expected
      }
    }
  })
}

pub fn a_gain_across_a_levels_minimum_rises_the_level_and_the_next_gain_weighs_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // 649 experience is level 1 and 655 level 2 (XpPerLevel.minXpForLevel rows 1 and 2): a kill
  // of 5 reaches 654 from 649 and 655 from 650.
  let below =
    credited(level: 1, experience: 649, creature_id: 73_464, creature_level: 1)
  assert below
    == Credited(
      progress: Progress(experience: 654, level: 1, rest_experience: 0),
      effects: [
        kill_of(gain: 5),
      ],
    )
    as "654 is still level 1: no level rises"
  let across =
    credited(level: 1, experience: 650, creature_id: 73_464, creature_level: 1)
  assert across
    == Credited(
      progress: Progress(experience: 655, level: 2, rest_experience: 0),
      effects: [
        kill_of(gain: 5),
        LevelRose(level: 2),
      ],
    )
    as "655 is level 2: the gain, then the level it made"
  let next =
    credited(
      level: across.progress.level,
      experience: across.progress.experience,
      creature_id: 73_464,
      creature_level: 1,
    )
  assert next.effects == [kill_of(gain: 4)]
    as "the next kill weighs the level held now: a creature one level below is 0.75, round(100 x 0.25 x 0.2 x 0.75) = 4, where level 1 would give 5"
}

pub fn the_highest_level_gains_nothing_and_a_gain_into_it_stops_at_its_minimum_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player at level 50 holds the least experience of it, 26,360,090 (XpPerLevel row 50).
  let top =
    credited(
      level: 50,
      experience: 26_360_090,
      creature_id: 73_464,
      creature_level: 50,
    )
  assert top
    == Credited(
      progress: Progress(experience: 26_360_090, level: 50, rest_experience: 0),
      effects: [],
    )
    as "the highest level (GameFormula 145) gains nothing, and nothing is sent"
  // A level 49 player 90 short of level 50, killing a level 60 creature: the formula gives
  // round(75000 x 0.25 x 0.2 x 1.4) = 5250 (XpPerLevel row 50's 75000 stands for every level
  // above it), and the experience stops at row 50's minXpForLevel.
  let into =
    credited(
      level: 49,
      experience: 26_360_000,
      creature_id: 73_464,
      creature_level: 60,
    )
  assert into
    == Credited(
      progress: Progress(experience: 26_360_090, level: 50, rest_experience: 0),
      effects: [
        kill_of(gain: 90),
        LevelRose(level: 50),
      ],
    )
    as "the gain sent is what was added, so the client's experience is the server's; the stop is below the 2147483647 of the rows above"
  let again =
    credited(
      level: into.progress.level,
      experience: into.progress.experience,
      creature_id: 73_464,
      creature_level: 60,
    )
  assert again.effects == [] as "at level 50 the next credit gains nothing"
}

// ---- quest_turn_in_rows_1: the character's rule on a turn-in at Dorian Walker or the communicator ----

/// A player of this faction at level 4 holding these quest rows, with Dorian Walker (Creature2
/// 74812, unit 40) in reach: its character, the rules and the facts of the walker's picture.
fn a_player_at_dorian(
  tables tables: table_store.Tables,
  class class: Int,
  race race: Int,
  faction faction: Int,
  quests quests: List(QuestRow),
) -> #(State, Rules, unit_facts.Facts, unit_address.UnitAddress) {
  a_player_at_dorian_holding(
    tables:,
    class:,
    race:,
    faction:,
    quests:,
    items: [],
  )
}

/// The same player holding these items beside the Novice set.
fn a_player_at_dorian_holding(
  tables tables: table_store.Tables,
  class class: Int,
  race race: Int,
  faction faction: Int,
  quests quests: List(QuestRow),
  items items: List(HeldItem),
) -> #(State, Rules, unit_facts.Facts, unit_address.UnitAddress) {
  let character =
    store.Character(
      ..world_entry_support.character(class:, faction:, level: 4),
      race_id: id.RaceId(race),
    )
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), items),
      quests:,
      now: world_entry_support.now(),
    )
  #(
    played,
    world_entry_support.character_rules(character: played, tables:),
    facts_support.at(
      picture: quest_walker_support.walker(
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    ),
    unit.address,
  )
}

/// The client's 0x035D of this quest and reward choice, as the unit forwards it.
fn turn_in_message(
  quest_id quest_id: Int,
  reward_id reward_id: Int,
  by_communicator by_communicator: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  let assert Ok(body) =
    quest_turn_in_message.encode(QuestTurnIn(
      quest_id:,
      reward_id:,
      by_communicator:,
    ))
    as "a quest and a reward fit the message"
  let assert Ok(asked) = intent.for_character(message_id: 0x035D, body:)
    as "the body is one the client's reader accepts"
  character_message.Forwarded(seq: 1, intent: asked, facts:)
}

/// The store's ask for the turn-in the message makes, with the entropy the rule drew answered
/// with zeros.
fn the_turn_in_ask(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, store.ItemsRequest) {
  let #(state, outs) = driver.steps(state:, rules:, messages: [message])
  let #(state, outs) = case outs {
    [Draw(count:)] ->
      driver.steps(state:, rules:, messages: [
        character_message.Drawn(
          entropy: list.fold(list.repeat(0, count), <<>>, fn(bytes, byte) {
            <<bytes:bits, byte>>
          }),
        ),
      ])
    _ -> #(state, outs)
  }
  let assert [
    Ask(request: store.Items(request), kind: character_ask.TurningIn(..)),
  ] = outs
    as "an accepted turn-in asks the store"
  #(state, request)
}

/// The frames the link is given in the outs, the settled intent's included.
fn written(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      _ -> []
    }
  })
}

/// The outs of the store's answer to a turn-in: the credits held after it and one held stack
/// for each stack the turn-in placed.
fn answered_turn_in(
  state state: State,
  rules rules: Rules,
  unit unit: unit_address.UnitAddress,
  asked asked: store.ItemsRequest,
) -> List(Out) {
  answered_turn_in_state(state:, rules:, unit:, asked:).1
}

/// The state after the answer and the unit's applying of the copies it sent, and the outs.
fn answered_turn_in_state(
  state state: State,
  rules rules: Rules,
  unit unit: unit_address.UnitAddress,
  asked asked: store.ItemsRequest,
) -> #(State, List(Out)) {
  let assert TurnInQuest(credits_after:, placed:, ..) = asked
    as "the ask is a turn-in"
  let made =
    list.index_map(placed, fn(one, index) {
      let assert [stack] = one.make
        as "one stack of each, the Item2s' counts being 1"
      item_builder.made(item_guid: 900 + index, item2_id: one.item2_id, stack:)
    })
  settling(
    state:,
    rules:,
    unit:,
    after_ms: 0,
    message: character_message.Answered(
      outcome: character_ask.Answered(
        answer: ForItems(
          answer: TurnedIn(
            credits: credits_after,
            made:,
            account_currencies: [],
          ),
        ),
      ),
    ),
  )
}

pub fn quest_turn_in_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 gives Item2 81917 and 29661 (one of each), 152 experience and 145 credits. Quest
  // 1854's type 4 objective 1959 (count 3) is changed to name 81917, the way 16 Item2s are both
  // an item reward and the data of a type 4 objective in the client's tables. Quest 7540's
  // objective 13654 (type 24, data 6305, count 1) waits for quest 6305 to be completed
  // (`QuestObjective.type.24`); Dorian Walker is made to receive 6305, whose rewards are three
  // choices, so the player picks 3276.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(5859),
    quest_turn_in_support.receiving_in(quest_id: 6305, slot: 2),
    #("QuestObjective", 1959, [#("data", Integer(81_917))]),
  ])
  // name, class race and faction, quests held, quest turned in, reward choice, the ids written, the progress frame last
  let rows = [
    #(
      "the rewards, then the experience, the credits and the quest's state",
      #(5, 3, 167),
      [quest_turn_in_support.achieved(quest_id: 5859)],
      5859,
      0,
      [0x0111, 0x0111, 0x01AC, 0x0919, 0x00DD, 0x035C],
      [],
    ),
    #(
      "then the progress of the other quest the reward item counts: 81917 made, 1 of 3",
      #(5, 3, 167),
      [
        quest_turn_in_support.achieved(quest_id: 5859),
        quest_support.accepted(quest_id: 1854, progress: [0]),
      ],
      5859,
      0,
      [0x0111, 0x0111, 0x01AC, 0x0919, 0x00DD, 0x035C, 0x0361],
      [#(15, 1854), #(32, 0), #(32, 1)],
    ),
    #(
      "then the progress of the quest whose objective names the completed one: 1 of 1",
      #(2, 1, 166),
      [
        quest_turn_in_support.achieved(quest_id: 6305),
        quest_support.accepted(quest_id: 7540, progress: [0, 0]),
      ],
      6305,
      3276,
      [],
      [#(15, 7540), #(32, 0), #(32, 1)],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, who, quests, quest_id, reward_id, ids, progress) = row
    let #(class, race, faction) = who
    let #(player, rules, facts, unit) =
      a_player_at_dorian(tables:, class:, race:, faction:, quests:)
    let #(waiting, asked) =
      the_turn_in_ask(
        state: player,
        rules:,
        message: turn_in_message(
          quest_id:,
          reward_id:,
          by_communicator: 0,
          facts:,
        ),
      )
    let frames =
      written(outs: answered_turn_in(state: waiting, rules:, unit:, asked:))
    let sent = cast_support.ids(frames:)
    let assert Ok(state_frame) =
      list.find(frames, fn(frame) { frame.message_id == 0x035C })
      as "the turn-in's answer writes the quest's state"
    assert state_frame.body
      == message_support.packed([#(15, quest_id), #(32, 3), #(32, 0)])
      as {
        name <> ": opcode.0x35c, the quest completed (state 3, objective 0)"
      }
    case ids {
      [] -> {
        assert list.drop(sent, list.length(sent) - 2) == [0x035C, 0x0361]
          as { name <> ": the quest's state is followed by the progress" }
      }
      _ -> {
        assert sent == ids as name
      }
    }
    case progress {
      [] -> Nil
      _ -> {
        let assert Ok(last) = list.last(frames)
        assert last.body == message_support.packed(progress) as name
      }
    }
  })
}

pub fn a_communicator_turn_in_asks_what_the_same_turn_in_at_the_giver_asks_and_answers_the_same_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 10519 (flags 0x4008) is turned in over the communicator with no creature shown to the
  // player: the store is asked for what it is asked when the same player turns it in at a
  // receiver (Dorian Walker, given the quest), and the answer is written in the same order.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(10_519),
  ])
  let held = [quest_turn_in_support.achieved(quest_id: 10_519)]
  let #(alone, rules, _, alone_unit) =
    a_player_at_dorian(
      tables: character_tables.shared(),
      class: 5,
      race: 3,
      faction: 167,
      quests: held,
    )
  let #(alone_waiting, by_communicator) =
    the_turn_in_ask(
      state: alone,
      rules:,
      message: turn_in_message(
        quest_id: 10_519,
        reward_id: 0,
        by_communicator: 1,
        facts: facts_support.none(),
      ),
    )
  let #(at_the_unit, unit_rules, facts, the_unit) =
    a_player_at_dorian(tables:, class: 5, race: 3, faction: 167, quests: held)
  let #(unit_waiting, by_unit) =
    the_turn_in_ask(
      state: at_the_unit,
      rules: unit_rules,
      message: turn_in_message(
        quest_id: 10_519,
        reward_id: 0,
        by_communicator: 0,
        facts:,
      ),
    )
  assert by_communicator == by_unit
    as "the store is asked the same: the save, the rewards and the log"
  let frames =
    written(outs: answered_turn_in(
      state: alone_waiting,
      rules:,
      unit: alone_unit,
      asked: by_communicator,
    ))
  assert frames
    == written(outs: answered_turn_in(
      state: unit_waiting,
      rules: unit_rules,
      unit: the_unit,
      asked: by_unit,
    ))
    as "the same frames in the same order"
  assert list.map(frames, fn(frame) { frame.message_id })
    |> list.reverse
    |> list.first
    == Ok(0x035C)
    as "opcode.0x35c, the quest's state, last"
}

pub fn a_timed_reward_is_made_with_its_lifetime_and_starts_the_expiry_timer_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 gives Item2 81917 and 29661; 81917 is given a lifetime of 1 minute
  // (`Item2.expirationTimeMinutes`), which no row of the client's rewards holds.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(5859),
    #("Item2", 81_917, [#("expirationTimeMinutes", Integer(1))]),
  ])
  let #(player, rules, facts, unit) =
    a_player_at_dorian(tables:, class: 5, race: 3, faction: 167, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let #(waiting, asked) =
    the_turn_in_ask(
      state: player,
      rules:,
      message: turn_in_message(
        quest_id: 5859,
        reward_id: 0,
        by_communicator: 0,
        facts:,
      ),
    )
  let assert TurnInQuest(placed:, ..) = asked as "the ask is a turn-in"
  let moments =
    list.map(placed, fn(one) {
      list.map(one.make, fn(stack) { stack.words.expires_at_unix_ms })
    })
  assert moments
    == [[Some(item_expiry_support.unix_at(after_ms: 60_000))], [None]]
    as "the timed reward runs out one lifetime, 60,000 ms, after the turn-in; the other has no moment"
  let outs = answered_turn_in(state: waiting, rules:, unit:, asked:)
  assert list.filter(outs, fn(out) {
      case out {
        character_out.MovesDeadline(timer: character_out.OfItems, ..) -> True
        _ -> False
      }
    })
    == [
      character_out.MovesDeadline(
        timer: character_out.OfItems,
        move: deadline_timer.StartDeadlineTimer(after_ms: 60_000),
      ),
    ]
    as "the first timed item the reward made starts the timer for its lifetime"
  let times_left =
    list.filter_map(written(outs:), fn(frame) {
      case frame.message_id == item_added.message_id {
        True -> {
          let assert Ok(added) = item_added.decode(frame.body)
            as "the 0x111 decodes"
          Ok(#(
            added.held_item.item.item_guid,
            added.held_item.item.time_left_ms,
          ))
        }
        False -> Error(Nil)
      }
    })
  assert times_left == [#(900, 60_000), #(901, 0)]
    as "opcode.0x111.time_left: the timed reward is sent with its whole lifetime, the other with 0"
}

/// A turn-in the store did not save leaves the quest Achieved and the player in the world: a
/// line (a warning for a change that did nothing, an error for a refused save), nothing
/// written, the intent settled, and the same turn-in asks again with the next save number. A
/// store that cannot say what it did ends the connection with an error line and writes
/// nothing; the server stopping ends the ask and no second save of the old log follows
/// (the turn-in's own save carries the place).
pub fn the_outcomes_of_a_turn_in_ask_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(player, rules, facts, _) =
    a_player_at_dorian(tables:, class: 5, race: 3, faction: 167, quests: [
      quest_turn_in_support.achieved(quest_id: 10_520),
    ])
  let message =
    turn_in_message(quest_id: 10_520, reward_id: 0, by_communicator: 0, facts:)
  let #(waiting, first) = the_turn_in_ask(state: player, rules:, message:)
  let assert TurnInQuest(save_sequence: first_sequence, ..) = first
    as "the ask is a turn-in"
  let answering = fn(outcome) {
    driver.steps(state: waiting, rules:, messages: [
      character_message.Answered(outcome:),
    ])
  }
  let items = fn(answer) { character_ask.Answered(answer: ForItems(answer:)) }
  // not saved: the level of the one line
  list.each(
    [
      #("a change that did nothing", items(store.ItemsNotSaved), LogWarning),
      #(
        "a refused save",
        items(store.SaveRefused(constraint: "character_item_one_per_slot")),
        LogError,
      ),
    ],
    fn(row) {
      let #(name, outcome, level) = row
      let #(after, outs) = answering(outcome)
      assert list.filter_map(outs, fn(out) {
          case out {
            character_out.Log(level:, ..) -> Ok(level)
            _ -> Error(Nil)
          }
        })
        == [level]
        as { name <> ": one line, of its level" }
      assert written(outs:) == []
        as { name <> ": nothing is sent, no 0x106, no experience, no state" }
      assert list.any(outs, fn(out) {
        case out {
          ToLink(link_message.Settled(seq: 1, ..)) -> True
          _ -> False
        }
      })
        as { name <> ": the client's intent is settled" }
      assert after.asking == None && after.quests == player.quests
        as { name <> ": the quest is Achieved still and the ask is over" }
      let #(_, again) = the_turn_in_ask(state: after, rules:, message:)
      let assert TurnInQuest(save_sequence: second_sequence, quests:, ..) =
        again
        as { name <> ": the same turn-in asks again" }
      assert second_sequence == first_sequence + 1
        as { name <> ": the save the store did not make is not reused" }
      assert list.map(quests, fn(row: QuestRow) { quest_support.state_of(row) })
        == [3]
        as { name <> ": the ask saves the quest completed" }
    },
  )
  // cannot say what it did
  list.each(
    [
      #(
        "the store is unavailable",
        character_ask.Answered(answer: store.Unavailable),
        "the store is unavailable",
      ),
      #(
        "the store is not running",
        character_ask.NotRunning,
        "the store was not running",
      ),
      #(
        "no answer in time",
        character_ask.NoAnswerInTime,
        "the store gave no answer in time",
      ),
      #(
        "the store ended before it answered",
        character_ask.EndedBeforeAnswer,
        "the store ended before it answered",
      ),
    ],
    fn(row) {
      let #(name, outcome, why) = row
      let #(ended, outs) = answering(outcome)
      assert outs
        == [
          character_out.Ends(
            level: LogError,
            text: "the turn-in of quest 10520: " <> why,
          ),
        ]
        as { name <> ": an error line and the end, nothing written" }
      assert ended.quests == player.quests
        as { name <> ": the log is as the store holds it" }
    },
  )
  let #(_, stopped) = answering(character_ask.StoppedWaiting)
  assert stopped == [character_out.StopsWaiting]
    as "a stop while the turn-in is out ends the wait and asks the store nothing more"
}

// ---- quest_turn_in_rows_3: the quests the server completes ----

/// A player of class 1 at level 4 holding these quest rows and these items beside the Novice
/// set, as the world entry builds it on these tables: its character, the rules and its unit.
fn a_player_holding(
  tables tables: table_store.Tables,
  quests quests: List(QuestRow),
  items items: List(HeldItem),
) -> #(State, Rules, unit_address.UnitAddress) {
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 4)
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), items),
      quests:,
      now: world_entry_support.now(),
    )
  #(
    played,
    world_entry_support.character_rules(character: played, tables:),
    unit.address,
  )
}

/// The ids and states of the quest rows a turn-in saves.
fn saved_states(request request: store.ItemsRequest) -> List(#(Int, Int)) {
  let assert TurnInQuest(quests:, ..) = request as "the ask is a turn-in"
  list.map(quests, fn(row) { #(row.quest_id, quest_support.state_of(row)) })
}

/// A quest no creature receives is completed by the server, in the order the kills achieved
/// them, each as a turn-in is. Quest 5859 (no receiver once Creature2 26071's is cleared) gives
/// the fixed Item2 81917 and 29661 and, at level 4, 145 credits (GameFormula 530, `0x1405542b0`).
/// Quest 1857 (flags 0, no receiver) has one objective, 1961, a kill of one creature, made here
/// the Beast (Creature2 73464); quest 1854's objective 1959 is made a kill of one Beast too, so
/// one kill achieves both. A refusal sends nothing to the store and leaves the quest Achieved.
pub fn the_server_completion_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let beast = 73_464
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.unreceived_5859(),
    #("QuestObjective", 1961, [#("data", Integer(beast))]),
    #("QuestObjective", 1959, [
      #("type", Integer(2)),
      #("data", Integer(beast)),
      #("count", Integer(1)),
    ]),
  ])
  let completing = character_message.Completing(facts: facts_support.none())
  let killed = fn(unit) {
    character_message.Event(
      from: unit,
      facts: facts_support.none(),
      event: character_message.Killed(credit: Credit(
        unit_id: 7,
        creature_id: Creature2Id(beast),
        faction_id: Faction2Id(0),
        level: 1,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit_support.paid_in_full(),
        checklist_index: 0,
      )),
    )
  }
  // A saved Achieved quest is completed after the entry, with the frames of a turn-in.
  let #(relogged, rules, unit) =
    a_player_holding(
      tables:,
      quests: [quest_turn_in_support.achieved(quest_id: 5859)],
      items: [],
    )
  assert relogged.completing == [5859]
    as "the entry owes the player the completion of the quest it was saved Achieved"
  let #(waiting, asked) =
    the_turn_in_ask(state: relogged, rules:, message: completing)
  let assert TurnInQuest(placed:, credits_after:, credits_held:, ..) = asked
    as "the ask is a turn-in"
  assert saved_states(request: asked) == [#(5859, 3)]
  assert list.map(placed, fn(one) { one.item2_id })
    == [id.Item2Id(81_917), id.Item2Id(29_661)]
    as "the fixed items of its reward rows"
  assert credits_held == 0 && credits_after == 145
  let frames =
    written(outs: answered_turn_in(state: waiting, rules:, unit:, asked:))
  assert cast_support.ids(frames:)
    == [0x0111, 0x0111, 0x01AC, 0x0919, 0x00DD, 0x035C]
    as "the frames of a turn-in at a creature of the same quest, the quest's state last"
  let assert Ok(last) = list.last(frames)
  assert last.body == message_support.packed([#(15, 5859), #(32, 3), #(32, 0)])
    as "opcode.0x35c: the quest in state 3 with objective 0"
  // A store that cannot say what it did ends the connection, as for a turn-in.
  let #(_, lost) =
    driver.steps(state: waiting, rules:, messages: [
      character_message.Answered(outcome: character_ask.NotRunning),
    ])
  assert lost
    == [
      character_out.Ends(
        level: LogError,
        text: "the turn-in of quest 5859: the store was not running",
      ),
    ]
    as "an error line and the end, nothing written, no save of the old log"
  // One kill achieves two quests; they are completed one after the other.
  let #(player, rules, unit) =
    a_player_holding(
      tables:,
      quests: [
        quest_support.accepted(quest_id: 1854, progress: [0]),
        quest_support.accepted(quest_id: 1857, progress: [0]),
      ],
      items: [],
    )
  let #(killed_state, outs) =
    driver.steps(state: player, rules:, messages: [killed(unit)])
  assert cast_support.ids(frames: written(outs:))
    == [0x01AC, 0x0361, 0x035C, 0x0361, 0x035C]
    as "the experience and each quest's progress and state 2, as before the server completes them"
  assert killed_state.completing == [1854, 1857]
    as "both quests are owed, in id order"
  let #(first_waiting, first) =
    the_turn_in_ask(state: killed_state, rules:, message: completing)
  assert saved_states(request: first) == [#(1854, 3), #(1857, 2)]
    as "the first ask saves quest 1854 Completed; quest 1857 is Achieved still"
  let assert TurnInQuest(credits_after: first_credits, ..) = first
    as "the ask is a turn-in"
  let #(first_done, outs) =
    answered_turn_in_state(state: first_waiting, rules:, unit:, asked: first)
  assert !list.any(outs, is_ask)
    as "the next completion waits for the shell's probe of the unit's facts, taken as Completing"
  let #(_, second) =
    the_turn_in_ask(state: first_done, rules:, message: completing)
  let assert TurnInQuest(credits_held:, ..) = second as "the ask is a turn-in"
  assert saved_states(request: second) == [#(1854, 3), #(1857, 3)]
    as "the second ask saves both Completed"
  assert credits_held == first_credits
    as "the second completion reads the credits the first one gave"
  // A reward the rule refuses is a warning and nothing asked; the quest stays Achieved and the
  // player in the world. Quest 1857's reward row 4819 is changed to a fixed TradeSkillXp row
  // (Quest2Reward type 4) of TradeskillTier 1. The client refuses such a row for a player who holds
  // no active entry of the tier row's tradeskill (`0x140557000` starts at the tier row), so the
  // row names a real tier row: the fixture's object id 81917 is no tier row, and the rule
  // declines only for the tradeskill a tier row names (it did before for every type 4 row).
  use refusing <- quest_turn_in_support.with_changes(changes: [
    #("QuestObjective", 1961, [#("data", Integer(beast))]),
    #("Quest2Reward", 4819, [
      #("quest2Id", Integer(1857)),
      #("quest2RewardTypeId", Integer(4)),
      #("objectId", Integer(1)),
    ]),
  ])
  let #(player, rules, _) =
    a_player_holding(
      tables: refusing,
      quests: [quest_turn_in_support.achieved(quest_id: 1857)],
      items: [],
    )
  let #(refused, outs) =
    driver.steps(state: player, rules:, messages: [completing])
  assert !list.any(outs, is_ask) && written(outs:) == []
    as "nothing is asked of the store and nothing is sent"
  let assert [character_out.Log(level: LogWarning, text:)] = outs
    as "one warning says why"
  assert string.contains(text, "tradeskill")
    as "the warning names the tradeskill reward, so no other check made the refusal"
  assert refused.asking == None
    && quest_log.stored_state(log: refused.quests, quest_id: 1857) == 2
    as "the quest is Achieved still and the player is in the world"
}

fn is_ask(out: Out) -> Bool {
  case out {
    Ask(..) -> True
    _ -> False
  }
}

/// A full bag refuses the server's completion with the client's 0x106 code 27 (Item_InventoryFull)
/// and asks the store nothing; the quest stays Achieved for a later login. Item2 179 holds one to
/// a stack, so a bag of 15 of them has no room in its stacks, and quest 5859 gives two stacks.
pub fn a_full_bag_refuses_the_server_completion_with_0x106_code_27_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.unreceived_5859(),
  ])
  let filler =
    list.index_map(list.repeat(Nil, 15), fn(_, index) {
      quest_turn_in_support.in_bag(
        guid: 700 + index,
        item2_id: 179,
        index:,
        count: 1,
      )
    })
  let #(player, rules, _) =
    a_player_holding(
      tables:,
      quests: [quest_turn_in_support.achieved(quest_id: 5859)],
      items: filler,
    )
  let #(refused, outs) =
    driver.steps(state: player, rules:, messages: [
      character_message.Completing(facts: facts_support.none()),
    ])
  assert !list.any(outs, is_ask)
    as "the completion is refused before the store is asked"
  let assert [refusal] = written(outs:)
  assert refusal.message_id == 0x0106
    && generic_error.decode(refusal.body) == Ok(GenericError(code: 27))
    as "opcode.0x106: code 27, Item_InventoryFull"
  assert refused.asking == None
    && quest_log.stored_state(log: refused.quests, quest_id: 5859) == 2
    as "the quest is Achieved still, to be completed on a later login"
}

// ---- item_expiry_rows_1: the character's rule on the item expiry timer ----

/// The clock `after_ms` after the entry: the monotonic time and the system time advance together.
fn clock(after_ms after_ms: Int) -> step.Now {
  let entered = world_entry_support.now()
  step.Now(
    monotonic_ms: entered.monotonic_ms + after_ms,
    filetime: entered.filetime + after_ms * 10_000,
  )
}

/// The Unix milliseconds `after_ms` after the entry.
fn unix_at(after_ms after_ms: Int) -> Int {
  step.unix_milliseconds(now: clock(after_ms:))
}

/// One step of the character's rule `after_ms` after the entry.
fn at(
  state state: State,
  rules rules: Rules,
  after_ms after_ms: Int,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: clock(after_ms:), message:)
}

fn expiry_moves(outs outs: List(Out)) -> List(deadline_timer.DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.MovesDeadline(timer: character_out.OfItems, move:) ->
        Ok(move)
      _ -> Error(Nil)
    }
  })
}

/// The guid and reason of each 0x148 the copies of the outs carry first.
fn removed_in(outs outs: List(Out)) -> List(#(Int, Int)) {
  list.flat_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(before:, ..)) -> removals(frames: before)
      _ -> []
    }
  })
}

fn removals(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == item_removed.message_id {
      True -> {
        let assert Ok(removed) = item_removed.decode(frame.body)
          as "the 0x148 decodes"
        Ok(#(removed.item_guid, removed.reason))
      }
      False -> Error(Nil)
    }
  })
}

/// The timed items g101 (out at 60,000 ms), g102 and g104 (together at 30,000 ms) and the
/// lasting g103, in inventory slots 10 to 13.
fn timed_items() -> List(HeldItem) {
  [
    item_expiry_support.single_in_slot(
      guid: 101,
      bag_index: 10,
      expires_at_unix_ms: unix_at(after_ms: 60_000),
    ),
    item_expiry_support.single_in_slot(
      guid: 102,
      bag_index: 11,
      expires_at_unix_ms: unix_at(after_ms: 30_000),
    ),
    item_expiry_support.lasting(guid: 103, bag_index: 12),
    item_expiry_support.single_in_slot(
      guid: 104,
      bag_index: 13,
      expires_at_unix_ms: unix_at(after_ms: 30_000),
    ),
  ]
}

/// The timer for the moment a held item runs out (`opcode.0x148.expired`: the removal is 0x148
/// with the reason 26, Expired, which the client shows nothing for). One timer is set for the
/// earliest moment of the items held; on its firing the earliest item that is due, the lower
/// guid of two, is deleted as the player's own delete is; a firing with nothing due starts the
/// timer again for what is left; a refused removal, and a delete that got no answer, keep the
/// item and ask again after the save period (a guess of the server's, so neither can spin); a
/// delete that found no row removes the item, for an earlier ask deleted it or a newer login
/// holds the character, whose load deletes it (`delete_expired_character_items.sql`).
pub fn item_expiry_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- item_expiry_support.tables_with(lifetimes: [
    #(item_expiry_support.single, 60),
  ])
  let #(entered, rules, unit) =
    a_player_holding(tables:, quests: [], items: timed_items())
  let firing = character_message.Expiring(facts: facts_support.none())
  let early = at(state: entered, rules:, after_ms: 10_000, message: firing)
  assert !list.any(early.1, is_ask) as "an early firing asks nothing"
  assert expiry_moves(early.1)
    == [
      deadline_timer.CancelDeadlineTimer,
      deadline_timer.StartDeadlineTimer(after_ms: 20_000),
    ]
    as "a firing before the earliest moment starts the timer again for the 20,000 ms left"
  let #(asking, outs) =
    at(state: entered, rules:, after_ms: 30_000, message: firing)
  let assert [Ask(request: store.Items(store.DeleteItem(item:, ..)), ..)] = outs
    as "the earliest due item is asked of the store as a delete"
  assert item.item_guid == 102
    as "the lower guid of the two items due together goes first"
  let answered = fn(state, answer, after_ms) {
    at(
      state:,
      rules:,
      after_ms:,
      message: character_message.Answered(
        outcome: character_ask.Answered(answer: ForItems(answer:)),
      ),
    )
  }
  let applied = fn(state, revision) {
    driver.steps(state:, rules:, messages: [
      character_message.Applied(from: unit, kind: copy.ItemsKind, revision:),
      character_message.Applied(from: unit, kind: copy.GearKind, revision:),
    ]).0
  }
  let #(removed, outs) = answered(asking, store.ItemsSaved, 30_000)
  assert removed_in(outs:) == [#(102, 26)]
    as "opcode.0x148.expired: 0x148 for the item with the reason 26"
  assert expiry_moves(outs)
    == [
      deadline_timer.CancelDeadlineTimer,
      deadline_timer.StartDeadlineTimer(after_ms: 0),
    ]
    as "the second item that runs out at the same moment is due at once: the timer starts in 0 ms"
  let #(asking, outs) =
    at(state: applied(removed, 1), rules:, after_ms: 30_000, message: firing)
  let assert [Ask(request: store.Items(store.DeleteItem(item:, ..)), ..)] = outs
    as "the second is asked"
  assert item.item_guid == 104
  let #(removed, outs) = answered(asking, store.ItemsSaved, 30_000)
  assert removed_in(outs:) == [#(104, 26)]
  assert expiry_moves(outs)
    == [
      deadline_timer.CancelDeadlineTimer,
      deadline_timer.StartDeadlineTimer(after_ms: 30_000),
    ]
    as "the timer goes on to g101, 60,000 - 30,000 ms away"
  let settled = applied(removed, 2)
  let stale = at(state: settled, rules:, after_ms: 31_000, message: firing)
  assert !list.any(stale.1, is_ask)
    as "a firing that finds nothing due, as the second of two firings does after the first removed the item, asks nothing"
  assert expiry_moves(stale.1)
    == [
      deadline_timer.CancelDeadlineTimer,
      deadline_timer.StartDeadlineTimer(after_ms: 29_000),
    ]
    as "and starts the timer again for g101"
  let asking_for_101 =
    at(state: settled, rules:, after_ms: 60_000, message: firing).0
  // A player who camps or leaves is asked no delete while the unit's report is still out: it
  // would take its time from the end's, and the next entry's load deletes the item.
  list.each(
    [
      #("a camp", after_save.Camped),
      #("an end", after_save.Leaving(notice: None)),
    ],
    fn(row) {
      let #(name, then) = row
      let leaving =
        at(
          state: settled,
          rules:,
          after_ms: 60_000,
          message: character_message.Save(then:),
        ).0
      let #(_, outs) =
        at(state: leaving, rules:, after_ms: 60_000, message: firing)
      assert !list.any(outs, is_ask) as { name <> " asks no delete" }
    },
  )
  // No row was deleted: the item leaves the client as it does when the store deleted it.
  let #(_, outs) = answered(asking_for_101, store.ItemsNotSaved, 60_000)
  assert removed_in(outs:) == [#(101, 26)]
  assert expiry_moves(outs) == [deadline_timer.CancelDeadlineTimer]
    as "no timed item is left to run out"
  let assert [_] = driver.warnings(outs:) as "one warning"
  // A removal the store refused keeps the item, tells the client nothing and tries again later.
  // The timer is cancelled before it is started: starting a running timer ends the connection.
  let asked_later = [
    deadline_timer.CancelDeadlineTimer,
    deadline_timer.StartDeadlineTimer(after_ms: place_save.save_period_ms),
  ]
  list.each(
    [
      #(
        "the store refused the change",
        store.SaveRefused(constraint: "character_item_one_per_slot"),
      ),
    ],
    fn(row) {
      let #(why, answer) = row
      let #(refused, outs) = answered(asking_for_101, answer, 60_000)
      assert removed_in(outs:) == [] && written(outs:) == []
        as {
          why
          <> ": the item is held and the client is told nothing, not even a 0x56A"
        }
      assert list.any(outs, fn(out) {
        case out {
          character_out.Log(text:, ..) ->
            string.contains(text, "the item was not deleted")
          _ -> False
        }
      })
        as { why <> ": the refusal is logged" }
      assert expiry_moves(outs) == asked_later
        as {
          why
          <> ": the timer starts again after the save period, so a refusal cannot spin"
        }
      let #(_, again) =
        at(
          state: refused,
          rules:,
          after_ms: 60_000 + place_save.save_period_ms,
          message: firing,
        )
      let assert [Ask(request: store.Items(store.DeleteItem(item:, ..)), ..)] =
        again
        as { why <> ": the item is asked for again" }
      assert item.item_guid == 101
    },
  )
  // A store that cannot say what it did writes nothing: a warning, no 0x148, the player stays
  // and the delete is asked again after the save period.
  list.each(
    [
      #(
        character_ask.Answered(answer: store.Unavailable),
        "the store is unavailable",
      ),
      #(character_ask.NotRunning, "the store was not running"),
      #(character_ask.NoAnswerInTime, "the store gave no answer in time"),
      #(character_ask.EndedBeforeAnswer, "the store ended before it answered"),
    ],
    fn(row) {
      let #(outcome, why) = row
      let #(_, outs) =
        at(
          state: asking_for_101,
          rules:,
          after_ms: 60_000,
          message: character_message.Answered(outcome:),
        )
      assert outs
        == [
          character_out.Log(
            level: LogWarning,
            text: "the item was not deleted: " <> why,
          ),
          ..list.map(asked_later, fn(move) {
            character_out.MovesDeadline(timer: character_out.OfItems, move:)
          })
        ]
        as "a warning and the timer: nothing says the store deleted the item"
    },
  )
}

/// The shell takes no message during an ask, so an expiry firing that came while a turn-in or an
/// item split was out is taken after its answer, and asks for the delete of the item that ran
/// out.
pub fn an_expiry_firing_during_an_ask_is_taken_after_its_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 gives Item2 81917 and 29661; g104, a stack of 10 in slot 13, runs out at 30,000 ms.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(5859),
    #("Item2", item_expiry_support.stackable, [
      #("expirationTimeMinutes", Integer(1)),
    ]),
  ])
  let stack =
    item_expiry_support.held(
      guid: 104,
      item2: item_expiry_support.stackable,
      location: 1,
      bag_index: 13,
      count: 10,
      expires_at_unix_ms: Some(unix_at(after_ms: 30_000)),
    )
  let #(player, rules, _) =
    a_player_holding(
      tables:,
      quests: [quest_turn_in_support.achieved(quest_id: 5859)],
      items: [stack],
    )
  let firing = character_message.Expiring(facts: facts_support.none())
  let deleting = fn(state, rules) {
    let #(_, outs) = at(state:, rules:, after_ms: 30_500, message: firing)
    let assert [Ask(request: store.Items(store.DeleteItem(item:, ..)), ..)] =
      outs
      as "the firing taken after the answer asks for the delete"
    item.item_guid
  }
  let split =
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.Inventory(
        asked: character_intent_support.inventory(
          message_id: item_split.message_id,
          body: character_support.split_body(guid: 104, to: #(1, 5), count: 3),
        ),
      ),
      facts: facts_support.none(),
    )
  let #(splitting, asked) =
    at(state: player, rules:, after_ms: 29_000, message: split)
  let assert [Ask(kind: character_ask.MovingItem(..), ..)] = asked
    as "the split asks the store"
  let #(after_the_split, _) =
    at(
      state: splitting,
      rules:,
      after_ms: 30_500,
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(answer: store.ItemMade(item_guid: 204)),
        ),
      ),
    )
  assert deleting(after_the_split, rules) == 104
    as "MovingItem: the firing that arrived during the split is taken after its answer"
  let #(dorian, dorian_rules, facts, dorian_unit) =
    a_player_at_dorian_holding(
      tables:,
      class: 5,
      race: 3,
      faction: 167,
      quests: [quest_turn_in_support.achieved(quest_id: 5859)],
      items: [stack],
    )
  let #(turning, asked) =
    the_turn_in_ask(
      state: dorian,
      rules: dorian_rules,
      message: turn_in_message(
        quest_id: 5859,
        reward_id: 0,
        by_communicator: 0,
        facts:,
      ),
    )
  let #(after_the_turn_in, _) =
    answered_turn_in_state(
      state: turning,
      rules: dorian_rules,
      unit: dorian_unit,
      asked:,
    )
  assert deleting(after_the_turn_in, dorian_rules) == 104
    as "TurningIn: the firing that arrived during the turn-in is taken after its answer"
}

/// The player's delete of the item in inventory slot `bag_index`, as the unit forwards it.
fn deleting_slot(bag_index bag_index: Int) -> character_message.Message {
  let assert Ok(body) =
    item_delete.encode(
      item_delete.ItemDelete(place: item_place.ItemPlace(
        location: 1,
        bag_index:,
      )),
    )
    as "a place fits the message"
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.Inventory(
      asked: character_intent_support.inventory(
        message_id: item_delete.message_id,
        body:,
      ),
    ),
    facts: facts_support.none(),
  )
}

/// The timer follows the earliest moment of the items held (`item_expiry.next_deadline`): a
/// delete of the earliest timed item moves it to the next, a delete of an item with no moment
/// leaves it, and a delete of the last timed item cancels it. The move is made with the answer,
/// not with the ask.
pub fn the_expiry_timer_follows_the_items_a_delete_leaves_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- item_expiry_support.tables_with(lifetimes: [
    #(item_expiry_support.single, 60),
  ])
  // g101 out at 60,000 ms, g102 at 30,000 ms and the lasting g103.
  let #(entered, rules, _) =
    a_player_holding(
      tables:,
      quests: [],
      items: list.filter(timed_items(), fn(item) { item.item_guid != 104 }),
    )
  // name, the slot deleted, the moves the answer makes at 5,000 ms
  let rows = [
    #(
      "the earliest, g102: the timer moves to g101's 60,000 ms, 55,000 ms away",
      11,
      [
        deadline_timer.CancelDeadlineTimer,
        deadline_timer.StartDeadlineTimer(after_ms: 55_000),
      ],
    ),
    #("an item with no moment is no deadline: the timer stays", 12, []),
  ]
  list.each(rows, fn(row) {
    let #(name, slot, moves) = row
    let #(asking, outs) =
      at(
        state: entered,
        rules:,
        after_ms: 5000,
        message: deleting_slot(bag_index: slot),
      )
    assert expiry_moves(outs) == []
      as { name <> ": the ask is out, the timer moves with the answer" }
    let #(_, outs) =
      at(
        state: asking,
        rules:,
        after_ms: 5000,
        message: character_message.Answered(
          outcome: character_ask.Answered(answer: ForItems(
            answer: store.ItemsSaved,
          )),
        ),
      )
    assert expiry_moves(outs) == moves as name
  })
  let #(alone, rules, _) =
    a_player_holding(tables:, quests: [], items: [
      item_expiry_support.single_in_slot(
        guid: 101,
        bag_index: 10,
        expires_at_unix_ms: unix_at(after_ms: 60_000),
      ),
    ])
  let #(asking, _) =
    at(
      state: alone,
      rules:,
      after_ms: 5000,
      message: deleting_slot(bag_index: 10),
    )
  let #(_, outs) =
    at(
      state: asking,
      rules:,
      after_ms: 5000,
      message: character_message.Answered(
        outcome: character_ask.Answered(answer: ForItems(
          answer: store.ItemsSaved,
        )),
      ),
    )
  assert expiry_moves(outs) == [deadline_timer.CancelDeadlineTimer]
    as "no timed item is left, so the timer is cancelled and not started"
}

// ---- interaction_rows_1: the character's rule on a request to talk to a unit ----

/// The client's 0x07EA of this kind for this unit, as the unit forwards it.
fn interaction_request(
  unit_id unit_id: Int,
  kind kind: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  let assert Ok(body) =
    interaction_request_message.encode(InteractionRequest(unit_id:, kind:))
    as "a unit id and a 7-bit kind fit the message"
  let assert Ok(asked) = intent.for_character(message_id: 0x07EA, body:)
    as "the body is one the client's reader accepts"
  character_message.Forwarded(seq: 1, intent: asked, facts:)
}

/// The facts of a picture, the units as they stand beside the player.
fn facts_of(picture picture: shown.Picture) -> unit_facts.Facts {
  facts_support.at(picture:, now_ms: 0)
}

/// Dorian Walker as unit 40 `gap` away, alive or dead, Hostile to the player or not.
fn walker_picture(
  gap gap: Float,
  alive alive: Bool,
  hostile hostile: Bool,
) -> shown.Picture {
  quest_walker_support.walker(gap:, alive:, hostile:)
}

/// The Virtual Battle Beast (Creature2 73464, which gives and receives no quest) as unit 41.
fn with_a_beast(picture picture: shown.Picture) -> shown.Picture {
  let assert Ok(shown.ShownCreature(..) as walker) = dict.get(picture, 40)
    as "the picture holds the walker"
  dict.insert(
    picture,
    41,
    shown.ShownCreature(..walker, creature_id: Creature2Id(73_464)),
  )
}

/// The ids of the frames the outs write.
fn written_ids(outs outs: List(Out)) -> List(Int) {
  cast_support.ids(frames: written(outs:))
}

/// The warnings among the outs.
fn warnings(outs outs: List(Out)) -> List(String) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Log(level: LogWarning, text:) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

/// A request to talk to a quest giver (kind 37, `opcode.0x7ea`) is answered with 0x357 alone when
/// the unit is a shown, alive creature or object whose row gives or receives a quest the player's
/// log shows, not Hostile to the player and within 6.0 + 3.0 of the player's edge (`0x14039d5d0`,
/// `0x1403ad690`); any other is one warning naming why and nothing written, the second time a
/// debug line. The client's own end of an interaction (unit 0, kind 0x65) and its 0x356 are
/// answered with nothing and no warning. Creature2 74812 (Dorian Walker) gives quest 10528 and
/// receives quest 10520; Creature2 73464 gives and receives none.
pub fn interaction_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  let reach = 9.0
  let holding = fn(tables, quest_id) {
    let #(state, rules, _) =
      a_player_holding(
        tables:,
        quests: [quest_support.accepted(quest_id, progress: [0, 0, 0, 0, 0])],
        items: [],
      )
    #(state, rules)
  }
  // answered with the dialog
  let answered = fn(name, state, rules, picture) {
    let message =
      interaction_request(unit_id: 40, kind: 37, facts: facts_of(picture:))
    let #(state, outs) = driver.steps(state:, rules:, messages: [message])
    assert written_ids(outs:) == [0x0357]
      as { name <> ": opcode.0x357, the answer alone" }
    let assert [frame] = written(outs:)
    assert unit_dialog_open.decode(frame.body)
      == Ok(UnitDialogOpen(unit_id: 40, unread_2: 0))
      as { name <> ": opcode.0x357: the answer names the unit" }
    assert warnings(outs:) == [] as name
    let #(_, again) = driver.steps(state:, rules:, messages: [message])
    assert written_ids(outs: again) == [0x0357]
      as {
        name <> ": a repeated request is answered again, no interaction is kept"
      }
  }
  let #(state, rules) = holding(character_tables.shared(), 10_520)
  answered(
    "a giver within 6.0 + 3.0 whose quest the player holds",
    state,
    rules,
    walker_picture(gap: reach -. 0.1, alive: True, hostile: False),
  )
  // A row that gives or receives is a giver as well, for either list.
  use only_gives <- fixture_tables.changed(
    table: "Creature2",
    id: 74_812,
    with: [
      #("questIdReceive00", Integer(0)),
    ],
  )
  let #(state, rules) = holding(only_gives, 10_528)
  answered(
    "a creature that only gives a quest",
    state,
    rules,
    walker_picture(gap: 1.0, alive: True, hostile: False),
  )
  use only_receives <- fixture_tables.changed(
    table: "Creature2",
    id: 74_812,
    with: [#("questIdGiven00", Integer(0))],
  )
  let #(state, rules) = holding(only_receives, 10_520)
  answered(
    "a creature that only receives a quest",
    state,
    rules,
    walker_picture(gap: 1.0, alive: True, hostile: False),
  )
  // each refusal: what it is, the picture, the request's unit, and the words of its one warning
  let #(state, rules) = holding(character_tables.shared(), 10_520)
  let refusals = [
    #("an unseen unit", dict.new(), 99, "not shown"),
    #(
      "a dead creature",
      walker_picture(gap: 1.0, alive: False, hostile: False),
      40,
      "dead",
    ),
    #(
      "a creature whose row has no quest",
      with_a_beast(picture: walker_picture(
        gap: 1.0,
        alive: True,
        hostile: False,
      )),
      41,
      "no quest",
    ),
    #(
      "a creature that is Hostile to the player",
      walker_picture(gap: 1.0, alive: True, hostile: True),
      40,
      "Hostile",
    ),
    #(
      "a giver beyond the reach",
      walker_picture(gap: reach +. 0.1, alive: True, hostile: False),
      40,
      "too far",
    ),
    #(
      "another player's unit",
      dict.from_list([
        #(9, shown.ShownPlayer(state: player_state_support.a_player())),
      ]),
      9,
      "not a creature",
    ),
  ]
  list.each(refusals, fn(row) {
    let #(what, picture, unit_id, words) = row
    let message =
      interaction_request(unit_id:, kind: 37, facts: facts_of(picture:))
    let #(next, first) = driver.steps(state:, rules:, messages: [message])
    assert written_ids(outs: first) == []
      as { what <> " is answered with nothing" }
    let assert [line] = warnings(outs: first)
      as { what <> " is logged once as a warning" }
    assert string.contains(line, words) as { what <> " says why: " <> words }
    assert !list.any(first, fn(out) {
      case out {
        character_out.Ends(..) -> True
        _ -> False
      }
    })
      as { what <> " leaves the connection up" }
    let #(_, second) = driver.steps(state: next, rules:, messages: [message])
    assert written_ids(outs: second) == [] && warnings(outs: second) == []
      as { what <> " is a debug line the second time" }
  })
  // The client's own end of an interaction (opcode.0x7ea), and its 0x356 (opcode.0x356).
  let picture = walker_picture(gap: 1.0, alive: True, hostile: False)
  let assert Ok(responses) =
    intent.for_character(message_id: 0x0356, body: <<>>)
    as "0x356 is accepted"
  let #(_, ended) =
    driver.steps(state:, rules:, messages: [
      interaction_request(unit_id: 0, kind: 0x65, facts: facts_of(picture:)),
      character_message.Forwarded(
        seq: 2,
        intent: responses,
        facts: facts_of(picture:),
      ),
    ])
  assert written_ids(outs: ended) == [] && warnings(outs: ended) == []
    as "an end and a dialog reply are accepted with nothing written and no warning"
}

// ---- interaction_rows_2: the character's rule on a request to open a vendor's window ----

/// 1.0 as the client's reader holds a float (0x3f800000).
const one = 0x3F800000

/// The item the client's reader gets for a stocked row (`0x140097ae0`): named by its position,
/// kind 0, the Item2 row, and every other column 0 with price slots of kind 0.
fn stocked_item(unique_id unique_id: Int, item_id item_id: Int) -> VendorItem {
  let no_price = VendorPriceSlot(kind: 0, amount: 0, currency_id: 0)
  VendorItem(
    unique_id:,
    kind: 0,
    entry_id: item_id,
    currency_type_id: 0,
    stock_count: 0,
    prerequisite_id: 0,
    amount: 0,
    tab_id: 0,
    flags: 0,
    field_10: 0,
    field_11: 0,
    price_slot_1: no_price,
    price_slot_2: no_price,
  )
}

/// A player holding these quests, whose server's vendors are those of `creature_ids`.
fn a_player_among_vendors(
  creature_ids creature_ids: List(Int),
  quests quests: List(QuestRow),
) -> #(State, Rules) {
  let #(state, rules, _) =
    a_player_holding(tables: character_tables.shared(), quests:, items: [])
  #(
    state,
    character_settings.Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        vendors: vendor_support.stocking(creature_ids:),
      ),
    ),
  )
}

/// A request to open a vendor's window (kind 0x31, `opcode.0x7ea`) is answered with 0x90b, the
/// stock in position order with the multipliers 1.0, open and full list, then 0xbc, the player's
/// buyback list. A request the client's own check (CheckInteractionTarget, `0x1403add00`) would
/// refuse is answered with 0x106 and the refusing 0x90b, and one warning naming why: a unit not
/// shown 59; not a creature, no stock or dead 16; a gap over 9.0 17; Hostile 62, in that order.
pub fn interaction_rows_2_test() -> Nil {
  use <- owned_test.run(60_000)
  let reach = 9.0
  let opening = fn(state, rules, picture, unit_id) {
    let message =
      interaction_request(unit_id:, kind: 0x31, facts: facts_of(picture:))
    driver.steps(state:, rules:, messages: [message])
  }
  let #(state, rules) =
    a_player_among_vendors(creature_ids: [74_812], quests: [])
  let #(state, outs) =
    opening(
      state,
      rules,
      walker_picture(gap: reach -. 0.1, alive: True, hostile: False),
      40,
    )
  let assert [items, buyback] = written(outs:)
    as "a vendor within 6.0 + 3.0 is answered with 0x90b, then 0xbc, and nothing else"
  assert items.message_id == 0x090B && buyback.message_id == 0x00BC
  assert vendor_items.decode(items.body)
    == Ok(VendorItems(
      unit_id: 40,
      tabs: [],
      items: [
        stocked_item(unique_id: 1, item_id: 12_044),
        stocked_item(unique_id: 2, item_id: 14_838),
        stocked_item(unique_id: 3, item_id: 20_791),
      ],
      buy_multiplier: one,
      sell_multiplier: one,
      open: 1,
      full_list: 1,
      refuse: 0,
    ))
    as "opcode.0x90b: the stock in position order, no tabs, multipliers 1.0, open and full list, no refusal"
  assert buyback_list.decode(buyback.body) == Ok(BuybackList(entries: []))
    as "opcode.0xbc: nothing has been sold to the vendor"
  assert warnings(outs:) == []
  let #(_, again) =
    opening(
      state,
      rules,
      walker_picture(gap: reach -. 0.1, alive: True, hostile: False),
      40,
    )
  assert written_ids(outs: again) == [0x090B, 0x00BC]
    as "a repeated request is answered again: the connection keeps no interaction"
  // each refusal: what it is, the vendors' creatures, the picture, the unit, the client's code
  // and the words of its one warning
  let refusals = [
    #(
      "an unseen unit",
      [74_812],
      walker_picture(gap: 1.0, alive: True, hostile: False),
      99,
      59,
      "not shown",
    ),
    #(
      "another player's unit",
      [74_812],
      vendor_support.picture_with_walker(gap: 1.0),
      9,
      16,
      "not a creature",
    ),
    #(
      "a creature with no stock",
      [73_464],
      walker_picture(gap: 1.0, alive: True, hostile: False),
      40,
      16,
      "no stock",
    ),
    #(
      "a dead vendor",
      [74_812],
      walker_picture(gap: 1.0, alive: False, hostile: False),
      40,
      16,
      "dead",
    ),
    #(
      "a vendor beyond the reach",
      [74_812],
      walker_picture(gap: reach +. 0.1, alive: True, hostile: False),
      40,
      17,
      "too far",
    ),
    #(
      "a vendor that is Hostile to the player",
      [74_812],
      walker_picture(gap: 1.0, alive: True, hostile: True),
      40,
      62,
      "Hostile",
    ),
    #(
      "a vendor that is both beyond the reach and Hostile: the range is checked first",
      [74_812],
      walker_picture(gap: reach +. 0.1, alive: True, hostile: True),
      40,
      17,
      "too far",
    ),
    #(
      "a Simple unit with stock: a window is opened only for a creature",
      [12_545],
      simple_unit_support.picture(
        creature_id: 12_545,
        faction_id: 219,
        checklist_index: 0,
        gap: 1.0,
        hostile_to: Hostile(exile: False, dominion: False),
      ),
      40,
      16,
      "not a creature",
    ),
  ]
  list.each(refusals, fn(row) {
    let #(what, creature_ids, picture, unit_id, code, words) = row
    let #(state, rules) = a_player_among_vendors(creature_ids:, quests: [])
    let #(next, first) = opening(state, rules, picture, unit_id)
    let assert [error, refusal] = written(outs: first)
      as { what <> " is answered with 0x106, then the refusing 0x90b" }
    assert error.message_id == 0x0106 && refusal.message_id == 0x090B
    assert generic_error.decode(error.body) == Ok(GenericError(code:))
      as { what <> " is refused with the client's code" }
    assert vendor_items.decode(refusal.body)
      == Ok(VendorItems(
        unit_id:,
        tabs: [],
        items: [],
        buy_multiplier: one,
        sell_multiplier: one,
        open: 1,
        full_list: 0,
        refuse: 1,
      ))
      as { what <> " closes the window with no stock (opcode.0x90b)" }
    let assert [line] = warnings(outs: first)
      as { what <> " is logged once as a warning" }
    assert string.contains(line, words) as { what <> " says why: " <> words }
    let #(_, second) = opening(next, rules, picture, unit_id)
    assert written_ids(outs: second) == [0x0106, 0x090B]
      as { what <> " is refused again" }
    assert warnings(outs: second) == []
      as { what <> " is a debug line the second time" }
  })
  // A Simple unit that gives and receives quest 3689 (Creature2 12545), which the player holds,
  // is answered with 0x357 alone: the client checks no unit type (`0x14047a060`), and one whose
  // row gives and receives none is refused as a creature with no quest is.
  let #(holding, rules, _) =
    a_player_holding(
      tables: character_tables.shared(),
      quests: [quest_support.accepted(3689, progress: [])],
      items: [],
    )
  let simple = fn(creature_id) {
    interaction_request(
      unit_id: 40,
      kind: 37,
      facts: facts_of(picture: simple_unit_support.picture(
        creature_id:,
        faction_id: 219,
        checklist_index: 0,
        gap: 8.9,
        hostile_to: Hostile(exile: False, dominion: False),
      )),
    )
  }
  let #(_, giving) =
    driver.steps(state: holding, rules:, messages: [simple(12_545)])
  assert written_ids(outs: giving) == [0x0357] && warnings(outs: giving) == []
    as "a TalkTo of a Simple giver within 6.0 + 3.0 is answered with 0x357 alone"
  let #(_, none) =
    driver.steps(state: holding, rules:, messages: [simple(73_606)])
  assert written_ids(outs: none) == []
    as "a Simple unit with no quest is answered with nothing"
  let assert [line] = warnings(outs: none) as "and logged once as a warning"
  assert string.contains(line, "no quest")
    && !string.contains(line, "not a creature")
    as "the line says the row has no quest: a Simple unit is a unit the client's check reads"
}

// ---- interaction_rows_3: the character's rule on a sale, a buy back and a buy ----

/// One step `after_ms` after the entry, then the unit's applying of each copy it sent: the state
/// and the outs of both, which hold every frame the step writes.
fn settling(
  state state: State,
  rules rules: Rules,
  unit unit: unit_address.UnitAddress,
  after_ms after_ms: Int,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let #(state, outs) = at(state:, rules:, after_ms:, message:)
  let applied =
    list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.Copy(revision:, change:, ..)) ->
          Ok(character_message.Applied(
            from: unit,
            kind: copy.kind_of(change:),
            revision:,
          ))
        _ -> Error(Nil)
      }
    })
  let #(state, released) =
    list.fold(applied, #(state, []), fn(so_far, message) {
      let #(state, outs) = at(state: so_far.0, rules:, after_ms:, message:)
      #(state, list.append(so_far.1, outs))
    })
  #(state, list.append(outs, released))
}

/// The client's message of this id and body, as the unit forwards it with the facts of the walker
/// `gap` away.
fn vendor_message(
  message_id message_id: Int,
  body body: BitArray,
  gap gap: Float,
) -> character_message.Message {
  let assert Ok(asked) = intent.for_character(message_id:, body:)
    as "the body is one the client's reader accepts"
  character_message.Forwarded(
    seq: 1,
    intent: asked,
    facts: facts_of(picture: walker_picture(gap:, alive: True, hostile: False)),
  )
}

fn selling(
  place place: item_place.ItemPlace,
  quantity quantity: Int,
) -> character_message.Message {
  let assert Ok(body) = vendor_sale.encode(VendorSale(place:, quantity:))
    as "a place and a quantity of 32 bits fit the message"
  vendor_message(message_id: 0x0166, body:, gap: 5.9)
}

fn buying_back(buyback_id buyback_id: Int) -> character_message.Message {
  let assert Ok(body) = vendor_buyback.encode(VendorBuyback(buyback_id:))
    as "a buyback id of 32 bits fits the message"
  vendor_message(message_id: 0x00BB, body:, gap: 5.9)
}

fn buying(
  unique_id unique_id: Int,
  quantity quantity: Int,
) -> character_message.Message {
  let assert Ok(body) =
    vendor_purchase.encode(VendorPurchase(unique_id:, quantity:))
    as "a unique id and a quantity of 32 bits fit the message"
  vendor_message(message_id: 0x00BE, body:, gap: 5.9)
}

/// The vendor's request to open its window, answered by 0xbc with the entries held.
fn opening_the_window() -> character_message.Message {
  interaction_request(
    unit_id: 40,
    kind: 0x31,
    facts: facts_of(picture: walker_picture(
      gap: 5.9,
      alive: True,
      hostile: False,
    )),
  )
}

/// The entries of the 0xBC the vendor's window opens with, as the id, the Item2, the quantity and
/// the credits of each in the order sent.
fn buyback_listed(outs outs: List(Out)) -> List(#(Int, Int, Int, Int)) {
  let assert Ok(list_frame) =
    list.find(written(outs:), fn(frame) { frame.message_id == 0x00BC })
    as "a vendor within reach is answered with 0xbc"
  let assert Ok(BuybackList(entries:)) = buyback_list.decode(list_frame.body)
    as "opcode.0xbc: the list decodes"
  list.map(entries, fn(entry) {
    #(entry.buyback_id, entry.item_id, entry.quantity, entry.amount_1)
  })
}

/// Dorian Walker's window open on a player holding 100 credits and, besides the Novice set, 5 of
/// Item2 20791 (guid 500, inventory slot 0).
fn at_the_window(
  tables tables: table_store.Tables,
  stack stack: HeldItem,
) -> #(State, Rules, unit_address.UnitAddress) {
  let #(state, rules, unit) =
    a_player_holding(tables:, quests: [], items: [stack])
  let rules =
    character_settings.Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    )
  let state =
    State(..state, currencies: quest_turn_in_support.credits(total: 100))
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [opening_the_window()])
  assert buyback_listed(outs:) == []
    as "opcode.0xbc: an empty list clears the tab; nothing has been sold"
  #(state, rules, unit)
}

fn stack_of_20791(count count: Int) -> HeldItem {
  item_expiry_support.held(
    guid: 500,
    item2: 20_791,
    location: 1,
    bag_index: 0,
    count:,
    expires_at_unix_ms: None,
  )
}

fn sold_answer(
  amount amount: Int,
  words words: store.ItemWords,
) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(
      answer: ForItems(
        answer: store.Sold(amount:, words: [
          store.SoldWord(item_guid: 500, words:),
        ]),
      ),
    ),
  )
}

/// The frames the outs write to the link and the ones the unit writes first with an items copy,
/// in the order of the outs.
fn all_frames(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

/// A sale of 2 of the 5 items of Item2 20791 at 1 credit each (`item_price_test`) asks the store
/// to delete them against the login's epoch and the 100 credits held (`opcode.0x166`), and its
/// answer writes the credits' total, the gain, the stack's new count (0x17F, reason 7) and the
/// buyback entry (0xBA), nothing before. A second sale is taken against the state the first left.
/// The window's 0xBC then lists every entry, the oldest first, and the list belongs to the
/// player. A buy back asks for the entry's items at the credits the sale paid, writes the total,
/// the grown stack (0x17F, reason 16 Buyback) and the entry's removal (0xBD), takes the entry off
/// the list, and answers an entry already bought back with 0x106 code 14 (Vendor_UnknownItem).
pub fn interaction_rows_3_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let place = item_place.ItemPlace(location: 1, bag_index: 0)
  let #(state, rules, unit) =
    at_the_window(tables:, stack: stack_of_20791(count: 5))
  let #(asked, outs) =
    at(state:, rules:, after_ms: 0, message: selling(place:, quantity: 2))
  let assert [Ask(request: first, ..)] = outs
    as "the accepted sale is the store's ask, nothing written before it is saved"
  assert first
    == store.Items(
      store.SellToVendor(
        account_id: store.AccountId(7),
        character_id: store.character_id(42),
        session_epoch: state.saves.session_epoch,
        currency_type_id: 1,
        held: 100,
        after: 102,
        sold: [
          store.SoldStack(
            item_guid: 500,
            location: 1,
            held_count: 5,
            sold_count: 2,
          ),
        ],
      ),
    )
    as "opcode.0x166: 2 of the 5 held, at the 1 credit each item sells for, fenced by the login's epoch and the 100 credits held"
  let #(sold_once, outs) =
    settling(
      state: asked,
      rules:,
      unit:,
      after_ms: 0,
      message: sold_answer(amount: 102, words: store.plain_words),
    )
  assert cast_support.ids(frames: all_frames(outs:))
    == [0x0919, 0x00DD, 0x017F, 0x00BA]
    as "opcode.0x919 (the total), opcode.0xdd (the gain), 0x17F (3 left, reason 7) and 0xBA (the buyback entry)"
  let #(asked_again, outs) =
    at(
      state: sold_once,
      rules:,
      after_ms: 0,
      message: selling(place:, quantity: 3),
    )
  let assert [Ask(request: second, ..)] = outs
    as "the second sale asks the store"
  assert second
    == store.Items(
      store.SellToVendor(
        account_id: store.AccountId(7),
        character_id: store.character_id(42),
        session_epoch: state.saves.session_epoch,
        currency_type_id: 1,
        held: 102,
        after: 105,
        sold: [
          store.SoldStack(
            item_guid: 500,
            location: 1,
            held_count: 3,
            sold_count: 3,
          ),
        ],
      ),
    )
    as "the second sale is taken against the state after the first: 3 are left and 102 credits are held"
  let #(sold_twice, _) =
    settling(
      state: asked_again,
      rules:,
      unit:,
      after_ms: 0,
      message: sold_answer(amount: 105, words: store.plain_words),
    )
  let #(_, listing) =
    driver.steps(state: sold_twice, rules:, messages: [opening_the_window()])
  let entries = buyback_listed(outs: listing)
  assert entries == [#(1, 20_791, 2, 2), #(2, 20_791, 3, 3)]
    as "opcode.0xbc: every entry held, the oldest sale first, as 0xBA adds the newest last"
  let #(_, relisting) =
    driver.steps(state: sold_twice, rules:, messages: [opening_the_window()])
  assert buyback_listed(outs: relisting) == entries
    as "a second opening sends the same list: the list belongs to the player, not the window"
  // The buy back of entry 1 from the state after the first sale.
  let #(back_asked, outs) =
    at(
      state: sold_once,
      rules:,
      after_ms: 0,
      message: buying_back(buyback_id: 1),
    )
  let assert [Ask(request: back, ..)] = outs as "the buy back asks the store"
  assert back
    == store.Items(
      store.BuyFromVendor(
        account_id: store.AccountId(7),
        character_id: store.character_id(42),
        session_epoch: state.saves.session_epoch,
        currency_type_id: 1,
        held: 102,
        cost: 2,
        grow: [store.StackGrowth(item_guid: 500, held_count: 3, new_count: 5)],
        make: [],
        item2_id: id.Item2Id(20_791),
        reuse_item_guid: None,
        satchel: [],
      ),
    )
    as "opcode.0xbb: the entry's 2 items for the 2 credits the sale paid, back into the held stack of 3"
  let #(bought_back, outs) =
    settling(
      state: back_asked,
      rules:,
      unit:,
      after_ms: 0,
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(answer: store.Bought(amount: 100, made: [])),
        ),
      ),
    )
  let assert [total, grown, removed] = all_frames(outs:)
    as "a 0x919, a 0x17F for the grown stack, then a 0xBD"
  assert currency_changed.decode(total.body)
    == Ok(CurrencyChanged(kind: 0, total: 100, field_3: 0, field_4: 0))
    as "opcode.0x919: kind 0 sets the credits to the total the store left"
  assert item_count_changed.decode(grown.body)
    == Ok(ItemCountChanged(item_guid: 500, count: 5, reason: 16))
    as "Item.CodeEnumItemUpdateReason: Buyback is 16"
  assert buyback_removed.decode(removed.body)
    == Ok(buyback_removed.BuybackRemoved(buyback_id: 1))
    as "opcode.0xbd: the id of the entry bought back"
  let #(_, listing) =
    driver.steps(state: bought_back, rules:, messages: [opening_the_window()])
  assert buyback_listed(outs: listing) == []
    as "the entry left the list the character holds: opening the vendor sends none"
  let #(_, again) =
    driver.steps(state: bought_back, rules:, messages: [
      buying_back(buyback_id: 1),
    ])
  assert !list.any(again, is_ask)
    as "an entry already bought back asks the store nothing"
  let assert [refusal] = written(outs: again)
    as "and is answered with one message"
  assert generic_error.decode(refusal.body) == Ok(GenericError(code: 14))
    as "enum 14, Vendor_UnknownItem"
}

/// The 0x111 each item added by the outs carries: the guid and the milliseconds to its moment
/// (`opcode.0x111.time_left`).
fn times_left(outs outs: List(Out)) -> List(#(Int, Int)) {
  list.filter_map(all_frames(outs:), fn(frame) {
    case frame.message_id == item_added.message_id {
      True -> {
        let assert Ok(added) = item_added.decode(frame.body)
          as "the 0x111 decodes"
        Ok(#(added.held_item.item.item_guid, added.held_item.item.time_left_ms))
      }
      False -> Error(Nil)
    }
  })
}

/// A timed item at a vendor: a sale of the only timed stack takes its moment off the timer, a
/// buy back makes the stack again with the moment it had when it was sold (the countdown does not
/// stop on the buyback list; a server choice, marked as a guess in `item_expiry`) and sends it with
/// the time left to that moment, at least 1 once it has passed, and a purchase of a timed row
/// makes the stack with a moment one lifetime from the purchase (`Item2.expirationTimeMinutes`),
/// sent with its whole lifetime (`opcode.0x111.time_left`).
pub fn interaction_rows_4_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 20791 runs out after 5 minutes and 14838 after 1, which no row of the client's
  // vendors does.
  use tables <- item_expiry_support.tables_with(lifetimes: [
    #(20_791, 5),
    #(14_838, 1),
  ])
  let place = item_place.ItemPlace(location: 1, bag_index: 0)
  let stack =
    item_expiry_support.held(
      guid: 500,
      item2: 20_791,
      location: 1,
      bag_index: 0,
      count: 5,
      expires_at_unix_ms: Some(unix_at(after_ms: 25_000)),
    )
  let #(state, rules, unit) = at_the_window(tables:, stack:)
  let #(asked, outs) =
    at(state:, rules:, after_ms: 0, message: selling(place:, quantity: 5))
  let assert [Ask(..)] = outs as "the sale asks the store"
  let #(sold, outs) =
    settling(
      state: asked,
      rules:,
      unit:,
      after_ms: 0,
      message: sold_answer(amount: 105, words: stack.words),
    )
  assert expiry_moves(outs) == [deadline_timer.CancelDeadlineTimer]
    as "the stack sold is no longer held, so its moment is no deadline and the timer is cancelled"
  // The buy back 15,000 ms in, 10,000 ms before the moment, and 40,000 ms in, after it.
  list.each(
    [
      #(15_000, 10_000, [deadline_timer.StartDeadlineTimer(after_ms: 10_000)]),
      #(40_000, 1, [deadline_timer.StartDeadlineTimer(after_ms: 0)]),
    ],
    fn(row) {
      let #(after_ms, time_left, moves) = row
      let #(back_asked, outs) =
        at(state: sold, rules:, after_ms:, message: buying_back(buyback_id: 1))
      let assert [
        Ask(request: store.Items(store.BuyFromVendor(make: [made], ..)), ..),
      ] = outs
        as "the buy back asks the store to make the stack again"
      assert made.words.expires_at_unix_ms == Some(unix_at(after_ms: 25_000))
        as "the stack is made with the moment it had when it was sold, not a new lifetime"
      let #(_, outs) =
        settling(
          state: back_asked,
          rules:,
          unit:,
          after_ms:,
          message: character_message.Answered(
            outcome: character_ask.Answered(
              answer: ForItems(
                answer: store.Bought(amount: 100, made: [
                  item_expiry_support.held(
                    guid: 900,
                    item2: 20_791,
                    location: made.location,
                    bag_index: made.bag_index,
                    count: 5,
                    expires_at_unix_ms: made.words.expires_at_unix_ms,
                  ),
                ]),
              ),
            ),
          ),
        )
      assert times_left(outs:) == [#(900, time_left)]
        as "opcode.0x111.time_left: the time left to the same moment, at least 1 once it has passed"
      assert expiry_moves(outs) == moves
        as "the timer is set for the moment, in 0 ms when it has passed"
    },
  )
  // A purchase of position 2, Item2 14838 at 67 credits.
  let #(plain, rules, unit) =
    at_the_window(tables:, stack: stack_of_20791(count: 5))
  let #(buying_asked, outs) =
    at(
      state: plain,
      rules:,
      after_ms: 0,
      message: buying(unique_id: 2, quantity: 1),
    )
  let assert [
    Ask(request: store.Items(store.BuyFromVendor(make: [new_stack], ..)), ..),
  ] = outs
    as "the purchase asks the store to make one stack"
  assert new_stack.words.expires_at_unix_ms == Some(unix_at(after_ms: 60_000))
    as "the new stack runs out one lifetime, 60,000 ms, from the purchase"
  let #(_, outs) =
    settling(
      state: buying_asked,
      rules:,
      unit:,
      after_ms: 0,
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(
            answer: store.Bought(amount: 33, made: [
              item_expiry_support.held(
                guid: 900,
                item2: 14_838,
                location: new_stack.location,
                bag_index: new_stack.bag_index,
                count: 1,
                expires_at_unix_ms: new_stack.words.expires_at_unix_ms,
              ),
            ]),
          ),
        ),
      ),
    )
  assert expiry_moves(outs)
    == [deadline_timer.StartDeadlineTimer(after_ms: 60_000)]
    as "the first timed item starts the timer for its lifetime"
  assert times_left(outs:) == [#(900, 60_000)]
    as "opcode.0x111.time_left: the new item is sent with its whole lifetime"
}

/// Whatever the held item that ran out is, the whole stack is asked of the store as a delete and
/// its 0x148 carries the reason 26, Expired: a stack of 5 in a bag, an item in the bank, and an
/// item the player cannot delete (the row's own flag `Item2.flags` 0x10000 refuses the player's
/// action, not an item that ran out).
pub fn an_item_that_runs_out_is_deleted_whole_wherever_it_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(row) =
    item2.get(
      tables: fixture_tables.shared(),
      id: id.Item2Id(item_expiry_support.single),
    )
    as "the fixture holds the single item's row"
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: item_expiry_support.single,
    with: [#("flags", Integer(int.bitwise_or(row.flags, 0x10000)))],
  )
  let due = Some(unix_at(after_ms: 30_000))
  let cases = [
    #(
      "a stack of 5 in a bag",
      item_expiry_support.held(
        guid: 301,
        item2: item_expiry_support.stackable,
        location: 1,
        bag_index: 10,
        count: 5,
        expires_at_unix_ms: due,
      ),
    ),
    #(
      "an item in the bank",
      item_expiry_support.held(
        guid: 302,
        item2: item_expiry_support.single,
        location: 2,
        bag_index: 0,
        count: 1,
        expires_at_unix_ms: due,
      ),
    ),
    #(
      "an item the player cannot delete",
      item_expiry_support.single_in_slot(
        guid: 303,
        bag_index: 10,
        expires_at_unix_ms: unix_at(after_ms: 30_000),
      ),
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, item) = row
    let #(state, rules, unit) =
      a_player_holding(tables:, quests: [], items: [item])
    let #(asking, outs) =
      at(
        state:,
        rules:,
        after_ms: 30_000,
        message: character_message.Expiring(facts: facts_support.none()),
      )
    let assert [
      Ask(request: store.Items(store.DeleteItem(item: asked, ..)), ..),
    ] = outs
      as { name <> ": the item is asked of the store as a delete" }
    assert asked == item as { name <> ": the whole stack is asked" }
    let #(_, outs) =
      settling(
        state: asking,
        rules:,
        unit:,
        after_ms: 30_000,
        message: character_message.Answered(
          outcome: character_ask.Answered(answer: ForItems(
            answer: store.ItemsSaved,
          )),
        ),
      )
    assert removed_in(outs:) == [#(item.item_guid, 26)]
      as { name <> ": the 0x148 carries the reason 26, Expired" }
  })
}

// ---- item_charges_rows: the character's rule on a spend the unit tells it of ----

/// The unit's spend numbered `ref` of the item `item_guid`, as it tells the character at the press.
fn spending(
  unit unit: unit_address.UnitAddress,
  ref ref: Int,
  item_guid item_guid: Int,
) -> character_message.Message {
  character_message.Spend(
    from: unit,
    ref:,
    item_guid:,
    facts: facts_support.none(),
    gives: item_gives.nothing,
  )
}

/// The held item running out `due_in_ms` after the entry.
fn timed(item item: HeldItem, due_in_ms due_in_ms: Int) -> HeldItem {
  store.HeldItem(
    ..item,
    words: store.ItemWords(
      ..item.words,
      expires_at_unix_ms: Some(unix_at(after_ms: due_in_ms)),
    ),
  )
}

/// The store is asked to save what a use spends, with the item as the character holds it: a
/// stack of 5 lowered to 4, an item of 3 charges to 2, and the last charge as a delete. A saved
/// answer moves the item expiry timer only when it removes the only timed item. A store that did
/// not save it (a warning) or refused it (an error) leaves the item as the store holds it: one
/// line, the unit given the true items, nothing written, and the next spend asks the same. A store
/// that cannot say what it did ends the connection. The cast already shown at the press stands.
pub fn the_spend_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- item_charge_support.with_charged_rows
  let account_id = store.AccountId(7)
  let character_id = store.character_id(42)
  let asked_for = fn(item) {
    let #(state, rules, unit) =
      a_player_holding(tables:, quests: [], items: [item])
    let #(waiting, outs) =
      at(
        state:,
        rules:,
        after_ms: 0,
        message: spending(unit:, ref: 1, item_guid: item.item_guid),
      )
    let assert [
      Ask(request: store.Items(request), kind: character_ask.Spending(..)),
    ] = outs
      as "the spend asks the store"
    #(waiting, rules, unit, request, state.saves.session_epoch)
  }
  // the ask for each item, and what the store holds after a saved spend
  list.each(
    [
      #(
        "a stack of 5 is lowered to 4",
        item_charge_support.stack(count: 5),
        fn(epoch) {
          store.SpendItem(
            account_id:,
            character_id:,
            session_epoch: epoch,
            item: item_charge_support.stack(count: 5),
            stack_count: 4,
            charges: 1,
            gives: item_gives.nothing,
          )
        },
      ),
      #(
        "an item of 3 charges holds 2",
        item_charge_support.single(charges: 3),
        fn(epoch) {
          store.SpendItem(
            account_id:,
            character_id:,
            session_epoch: epoch,
            item: item_charge_support.single(charges: 3),
            stack_count: 1,
            charges: 2,
            gives: item_gives.nothing,
          )
        },
      ),
      #(
        "the last charge removes the item",
        item_charge_support.single(charges: 1),
        fn(epoch) {
          store.DeleteItem(
            account_id:,
            character_id:,
            session_epoch: epoch,
            item: item_charge_support.single(charges: 1),
            gives: item_gives.nothing,
          )
        },
      ),
    ],
    fn(row) {
      let #(why, item, expected) = row
      let #(_, _, _, request, epoch) = asked_for(item)
      assert request == expected(epoch)
        as {
          why <> ": the character asks the store with the item as it holds it"
        }
    },
  )
  // the timer: the last charge removes the only timed item and cancels it; a charge or a count
  // lowered leaves the item and its moment
  list.each(
    [
      #(
        timed(item: item_charge_support.single(charges: 1), due_in_ms: 30_000),
        [deadline_timer.CancelDeadlineTimer],
        "the last charge removes the only timed item, so no moment is left and the timer is cancelled",
      ),
      #(
        timed(item: item_charge_support.single(charges: 3), due_in_ms: 30_000),
        [],
        "a charge lowered leaves the item and its moment: the timer stays",
      ),
      #(
        timed(item: item_charge_support.stack(count: 5), due_in_ms: 30_000),
        [],
        "a stack lowered by one leaves the item and its moment: the timer stays",
      ),
    ],
    fn(row) {
      let #(item, moves, why) = row
      let #(waiting, rules, unit, _, _) = asked_for(item)
      let #(_, outs) =
        settling(
          state: waiting,
          rules:,
          unit:,
          after_ms: 0,
          message: character_message.Answered(
            outcome: character_ask.Answered(answer: ForItems(
              answer: store.ItemsSaved,
            )),
          ),
        )
      assert expiry_moves(outs) == moves as why
    },
  )
  // a store that did not save it: the item stays as the store holds it
  list.each(
    [
      #(store.ItemsNotSaved, LogWarning),
      #(store.SaveRefused(constraint: "a_check"), LogError),
    ],
    fn(answer) {
      let #(answer, level) = answer
      let item = item_charge_support.single(charges: 3)
      let #(waiting, rules, unit, request, _) = asked_for(item)
      let #(refused, outs) =
        at(
          state: waiting,
          rules:,
          after_ms: 0,
          message: character_message.Answered(
            outcome: character_ask.Answered(answer: ForItems(answer:)),
          ),
        )
      assert list.filter_map(outs, fn(out) {
          case out {
            character_out.Log(level: logged, ..) -> Ok(logged)
            _ -> Error(Nil)
          }
        })
        == [level]
        as "the refusal is logged once, as an error when the store refused by a constraint"
      assert written(outs:) == []
        as "nothing is written by the character: the cast stands (one use may go uncharged)"
      assert list.any(outs, fn(out) {
        case out {
          ToUnit(unit_message.Copy(change: copy.ItemsChanged(items:, ..), ..)) ->
            list.contains(items, item)
          _ -> False
        }
      })
        as "the unit is given the items as the store holds them, so it writes the item's true frame"
      let #(settled, _) =
        driver.steps(state: refused, rules:, messages: [
          character_message.Applied(
            from: unit,
            kind: copy.ItemsKind,
            revision: 1,
          ),
        ])
      let #(_, again) =
        at(
          state: settled,
          rules:,
          after_ms: 5000,
          message: spending(unit:, ref: 2, item_guid: item.item_guid),
        )
      let assert [Ask(request: next, ..)] = again as "the next spend asks"
      assert next == store.Items(request)
        as "the item is as the store holds it: the next press asks the same"
    },
  )
  // a store that cannot say what it did ends the connection, the cast and the frame shown at the
  // press standing
  list.each(
    [
      #(
        character_ask.Answered(answer: store.Unavailable),
        "the store is unavailable",
      ),
      #(character_ask.NotRunning, "the store was not running"),
      #(character_ask.NoAnswerInTime, "the store gave no answer in time"),
      #(character_ask.EndedBeforeAnswer, "the store ended before it answered"),
    ],
    fn(row) {
      let #(outcome, why) = row
      let #(waiting, rules, _, _, _) =
        asked_for(item_charge_support.single(charges: 3))
      let #(_, outs) =
        at(
          state: waiting,
          rules:,
          after_ms: 0,
          message: character_message.Answered(outcome:),
        )
      assert outs
        == [
          character_out.Ends(
            level: LogError,
            text: "the spend of a charge of the item 4000001: " <> why,
          ),
        ]
        as "an error line and the end, nothing written: nothing says whether the charge was spent"
    },
  )
  // An expiry firing that arrived while the spend was out is taken after its answer and asks for
  // the delete of the stack that ran out.
  let single = item_charge_support.single(charges: 3)
  let due = timed(item: item_charge_support.stack(count: 5), due_in_ms: 0)
  let #(state, rules, unit) =
    a_player_holding(tables:, quests: [], items: [single, due])
  let #(waiting, _) =
    at(
      state:,
      rules:,
      after_ms: 29_000,
      message: spending(unit:, ref: 1, item_guid: single.item_guid),
    )
  let #(answered, _) =
    at(
      state: waiting,
      rules:,
      after_ms: 30_500,
      message: character_message.Answered(
        outcome: character_ask.Answered(answer: ForItems(
          answer: store.ItemsSaved,
        )),
      ),
    )
  let #(_, outs) =
    at(
      state: answered,
      rules:,
      after_ms: 30_500,
      message: character_message.Expiring(facts: facts_support.none()),
    )
  let assert [Ask(request: store.Items(store.DeleteItem(item:, ..)), ..)] = outs
    as "the firing taken after the spend's answer asks for the delete"
  assert item.item_guid == 4_000_002
}
