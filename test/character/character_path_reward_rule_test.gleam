//// How the character's rule pays what a path owes it (`character_rule`, `path_reward`): the
//// item of one PathReward row asked of the store at a time, after the path mission save.
//// Expected values come from these places.
//// - PathReward 32: Soldier level 3 (120 experience) gives item 12886.
//// - PathReward 375: Soldier level 2 gives a Dominion character title 200.
//// - `GenericError` 27: the bags are full.
//// - `Item.CodeEnumItemUpdateReason`: PathReward is 11.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_rule.{type Out, type Rules, Ends, Log}
import genesis_prime/character/message as character_message
import genesis_prime/character/path_reward
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, HeldItem, HeldTitle, PathExperience,
}
import genesis_prime/shared/item/item_frame
import gleam/list
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/item_builder
import support/path_unlock_support
import tools/owned_test

const inventory_full = 27

const soldier_level_three = 120

/// A Dominion Soldier at path level 3 who owns the title of level 2, holding what it holds.
fn a_soldier(player player: driver.Player, paid paid: List(Int)) -> State {
  State(
    ..player.character,
    loaded: store.Character(..player.character.loaded, path: 0),
    titles: [HeldTitle(title_id: 200, revoked: False, received_unix_seconds: 1)],
    path_experience: PathExperience(
      ..player.character.path_experience,
      soldier: soldier_level_three,
    ),
    path_rewards: path_reward.starting(paid:),
  )
}

fn completing(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Completing(facts: facts_support.none()),
  ])
}

fn made() -> HeldItem {
  HeldItem(
    ..item_builder.held_item(),
    item_guid: 9001,
    item2_id: Item2Id(12_886),
    location: 1,
    bag_index: 7,
    stack_count: 1,
  )
}

fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Answered(outcome:),
  ])
}

fn paid_answer(
  answer answer: store.PathMissionsAnswer,
) -> character_ask.Outcome {
  character_ask.Answered(answer: store.ForPathMissions(answer:))
}

/// The claim of reward 32 the outs ask for, or none.
fn claimed(outs outs: List(Out)) -> List(Int) {
  path_unlock_support.asked(outs:)
  |> list.filter_map(fn(request) {
    case request {
      store.PathMissions(store.ClaimPathReward(path_reward_id:, placed:, ..))
        if placed.item2_id == Item2Id(12_886)
      -> Ok(path_reward_id)
      _ -> Error(Nil)
    }
  })
}

pub fn a_full_bag_keeps_the_reward_owed_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(full, rules) = loot.a_player_with_full_bags(quests: [])
  let state = a_soldier(player: full, paid: [])
  let #(state, outs) = completing(state:, rules:)
  assert claimed(outs:) == [] as "no room, so nothing is asked"
  assert driver.link_frames(outs:)
    == [character_frame.generic_error_frame(code: inventory_full)]
    as "the client is told the bags are full"
  assert !character.owes_completion(state:)
    as "and nothing is tried again while the bags are as they were"
  let #(state, outs) = completing(state:, rules:)
  assert driver.link_frames(outs:) == [] as "told once"
  assert claimed(outs:) == []
  // Another change that frees no room is tried and told nothing.
  let assert [first, ..rest] = state.items
  let still_full =
    State(..state, items: [
      HeldItem(..first, stack_count: first.stack_count + 1),
      ..rest
    ])
  let #(state, outs) = completing(state: still_full, rules:)
  assert driver.link_frames(outs:) == [] as "not told again"
  assert claimed(outs:) == []
  // An item leaves the bags.
  let freed =
    State(
      ..state,
      items: list.filter(state.items, fn(item) { item.item_guid != 700 }),
    )
  assert character.owes_completion(state: freed)
    as "an item that left is a reason to try again"
  let #(_, outs) = completing(state: freed, rules:)
  assert claimed(outs:) == [32] as "the reward is claimed"
}

pub fn a_reward_lost_before_its_save_is_owed_at_the_next_play_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let played = fn(paid) {
    let entry =
      world_entry_support.entry_rewarded(
        tables:,
        character: store.Character(
          ..world_entry_support.character(class: 1, faction: 166, level: 4),
          path: 0,
        ),
        path_experience: PathExperience(
          soldier: soldier_level_three,
          settler: 0,
          scientist: 0,
          explorer: 0,
        ),
        path_rewards: paid,
      )
    let state = world_entry_support.judged(state: entry.character)
    let rules =
      world_entry_support.character_rules(character: entry.character, tables:)
    completing(state:, rules:).1
  }
  list.each(
    [
      #([], [32], "lost before the save: owed at the next play"),
      #([32], [], "saved, and only the answer lost: nothing is owed"),
    ],
    fn(row) {
      let #(paid, asked, because) = row
      assert claimed(outs: played(paid)) == asked as because
    },
  )
}

pub fn a_refused_claim_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) =
    driver.a_player_in(tables: character_tables.shared(), level: 4, quests: [])
  let state =
    a_soldier(player:, paid: [])
    |> fn(state) { State(..state, loaded: state.loaded) }
  let #(asking, outs) = completing(state:, rules:)
  assert claimed(outs:) == [32] as "the claim is asked"
  list.each(
    [
      #("not held", paid_answer(store.PathMissionsNotHeld)),
      #(
        "refused",
        paid_answer(store.PathMissionsRefused(
          constraint: "character_path_reward_id_in_range",
        )),
      ),
      #("store unavailable", character_ask.Answered(answer: store.Unavailable)),
      #("no answer in time", character_ask.NoAnswerInTime),
    ],
    fn(row) {
      let #(when, outcome) = row
      let #(after, outs) = answered(state: asking, rules:, outcome:)
      assert driver.link_frames(outs:) == [] as { when <> ": nothing is told" }
      assert !list.any(outs, fn(out) {
        case out {
          Ends(..) -> True
          _ -> False
        }
      })
        as { when <> ": play goes on" }
      assert list.length(
          list.filter(outs, fn(out) {
            case out {
              Log(..) -> True
              _ -> False
            }
          }),
        )
        == 1
        as { when <> ": one log line" }
      assert after.items == asking.items as { when <> ": no item" }
      assert after.path_rewards.paid == set.new()
        as { when <> ": nothing held as paid" }
      assert claimed(outs: completing(state: after, rules:).1) == []
        as { when <> ": owed again at the next login, not asked in a loop" }
    },
  )
  // The paid answer joins the item and tells it, and the row is held as paid.
  let #(after, outs) =
    answered(
      state: asking,
      rules:,
      outcome: paid_answer(store.PathRewardPaid(made: [made()])),
    )
  assert list.contains(after.items, made()) as "the item is in the bags"
  assert after.path_rewards.paid == set.from_list([32])
  let told =
    item_frame.placed_frames(
      tables: rules.tables,
      made: [made()],
      grow: [],
      now_unix_ms: 0,
      reason: 11,
    )
  assert list.map(driver.all_frames(outs:), fn(frame) { frame.message_id })
    == list.map(told, fn(frame) { frame.message_id })
    as "the item messages"
  assert claimed(outs: completing(state: after, rules:).1) == [] as "paid once"
}
