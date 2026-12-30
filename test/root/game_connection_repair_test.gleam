//// The game connection's rule over the repair at a vendor and the sale of damaged gear:
//// inputs in, effects out. Expected values come from these places.
//// - `opcode.0x14c`: the item's guid (0 for all), the guild id (0 for none) and the limit,
////   three 64-bit values. The client's limit is the money held for a repair of all and 0 for
////   one item (`0x14050cf00`).
//// - `0x1406f8e80`, `0x1403c2a20`: a repair of all takes what is equipped and in the bags, not
////   the bank.
//// - The costs are the client's (`item_price_test`): Item2 13154 that lost 12 of 25 points
////   costs 34, 13176 that lost 25 costs 131 and 1 costs 5, 37683 that lost 4 of 70 costs 1500.
////   13154 that lost 1 costs 3.
//// - `opcode.0x919`, `opcode.0x1a7`, `opcode.0x14d`: the answer is the new credits, each
////   item's durability (1.0) and the repair-done message.
//// - `GameLib.CodeEnumGenericError`: 5 DbFailure, 16 Vendor_NotAVendor, 17 Vendor_TooFar, 18
////   Vendor_BadItemRec, 20 Vendor_NotEnoughCash, 57 Player_CantDoWhileDead. Which of them
////   answers a stale client's repair is the server's choice.

import genesis_prime/data/message/guild_result
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/exchange.{
  AskGame, AskStore, FromGame, FromStore,
} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{DurabilityChange}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None, Some}
import support/durability_support
import support/game_connection_support as connection_support
import support/guilds_rule_support as guilds
import support/vendor_support
import tools/owned_test

/// A worn armor that lost 12 of its 25 points.
fn damaged_armor(guid guid: Int) {
  durability_support.item(
    guid:,
    item2_id: 13_154,
    location: 0,
    bag_index: 0,
    lost: 12,
  )
}

/// The repair the step asks the store for: the credits held, the cost and the changes.
fn repair_asked(taken taken: ConnectionStep(Request)) {
  case durability_support.items_asked(taken:) {
    Some(store.RepairItems(currency_type_id:, held:, cost:, repaired:, ..)) ->
      Some(#(currency_type_id, held, cost, repaired))
    _ -> None
  }
}

/// What the step writes of a repair's answer.
fn written(taken taken: ConnectionStep(Request)) {
  durability_support.written_of(taken:, ids: durability_support.answer_ids)
}

/// Asserts the step asks nothing and answers with this code.
fn refused(
  taken taken: ConnectionStep(Request),
  code code: Int,
  why why: String,
) {
  assert durability_support.items_asked(taken:) == None as why
  assert written(taken:) == [durability_support.refusal_frame(code:)] as why
}

pub fn repairing_one_item_takes_its_price_and_refuses_one_credit_short_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [damaged_armor(guid: 1)]
  let state = durability_support.at_the_vendor(items:, credits: 34)
  let #(state, asked) =
    durability_support.repair(state:, guid: 1, guild: 0, limit: 0)
  assert repair_asked(taken: asked)
    == Some(#(1, 34, 34, [DurabilityChange(item_guid: 1, lost: 0)]))
    as "the client's limit of 0 for one item is not read: the money equals the cost"
  let #(_, saved) =
    durability_support.answered(state:, taken: asked, answer: store.ItemsSaved)
  assert written(taken: saved)
    == [
      durability_support.credits_frame(total: 0),
      durability_support.durability_frame(guid: 1, fraction: 1.0),
      durability_support.repair_done_frame(),
    ]
  let state = durability_support.at_the_vendor(items:, credits: 33)
  let #(_, short) =
    durability_support.repair(state:, guid: 1, guild: 0, limit: 0)
  refused(taken: short, code: 20, why: "one credit short")
  [store.ItemsNotSaved, store.SaveRefused(constraint: "credits")]
  |> list.each(fn(answer) {
    let state = durability_support.at_the_vendor(items:, credits: 100)
    let #(state, asked) =
      durability_support.repair(state:, guid: 1, guild: 0, limit: 0)
    let #(state, not_saved) =
      durability_support.answered(state:, taken: asked, answer:)
    assert written(taken: not_saved)
      == [durability_support.refusal_frame(code: 5)]
      as "a store that did not save answers as the other vendor requests do"
    let #(_, again) =
      durability_support.repair(state:, guid: 1, guild: 0, limit: 0)
    assert repair_asked(taken: again) == repair_asked(taken: asked)
      as "the money and the item are as they were held"
  })
}

pub fn repairing_all_takes_the_sum_for_equipped_and_bag_items_and_leaves_the_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [
    damaged_armor(guid: 1),
    durability_support.item(
      guid: 2,
      item2_id: 13_176,
      location: 0,
      bag_index: 16,
      lost: 25,
    ),
    durability_support.item(
      guid: 3,
      item2_id: 13_176,
      location: 1,
      bag_index: 0,
      lost: 1,
    ),
    durability_support.item(
      guid: 4,
      item2_id: 13_154,
      location: 2,
      bag_index: 0,
      lost: 5,
    ),
    durability_support.item(
      guid: 5,
      item2_id: 13_154,
      location: 1,
      bag_index: 1,
      lost: 0,
    ),
  ]
  let state = durability_support.at_the_vendor(items:, credits: 200)
  let #(state, asked) =
    durability_support.repair(state:, guid: 0, guild: 0, limit: 200)
  assert repair_asked(taken: asked)
    == Some(
      #(1, 200, 170, [
        DurabilityChange(item_guid: 1, lost: 0),
        DurabilityChange(item_guid: 2, lost: 0),
        DurabilityChange(item_guid: 3, lost: 0),
      ]),
    )
    as "34 + 131 + 5: the bank's item and the whole one are left"
  let #(_, saved) =
    durability_support.answered(state:, taken: asked, answer: store.ItemsSaved)
  assert written(taken: saved)
    == [
      durability_support.credits_frame(total: 30),
      durability_support.durability_frame(guid: 1, fraction: 1.0),
      durability_support.durability_frame(guid: 2, fraction: 1.0),
      durability_support.durability_frame(guid: 3, fraction: 1.0),
      durability_support.repair_done_frame(),
    ]
}

