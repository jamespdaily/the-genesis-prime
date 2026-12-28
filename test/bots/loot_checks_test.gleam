//// The five lines a looting bot prints (`bots/sitting_bot/loot_checks`): notice, pickup units,
//// take, vacuum and bag message, each PASS, FAIL or NOT SEEN from what the bot sent and what
//// the server told it. Times are milliseconds since the sitting began.
////
//// Expected verdicts come from the client's own reading: a loot notice (0x07F2) names the
//// corpse that owns the drops, each drop's loot id is its pickup unit's id (the 0x0262 of type
//// 18), a take or vacuum is answered by one 0x08A5 per drop in loot-id order (the server's
//// `loot_take` answers), and each taken item has its 0x0111 with reason 15 first.

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/loot.{Item, Killed, Notified}
import bots/sitting_bot/loot_checks.{
  type State, BagMessage, Notify, Pickups, Take, Vacuum,
}
import gleam/list
import gleam/string
import tools/owned_test

/// The bot's unit id, the two corpses and another looter.
const own = 0x3001

const corpse = 77

const other_corpse = 88

const stranger = 0x4002

fn fresh() -> State {
  loot_checks.new(own_unit_id: own)
}

fn drop(loot_id loot_id: Int) -> loot.Item {
  Item(
    loot_id:,
    loot_type: 1,
    item_id: 14_000 + loot_id,
    can_loot: 1,
    explosion: 0,
  )
}

fn heard(
  state state: State,
  heard heard: loot.Heard,
  at_ms at_ms: Int,
) -> State {
  loot_checks.heard(state:, heard:, at_ms:)
}

/// The kill of the corpse and its notice naming these owner and loot ids.
fn killed_and_notified(
  state state: State,
  corpse corpse: Int,
  owner owner: Int,
  loot_ids loot_ids: List(Int),
  at_ms at_ms: Int,
) -> State {
  state
  |> heard(Killed(unit_id: corpse), at_ms)
  |> heard(
    Notified(
      owner_unit_id: owner,
      parent_unit_id: 12,
      explosion: 0,
      items: list.map(loot_ids, fn(id) { drop(loot_id: id) }),
    ),
    at_ms,
  )
}

fn shown(state state: State, loot_id loot_id: Int, at_ms at_ms: Int) -> State {
  heard(
    state,
    loot.PickupShown(loot_id:, item_id: 14_000 + loot_id, place: #(
      1.0,
      0.0,
      1.0,
    )),
    at_ms,
  )
}

fn added(
  state state: State,
  loot_id loot_id: Int,
  reason reason: Int,
  at_ms at_ms: Int,
) -> State {
  heard(
    state,
    loot.ItemAdded(item_id: 14_000 + loot_id, item_guid: 900 + loot_id, reason:),
    at_ms,
  )
}

fn taken(
  state state: State,
  by looter: Int,
  loot_id loot_id: Int,
  owner owner: Int,
  at_ms at_ms: Int,
) -> State {
  heard(
    state,
    loot.Taken(
      owner_unit_id: owner,
      looter_unit_id: looter,
      loot_id:,
      item_id: 14_000 + loot_id,
    ),
    at_ms,
  )
}

/// What the check says at `now_ms`, as the verdict and whether its reason holds `word`.
fn says(
  state state: State,
  check check: loot_checks.Check,
  now_ms now_ms: Int,
  word word: String,
) -> #(cast_checks.Verdict, Bool) {
  let outcome = loot_checks.outcome(state:, check:, now_ms:)
  #(outcome.verdict, string.contains(outcome.reason, word))
}

