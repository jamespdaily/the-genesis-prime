//// The tradeskill rewards of a quest turn-in (`genesis_prime/character/quest/quest_tradeskill_reward`,
//// taken through `genesis_prime/character/quest/quest_turn_in`). Expected values come from these places.
//// - `Quest2Reward.quest2RewardTypeId` 4: the object is a TradeskillTier id and `objectAmount` is a
////   percent of that tier's `questXp`. The client's amount rule `0x1405be210` gives 0 for a tier
////   with no row, the tier's `questXp` for an amount of 100, and otherwise the amount times
////   0.01f times `questXp` in 32-bit floats, cut to a whole number. Jim decided on 2026-12-05
////   that the server follows it. The expected numbers below are worked by hand in those floats:
////   the amount 10 of a `questXp` of 10 is 0 (the exact share is 1), and 5 percent of 4860 is
////   242 (the exact share is 243).
//// - `0x140557000` refuses the turn-in of a fixed type 4 row whose tier's tradeskill has no
////   active entry in the player's list (the client's text 60109 names the profession).
//// - Quest2Reward type 5: the object is a Tradeskill id (`0x140665c80`). What the grant does beyond
////   showing the name is a marked guess: the server learns it as the trainer does, with no
////   replacement, and leaves it out with a logged line when the book does not take it.
//// - Marked guesses: experience is added as the client keeps it, with no cap; entries keep the
////   order of their first change.
//// - Fixture rows: Quest2Reward 2471 is quest 5084's (tier 1 of tradeskill 1, 50 percent; tier 1
////   has questXp 18); 4138 is quest 7415's (tier 40 of tradeskill 17, 50 percent, questXp 10).
////   TradeskillTier 2 (tradeskill 1) has questXp 72, 25 (tradeskill 13) has 4860, 52 (tradeskill
////   19) and 65 (tradeskill 2) have 0. Tradeskills 12, 13 and 21 are rows a trainer teaches.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/quest/quest_tradeskill_reward.{
  ChosenRow, NotLearned, Rewarded,
}
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_trade.{Log}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/data/table/quest2_reward.{Quest2Reward}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/string
import support/character_support
import support/character_tables
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Integer}
import support/tradeskill_learn_support
import support/vendor_support
import tools/owned_test

/// The experience a type 4 row of tier `tier` and percent `amount` gives.
fn gives(tier tier: Int, amount amount: Int) -> Int {
  quest_tradeskill_reward.quest_experience(
    tables: fixture_tables.shared(),
    reward: support.reward_row(type_number: 4, object_id: tier, amount:),
  )
}

pub fn an_experience_reward_of_100_gives_the_tiers_quest_experience_test() -> Nil {
  use <- owned_test.run(10_000)
  assert gives(tier: 1, amount: 100) == 18
    as "tier 1 of tradeskill 1 has questXp 18 (TradeskillTier 1)"
  assert gives(tier: 2, amount: 100) == 72 as "tier 2 has questXp 72"
  assert gives(tier: 25, amount: 100) == 4860 as "tier 25 has questXp 4860"
  assert gives(tier: 40, amount: 100) == 10
    as "tier 40 of tradeskill 17 has questXp 10"
  let tables = fixture_tables.shared()
  assert quest_tradeskill_reward.rewarded(
      tables:,
      given: [support.reward_row(type_number: 4, object_id: 2, amount: 100)],
      book: [
        tradeskill_learn_support.held_active(1, 300),
        tradeskill_learn_support.held_active(12, 5),
      ],
    )
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(1, 372)],
      left_out: [],
    )
    as "the row adds 72 to the held entry of tradeskill 1 and changes no other entry"
}

pub fn an_experience_reward_of_another_percent_gives_that_share_cut_to_a_whole_number_in_32_bit_floats_test() -> Nil {
  use <- owned_test.run(10_000)
  // Tier, percent, the experience, and why.
  let cases = [
    #(2, 50, 36, "50 percent of 72"),
    #(2, 75, 54, "75 percent of 72"),
    #(2, 125, 90, "125 percent of 72"),
    #(2, 166, 119, "166 percent of 72 is 119.52, cut to 119"),
    #(2, 275, 198, "275 percent of 72"),
    #(1, 75, 13, "75 percent of 18 is 13.5, cut to 13"),
    #(1, 125, 22, "125 percent of 18 is 22.5, cut to 22"),
    #(1, 166, 29, "166 percent of 18 is 29.88, cut to 29"),
    #(1, 275, 49, "275 percent of 18 is 49.5, cut to 49"),
    #(25, 166, 8067, "166 percent of 4860"),
    #(
      40,
      10,
      0,
      "10 percent of 10 is 0 in 32-bit floats (10 times 0.01f is a little under 0.1), where the exact share is 1",
    ),
    #(
      25,
      5,
      242,
      "5 percent of 4860 is 242 in 32-bit floats, where the exact share is 243",
    ),
  ]
  list.each(cases, fn(entry) {
    let #(tier, amount, expected, why) = entry
    assert gives(tier:, amount:) == expected as why
  })
}