pub fn a_repair_the_server_cannot_do_is_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [
    damaged_armor(guid: 1),
    durability_support.item(
      guid: 2,
      item2_id: 13_154,
      location: 1,
      bag_index: 0,
      lost: 0,
    ),
    durability_support.item(
      guid: 3,
      item2_id: 13_154,
      location: 2,
      bag_index: 0,
      lost: 5,
    ),
    durability_support.item(
      guid: 4,
      item2_id: 13_154,
      location: 10,
      bag_index: 0,
      lost: 5,
    ),
  ]
  let state = durability_support.at_the_vendor(items:, credits: 1000)
  let asked = fn(state, guid, guild, limit) {
    durability_support.repair(state:, guid:, guild:, limit:).1
  }
  assert repair_asked(taken: asked(state, 1, 0, 0)) != None
    as "the repair these rows refuse goes through at the open window"
  let #(windowless, _) =
    durability_support.entered(items:, credits: 1000, saved_health: None)
  refused(taken: asked(windowless, 1, 0, 0), code: 16, why: "no window")
  let #(dead, _) = connection_support.killed(state)
  refused(taken: asked(dead, 1, 0, 0), code: 57, why: "dead")
  // 40 units along x from the entry place, beside which Dorian Walker stands.
  let far =
    connection_support.moved_to(
      state:,
      x: 69.1,
      y: -853.87158203125,
      z: -560.18798828125,
    )
  refused(taken: asked(far, 1, 0, 0), code: 17, why: "out of reach")
  refused(taken: asked(state, 2, 0, 0), code: 18, why: "nothing damaged")
  refused(taken: asked(state, 99, 0, 0), code: 18, why: "unknown guid")
  refused(taken: asked(state, 3, 0, 0), code: 18, why: "in the bank")
  refused(taken: asked(state, 4, 0, 0), code: 18, why: "in the realm bank")
  refused(taken: asked(state, 1, 7, 0), code: 20, why: "paid by a guild")
  refused(taken: asked(state, 0, 0, 33), code: 20, why: "all over the limit")
  let whole =
    durability_support.at_the_vendor(
      items: [
        durability_support.item(
          guid: 2,
          item2_id: 13_154,
          location: 1,
          bag_index: 0,
          lost: 0,
        ),
      ],
      credits: 1000,
    )
  refused(
    taken: asked(whole, 0, 0, 1000),
    code: 18,
    why: "all with none damaged",
  )
}

