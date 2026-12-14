//// The loot rule of the sitting bot (`--hunt` with `--loot`): what it sends for the loot of
//// the two kills it makes and what the server tells it. Each case is one rule call: state and
//// input in, new state and sends out; the sending is the shell's.
////
//// Expected sends come from the client's own senders and checks: a click's take (opcode.0x14f)
//// is sent only within 5.0 of the pickup unit (IsUnitLootableInRange 0x1403a6440), with the
//// corpse's unit id the notice (opcode.0x7f2) names and the pickup unit's id as the loot id; a
//// vacuum (opcode.0x1ad) takes the drops CanTakeLoot (0x1403a64f0) allows: can-loot set,
//// explosion clear, cash at any range and other loot within 30.0 (GameFormula 326). The
//// ten-second window is this project's marked guess.

import bots/sitting_bot/loot.{
  type Heard, type Item, type Loot, Item, Killed, Notified, OwnDied, PickupGone,
  PickupShown, Placed, Removed, Take, Taken, Vacuum, WalkTo,
}
import gleam/list
import tools/owned_test

/// The bot's unit id, the corpse of the first kill and the corpse of the second.
const own = 0x3001

const first_corpse = 77

const second_corpse = 88

/// The parent unit a notice names, which is not the corpse.
const parent = 12

/// Where the bot stands in the tests.
const here = #(0.0, 0.0, 0.0)

/// An ordinary item drop, lootable, with this loot id.
fn drop(loot_id loot_id: Int) -> Item {
  Item(loot_id:, loot_type: 1, item_id: 14_838, can_loot: 1, explosion: 0)
}

/// A cash drop with this loot id.
fn cash(loot_id loot_id: Int) -> Item {
  Item(
    loot_id:,
    loot_type: loot.cash_loot_type,
    item_id: 0,
    can_loot: 1,
    explosion: 0,
  )
}

/// The notice of a corpse's loot, its own explosion bit clear.
fn notice(owner owner: Int, items items: List(Item)) -> Heard {
  Notified(owner_unit_id: owner, parent_unit_id: parent, explosion: 0, items:)
}

/// The pickup unit of a loot id, `distance` east of where the bot stands.
fn pickup(loot_id loot_id: Int, distance distance: Float) -> Heard {
  PickupShown(loot_id:, item_id: 14_838, place: #(distance, 0.0, 0.0))
}

/// The rule of the bot, standing at `here`, after it was told each of these at `at_ms`.
fn told(
  loot running: Loot,
  heard heard: List(Heard),
  at_ms at_ms: Int,
) -> Loot {
  list.fold(heard, running, fn(running, heard) {
    loot.took(loot: running, heard:, at_ms:)
  })
}

fn fresh() -> Loot {
  told(loot.new(own_unit_id: own), [Placed(place: here)], at_ms: 0)
}

/// The rule after the first kill, its notice of these items and the pickups at `distance`.
fn after_the_first_kill(
  items items: List(Item),
  distance distance: Float,
) -> Loot {
  told(
    fresh(),
    list.flatten([
      [Killed(unit_id: first_corpse), notice(owner: first_corpse, items:)],
      list.map(items, fn(item) { pickup(loot_id: item.loot_id, distance:) }),
    ]),
    at_ms: 1000,
  )
}

fn stepped(loot running: Loot, at_ms at_ms: Int) -> #(Loot, List(loot.Send)) {
  loot.step(loot: running, at_ms:)
}

pub fn loot_sends_nothing_before_the_first_kill_test() -> Nil {
  use <- owned_test.run(5000)
  let #(running, sent) = stepped(fresh(), at_ms: 0)
  assert sent == [] as "a rule that was told nothing sends nothing"
  assert !loot.waiting(loot: running, at_ms: 0)
    as "and the hunt has no loot to wait for"
  let early =
    told(
      fresh(),
      [notice(owner: first_corpse, items: [drop(loot_id: 5)]), pickup(5, 2.0)],
      at_ms: 10,
    )
  let #(early, sent) = stepped(early, at_ms: 20)
  assert sent == []
    as "a notice and a pickup with no kill of the bot's are not its loot"
  assert !loot.waiting(loot: early, at_ms: 20) as "and nothing is waited for"
}

pub fn loot_takes_with_the_corpse_id_and_the_pickup_id_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    after_the_first_kill(
      items: [drop(loot_id: 5), drop(loot_id: 6)],
      distance: 2.0,
    )
  assert loot.waiting(loot: running, at_ms: 1000)
    as "the hunt waits for the loot of the first kill"
  let #(_, sent) = stepped(running, at_ms: 1000)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 5)]
    as "the take names the corpse the notice names, not its parent, and the lowest loot id"
}

