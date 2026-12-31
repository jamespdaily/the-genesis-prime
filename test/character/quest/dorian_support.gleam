//// What the tests of a client's turn-in at Dorian Walker share: a player at Dorian Walker
//// (Creature2 74812) holding quest 10520 Achieved, his facts, and the steps up to the ask of
//// the store (`quest_turn_in_support` holds the rule's own inputs).

import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, ToLink}
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/item/loot_bag_content
import genesis_prime/shared/tradeskill/harvest_yield
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import gleam/dict
import gleam/list
import gleam/option
import gleam/set
import shared/creature/spawn_support
import support/character_intent_support
import support/character_rule_driver_support.{type Player, Player} as driver
import support/facts_support
import support/quest_support
import support/quest_walker_support

/// A player at Dorian Walker (Creature2 74812) holding quest 10520 Achieved, with his facts: the
/// scene the turn-in tests share (`quest_turn_in_support`). The turn-in gives 1055 experience and
/// the level rises from 1.
pub fn a_player_at_dorian(
  tables tables: table_store.Tables,
) -> #(Player, Rules, unit_facts.Facts) {
  a_player_at_dorian_holding(tables:, quest_id: 10_520, tradeskills: [])
}

/// A player at Dorian Walker holding quest `quest_id` Achieved and these tradeskill entries. The
/// tables must have Dorian receive the quest when it is not 10520.
pub fn a_player_at_dorian_holding(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> #(Player, Rules, unit_facts.Facts) {
  let character =
    store.Character(
      ..world_entry_support.character(class: 5, faction: 167, level: 1),
      race_id: id.RaceId(3),
    )
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [quest_turn_in_support.achieved(quest_id:)],
      now: world_entry_support.now(),
    )
  // The entry re-derives the state of a quest with objectives from the world, so the log (and
  // the copy of it the unit holds) is set to the Achieved row after it.
  let log =
    quest_support.log_of(rows: [quest_turn_in_support.achieved(quest_id:)])
  let entered =
    Player(
      character: State(
        ..played,
        tradeskills:,
        quests: log,
        sent_quests: copy.Quests(
          ..played.sent_quests,
          view: quest_log.view(log:),
        ),
      ),
      unit:,
    )
  let rules =
    Rules(
      tables:,
      numbers: spawn_support.numbers,
      drops: creature_drop.none(),
      bag_contents: loot_bag_content.none(),
      store_catalog: store_catalog.none(),
      harvest: harvest_yield.none(),
      loadout: entered.unit.loadout,
      account_id: AccountId(7),
      quests: world_entry_support.quest_rules(),
      realm_name: "Test Realm",
      realm_id: 1,
      connection: ConnectionId(1),
      dev_commands: False,
      given_entitlements: world_entry_support.given_entitlements(),
      bind_places: dict.new(),
      beaconed_missions: set.new(),
      ending_by_ms: option.None,
    )
  let facts =
    facts_support.at(
      picture: quest_walker_support.walker(
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    )
  #(entered, rules, facts)
}

/// `count` bytes of entropy, all zero.
pub fn zeros(count count: Int) -> BitArray {
  list.fold(list.repeat(0, count), <<>>, fn(bytes, byte) {
    <<bytes:bits, byte>>
  })
}

/// The player of `a_player_at_dorian`, holding these achievement entries.
pub fn a_player_holding_at_dorian(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
) -> #(Player, Rules, unit_facts.Facts) {
  let #(entered, rules, facts) = a_player_at_dorian(tables:)
  #(
    Player(..entered, character: State(..entered.character, achievements: held)),
    rules,
    facts,
  )
}

/// The state and effects after the client's turn-in of quest 10520 at Dorian is taken, with the
/// roll of its rewards answered by zero entropy: the effects hold the ask of the store.
pub fn turn_in_asked(
  entered entered: Player,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  turn_in_of_asked(entered:, rules:, facts:, quest_id: 10_520)
}

/// `turn_in_asked` for the turn-in of quest `quest_id` at Dorian.
pub fn turn_in_of_asked(
  entered entered: Player,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  quest_id quest_id: Int,
) -> #(State, List(Out)) {
  asked_and_drawn(
    state: entered.character,
    rules:,
    message: character_message.Forwarded(
      seq: 1,
      intent: character_intent_support.turn_in_of(quest_id:),
      facts:,
    ),
  )
}

/// The character after a turn-in's ask and the draw it may ask for first.
pub fn asked_and_drawn(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let #(state, outs) = driver.steps(state:, rules:, messages: [message])
  case outs {
    [character_out.Draw(count:)] ->
      driver.steps(state:, rules:, messages: [
        character_message.Drawn(entropy: zeros(count:)),
      ])
    _ -> #(state, outs)
  }
}

/// The store's answer that a turn-in is saved: the credits it left the character, no row made.
pub fn saved(
  turn_in turn_in: quest_turn_in.TurnIn,
) -> character_message.Message {
  answered_with(
    answer: store.TurnedIn(
      credits: turn_in.credits_after,
      made: [],
      account_currencies: [],
    ),
  )
}

/// An answer of the store to the ask.
pub fn answered_with(
  answer answer: store.ItemsAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForItems(answer:)),
  )
}

/// The frames the outs write, or settle the client's intent with, in order.
pub fn frames_of(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      _ -> []
    }
  })
}

/// What the character does at the message after a turn-in is asked: its state, and every frame
/// it writes, in order, once the unit applied each copy it was sent (the frames a pending copy
/// holds back are written then).
pub fn after(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Frame)) {
  let #(state, outs) = driver.steps(state:, rules:, messages: [message])
  let #(state, released) = driver.applied_each(state:, rules:, outs:)
  #(state, list.append(frames_of(outs:), frames_of(outs: released)))
}

/// The player at the Dorian scene, holding these contracts Achieved, with the dispenser beside
/// them in place of Dorian Walker.
pub fn at_the_dispenser(
  tables tables: table_store.Tables,
  contracts contracts: List(Int),
  tracks tracks: List(store.HeldRewardTrack),
) -> #(Player, Rules, unit_facts.Facts) {
  let assert [first, ..] = contracts
  let #(entered, rules, _) =
    a_player_at_dorian_holding(tables:, quest_id: first, tradeskills: [])
  let log =
    quest_support.log_of(
      rows: list.map(contracts, fn(quest_id) {
        quest_turn_in_support.achieved(quest_id:)
      }),
    )
  let state =
    State(
      ..entered.character,
      quests: log,
      sent_quests: copy.Quests(
        ..entered.character.sent_quests,
        view: quest_log.view(log:),
      ),
      reward_tracks: tracks,
    )
  let facts =
    facts_support.at(
      picture: quest_walker_support.creature(
        creature_id: 69_721,
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    )
  #(Player(..entered, character: state), rules, facts)
}
