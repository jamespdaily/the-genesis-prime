//// The character's rule for a reward track claim (`character_rule.step` on
//// `RewardTrackClaimRequested`, and on the store's answer), over the shared fixture tables.
//// Expected values come from these places.
//// - `RewardTrackCanClaim` (0x1404d2240): the client sends 0x7CE only for a milestone whose
////   cost the points reach and whose bit is clear; every other request is one the client would
////   not send, so it gets no answer and no write.
//// - `opcode.0x7ce.answer`: the answer to a granted claim is the track's 0x7D5 with the same
////   points and the claimed bit set; the client has no refusal message to read.
//// - The committed RewardTrackRewards row 69 (PvE track, final milestone, cost 5,000): three
////   Item2 choices (90844, 90845, 72417), 2,500,000 credits of currency 1, all of which a
////   character gets (`GetCurrencyCap.entitlement_14`).
//// - The reward item is told with the reason RewardTrack (39, `Item.CodeEnumItemUpdateReason`
////   read from the client's table at 0x140c33530).
//// - A claim the bags have no room for is answered with the 0x106 code 27 and changes nothing: a
////   marked guess, as the client's check (`RewardTrackCanClaim`) does not test the bags, so the
////   client sends the claim and the server picks the quest turn-in's answer.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/reward_track_progress.{
  type RewardTrackProgress, RewardTrackProgress,
}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step

import genesis_prime/platform/store/store.{
  type HeldRewardTrack, HeldItem, HeldRewardTrack, RewardTrackAlreadyClaimed,
  RewardTrackClaimed,
}
import genesis_prime/shared/item/item_frame
import gleam/list
import support/character_rule_driver_support
import support/character_tables
import support/friendship_support
import support/item_builder
import tools/owned_test

const pve_track = 5

/// A 14-bit reward id no RewardTrackRewards row holds: a value the client can send.
const no_row_reward = 16_383

/// 39 RewardTrack of Item.CodeEnumItemUpdateReason (the client's table at 0x140c33530, row 39).
const reward_track_reason = 39

/// 27 Item_InventoryFull, the code the client's list of generic errors holds for a full bag.
const item_inventory_full = 27

/// The reward id of the PvE track's final milestone: its cost is 5,000 points.
const final_reward = 69

/// A player of the shared tables holding these reward track rows when it enters the world.
fn player_holding(tracks tracks: List(HeldRewardTrack)) -> #(State, Rules) {
  let #(player, rules) = character_rule_driver_support.a_player_with(quests: [])
  #(State(..player.character, reward_tracks: tracks), rules)
}

fn claiming(
  state state: State,
  rules rules: Rules,
  at at: Int,
  reward_id reward_id: Int,
  choice_index choice_index: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: at),
    message: character_message.RewardTrackClaimRequested(
      reward_id:,
      choice_index:,
    ),
  )
}

fn progress_of(frames frames: List(Frame)) -> List(RewardTrackProgress) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == reward_track_progress.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(message) = reward_track_progress.decode(frame.body)
          as "the 0x7D5 the rule writes decodes"
        Ok(message)
      }
    }
  })
}

fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: 2000),
    message: character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForItems(answer:)),
    ),
  )
}

pub fn a_full_bag_refuses_the_claim_and_leaves_the_bit_clear_test() -> Nil {
  use <- owned_test.run(60_000)
  let tracks = [
    HeldRewardTrack(reward_track_id: pve_track, points: 5000, claimed_mask: 0),
  ]
  let #(full, rules) = loot.a_player_with_full_bags(quests: [])
  let state = State(..full.character, reward_tracks: tracks)
  let #(after, outs) =
    claiming(state:, rules:, at: 1000, reward_id: final_reward, choice_index: 0)
  assert friendship_support.asks_of(outs:) == []
    as "a claim with no room asks the store nothing"
  assert character_rule_driver_support.link_frames(outs:)
    == [character_frame.generic_error_frame(code: item_inventory_full)]
    as "and tells the client only the 0x106 with the code of a full bag, the answer a quest turn-in gives"
  assert after == state as "and changes nothing: the bit stays clear"
  // The control: with the bags free the same claim is asked of the store.
  let #(free, rules) = player_holding(tracks:)
  let #(_, outs) =
    claiming(
      state: free,
      rules:,
      at: 1000,
      reward_id: final_reward,
      choice_index: 0,
    )
  let assert [
    Ask(
      request: store.Items(store.ClaimRewardTrack(
        expected_claimed_mask: 0,
        row:,
        reward: store.TrackItem(placed:),
        credits_held: 0,
        credits_after: 2_500_000,
        ..,
      )),
      ..,
    ),
  ] = friendship_support.asks_of(outs:)
    as "a claim with a free bag asks the store to save the bit, the item and the credits"
  assert row
    == HeldRewardTrack(
      reward_track_id: pve_track,
      points: 5000,
      claimed_mask: 16,
    )
    as "the row after the claim holds the milestone's bit"
  assert placed.item2_id == Item2Id(90_844)
    as "choice 0 of row 69 gives Item2 90844"
}