pub fn loot_waits_for_the_pickup_unit_before_it_takes_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    told(
      fresh(),
      [
        Killed(unit_id: first_corpse),
        notice(owner: first_corpse, items: [drop(loot_id: 5)]),
      ],
      at_ms: 1000,
    )
  let #(running, sent) = stepped(running, at_ms: 1000)
  assert sent == []
    as "the notice alone sends no take: the client holds no pickup unit yet"
  let running = told(running, [pickup(loot_id: 5, distance: 2.0)], at_ms: 1100)
  let #(_, sent) = stepped(running, at_ms: 1100)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 5)]
    as "the take goes once the pickup unit is shown"
  let other_pickup =
    told(
      told(
        fresh(),
        [
          Killed(unit_id: first_corpse),
          notice(owner: first_corpse, items: [drop(loot_id: 5)]),
        ],
        at_ms: 1000,
      ),
      [pickup(loot_id: 9, distance: 2.0)],
      at_ms: 1100,
    )
  let #(_, sent) = stepped(other_pickup, at_ms: 1100)
  assert sent == [] as "a pickup unit of another loot id is not the drop's"
}

pub fn loot_refuses_an_item_the_notify_marks_not_lootable_test() -> Nil {
  use <- owned_test.run(5000)
  let locked = Item(..drop(loot_id: 5), can_loot: 0)
  let running =
    after_the_first_kill(items: [locked, drop(loot_id: 6)], distance: 2.0)
  let #(_, sent) = stepped(running, at_ms: 1000)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 6)]
    as "an item with can-loot clear is passed over for the next"
  let only_locked = after_the_first_kill(items: [locked], distance: 2.0)
  let #(only_locked, sent) = stepped(only_locked, at_ms: 1000)
  assert sent == [] as "and when none is lootable nothing is taken"
  assert !loot.waiting(loot: only_locked, at_ms: 1000)
    as "and the hunt does not wait for a take that will not come"
}

pub fn loot_refuses_an_item_with_explosion_set_test() -> Nil {
  use <- owned_test.run(5000)
  let exploding = Item(..drop(loot_id: 5), explosion: 1)
  let running =
    after_the_first_kill(items: [exploding, drop(loot_id: 6)], distance: 2.0)
  let #(_, sent) = stepped(running, at_ms: 1000)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 6)]
    as "an item with its explosion bit set is passed over: CanTakeLoot refuses it"
}

pub fn loot_refuses_a_notify_with_its_explosion_bit_set_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    told(
      fresh(),
      [
        Killed(unit_id: first_corpse),
        Notified(
          owner_unit_id: first_corpse,
          parent_unit_id: parent,
          explosion: 1,
          items: [drop(loot_id: 5)],
        ),
        pickup(loot_id: 5, distance: 2.0),
      ],
      at_ms: 1000,
    )
  let #(_, sent) = stepped(running, at_ms: 1000)
  assert sent == []
    as "a notice with its own explosion bit set is refiled by the client under its own id: no take"
}

pub fn loot_does_not_take_when_the_bot_is_dead_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    told(
      after_the_first_kill(items: [drop(loot_id: 5)], distance: 2.0),
      [OwnDied],
      at_ms: 1500,
    )
  let #(_, sent) = stepped(running, at_ms: 1500)
  assert sent == [] as "CanPlayerCollect refuses a dead player: no take"
  let second =
    told(
      running,
      [
        Killed(unit_id: second_corpse),
        notice(owner: second_corpse, items: [drop(loot_id: 7)]),
        pickup(loot_id: 7, distance: 2.0),
      ],
      at_ms: 2000,
    )
  let #(_, sent) = stepped(second, at_ms: 2000)
  assert sent == [] as "and no vacuum either"
}