pub fn the_notify_line_passes_for_the_killed_corpse_fails_for_another_owner_and_is_not_seen_without_one_test() -> Nil {
  use <- owned_test.run(5000)
  assert says(fresh(), Notify, 5000, "").0 == NotSeen as "no kill, no notice"
  let killed = heard(fresh(), Killed(unit_id: corpse), 1000)
  assert says(killed, Notify, 9000, "77") == #(NotSeen, True)
    as "a kill with no notice: NOT SEEN, naming the corpse"
  let notified =
    killed_and_notified(
      fresh(),
      corpse:,
      owner: corpse,
      loot_ids: [5, 6],
      at_ms: 1000,
    )
  assert says(notified, Notify, 1100, "").0 == Pass
    as "a notice whose owner is the killed corpse: PASS"
  let other =
    killed_and_notified(
      fresh(),
      corpse:,
      owner: stranger,
      loot_ids: [5],
      at_ms: 1000,
    )
  assert says(other, Notify, 1100, "16386").0 == Fail
    as "a notice naming another owner: FAIL, naming it"
  let two_kills =
    notified
    |> killed_and_notified(
      corpse: other_corpse,
      owner: other_corpse,
      loot_ids: [7],
      at_ms: 3000,
    )
  assert says(two_kills, Notify, 3100, "").0 == Pass
    as "each of two kills with its own notice: PASS"
  let second_missing = notified |> heard(Killed(unit_id: other_corpse), 3000)
  assert says(second_missing, Notify, 3100, "88") == #(NotSeen, True)
    as "a second kill with no notice is not a PASS"
}

pub fn the_pickup_units_line_fails_when_a_notified_loot_id_has_no_type_18_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let notified =
    killed_and_notified(
      fresh(),
      corpse:,
      owner: corpse,
      loot_ids: [5, 6],
      at_ms: 1000,
    )
  assert says(fresh(), Pickups, 9000, "").0 == NotSeen as "no notice: NOT SEEN"
  assert says(notified, Pickups, 2000, "").0 == NotSeen
    as "a notice 1000 ms old with no unit yet is not judged"
  let both =
    notified |> shown(loot_id: 5, at_ms: 1200) |> shown(loot_id: 6, at_ms: 1200)
  assert says(both, Pickups, 1300, "").0 == Pass
    as "a unit for each notified loot id: PASS"
  let one = notified |> shown(loot_id: 5, at_ms: 1200)
  assert says(one, Pickups, 3000, "6") == #(Fail, True)
    as "loot id 6 has no unit 2 s after the notice: FAIL, naming it"
  assert says(one, Pickups, 1300, "").0 == NotSeen
    as "before the 2 s it is not judged"
  let gone = both |> heard(loot.PickupGone(loot_id: 5), 1500)
  assert says(gone, Pickups, 1600, "").0 == Pass
    as "a unit that was shown and then gone still counts as shown"
}

pub fn the_take_line_passes_on_item_added_then_0x8a5_fails_on_another_looter_or_loot_id_and_is_not_seen_for_a_full_bag_test() -> Nil {
  use <- owned_test.run(5000)
  let base =
    killed_and_notified(
      fresh(),
      corpse:,
      owner: corpse,
      loot_ids: [5, 6],
      at_ms: 1000,
    )
  assert says(base, Take, 9000, "").0 == NotSeen as "no take sent"
  let sent =
    loot_checks.sent(
      base,
      loot_checks.Took(owner_unit_id: corpse, loot_id: 5),
      1100,
    )
  assert says(sent, Take, 1200, "").0 == NotSeen
    as "a take with no answer yet is not judged"
  let answered =
    sent
    |> added(loot_id: 5, reason: 15, at_ms: 1200)
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1200)
  assert says(answered, Take, 1300, "").0 == Pass
    as "the item added then 0x8A5 of the bot's own for that corpse and loot id: PASS"
  let stranger_took =
    sent |> taken(by: stranger, loot_id: 5, owner: corpse, at_ms: 1200)
  assert says(stranger_took, Take, 1300, "").0 == Fail
    as "another looter's 0x8A5 for the loot id: FAIL"
  let other_loot =
    sent |> taken(by: own, loot_id: 6, owner: corpse, at_ms: 1200)
  assert says(other_loot, Take, 1300, "").0 == Fail
    as "the bot's own 0x8A5 of another loot id: FAIL"
  let other_owner =
    sent |> taken(by: own, loot_id: 5, owner: other_corpse, at_ms: 1200)
  assert says(other_owner, Take, 1300, "").0 == Fail
    as "the bot's own 0x8A5 naming another corpse: FAIL"
  assert says(sent, Take, 4000, "full bag") == #(NotSeen, True)
    as "nothing came: NOT SEEN, since the server sends nothing for a full bag"
}

