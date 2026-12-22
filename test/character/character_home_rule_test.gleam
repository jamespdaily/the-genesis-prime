//// How a character comes to own a home, at the character's rule: a housing quest it holds
//// makes it ask the store to settle it on the Skyplot, and the store's answer is sent to
//// the client. Expected values come from these places.
//// - The housing quests are Quest2 9160 for the Exile (faction 167) and 9159 for the
////   Dominion (faction 166), both of level 14. The client's LevelUpUnlock row 124 names the
////   unlock of housing and LocalizedText 552563 tells the player the call that offers it.
//// - HousingPropertyInfo 35 is the client's one Skyplot property (`skyplot_property_test`).
//// - `opcode.0x10e`, `0x14077f8d0`, `0x14077faa0`: the client's housing basics are the
////   residence id (64 bits), a second id and the privacy bits; a residence id that is not 0
////   makes the client take the player as a homeowner.
//// - When a home is owed, and that it is kept when the quest is abandoned, are this
////   server's design (the second a marked guess).

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, Ends, Log,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/housing_basics.{HousingBasics}
import genesis_prime/data/message/recall_action.{RecallHouse}
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store.{
  ForResidence, HeldResidence, ResidenceNotHeld, ResidenceRefused,
  ResidenceSettled,
}
import genesis_prime/shared/spell/recall_spells
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/quest_request_support
import support/quest_support
import tools/owned_test

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

/// Quest2 9160, the Exile's housing quest, and 9159, the Dominion's.
const exile_quest = 9160

const dominion_quest = 9159

/// Quest2 9160 and 9159 require level 14 (`preq_level`).
const quest_level = 14

const exile = 167

const dominion = 166

/// A quest the client holds as Mentioned (lua QuestState 5), as the communicator's call
/// leaves it, then Abandoned (6) and Ignored (7).
const mentioned = 5

const abandoned = 6

const ignored = 7

const frame_0x10e = 0x010E

fn held() -> store.HeldResidence {
  HeldResidence(residence_id: 12, housing_property_info_id: the_property)
}

/// A level 14 player of the faction holding these quest rows, as its entry left it.
fn a_player(
  faction faction: Int,
  quests quests: List(store.QuestRow),
) -> #(driver.Player, Rules) {
  driver.a_player_of_faction(
    tables: character_tables.shared(),
    faction:,
    level: quest_level,
    quests:,
  )
}

/// The completion passes the shell fires while the character owes one and waits on no ask
/// (`connection/character.completing`), five at most: the state and every out.
fn completed(
  state state: State,
  rules rules: Rules,
  passes passes: Int,
) -> #(State, List(Out)) {
  case passes > 0 && character.owes_completion(state:) && state.asking == None {
    False -> #(state, [])
    True -> {
      let #(state, outs) =
        driver.steps(state:, rules:, messages: [
          character_message.Completing(facts: facts_support.none()),
        ])
      let #(state, rest) = completed(state:, rules:, passes: passes - 1)
      #(state, list.append(outs, rest))
    }
  }
}

/// Each message and the completion passes it leaves owed, and first those the state owes
/// already: the state and every out, in order.
fn run(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> #(State, List(Out)) {
  list.fold(messages, completed(state:, rules:, passes: 5), fn(so_far, message) {
    let #(state, outs) =
      driver.steps(state: so_far.0, rules:, messages: [message])
    let #(state, after) = completed(state:, rules:, passes: 5)
    #(state, list.flatten([so_far.1, outs, after]))
  })
}

fn abandon(quest_id quest_id: Int) -> character_message.Message {
  character_message.Forwarded(
    seq: 2,
    intent: character_intent_support.quest_abandon_of(quest_id:),
    facts: facts_support.none(),
  )
}

fn answered(answer answer: store.ResidenceAnswer) -> character_message.Message {
  character_message.Answered(character_ask.Answered(ForResidence(answer)))
}

/// The settles the outs ask the store for.
fn settles_asked(outs outs: List(Out)) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Residence(store.SettleCharacter(..)) as request, ..) ->
        Ok(request)
      _ -> Error(Nil)
    }
  })
}