/// The client reads a repair as three 64-bit values: the item's guid, the guild id and the
/// limit (`0x140088e60`). Values above 32 bits show each is read whole.
pub fn a_repair_request_reads_three_64_bit_values_and_a_short_body_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let guid = 0x1_0000_0001
  let state =
    durability_support.at_the_vendor(
      items: [damaged_armor(guid:)],
      credits: 1000,
    )
  let #(_, asked) = durability_support.repair(state:, guid:, guild: 0, limit: 0)
  assert repair_asked(taken: asked)
    == Some(#(1, 1000, 34, [DurabilityChange(item_guid: guid, lost: 0)]))
  let #(_, guild) =
    durability_support.repair(state:, guid:, guild: 0x1_0000_0000, limit: 0)
  refused(taken: guild, code: 20, why: "a guild id of 2 to the 32 is not 0")
  let #(_, all) =
    durability_support.repair(state:, guid: 0, guild: 0, limit: 0x1_0000_0000)
  assert repair_asked(taken: all) != None
    as "a limit of 2 to the 32 is above the cost"
  connection_support.assert_short_bodies_end_the_connection(
    name: "0x14C",
    bodies: connection_support.short_bodies(
      whole: durability_support.repair_body(guid: 1, guild: 0, limit: 0),
    ),
    frame: connection_support.world_message(message_id: 0x014C, body: _),
  )
}

pub fn a_sold_damaged_item_is_bought_back_still_damaged_test() -> Nil {
  use <- owned_test.run(60_000)
  let held =
    durability_support.item(
      guid: 1,
      item2_id: 13_176,
      location: 1,
      bag_index: 0,
      lost: 12,
    )
  let state = durability_support.at_the_vendor(items: [held], credits: 100)
  let #(state, sale) =
    connection_support.sale_requested(
      state:,
      place: ItemPlace(location: 1, bag_index: 0),
      quantity: 1,
    )
  let #(state, _) =
    durability_support.answered(
      state:,
      taken: sale,
      // The row the sale returns is behind: no place save has written the last of the wear.
      answer: store.Sold(amount: 115, words: [
        store.SoldWord(
          item_guid: 1,
          words: store.ItemWords(..held.words, durability_lost: 9),
        ),
      ]),
    )
  let #(state, back) =
    connection_support.buyback_requested(state:, buyback_id: 1)
  let assert Some(store.BuyFromVendor(make: [made], ..)) =
    durability_support.items_asked(taken: back)
    as "the buy back asks the store to make the stack"
  assert made.words.durability_lost == 12
    as "as it was sold, with the loss the character held, not the row's"
  let #(_, bought) =
    durability_support.answered(
      state:,
      taken: back,
      answer: store.Bought(amount: 100, made: [
        store.HeldItem(..held, item_guid: 2),
      ]),
    )
  assert durability_support.added_durability(taken: bought)
    == [#(2, durability_support.fraction_bits(13.0 /. 25.0))]
    as "13 of its 25 points"
}

pub fn a_player_dies_and_repairs_all_at_a_vendor_in_the_clients_frame_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [
    durability_support.item(
      guid: 1,
      item2_id: 13_154,
      location: 0,
      bag_index: 0,
      lost: 0,
    ),
    durability_support.item(
      guid: 2,
      item2_id: 37_683,
      location: 0,
      bag_index: 16,
      lost: 0,
    ),
  ]
  let state = durability_support.at_the_vendor(items:, credits: 5000)
  let #(state, death) = connection_support.killed(state)
  let death_line =
    durability_support.death_frame(unit_id: connection_support.own_unit_id)
  // Where the death's own combat line stands among the character's frames is the order of
  // two processes, which the unit driver does not keep, so it is not asserted.
  let #(lines, worn) =
    list.partition(written(taken: death), fn(frame) { frame == death_line })
  assert lines == [death_line]
  assert list.map(worn, fn(frame) { frame.message_id })
    == [0x01A7, 0x01A7, 0x0247]
  let #(state, _) =
    connection_support.read(state:, bytes: connection_support.wake_here())
  let #(state, _) =
    connection_support.interaction_requested(
      state:,
      unit_id: vendor_support.walker_unit,
      kind: 0x31,
    )
  let #(state, asked) =
    durability_support.repair(state:, guid: 0, guild: 0, limit: 5000)
  assert repair_asked(taken: asked)
    == Some(
      #(1, 5000, 1503, [
        DurabilityChange(item_guid: 1, lost: 0),
        DurabilityChange(item_guid: 2, lost: 0),
      ]),
    )
  let #(_, repaired) =
    durability_support.answered(state:, taken: asked, answer: store.ItemsSaved)
  assert list.map(written(taken: repaired), fn(frame) { frame.message_id })
    == [0x0919, 0x01A7, 0x01A7, 0x014D]
}