pub fn the_vacuum_line_passes_in_loot_id_order_and_fails_on_a_missing_or_out_of_order_drop_test() -> Nil {
  use <- owned_test.run(5000)
  let base =
    killed_and_notified(
      fresh(),
      corpse:,
      owner: corpse,
      loot_ids: [5, 6],
      at_ms: 1000,
    )
    |> killed_and_notified(
      corpse: other_corpse,
      owner: other_corpse,
      loot_ids: [7, 8],
      at_ms: 3000,
    )
  assert says(base, Vacuum, 9000, "").0 == NotSeen as "no vacuum sent"
  let sent =
    loot_checks.sent(base, loot_checks.Vacuumed(loot_ids: [6, 7, 8]), 3100)
  let one_taken = fn(state, id, owner) {
    state
    |> added(loot_id: id, reason: 15, at_ms: 3200)
    |> taken(by: own, loot_id: id, owner:, at_ms: 3200)
  }
  let all =
    sent
    |> one_taken(6, corpse)
    |> one_taken(7, other_corpse)
    |> one_taken(8, other_corpse)
  assert says(all, Vacuum, 3300, "").0 == Pass
    as "every expected drop taken in loot-id order: PASS"
  let missing = sent |> one_taken(6, corpse) |> one_taken(7, other_corpse)
  assert says(missing, Vacuum, 3300, "8") == #(Fail, True)
    as "some arrived and loot id 8 did not: FAIL, naming it"
  let out_of_order =
    sent
    |> one_taken(7, other_corpse)
    |> one_taken(6, corpse)
    |> one_taken(8, other_corpse)
  assert says(out_of_order, Vacuum, 3300, "order").0 == Fail
    as "taken out of loot-id order: FAIL"
  let extra = all |> one_taken(9, other_corpse)
  assert says(extra, Vacuum, 3300, "9") == #(Fail, True)
    as "a drop the vacuum was not expected to take: FAIL"
  // A kill's money has its own notice. The vacuum takes every drop the server holds, so it
  // takes money whose notice the bot had not read when it sent the vacuum.
  let money = fn(state) {
    heard(
      state,
      Notified(
        owner_unit_id: other_corpse,
        parent_unit_id: 12,
        explosion: 0,
        items: [Item(..drop(loot_id: 9), loot_type: loot.cash_loot_type)],
      ),
      3150,
    )
  }
  let money_taken = taken(
    _,
    by: own,
    loot_id: 9,
    owner: other_corpse,
    at_ms: 3200,
  )
  assert says(all |> money |> money_taken, Vacuum, 3300, "").0 == Pass
    as "money whose notice came after the send: PASS"
  let known_money =
    loot_checks.sent(
      money(base),
      loot_checks.Vacuumed(loot_ids: [6, 7, 8]),
      3160,
    )
    |> one_taken(6, corpse)
    |> one_taken(7, other_corpse)
    |> one_taken(8, other_corpse)
    |> money_taken
  assert says(known_money, Vacuum, 3300, "9") == #(Fail, True)
    as "money the bot knew of and did not expect to take: FAIL"
  assert says(sent, Vacuum, 9000, "").0 == NotSeen
    as "no 0x8A5 at all: NOT SEEN"
}

