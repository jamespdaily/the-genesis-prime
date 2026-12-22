//// "Housing of the Future" (Quest2 9160 for the Exiles, 9159 for the Dominion) as
//// `character_rule` takes it from the client's own rows. Expected values come from these
//// places.
//// - Quest2 9160 and 9159: flags 2097164 (0x4 accept and 0x8 turn-in by communicator),
////   level 14.
//// - Quest2Reward 5949 and 5950 (9160), 5951 and 5952 (9159): the player takes one of the
////   items 41983 and 41984.
//// - QuestObjective 16550 (flags 160), 17643 (flags 48), 17920 (type 14, TargetGroup 8966 for
////   the Exiles: the four displays, Creature2 54400, 54401, 54403, 54404; 17921 for the
////   Dominion, TargetGroup 10965: Creature2 65296 to 65299) and 18082, 18081 (type 12, the
////   hologram, Creature2 26350).

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ask}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/quest_turn_in
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{HeldResidence}
import genesis_prime/shared/quest/objective_event
import gleam/list
import gleam/option.{Some}
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/quest_request_support
import support/quest_support
import tools/owned_test

/// A quest the client holds as Mentioned (lua QuestState 5), as the communicator's call
/// leaves it.
const mentioned = 5

const accepted = 1

const achieved = 2

const completed = 3

/// Creature2 26350, the Protostar housing hologram.
const hologram = 26_350

/// One faction's quest: its id, its displays, and the reward the player chooses with the item
/// it names.
type Housing {
  Housing(
    faction: Int,
    quest_id: Int,
    displays: List(Int),
    reward_id: Int,
    item_id: Int,
  )
}

fn both_factions() -> List(Housing) {
  [
    Housing(
      faction: 167,
      quest_id: 9160,
      displays: [54_400, 54_401, 54_403, 54_404],
      reward_id: 5950,
      item_id: 41_984,
    ),
    Housing(
      faction: 166,
      quest_id: 9159,
      displays: [65_296, 65_297, 65_298, 65_299],
      reward_id: 5951,
      item_id: 41_983,
    ),
  ]
}

/// A level 14 player of the faction who was called about the quest and holds a home already,
/// so that the quest alone is what the steps change.
fn called(housing housing: Housing) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: character_tables.shared(),
      faction: housing.faction,
      level: 14,
      quests: [
        quest_support.known(quest_id: housing.quest_id, state: mentioned),
      ],
    )
  let residence =
    Some(HeldResidence(residence_id: 12, housing_property_info_id: 35))
  #(character.State(..player.character, residence:), rules)
}

/// The intent from the player's own unit.
fn sent(intent intent: intent_character.Intent) -> character_message.Message {
  character_message.Forwarded(seq: 1, intent:, facts: facts_support.none())
}

/// The client's 0x035B accept of the quest at the communicator, which names no item.
fn accept(quest_id quest_id: Int) -> character_message.Message {
  sent(
    intent: intent_character.Quest(asked: character_intent_support.quest(
      message_id: quest_accept.message_id,
      body: quest_request_support.accept_body(
        location: 300,
        bag_index: 4_294_967_295,
        quest_id:,
      ),
    )),
  )
}

/// The client's 0x035D hand-in of the quest at the communicator, with the chosen reward.
fn hand_in(housing housing: Housing) -> character_message.Message {
  let assert Ok(body) =
    quest_turn_in.encode(quest_turn_in.QuestTurnIn(
      quest_id: housing.quest_id,
      reward_id: housing.reward_id,
      by_communicator: 1,
    ))
    as "a quest and a reward fit the message"
  sent(
    intent: intent_character.QuestTurnedIn(
      turn_in: character_intent_support.turn_in(body:),
    ),
  )
}

/// The use of the creature at `checklist_index` of its objective, as the unit tells it.
fn used(
  state state: State,
  creature creature: Int,
  checklist_index checklist_index: Int,
) -> character_message.Message {
  character_message.Event(
    from: state.unit,
    facts: facts_support.none(),
    event: character_message.Counted(event: objective_event.Used(
      target: quest_support.unit_of(creature:),
      checklist_index:,
      unit: quest_support.unit_ref(unit_id: 100 + checklist_index),
      by_item: False,
    )),
  )
}

/// The four displays, then the hologram.
fn required_uses(
  state state: State,
  housing housing: Housing,
) -> List(character_message.Message) {
  list.append(
    list.index_map(housing.displays, fn(creature, checklist_index) {
      used(state:, creature:, checklist_index:)
    }),
    [used(state:, creature: hologram, checklist_index: 0)],
  )
}

fn steps(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages:)
}

/// The quest's saved row, as the log holds it.
fn row_of(state state: State, quest_id quest_id: Int) -> store.QuestRow {
  let assert Ok(row) =
    list.find(quest_log.rows(log: state.quests, now_ms: 0), fn(row) {
      row.quest_id == quest_id
    })
    as "the log holds the quest"
  row
}

fn state_of(state state: State, quest_id quest_id: Int) -> Int {
  quest_support.state_of(row: row_of(state:, quest_id:))
}

pub fn the_two_housing_quests_are_taken_and_handed_in_by_communicator_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(both_factions(), fn(housing) {
    let quest_id = housing.quest_id
    let #(state, rules) = called(housing:)
    let #(state, _) = steps(state:, rules:, messages: [accept(quest_id:)])
    assert state_of(state:, quest_id:) == accepted
      as "Quest2 9160 and 9159, flags 0x4: a quest the player was only told about is accepted at the communicator"
    let #(state, _) =
      steps(state:, rules:, messages: required_uses(state:, housing:))
    assert state_of(state:, quest_id:) == achieved
    let #(state, outs) = steps(state:, rules:, messages: [hand_in(housing:)])
    let assert [placed] =
      list.filter_map(outs, fn(out) {
        case out {
          Ask(request: store.Items(store.TurnInQuest(placed:, ..)), ..) ->
            Ok(placed)
          _ -> Error(Nil)
        }
      })
      as "flags 0x8: and is handed in there, which saves the turn-in"
    assert list.map(placed, fn(stack) { stack.item2_id })
      == [Item2Id(housing.item_id)]
      as "Quest2Reward 5949 to 5952: the chosen item is given, and it alone"
    let #(state, _) =
      steps(state:, rules:, messages: [
        character_message.Answered(
          character_ask.Answered(
            store.ForItems(
              store.TurnedIn(credits: 0, made: [], account_currencies: []),
            ),
          ),
        ),
      ])
    assert state_of(state:, quest_id:) == completed
      as "the store saved it: the quest is completed"
  })
}

pub fn the_housing_quest_completes_with_its_two_optional_steps_open_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(both_factions(), fn(housing) {
    let quest_id = housing.quest_id
    let #(state, rules) = called(housing:)
    let #(state, _) = steps(state:, rules:, messages: [accept(quest_id:)])
    let #(displays, last) =
      list.split(required_uses(state:, housing:), list.length(housing.displays))
    let #(state, _) = steps(state:, rules:, messages: displays)
    assert state_of(state:, quest_id:) == accepted
      as "with the hologram not yet used the quest is not achieved"
    let #(state, _) = steps(state:, rules:, messages: last)
    assert state_of(state:, quest_id:) == achieved
      as "QuestObjective flags 160 and 48: the objectives 16550 and 17643 are not waited for"
    let assert store.ActiveRow(active:, ..) = row_of(state:, quest_id:)
    assert list.take(active.progress, 2) == [0, 0]
      as "and both stay open: nothing counted them"
  })
}