pub fn a_claim_is_answered_with_the_tracks_new_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let tracks = [
    HeldRewardTrack(reward_track_id: pve_track, points: 5000, claimed_mask: 0),
  ]
  let #(state, rules) = player_holding(tracks:)
  let #(asked, outs) =
    claiming(state:, rules:, at: 1000, reward_id: final_reward, choice_index: 0)
  let assert [Ask(request: store.Items(store.ClaimRewardTrack(row:, ..)), ..)] =
    friendship_support.asks_of(outs:)
    as "the claim asks the store"
  let made = [
    HeldItem(
      ..item_builder.held_item(),
      item_guid: 9001,
      item2_id: Item2Id(90_844),
      location: 1,
      bag_index: 7,
      stack_count: 1,
    ),
  ]
  // The answer, the frame ids written, the track the client is told, the row held after, the
  // credits held after, and why.
  let rows = [
    #(
      RewardTrackClaimed(
        made:,
        credits: 2_500_000,
        row:,
        held_items: [],
        account_currencies: [],
      ),
      [0x0111, 0x0919, 0x00DD, 0x07D5],
      [
        RewardTrackProgress(
          reward_track_id: pve_track,
          points: 5000,
          claimed_milestones: 16,
          field_4: 0,
          active: 1,
        ),
      ],
      [row],
      2_500_000,
      "a saved claim: the item, the credits, then the track's new state",
    ),
    #(
      RewardTrackAlreadyClaimed(row: HeldRewardTrack(
        reward_track_id: pve_track,
        points: 6000,
        claimed_mask: 31,
      )),
      [0x07D5],
      [
        RewardTrackProgress(
          reward_track_id: pve_track,
          points: 6000,
          claimed_milestones: 31,
          field_4: 0,
          active: 1,
        ),
      ],
      [
        HeldRewardTrack(
          reward_track_id: pve_track,
          points: 6000,
          claimed_mask: 31,
        ),
      ],
      0,
      "a bit stored first: the stored state alone, with no item and no credits",
    ),
    #(
      store.ItemsNotSaved,
      [],
      [],
      tracks,
      0,
      "a claim the store did not save: nothing is told and the bit stays clear",
    ),
  ]
  list.each(rows, fn(row) {
    let #(answer, ids, progress, held, credits, why) = row
    let #(after, outs) = answered(state: asked, rules:, answer:)
    assert character_rule_driver_support.written_ids(outs:) == ids as why
    assert progress_of(frames: character_rule_driver_support.link_frames(outs:))
      == progress
      as why
    assert after.reward_tracks == held as why
    assert currency.held(
        currencies: after.currencies,
        currency_type_id: currency.credits_type,
      )
      == credits
      as why
  })
  // The saved claim's item is held.
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: RewardTrackClaimed(
        made:,
        credits: 2_500_000,
        row:,
        held_items: [],
        account_currencies: [],
      ),
    )
  assert list.any(after.items, fn(item) { item.item_guid == 9001 })
    as "the item the store made is held"
  let assert [item, ..] = made
  assert list.first(character_rule_driver_support.link_frames(outs:))
    == Ok(item_frame.held_item_frame(
      tables: character_tables.shared(),
      item:,
      now_unix_ms: step.unix_milliseconds(now: world_entry_support.after(
        ms: 2000,
      )),
      reason: reward_track_reason,
    ))
    as "the item is told with the reason RewardTrack"
}

pub fn a_second_claim_of_the_same_bit_in_one_stay_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let state =
    world_entry_support.entry_with_reward_tracks_played(
      tables:,
      character: world_entry_support.character(class: 1, faction: 166, level: 3),
      reward_tracks: [
        HeldRewardTrack(
          reward_track_id: pve_track,
          points: 5000,
          claimed_mask: 0,
        ),
      ],
    )
  let rules = world_entry_support.character_rules(character: state, tables:)
  let #(asked, outs) =
    claiming(state:, rules:, at: 1000, reward_id: final_reward, choice_index: 0)
  let assert [Ask(request: store.Items(store.ClaimRewardTrack(row:, ..)), ..)] =
    friendship_support.asks_of(outs:)
    as "the first claim asks the store"
  let #(after, _) =
    answered(
      state: asked,
      rules:,
      answer: RewardTrackClaimed(
        made: [
          HeldItem(
            ..item_builder.held_item(),
            item_guid: 9001,
            item2_id: Item2Id(90_844),
            location: 1,
            bag_index: 7,
            stack_count: 1,
          ),
        ],
        credits: 2_500_000,
        row:,
        held_items: [],
        account_currencies: [],
      ),
    )
  let #(again, outs) =
    claiming(
      state: after,
      rules:,
      at: 3000,
      reward_id: final_reward,
      choice_index: 1,
    )
  assert friendship_support.asks_of(outs:) == []
    as "the same bit claimed again asks the store nothing"
  assert character_rule_driver_support.written_ids(outs:) == []
    as "and writes nothing"
  assert again == after as "and changes nothing"
  // A reward id no row holds is refused as well.
  let #(_, outs) =
    claiming(
      state: after,
      rules:,
      at: 3000,
      reward_id: no_row_reward,
      choice_index: 0,
    )
  assert friendship_support.asks_of(outs:) == []
    as "an id no row holds asks the store nothing"
}