pub fn an_experience_reward_whose_tier_gives_no_quest_experience_changes_nothing_and_sends_no_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // Tier 52 is tradeskill 19's and tier 65 tradeskill 2's: each has questXp 0.
  list.each([#(52, 19), #(65, 2)], fn(entry) {
    let #(tier, tradeskill_id) = entry
    assert gives(tier:, amount: 100) == 0 as "a tier with questXp 0 gives 0"
    assert quest_tradeskill_reward.rewarded(
        tables:,
        given: [
          support.reward_row(type_number: 4, object_id: tier, amount: 100),
        ],
        book: [tradeskill_learn_support.held_active(tradeskill_id, 50)],
      )
      == Rewarded(changes: [], left_out: [])
      as "no entry changes for a gain of 0"
  })
  assert gives(tier: 9999, amount: 100) == 0
    as "a tier with no row gives 0, as the client's rule does"
  assert quest_tradeskill_reward.rewarded(
      tables:,
      given: [support.reward_row(type_number: 4, object_id: 1, amount: 100)],
      book: [tradeskill_learn_support.held_active(1, 50)],
    )
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(1, 68)],
      left_out: [],
    )
    as "a tier with questXp 18 does change the entry: the cases above are the tier's doing"
  // The same through a turn-in: quest 7415's row names tier 52, so the turn-in asks for no entry
  // and the answer sends no 0x0860.
  use tables <- support.with_changes(changes: [
    support.receiving(7415),
    #("Quest2Reward", 4138, [#("objectId", Integer(52))]),
  ])
  let scene =
    support.Scene(..support.scene(quest_id: 7415), tradeskills: [
      tradeskill_learn_support.held_active(19, 50),
    ])
  let #(turn_in, _) = support.asked(scene:, tables:)
  assert turn_in.tradeskills == []
    as "the turn-in asks the store to save no entry"
  let assert quest_turn_in.Saved(then:, ..) =
    quest_turn_in.answered(
      tables: character_tables.shared(),
      turn_in:,
      items: [],
      currencies: support.held_currencies(scene:),
      account_currencies: support.no_account_currencies(),
      tradeskills: turn_in.tradeskills,
      talents: tradeskill_book.Talents(dict.new(), dict.new()),
      answer: store.TurnedIn(
        credits: turn_in.credits_after,
        made: [],
        account_currencies: [],
      ),
      now_unix_ms: 0,
    )
    as "the store's answer is saved"
  assert !list.contains(
    list.map(vendor_support.frames(effects: then), fn(frame) {
      frame.message_id
    }),
    tradeskill_update.message_id,
  )
    as "no 0x0860 is sent"
}

pub fn experience_is_added_to_the_held_active_entry_and_never_capped_test() -> Nil {
  use <- owned_test.run(10_000)
  // The cap is a marked guess: the client keeps the sum as sent, and retail's top tier is open.
  let tables = fixture_tables.shared()
  let rewarded = fn(book, rows) {
    quest_tradeskill_reward.rewarded(tables:, given: rows, book:)
  }
  let row = fn(tier, amount) {
    support.reward_row(type_number: 4, object_id: tier, amount:)
  }
  assert rewarded([tradeskill_learn_support.held_active(1, 100)], [row(1, 100)])
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(1, 118)],
      left_out: [],
    )
    as "18 is added to the 100 held"
  assert rewarded([tradeskill_learn_support.held_active(1, 4_294_967_290)], [
      row(1, 100),
    ])
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(1, 4_294_967_308)],
      left_out: [],
    )
    as "a sum past 4294967295 is kept, never capped (the store's check refuses the row)"
  assert rewarded(
      [
        tradeskill_learn_support.held_active(1, 0),
        tradeskill_learn_support.held_active(12, 0),
      ],
      [
        row(1, 100),
        row(9, 100),
        row(2, 50),
      ],
    )
    == Rewarded(
      changes: [
        tradeskill_learn_support.held_active(1, 54),
        tradeskill_learn_support.held_active(12, 18),
      ],
      left_out: [],
    )
    as "rows of one tradeskill add into one entry, which keeps the place of its first row: tier 1 and tier 2 of tradeskill 1 give 18 and 36, and tier 9 of 12 gives 18"
  assert rewarded([tradeskill_learn_support.held_inactive(1, 7)], [
      row(1, 100),
    ])
    == Rewarded(changes: [], left_out: [])
    as "an inactive entry gains nothing: the client's check refuses such a turn-in before the rule gives anything"
  assert rewarded([], [row(1, 100)]) == Rewarded(changes: [], left_out: [])
    as "a book with no entry of the tradeskill gains nothing"
  assert rewarded([tradeskill_learn_support.held_active(1, 1)], [
      support.reward_row(type_number: 3, object_id: 1, amount: 100),
      support.reward_row(type_number: 1, object_id: 1, amount: 100),
      support.reward_row(type_number: 2, object_id: 1, amount: 100),
    ])
    == Rewarded(changes: [], left_out: [])
    as "rows of other types are not tradeskill rewards"
}