/// The guild of the player whose bank pays a repair; the number is the test's own.
const our_guild = 7

/// What the guilds service answers the repair it was asked.
fn guild_says(answer: guilds_rule.BankAnswer) {
  step.Answer(FromGame(exchange.FromGuilds(guilds_rule.BankAnswered(answer:))))
}

/// The store may have paid a repair whose answer is lost, so the save at the connection's end
/// leaves the repaired item out: its old wear would undo the repair. The end asks that save and
/// nothing else, so no repair is paid twice. Once an answer came, the save holds what it says.
pub fn a_repair_whose_answer_is_lost_is_not_undone_by_the_ends_save_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    durability_support.at_the_vendor(
      items: [
        damaged_armor(guid: 1),
        durability_support.item(
          guid: 2,
          item2_id: 13_154,
          location: 1,
          bag_index: 0,
          lost: 5,
        ),
      ],
      credits: 1000,
    )
  let #(member, _) =
    connection_support.feed(
      state:,
      event: step.OwnEvent(
        step.Woken(
          exchange.SentByGuilds(guilds_rule.Addressed(
            to: store.character_id(42),
            delivery: guilds_rule.Standing(
              guilds: [
                guilds_rule.Counted(
                  guild: guilds.standing(
                    42,
                    guild: our_guild,
                    rank: 0,
                    members: 1,
                  ),
                  online_count: 1,
                ),
              ],
              enter_number: 1,
            ),
          )),
        ),
      ),
    )
  let store_says = fn(answer) { step.Answer(FromStore(answer)) }
  let left_out = [DurabilityChange(2, 5)]
  let whole = [DurabilityChange(1, 0), ..left_out]
  let worn = [DurabilityChange(1, 12), ..left_out]
  let lost = [
    #("no answer in time", step.NoAnswerInTime),
    #("the asked process ended", step.EndedBeforeAnswer),
    #("the server stops", step.StoppedWaiting),
  ]
  list.each(
    [
      #(
        "the player pays",
        state,
        0,
        [
          #("paid", store_says(store.ForItems(store.ItemsSaved)), whole),
          #("not paid", store_says(store.ForItems(store.ItemsNotSaved)), worn),
        ],
        [#("the store failed", store_says(store.Unavailable)), ..lost],
      ),
      #(
        "the guild pays",
        member,
        our_guild,
        [
          #("paid", guild_says(guilds_rule.Repaired), whole),
          #(
            "not paid",
            guild_says(guilds_rule.Refused(
              guild_result.InsufficientMoneyInGuild,
            )),
            worn,
          ),
        ],
        [#("nobody knows", guild_says(guilds_rule.Unknown)), ..lost],
      ),
    ],
    fn(payer) {
      let #(who, state, guild, answered, lost) = payer
      let #(state, asked) =
        durability_support.repair(state:, guid: 1, guild:, limit: 0)
      let is_right = case connection_support.ask_request(asked) {
        AskGame(exchange.AskGuilds(_)) -> guild == our_guild
        AskStore(store.Items(store.RepairItems(..))) -> guild == 0
        _ -> False
      }
      assert is_right as { who <> ": the repair is asked" }
      list.each(answered, fn(row) {
        let #(what, outcome, wear) = row
        let #(state, _) =
          connection_support.answer(state:, taken: asked, outcome:)
        let #(_, ended) =
          connection_support.at(
            state:,
            ms: 2000,
            event: step.Stopping(deadline_ms: 9000),
          )
        assert end_save_wear(taken: ended) == wear as { who <> ", " <> what }
      })
      list.each(lost, fn(row) {
        let #(what, outcome) = row
        let #(_, ended) =
          connection_support.answer(state:, taken: asked, outcome:)
        assert end_save_wear(taken: ended) == left_out
          as { who <> ", " <> what }
      })
    },
  )
}

/// The wear in the save of the place that the step asks at the connection's end.
fn end_save_wear(
  taken taken: ConnectionStep(Request),
) -> List(store.DurabilityChange) {
  let assert AskStore(store.Move(store.SavePlace(wear:, ..))) =
    connection_support.ask_request(taken)
    as "the end asks the save of the place"
  wear
}