pub fn loot_walks_onto_the_pickup_before_it_takes_when_it_is_further_than_5_0_test() -> Nil {
  use <- owned_test.run(5000)
  let running = after_the_first_kill(items: [drop(loot_id: 5)], distance: 5.1)
  let #(running, sent) = stepped(running, at_ms: 1000)
  assert sent == [WalkTo(place: #(5.1, 0.0, 0.0))]
    as "beyond 5.0 the bot walks onto the pickup's place first"
  let #(running, sent) = stepped(running, at_ms: 1100)
  assert sent == [] as "and sends nothing while it walks"
  let running = told(running, [Placed(place: #(5.1, 0.0, 0.0))], at_ms: 1200)
  let #(_, sent) = stepped(running, at_ms: 1200)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 5)]
    as "and takes once it stands there"
}

pub fn loot_takes_at_once_when_already_within_5_0_test() -> Nil {
  use <- owned_test.run(5000)
  let running = after_the_first_kill(items: [drop(loot_id: 5)], distance: 4.9)
  let #(_, sent) = stepped(running, at_ms: 1000)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 5)]
    as "within 5.0 no walk goes before the take"
  let exact =
    after_the_first_kill(items: [drop(loot_id: 5)], distance: loot.take_range)
  let #(_, sent) = stepped(exact, at_ms: 1000)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 5)]
    as "at 5.0 exactly the click's range still holds"
}

pub fn loot_takes_only_the_lowest_loot_id_of_the_first_kill_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    after_the_first_kill(
      items: [drop(loot_id: 8), drop(loot_id: 5), drop(loot_id: 6)],
      distance: 2.0,
    )
  let #(running, sent) = stepped(running, at_ms: 1000)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 5)]
    as "of three drops the lowest loot id is taken"
  let #(running, sent) = stepped(running, at_ms: 1100)
  assert sent == [] as "and the take is sent once"
  assert loot.waiting(loot: running, at_ms: 1100)
    as "the hunt waits for the answer"
  assert loot.waiting(loot: running, at_ms: 1000 + loot.window_ms - 1)
    as "up to the end of the window"
  assert !loot.waiting(loot: running, at_ms: 1000 + loot.window_ms)
    as "and no longer"
  let answered =
    told(
      running,
      [
        Taken(
          owner_unit_id: first_corpse,
          looter_unit_id: own,
          loot_id: 5,
          item_id: 14_838,
        ),
      ],
      at_ms: 1200,
    )
  assert !loot.waiting(loot: answered, at_ms: 1200)
    as "the bot's own 0x08A5 ends the wait"
  let #(_, sent) = stepped(answered, at_ms: 1300)
  assert sent == [] as "and no second drop is taken after the first"
  let another =
    told(
      running,
      [
        Taken(
          owner_unit_id: first_corpse,
          looter_unit_id: 0x9999,
          loot_id: 6,
          item_id: 14_838,
        ),
      ],
      at_ms: 1200,
    )
  assert loot.waiting(loot: another, at_ms: 1200)
    as "another player's 0x08A5 does not answer the bot's take"
}

/// The rule after the first kill's take of drop 5 (of drops 5 and 6, 2.0 away) was sent and
/// answered.
fn answered_first_take() -> Loot {
  let first =
    after_the_first_kill(
      items: [drop(loot_id: 5), drop(loot_id: 6)],
      distance: 2.0,
    )
  let #(first, _) = stepped(first, at_ms: 1000)
  told(
    first,
    [
      Taken(
        owner_unit_id: first_corpse,
        looter_unit_id: own,
        loot_id: 5,
        item_id: 14_838,
      ),
    ],
    at_ms: 1200,
  )
}

/// The rule after the second kill: drop 5 was taken, drop 6 stays, and the second corpse
/// holds `items` with pickups at `distance`.
fn after_the_second_kill(
  items items: List(Item),
  distance distance: Float,
) -> Loot {
  told(
    answered_first_take(),
    list.flatten([
      [
        Killed(unit_id: second_corpse),
        notice(owner: second_corpse, items:),
      ],
      list.map(items, fn(item) { pickup(loot_id: item.loot_id, distance:) }),
    ]),
    at_ms: 3000,
  )
}

pub fn loot_vacuums_after_the_second_kill_with_the_empty_body_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    after_the_second_kill(
      items: [drop(loot_id: 7), drop(loot_id: 9)],
      distance: 2.0,
    )
  let #(_, sent) = stepped(running, at_ms: 3000)
  assert sent == [Vacuum(loot_ids: [6, 7, 9])]
    as "the vacuum takes the rest of the first kill and both drops of the second, in loot id order"
  let before_notice =
    told(answered_first_take(), [Killed(unit_id: second_corpse)], at_ms: 3000)
  let #(before_notice, sent) = stepped(before_notice, at_ms: 3000)
  assert sent == []
    as "with the second kill known and its notice not yet read, no vacuum goes"
  assert !loot.waiting(loot: before_notice, at_ms: 3000)
    as "and the hunt, which has made its kills, waits for nothing"
}

pub fn loot_vacuums_nothing_when_no_drop_is_lootable_or_in_range_test() -> Nil {
  use <- owned_test.run(5000)
  let first = after_the_first_kill(items: [drop(loot_id: 5)], distance: 2.0)
  let #(first, _) = stepped(first, at_ms: 1000)
  let answered =
    told(
      first,
      [
        Taken(
          owner_unit_id: first_corpse,
          looter_unit_id: own,
          loot_id: 5,
          item_id: 14_838,
        ),
      ],
      at_ms: 1200,
    )
  let locked = Item(..drop(loot_id: 7), can_loot: 0)
  let exploding = Item(..drop(loot_id: 8), explosion: 1)
  let nothing =
    told(
      answered,
      [
        Killed(unit_id: second_corpse),
        notice(owner: second_corpse, items: [locked, exploding]),
        pickup(loot_id: 7, distance: 2.0),
        pickup(loot_id: 8, distance: 2.0),
      ],
      at_ms: 3000,
    )
  let #(_, sent) = stepped(nothing, at_ms: 3000)
  assert sent == []
    as "drops with can-loot clear or the explosion bit set are not vacuumed"
  let far = after_the_second_kill(items: [drop(loot_id: 7)], distance: 30.1)
  let #(_, sent) = stepped(far, at_ms: 3000)
  assert sent == [Vacuum(loot_ids: [6])]
    as "a drop beyond 30.0 is left out, and the first kill's drop 6, 2.0 away, is in"
  let edge =
    after_the_second_kill(
      items: [drop(loot_id: 7)],
      distance: loot.vacuum_range,
    )
  let #(_, sent) = stepped(edge, at_ms: 3000)
  assert sent == [Vacuum(loot_ids: [6, 7])]
    as "a drop at 30.0 exactly is in range"
  let far_only =
    told(
      answered,
      [
        Killed(unit_id: second_corpse),
        notice(owner: second_corpse, items: [drop(loot_id: 7)]),
        pickup(loot_id: 7, distance: 30.1),
        Removed(owner_unit_id: first_corpse),
      ],
      at_ms: 3000,
    )
  let #(_, sent) = stepped(far_only, at_ms: 3000)
  assert sent == [] as "when no drop qualifies no vacuum is sent"
}

pub fn loot_vacuums_cash_from_any_range_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    after_the_second_kill(
      items: [cash(loot_id: 7), drop(loot_id: 8)],
      distance: 500.0,
    )
  let #(_, sent) = stepped(running, at_ms: 3000)
  assert sent == [Vacuum(loot_ids: [6, 7])]
    as "cash 500.0 away is vacuumed, an item at that range is not, and drop 6, 2.0 away, is"
}

pub fn loot_sends_the_vacuum_once_per_kill_test() -> Nil {
  use <- owned_test.run(5000)
  let running = after_the_second_kill(items: [drop(loot_id: 7)], distance: 2.0)
  let #(running, sent) = stepped(running, at_ms: 3000)
  assert sent == [Vacuum(loot_ids: [6, 7])] as "the vacuum goes"
  let #(running, sent) = stepped(running, at_ms: 3100)
  assert sent == [] as "and goes once for that kill"
  let third =
    told(
      running,
      [
        Killed(unit_id: 99),
        notice(owner: 99, items: [drop(loot_id: 11)]),
        pickup(loot_id: 11, distance: 2.0),
      ],
      at_ms: 5000,
    )
  let #(_, sent) = stepped(third, at_ms: 5000)
  assert sent == [Vacuum(loot_ids: [6, 7, 11])]
    as "a later kill earns its own vacuum"
}

pub fn loot_forgets_a_pickup_the_server_removed_test() -> Nil {
  use <- owned_test.run(5000)
  let running =
    told(
      after_the_first_kill(
        items: [drop(loot_id: 5), drop(loot_id: 6)],
        distance: 2.0,
      ),
      [PickupGone(loot_id: 5)],
      at_ms: 1100,
    )
  let #(_, sent) = stepped(running, at_ms: 1100)
  assert sent == [Take(owner_unit_id: first_corpse, loot_id: 6)]
    as "a pickup unit removed from sight is not taken"
  let corpse_gone =
    told(
      after_the_first_kill(
        items: [drop(loot_id: 5), drop(loot_id: 6)],
        distance: 2.0,
      ),
      [Removed(owner_unit_id: first_corpse)],
      at_ms: 1100,
    )
  let #(corpse_gone, sent) = stepped(corpse_gone, at_ms: 1100)
  assert sent == []
    as "a corpse whose loot the server removed (0x08A1) holds nothing to take"
  assert !loot.waiting(loot: corpse_gone, at_ms: 1100)
    as "and the hunt does not wait for it"
  let vacuumed =
    told(
      after_the_second_kill(items: [drop(loot_id: 7)], distance: 2.0),
      [PickupGone(loot_id: 6), Removed(owner_unit_id: second_corpse)],
      at_ms: 3100,
    )
  let #(_, sent) = stepped(vacuumed, at_ms: 3100)
  assert sent == [] as "a vacuum names no drop the server removed"
}