pub fn the_refusal_text_names_the_tradeskill_the_reward_needs_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client's check `0x140557000` refuses with the profession the tier names; the log line
  // names it as "tradeskill N,".
  use tables <- support.with_changes(changes: [
    support.receiving(5084),
    support.receiving_in(7415, slot: 2),
  ])
  let text_of = fn(scene) {
    let #(effects, _) = support.refused(scene:, tables:)
    let assert [Log(level: LogWarning, text:)] = effects
      as "a warning and nothing sent"
    text
  }
  let unheld = text_of(support.scene(quest_id: 5084))
  assert string.contains(unheld, "tradeskill 1,")
    as "quest 5084's row names tier 1, of tradeskill 1, and the player holds no entry"
  assert string.contains(unheld, "quest 5084") as "the line names the quest"
  let inactive =
    text_of(
      support.Scene(..support.scene(quest_id: 5084), tradeskills: [
        tradeskill_learn_support.held_inactive(1, 40),
      ]),
    )
  assert inactive == unheld
    as "an inactive entry of tradeskill 1 is refused with the same words"
  let other =
    text_of(
      support.Scene(..support.scene(quest_id: 5084), tradeskills: [
        tradeskill_learn_support.held_active(12, 0),
      ]),
    )
  assert string.contains(other, "tradeskill 1,")
    as "an active entry of another tradeskill does not change what is named"
  let seventeen = text_of(support.scene(quest_id: 7415))
  assert string.contains(seventeen, "tradeskill 17,")
    as "quest 7415's row names tier 40, of tradeskill 17"
  assert !string.contains(unheld, "#") as "the line names no issue"
}

pub fn a_type_5_reward_learns_the_tradeskill_with_no_replacement_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest2Reward 3793 (quest 6380) gives Tradeskill 21; the grant is the trainer's learn with no
  // tradeskill to drop (a marked guess: the client shows only the name).
  let tables = fixture_tables.shared()
  let grant = support.reward_row(type_number: 5, object_id: 21, amount: 1)
  let rewarded = fn(book) {
    quest_tradeskill_reward.rewarded(tables:, given: [grant], book:)
  }
  assert rewarded([])
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(21, 0)],
      left_out: [],
    )
    as "a character with no tradeskill learns 21 with no experience"
  assert rewarded([tradeskill_learn_support.held_active(12, 90)])
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(21, 0)],
      left_out: [],
    )
    as "a character with one tradeskill learns 21 beside it and changes no other entry"
  assert rewarded([
      tradeskill_learn_support.held_inactive(21, 300),
    ])
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(21, 300)],
      left_out: [],
    )
    as "a dropped entry of 21 is learned again with the experience it kept"
  assert tradeskill_book.learn(
      book: [],
      tables:,
      tradeskill_id: TradeskillId(21),
      replaced: None,
    )
    == tradeskill_book.Learned(
      book: [tradeskill_learn_support.held_active(21, 0)],
      changes: [
        tradeskill_learn_support.held_active(21, 0),
      ],
    )
    as "the reward is what the trainer's learn gives"
}

pub fn a_type_5_reward_of_a_tradeskill_already_active_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // A marked guess: the client sends no learn for an entry it shows active.
  let tables = fixture_tables.shared()
  assert quest_tradeskill_reward.rewarded(
      tables:,
      given: [support.reward_row(type_number: 5, object_id: 21, amount: 1)],
      book: [
        tradeskill_learn_support.held_active(21, 70),
        tradeskill_learn_support.held_active(12, 3),
      ],
    )
    == Rewarded(changes: [], left_out: [])
    as "the entry is held active: no change, and nothing is left out"
  // The same row against a book that does not hold 21 is learned, so the case above is the held
  // entry's doing and not a row that never gives.
  assert quest_tradeskill_reward.rewarded(
      tables:,
      given: [support.reward_row(type_number: 5, object_id: 21, amount: 1)],
      book: [tradeskill_learn_support.held_active(12, 3)],
    )
    == Rewarded(
      changes: [tradeskill_learn_support.held_active(21, 0)],
      left_out: [],
    )
    as "a book that does not hold 21 learns it"
}