pub fn accepting_either_housing_quest_with_no_home_asks_to_settle_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(exile, exile_quest), #(dominion, dominion_quest)], fn(row) {
    let #(faction, quest_id) = row
    let #(player, rules) =
      a_player(faction:, quests: [
        quest_support.known(quest_id:, state: mentioned),
      ])
    let #(before, unasked) = run(state: player.character, rules:, messages: [])
    assert settles_asked(unasked) == []
      as "a quest that is only mentioned owes no home"
    let #(_, outs) =
      run(state: before, rules:, messages: [
        quest_request_support.accepting(quest_id:, facts: facts_support.none()),
      ])
    assert settles_asked(outs)
      == [driver.settle_request(rules:, state: before, property: the_property)]
      as "Quest2 9160 or 9159 accepted with no home: the store is asked once to settle the character on HousingPropertyInfo 35"
  })
}

pub fn an_owed_home_is_granted_at_world_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("accepted", quest_support.accepted(exile_quest, [0, 0, 0, 0])),
      #(
        "achieved",
        quest_support.active(
          quest_id: exile_quest,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 0,
          progress: [0, 0, 4, 1],
        ),
      ),
      #("completed", quest_support.completed(quest_id: exile_quest, at: 0)),
    ],
    fn(row) {
      let #(how, saved) = row
      let #(player, rules) = a_player(faction: exile, quests: [saved])
      assert character.owes_completion(state: player.character)
        as { how <> ": the entry leaves the home owed" }
      let #(asking, outs) = run(state: player.character, rules:, messages: [])
      assert settles_asked(outs)
        == [
          driver.settle_request(
            rules:,
            state: player.character,
            property: the_property,
          ),
        ]
        as { how <> ": and the settle is asked at once" }
      let #(after, more) =
        run(state: asking, rules:, messages: [
          answered(ResidenceSettled(residence: held())),
        ])
      assert after.residence == Some(held())
        as { how <> ": the answer gives the home" }
      assert settles_asked(more) == []
        as { how <> ": and nothing more is asked" }
    },
  )
}

pub fn no_housing_quest_or_a_home_already_held_asks_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("no record", []),
      #("mentioned", [quest_support.known(exile_quest, mentioned)]),
      #("abandoned", [quest_support.known(exile_quest, abandoned)]),
      #("ignored", [quest_support.known(exile_quest, ignored)]),
    ],
    fn(row) {
      let #(how, quests) = row
      let #(player, rules) = a_player(faction: exile, quests:)
      let #(_, outs) = run(state: player.character, rules:, messages: [])
      assert settles_asked(outs) == [] as { how <> ": no home is owed" }
    },
  )
  // A home already held: the quest it holds asks nothing, and neither does taking the quest
  // again when the quest's own save was lost.
  let #(player, rules) =
    a_player(faction: exile, quests: [
      quest_support.accepted(exile_quest, [0, 0, 0, 0]),
    ])
  let owner = State(..player.character, residence: Some(held()))
  let #(_, outs) = run(state: owner, rules:, messages: [])
  assert settles_asked(outs) == [] as "a home already held is not asked again"
  let #(player_again, rules_again) =
    a_player(faction: exile, quests: [
      quest_support.known(exile_quest, mentioned),
    ])
  let owner_again = State(..player_again.character, residence: Some(held()))
  let #(_, outs) =
    run(state: owner_again, rules: rules_again, messages: [
      quest_request_support.accepting(
        quest_id: exile_quest,
        facts: facts_support.none(),
      ),
    ])
  assert settles_asked(outs) == []
    as "a second accept after a lost quest save asks nothing: the home is held"
  // The same quest with no home is the one that asks.
  let #(_, outs) = run(state: player.character, rules:, messages: [])
  assert settles_asked(outs)
    == [
      driver.settle_request(
        rules:,
        state: player.character,
        property: the_property,
      ),
    ]
    as "an accepted housing quest with no home asks"
}

pub fn the_settle_answer_sends_the_residence_and_moves_no_bag_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) =
    a_player(faction: exile, quests: [
      quest_support.accepted(exile_quest, [0, 0, 0, 0]),
    ])
  let #(asking, outs) = run(state: player.character, rules:, messages: [])
  assert settles_asked(outs)
    == [
      driver.settle_request(
        rules:,
        state: player.character,
        property: the_property,
      ),
    ]
  let #(after, outs) =
    driver.steps(state: asking, rules:, messages: [
      answered(ResidenceSettled(residence: held())),
    ])
  assert after.residence == Some(held()) && after.asking == None
    as "the residence is the character's at the answer"
  assert driver.written_ids(outs) == [frame_0x10e]
    as "opcode.0x10e: the answer sends the housing basics alone: no system line and no ability or bag message"
  assert list.map(driver.link_frames(outs:), fn(frame) {
      housing_basics.decode(frame.body)
    })
    == [Ok(HousingBasics(residence_id: 12, field_2: 0, privacy: 0))]
    as "the residence id the store made, a second id of 0 and privacy 0"
}