pub fn the_bag_message_line_requires_reason_15_before_the_0x8a5_and_no_line_passes_after_the_connection_closed_test() -> Nil {
  use <- owned_test.run(5000)
  let base =
    killed_and_notified(
      fresh(),
      corpse:,
      owner: corpse,
      loot_ids: [5],
      at_ms: 1000,
    )
  assert says(base, BagMessage, 9000, "").0 == NotSeen as "no 0x8A5: NOT SEEN"
  let good =
    base
    |> added(loot_id: 5, reason: 15, at_ms: 1200)
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1200)
  assert says(good, BagMessage, 1300, "").0 == Pass
    as "an item added with reason 15 before the 0x8A5: PASS"
  // A drop of an item already held grows its stack and sends a 0x17F, not a 0x111.
  let held =
    base
    |> added(loot_id: 6, reason: 15, at_ms: 1100)
    |> taken(by: own, loot_id: 6, owner: corpse, at_ms: 1100)
  let stacked =
    held
    |> heard(heard: loot.ItemCounted(item_guid: 906, reason: 15), at_ms: 1200)
    |> taken(by: own, loot_id: 6, owner: corpse, at_ms: 1200)
  assert says(stacked, BagMessage, 1300, "").0 == Pass
    as "the stack of the item grown with reason 15 before the 0x8A5: PASS"
  let stacked_wrong =
    held
    |> heard(heard: loot.ItemCounted(item_guid: 906, reason: 3), at_ms: 1200)
    |> taken(by: own, loot_id: 6, owner: corpse, at_ms: 1200)
  assert says(stacked_wrong, BagMessage, 1300, "3").0 == Fail
    as "a stack grown for another reason: FAIL"
  let wrong_reason =
    base
    |> added(loot_id: 5, reason: 3, at_ms: 1200)
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1200)
  assert says(wrong_reason, BagMessage, 1300, "3").0 == Fail
    as "another reason: FAIL"
  let no_message =
    base |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1200)
  assert says(no_message, BagMessage, 1300, "").0 == Fail
    as "a 0x8A5 with no item added before it: FAIL"
  let after =
    base
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1200)
    |> added(loot_id: 5, reason: 15, at_ms: 1300)
  assert says(after, BagMessage, 1400, "").0 == Fail
    as "the item added after the 0x8A5: FAIL"
  // Cash goes to the purse: no 0x111 comes for it (opcode.0xdd.with_0x919), and it needs none.
  let with_cash =
    fresh()
    |> heard(Killed(unit_id: corpse), 1000)
    |> heard(
      Notified(owner_unit_id: corpse, parent_unit_id: 0, explosion: 0, items: [
        drop(loot_id: 5),
        Item(loot_id: 6, loot_type: 2, item_id: 1, can_loot: 1, explosion: 0),
      ]),
      1000,
    )
  let cash_taken = fn(state) {
    heard(
      state,
      loot.Taken(
        owner_unit_id: corpse,
        looter_unit_id: own,
        loot_id: 6,
        item_id: 1,
      ),
      1200,
    )
  }
  let both =
    with_cash
    |> added(loot_id: 5, reason: 15, at_ms: 1100)
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1100)
    |> cash_taken
  assert says(both, BagMessage, 1300, "").0 == Pass
    as "a take of cash needs no 0x111"
  let item_missing =
    with_cash
    |> cash_taken
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 1200)
  assert says(item_missing, BagMessage, 1300, "14005") == #(Fail, True)
    as "an item with no 0x111 still fails"
  // After the close nothing changes, and a NOT SEEN line names the reason.
  let sent =
    loot_checks.sent(
      base,
      loot_checks.Took(owner_unit_id: corpse, loot_id: 5),
      1100,
    )
  let closed = loot_checks.closed(sent, "the server closed the connection")
  let late =
    closed
    |> added(loot_id: 5, reason: 15, at_ms: 5000)
    |> taken(by: own, loot_id: 5, owner: corpse, at_ms: 5000)
  assert says(late, Take, 6000, "closed the connection") == #(NotSeen, True)
    as "an answer after the close is ignored and the reason is named"
  assert says(late, BagMessage, 6000, "closed the connection")
    == #(NotSeen, True)
    as "so is the bag message"
  let lines = loot_checks.lines(good, 1300)
  assert list.length(lines) == 5 as "five lines"
  assert list.all(lines, string.starts_with(_, "loot "))
    as "each begins with loot"
  Nil
}