pub fn a_type_5_reward_with_two_active_tradeskills_is_left_out_with_its_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // A marked guess (the row has no giver in the client's tables): the turn-in goes on, the
  // tradeskill is not learned, and the line says why.
  let tables = fixture_tables.shared()
  let two = [
    tradeskill_learn_support.held_active(12, 5),
    tradeskill_learn_support.held_active(13, 6),
  ]
  assert quest_tradeskill_reward.rewarded(
      tables:,
      given: [support.reward_row(type_number: 5, object_id: 21, amount: 1)],
      book: two,
    )
    == Rewarded(changes: [], left_out: [
      NotLearned(tradeskill_id: 21, refusal: tradeskill_book.AtMax),
    ])
    as "two active tradeskills: 21 is left out as AtMax"
  assert quest_tradeskill_reward.rewarded(
      tables:,
      given: [support.reward_row(type_number: 5, object_id: 99, amount: 1)],
      book: [],
    )
    == Rewarded(changes: [], left_out: [
      NotLearned(tradeskill_id: 99, refusal: tradeskill_book.NoTradeskillRow),
    ])
    as "a tradeskill with no row is left out with its reason"
  let chosen =
    quest_tradeskill_reward.rewarded(
      tables:,
      given: [
        support.reward_row(type_number: 5, object_id: 21, amount: 1),
        support.reward_row(type_number: 4, object_id: 1, amount: 100),
      ],
      book: [],
    )
  assert chosen.changes == [tradeskill_learn_support.held_active(21, 0)]
    as "a row left out does not stop the others"
  // The same through a turn-in: Quest2Reward 4138 of quest 7415 made a type 5 row of tradeskill 21.
  use tables <- support.with_changes(changes: [
    support.receiving(7415),
    #("Quest2Reward", 4138, [
      #("quest2RewardTypeId", Integer(5)),
      #("objectId", Integer(21)),
    ]),
  ])
  let scene = support.Scene(..support.scene(quest_id: 7415), tradeskills: two)
  let #(turn_in, effects) = support.asked(scene:, tables:)
  assert turn_in.tradeskills == [] as "the turn-in asks for no entry"
  assert effects
    == [
      Log(
        level: LogWarning,
        text: "quest 7415 has a reward of the tradeskill 21, which the character does not learn: the character holds the most tradeskills and named none to drop; the turn-in goes on without it",
      ),
    ]
    as "the line names the quest, the tradeskill and the reason, and no issue"
  let with_room = support.Scene(..scene, tradeskills: [])
  let #(learned, _) = support.asked(scene: with_room, tables:)
  assert learned.tradeskills == [tradeskill_learn_support.held_active(21, 0)]
    as "the same turn-in of a character with room learns it"
  let choice =
    Quest2Reward(
      ..support.reward_row(type_number: 4, object_id: 1, amount: 50),
      flags: 1,
    )
  assert quest_tradeskill_reward.rewarded(tables:, given: [choice], book: [])
    == Rewarded(changes: [], left_out: [ChosenRow])
    as "a choice row (flags bit 0) of type 4 is left out: the server gives no choice of tradeskill experience"
}

pub fn the_turn_in_request_carries_each_tradeskill_entry_it_changes_test() -> Nil {
  use <- owned_test.run(10_000)
  // The request holds each entry as it will be stored, whole: the held experience plus the gain,
  // as the account-currency request holds its change; entries the turn-in does not change are
  // not in it.
  use tables <- support.with_changes(changes: [support.receiving(5084)])
  let scene =
    support.Scene(..support.scene(quest_id: 5084), tradeskills: [
      tradeskill_learn_support.held_active(1, 100),
      tradeskill_learn_support.held_active(12, 5),
    ])
  let #(turn_in, _) = support.asked(scene:, tables:)
  let assert store.Items(store.TurnInQuest(tradeskills:, ..)) =
    quest_turn_in.request(
      turn_in:,
      account_id: store.AccountId(1),
      character_id: store.character_id(number: 1),
      session_epoch: character_support.epoch(number: 1),
      save_sequence: 1,
      saved_at_unix_ms: 0,
      place: connection_support.entry_place(),
      return_place: None,
      health: None,
      path_experience: character_support.no_path_experience,
      quests: [],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      copy: None,
      wear: [],
    )
    as "the request is a turn-in"
  assert tradeskills == [tradeskill_learn_support.held_active(1, 109)]
    as "50 percent of tier 1's 18 is 9, added to the 100 held; the entry of 12 is not in it"
}