pub fn a_refused_or_failed_settle_changes_nothing_and_is_asked_again_at_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let quests = [quest_support.accepted(exile_quest, [0, 0, 0, 0])]
  list.each(
    [
      #("not held", ResidenceNotHeld),
      #("refused", ResidenceRefused(constraint: "a_check")),
    ],
    fn(row) {
      let #(how, answer) = row
      let #(player, rules) = a_player(faction: exile, quests:)
      let #(asking, outs) = run(state: player.character, rules:, messages: [])
      assert settles_asked(outs)
        == [
          driver.settle_request(
            rules:,
            state: player.character,
            property: the_property,
          ),
        ]
      let #(after, outs) =
        run(state: asking, rules:, messages: [answered(answer)])
      assert after.residence == None as { how <> ": no home" }
      assert driver.written_ids(outs) == []
        as { how <> ": the client is sent nothing" }
      assert !driver.ends(outs:) as { how <> ": and the connection goes on" }
      assert settles_asked(outs) == []
        as { how <> ": the same process does not ask again" }
      // The next login's process.
      let #(next, rules) = a_player(faction: exile, quests:)
      let #(_, outs) = run(state: next.character, rules:, messages: [])
      assert settles_asked(outs)
        == [
          driver.settle_request(
            rules:,
            state: next.character,
            property: the_property,
          ),
        ]
        as { how <> ": the next login asks again" }
    },
  )
  // A store that did not answer may have committed: the connection ends, and the next login
  // loads the home or asks again.
  let #(player, rules) = a_player(faction: exile, quests:)
  let #(asking, _) = run(state: player.character, rules:, messages: [])
  let #(after, outs) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Answered(character_ask.Answered(store.Unavailable)),
    ])
  assert after.residence == None
  assert list.any(outs, fn(out) {
    case out {
      Ends(level: LogError, ..) -> True
      _ -> False
    }
  })
    as "an unanswered settle ends the connection"
}

pub fn abandoning_the_housing_quest_keeps_the_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) =
    a_player(faction: exile, quests: [
      quest_support.known(exile_quest, mentioned),
    ])
  let #(asking, outs) =
    run(state: player.character, rules:, messages: [
      quest_request_support.accepting(
        quest_id: exile_quest,
        facts: facts_support.none(),
      ),
    ])
  assert settles_asked(outs)
    == [
      driver.settle_request(
        rules:,
        state: player.character,
        property: the_property,
      ),
    ]
  let #(owner, _) =
    run(state: asking, rules:, messages: [
      answered(ResidenceSettled(residence: held())),
    ])
  let #(after, outs) =
    run(state: owner, rules:, messages: [abandon(exile_quest)])
  assert after.residence == Some(held())
    as "abandoning the quest leaves the home (marked guess)"
  assert settles_asked(outs) == []
  let #(_, outs) =
    run(state: after, rules:, messages: [
      quest_request_support.accepting(
        quest_id: exile_quest,
        facts: facts_support.none(),
      ),
    ])
  assert settles_asked(outs) == []
    as "taking the quest again asks nothing: the home is held"
}

pub fn a_house_press_by_a_non_owner_moves_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    world_entry_support.character(class: 1, faction: exile, level: quest_level)
  let #(effects, played, unit) =
    world_entry_support.entry_at_played(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      now: world_entry_support.now(),
    )
  let bag =
    world_entry_support.items_added(frames: world_entry_support.frames_of(
      effects:,
    ))
    |> list.filter(fn(added) { added.held_item.item.location == 4 })
    |> list.map(fn(added) { added.held_item.item.item_id })
  assert list.contains(bag, recall_spells.house_item_base)
    as "Spell4Base 22919: a player with no home holds the House item, so the client can press it"
  let rules =
    world_entry_support.character_rules(
      character: played,
      tables: character_tables.shared(),
    )
  let #(after, outs) =
    driver.steps(state: played, rules:, messages: [
      character_message.Recall(
        from: played.unit,
        action: RecallHouse,
        source: character_message.Pressed,
        health: 700,
        alive: True,
        map: unit.map,
      ),
    ])
  assert after == played as "a non-owner's House press changes nothing"
  assert list.all(outs, fn(out) {
    case out {
      Log(..) -> True
      _ -> False
    }
  })
    as "no map ask, no move for the unit and no message: the client's housing result is for the hologram"
  let assert [line] = driver.warnings(outs:)
    as "the press is logged once, as a warning"
  assert string.contains(line, "no residence")
}
