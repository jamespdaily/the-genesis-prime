//// The client's take (0x014F) and vacuum (0x01AD) of held loot, decided by the character's rule
//// (`genesis_prime/character/character_rule`) from the holder of `genesis_prime/character/loot_holder`.
//// Expected values come from these places.
//// - Jim's decisions of 2026-12-11: a take meeting a full bag keeps the item in the holder and
////   sends nothing (no item error); a take with the one bit set is refused and listed as a gap;
////   no 0x08A1 is sent after the last take; held loot lives in the character's state beside the
////   bags, so a take is one pure rule; a take of loot another player holds is refused.
//// - The vacuum's check, CanTakeLoot (0x1403a64f0, which sets the client's can-vacuum flag): the
////   pickup unit must be of type 18, the loot manager must hold its loot id, can-loot must be set
////   and the explosion word must be 0; a loot of type 2 (cash) is then taken at any range, other
////   loot within GameFormula 326's datafloat0, 30.0 (0x14039d230, `GameFormula.tsv`).
//// - A click's checks (every sender of 0x014F: 0x14039cff0, 0x14039d0f0 and the walk-over in
////   0x140459330): the player may act (CanPlayerCollect 0x1403ad600) and IsUnitLootableInRange
////   (0x1403a6440) holds, 5.0 between the two edges for every loot type, cash too.
//// - The take message's first word is the loot's owner (`opcode.0x14f`), its second the loot id,
////   its bit the loot window's take of one item.
//// - The answer 0x08A5 names the owner, the looter (the player's own unit id) and the item as the
////   window knew it (`opcode.0x8a5`); the bag's 0x0111 carries the loot reason 15
////   (Item.CodeEnumItemUpdateReason, client-facts "item.update_reason").
//// - A gear item's random stats are rolled from 12 bytes: the fractions 0.0, 0.5 and 0.99 pick
////   rows 1, 4 and 5 of Item2 48169's group, which make the word 0x0100000000050401
////   (`vendor_purchase_test`).
//// - The held item stays in the holder until the store answers: a refused or lost answer loses
////   nothing, and the character's state, not the store, holds it.
//// Every row plants the drops in the holder at set distances from the player (the player stands
//// at `game_connection_support.entry_place`, a distance is east of it), and the edge gap is the
//// distance less the player's hit radius 1.2 (the Race row) and a pickup unit's radius 0 (a guess).

import character/character_loot_support as loot
import character/character_take_support as take_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{Ask, Draw, Ends}
import genesis_prime/character/character_settings
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/loot_holder
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/kill_credit
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/unit/unit_id_range
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/kill_credit_support
import support/place_support
import tools/owned_test
import unitest

/// The item the lists give: Item2 14838 stacks to 50.
const stimpack = 14_838

/// Quest 5474's collect item (objective 8080).
const collected = 13_391

/// The item the full bags are filled with.
const filler = 179

/// The creature whose list the kill of test 21 plants.
const beast = 73_464

/// Credits, the first currency type.
const credits = 1

/// The bytes that give Item2 48169's three entries the fractions 0.0, 0.5 and 0.99, which
/// pick rows 1, 4 and 5 of the item's group: the word 0x0100000000050401.
const bracer_entropy = <<
  0x00000000:size(32),
  0x80000000:size(32),
  0xFD70A3D7:size(32),
>>

/// A player with the novice set and these drops in the holder.
fn holding(
  drops drops: List(#(Int, Int, Float)),
) -> #(State, character_settings.Rules) {
  let #(player, rules) = driver.a_player_with(quests: [])
  #(take_support.holding(state: player.character, drops:), rules)
}

pub fn a_take_of_a_held_item_puts_it_in_the_bag_and_tells_the_looter_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let #(asked, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(
      item2_id:,
      cost:,
      grow:,
      make: [stack],
      ..,
    )),
    ..,
  )) = list.last(outs)
    as "the take asks the store for the item"
  assert item2_id == Item2Id(stimpack)
    && cost == 0
    && grow == []
    && stack.stack_count == 3
    as "the held item and its count, for nothing: a take has no price"
  assert asked.loot_holder.drops == [drop]
    as "the entry stays in the holder until the store has answered"
  assert loot.written(outs:) == []
    as "nothing is written before the store has answered"
  let item = loot.made(item2: stimpack, guid: 900, count: 3)
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.Bought(amount: 0, made: [item])),
    )
  assert loot.ids(outs:) == [0x0111, 0x08A5]
    as "the bag's item frame, then the answer to the looter: no 0x08A1, as the last take sends none"
  let assert [first, ..] = loot.written(outs:)
  let assert Ok(added) = item_added.decode(first.body)
  assert added.held_item.reason == 15
    as "the client's loot reason, 15, not the Cheat reason of a development command"
  assert list.contains(done.items, item) as "the bag holds the item"
  assert done.loot_holder.drops == [] as "the entry left the holder"
  assert done.asking == None as "nothing is left waiting"
  let assert [taken] = take_support.taken_frames(outs:)
  assert taken.owner_unit_id == drop.corpse.unit_id
    as "the answer names the corpse the loot came from"
  assert taken.looter_unit_id == facts_support.own_unit_id
    as "the looter is the player's own unit"
  assert taken.item == loot_holder.item_of(drop:)
    as "the item is the one the window held for that loot id"
}

pub fn a_take_of_cash_adds_to_the_currency_and_uses_no_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) = holding(drops: [#(credits, 1, 1.0)])
  let held =
    take_support.made_cash(
      state: held,
      index: 0,
      currency_type_id: credits,
      amount: 500,
    )
  let drop = take_support.drop_at(state: held, index: 0)
  let before = currency.credits(currencies: held.currencies)
  let #(asked, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  let assert Ok(Ask(
    request: store.Items(store.SetCurrency(
      currency_type_id:,
      held: asked_held,
      after:,
      ..,
    )),
    ..,
  )) = list.last(outs)
    as "a cash take asks the store to set the currency, not to make a stack"
  assert #(currency_type_id, asked_held, after)
    == #(credits, before, before + 500)
    as "the credits held, and the credits held with the amount added"
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.CurrencySet(amount: before + 500)),
    )
  assert loot.ids(outs:) == [0x0919, 0x00DD, 0x08A5]
    as "the currency total, the notice of the gain, then the answer to the looter"
  assert currency.credits(currencies: done.currencies) == before + 500
    as "the credits rose by the amount"
  assert done.items == held.items as "a take of cash uses no slot"
  assert done.loot_holder.drops == [] as "the entry left the holder"
  let assert [taken] = take_support.taken_frames(outs:)
  assert taken.item.loot_type == 2 as "the answer names a loot of type 2"
}

pub fn a_take_of_an_unknown_id_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #([#(stimpack, 3, 1.0)], "a holder with a drop of another id"),
    #([], "an empty holder"),
  ]
  list.each(rows, fn(row) {
    let #(drops, why) = row
    let #(held, rules) = holding(drops:)
    let #(after, outs) =
      take_support.input(
        state: held,
        rules:,
        message: take_support.take_naming(
          owner_unit_id: take_support.first_corpse,
          loot_id: unit_id_range.loot_id(counter: 77),
          one_item: 0,
        ),
      )
    take_support.unchanged(before: held, after:, outs:, why:)
  })
  // The control: the id the holder holds is taken.
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  take_support.asks_for(
    state: held,
    rules:,
    message: take_support.take(drop: take_support.drop_at(state: held, index: 0)),
    item2_id: stimpack,
    why: "the held id",
  )
}

pub fn a_take_while_dead_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0), #(credits, 1, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let rows = [
    #(
      take_support.forwarded(
        intent: take_loot_of(drop:),
        facts: take_support.dead_facts(),
      ),
      "a take",
    ),
    #(
      take_support.forwarded(
        intent: character_vacuum(),
        facts: take_support.dead_facts(),
      ),
      "a vacuum",
    ),
  ]
  list.each(rows, fn(row) {
    let #(message, why) = row
    let #(after, outs) = take_support.input(state: held, rules:, message:)
    take_support.unchanged(
      before: held,
      after:,
      outs:,
      why: why <> " of a dead player",
    )
  })
  // The control: the same take of a player who is alive is accepted.
  take_support.asks_for(
    state: held,
    rules:,
    message: take_support.take(drop:),
    item2_id: stimpack,
    why: "a take of a living player",
  )
}

pub fn a_take_of_a_loot_the_client_would_refuse_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #(
      fn(drop: loot_holder.Drop) { loot_holder.Drop(..drop, can_loot: False) },
      "a loot with can-loot 0 (CanTakeLoot, 0x1403a64f0)",
    ),
    #(
      fn(drop: loot_holder.Drop) { loot_holder.Drop(..drop, explosion: True) },
      "a loot with an explosion word not 0 (CanTakeLoot, 0x1403a64f0)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(change, why) = row
    let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
    let held = take_support.changed_drop(state: held, index: 0, change:)
    let drop = take_support.drop_at(state: held, index: 0)
    let #(after, outs) =
      take_support.input(state: held, rules:, message: take_support.take(drop:))
    take_support.unchanged(before: held, after:, outs:, why:)
    // The control: the same drop with its words as the list gave them is taken.
    let #(whole, rules) = holding(drops: [#(stimpack, 3, 1.0)])
    take_support.asks_for(
      state: whole,
      rules:,
      message: take_support.take(drop: take_support.drop_at(
        state: whole,
        index: 0,
      )),
      item2_id: stimpack,
      why:,
    )
  })
}

pub fn a_click_take_beyond_five_is_refused_and_within_is_accepted_test() -> Nil {
  use <- owned_test.run(10_000)
  // The edge gap is the distance less the player's hit radius, the pickup unit's radius being 0.
  let reach = 5.0 +. place_support.player_hit_radius
  let rows = [
    #(reach -. 0.01, True, "just inside 5.0 between the edges"),
    #(reach +. 0.01, False, "just outside 5.0 between the edges"),
  ]
  list.each(rows, fn(row) {
    let #(distance, accepted, why) = row
    let #(held, rules) = holding(drops: [#(stimpack, 3, distance)])
    let drop = take_support.drop_at(state: held, index: 0)
    let #(after, outs) =
      take_support.input(state: held, rules:, message: take_support.take(drop:))
    case accepted {
      True -> {
        assert loot.asked_item(outs:) == Ok(stimpack)
          as { why <> ": the take is accepted and asks for the item" }
        Nil
      }
      False -> take_support.unchanged(before: held, after:, outs:, why:)
    }
  })
}

pub fn a_click_take_of_cash_beyond_five_is_refused_and_a_vacuum_takes_cash_at_any_range_test() -> Nil {
  use <- owned_test.run(10_000)
  let reach = 5.0 +. place_support.player_hit_radius
  let cash_at = fn(distance) {
    let #(held, rules) = holding(drops: [#(credits, 1, distance)])
    let held =
      take_support.made_cash(
        state: held,
        index: 0,
        currency_type_id: credits,
        amount: 250,
      )
    #(held, rules, take_support.drop_at(state: held, index: 0))
  }
  let asks_to_set = fn(outs) {
    case list.last(outs) {
      Ok(Ask(request: store.Items(store.SetCurrency(..)), ..)) -> True
      _ -> False
    }
  }
  // A click is held to 5.0 whatever the loot type (0x1403a6440 has no case for cash).
  let rows = [
    #(reach -. 0.01, True, "a click of cash just inside 5.0 between the edges"),
    #(
      reach +. 0.01,
      False,
      "a click of cash just outside 5.0 between the edges",
    ),
    #(500.0, False, "a click of cash 500 away"),
  ]
  list.each(rows, fn(row) {
    let #(distance, accepted, why) = row
    let #(held, rules, drop) = cash_at(distance)
    let #(after, outs) =
      take_support.input(state: held, rules:, message: take_support.take(drop:))
    case accepted {
      True -> {
        assert asks_to_set(outs)
          as { why <> ": the take is accepted and sets the currency" }
        Nil
      }
      False -> take_support.unchanged(before: held, after:, outs:, why:)
    }
  })
  // Only the vacuum takes cash at any range (0x1403a64f0 sets the can-vacuum flag).
  let #(held, rules, _) = cash_at(500.0)
  let #(_, outs) =
    take_support.input(state: held, rules:, message: take_support.vacuum())
  assert asks_to_set(outs) as "a vacuum takes the cash 500 away"
}

pub fn a_take_with_the_one_bit_is_refused_and_listed_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let #(after, outs) =
    take_support.input(
      state: held,
      rules:,
      message: take_support.take_naming(
        owner_unit_id: drop.corpse.unit_id,
        loot_id: drop.loot_id,
        one_item: 1,
      ),
    )
  take_support.unchanged(
    before: held,
    after:,
    outs:,
    why: "a take of one item, the loot window's",
  )
  assert list.any(creature_drop.gaps(), fn(entry) {
    string.contains(entry.missing, "take with the one bit set")
  })
    as "the refusal is listed as a gap of the loot drops"
}

pub fn a_take_with_a_full_bag_keeps_the_item_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = loot.a_player_with_full_bags(quests: [])
  let held =
    take_support.holding(state: player.character, drops: [#(stimpack, 3, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let #(after, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  take_support.unchanged(
    before: held,
    after:,
    outs:,
    why: "a take of an item with no free slot",
  )
  assert after.loot_holder.drops == [drop]
    as "the item stays in the holder, to be taken when a slot is free"
  // The control: with the bags free the same take is accepted.
  let #(free, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  take_support.asks_for(
    state: free,
    rules:,
    message: take_support.take(drop: take_support.drop_at(state: free, index: 0)),
    item2_id: stimpack,
    why: "a take with a free slot",
  )
}

pub fn a_second_take_of_one_id_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let message = take_support.take(drop:)
  // Two takes before the store answers: one ask, one answer to the looter.
  let #(asked, first) = take_support.input(state: held, rules:, message:)
  let #(asked, second) = take_support.input(state: asked, rules:, message:)
  let item = loot.made(item2: stimpack, guid: 900, count: 3)
  let #(done, answer) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.Bought(amount: 0, made: [item])),
    )
  let outs = list.flatten([first, second, answer])
  assert list.count(outs, loot.is_ask) == 1
    as "the store is asked once for the two takes of one id"
  assert list.length(take_support.taken_frames(outs:)) == 1
    as "one answer to the looter"
  assert list.count(done.items, fn(held) { held.item2_id == Item2Id(stimpack) })
    == 1
    as "one stack in the bag"
  // A take of the id after it was taken.
  let #(again, outs) = take_support.input(state: done, rules:, message:)
  take_support.unchanged(
    before: done,
    after: again,
    outs:,
    why: "a take of an id already taken",
  )
  // Cash is paid once too.
  let #(held, rules, drop) = money_of_a_kill()
  let message = take_support.take(drop:)
  let before = currency.credits(currencies: held.currencies)
  let #(asked, first) = take_support.input(state: held, rules:, message:)
  let #(asked, second) = take_support.input(state: asked, rules:, message:)
  let #(done, answer) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.CurrencySet(amount: before + 400)),
    )
  let outs = list.flatten([first, second, answer])
  assert list.count(outs, loot.is_ask) == 1 as "cash: the store is asked once"
  assert list.length(take_support.taken_frames(outs:)) == 1
    as "cash: one answer to the looter"
  assert currency.credits(currencies: done.currencies) == before + 400
    as "cash: paid once"
  let #(again, outs) = take_support.input(state: done, rules:, message:)
  take_support.unchanged(
    before: done,
    after: again,
    outs:,
    why: "a take of cash already taken",
  )
}

/// A player whose kill has left 400 copper in the holder, where the player stands: Creature2
/// 4148 (difficulty 4) at level 20, the middle word of the roll.
fn money_of_a_kill() -> #(State, character_settings.Rules, loot_holder.Drop) {
  let #(player, rules) = driver.a_player_with(quests: [])
  let kill =
    character_message.Event(
      from: player.unit.address,
      facts: facts_support.none(),
      event: character_message.Killed(credit: kill_credit.Credit(
        unit_id: take_support.first_corpse,
        creature_id: Creature2Id(4148),
        faction_id: Faction2Id(0),
        level: 20,
        place: take_support.east_of_the_player(distance: 1.0),
        corpse_for_ms: take_support.corpse_ends_ms,
        share: kill_credit_support.paid_in_full(),
        checklist_index: 0,
      )),
    )
  let #(held, _) =
    take_support.inputs(state: player.character, rules:, messages: [
      kill,
      loot.drawn(<<0x80000000:32>>),
    ])
  let assert [drop] = held.loot_holder.drops as "the kill's money is held"
  #(held, rules, drop)
}

pub fn a_take_of_another_players_loot_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let rows = [
    #(
      take_support.take_naming(
        owner_unit_id: drop.corpse.unit_id + 1,
        loot_id: drop.loot_id,
        one_item: 0,
      ),
      "the player's loot id under the corpse of another player's kill",
    ),
    #(
      take_support.take_naming(
        owner_unit_id: drop.corpse.unit_id,
        loot_id: unit_id_range.loot_id(counter: 1),
        one_item: 0,
      ),
      "the id of the loot in another player's holder: this holder has no such id",
    ),
  ]
  list.each(rows, fn(row) {
    let #(message, why) = row
    let #(after, outs) = take_support.input(state: held, rules:, message:)
    take_support.unchanged(before: held, after:, outs:, why:)
  })
  // The control: the player's own loot id under its own corpse is taken.
  take_support.asks_for(
    state: held,
    rules:,
    message: take_support.take(drop:),
    item2_id: stimpack,
    why: "the player's own loot",
  )
}

/// The vacuum's asks and answers: the item each ask names, in order, until nothing more is asked,
/// and the 0x08A5 frames it wrote. Each answer makes the asked item at the bag's slot `slot`.
fn vacuumed(
  state state: State,
  rules rules: character_settings.Rules,
  slot slot: Int,
) -> #(State, List(Int), List(Int)) {
  let #(state, outs) =
    take_support.input(state:, rules:, message: take_support.vacuum())
  drain(state:, rules:, slot:, outs:, asked: [], taken: [])
}

fn drain(
  state state: State,
  rules rules: character_settings.Rules,
  slot slot: Int,
  outs outs: List(character_out.Out),
  asked asked: List(Int),
  taken taken: List(Int),
) -> #(State, List(Int), List(Int)) {
  let taken =
    list.append(
      taken,
      list.map(take_support.taken_frames(outs:), fn(frame) {
        frame.item.loot_id
      }),
    )
  case loot.asked_item(outs:) {
    Error(Nil) -> #(state, asked, taken)
    Ok(item2) -> {
      let item =
        item_expiry_support.held(
          guid: 900 + list.length(asked),
          item2:,
          location: 1,
          bag_index: slot,
          count: 1,
          expires_at_unix_ms: None,
        )
      let #(state, outs) =
        take_support.input(
          state:,
          rules:,
          message: loot.answered(store.Bought(amount: 0, made: [item])),
        )
      drain(
        state:,
        rules:,
        slot:,
        outs:,
        asked: list.append(asked, [item2]),
        taken:,
      )
    }
  }
}

pub fn a_vacuum_takes_every_takeable_entry_within_thirty_in_loot_id_order_test() -> Nil {
  use <- owned_test.run(10_000)
  // The third drop is out of the 30.0 between the edges, the others are in; the holder lists
  // them in the reverse of their loot id order.
  let #(held, rules) =
    holding(drops: [
      #(stimpack, 3, 10.0),
      #(collected, 1, 40.0),
      #(filler, 1, 20.0),
      #(stimpack, 2, 29.0),
    ])
  let held = take_support.reversed(state: held)
  let ids =
    list.map(held.loot_holder.drops, fn(drop) { drop.loot_id })
    |> list.sort(by: int.compare)
  let assert [first, far, third, fourth] = ids
  let #(done, asked, taken) = vacuumed(state: held, rules:, slot: 0)
  assert asked == [stimpack, filler, stimpack]
    as "the drops within 30.0 are asked in loot id order, the far one is not asked"
  assert taken == [first, third, fourth]
    as "one 0x08A5 for each drop taken, in loot id order"
  assert list.map(done.loot_holder.drops, fn(drop) { drop.loot_id }) == [far]
    as "the drop beyond 30.0 stays in the holder"
}

pub fn a_vacuum_with_a_partly_full_bag_takes_what_fits_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = loot.a_player_with_full_bags(quests: [])
  // One slot is freed: the stack of guid 700 leaves the bag.
  let freed =
    character.State(
      ..player.character,
      items: list.filter(player.character.items, fn(item) {
        item.item_guid != 700
      }),
    )
  let held =
    take_support.holding(state: freed, drops: [
      #(stimpack, 3, 5.0),
      #(collected, 1, 6.0),
    ])
  let before = list.length(player.character.items)
  assert list.length(freed.items) == before - 1 as "the test frees one slot"
  let #(done, asked, taken) = vacuumed(state: held, rules:, slot: 0)
  let first = take_support.drop_at(state: held, index: 0)
  let second = take_support.drop_at(state: held, index: 1)
  assert asked == [stimpack] as "only the item that fits is asked for"
  assert taken == [first.loot_id] as "one 0x08A5, for the item that fit"
  assert done.loot_holder.drops == [second]
    as "the item that did not fit stays in the holder"
}

pub fn a_vacuum_with_nothing_in_range_sends_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) =
    holding(drops: [#(stimpack, 3, 40.0), #(collected, 1, 60.0)])
  let #(after, outs) =
    take_support.input(state: held, rules:, message: take_support.vacuum())
  take_support.unchanged(
    before: held,
    after:,
    outs:,
    why: "a vacuum with every drop beyond 30.0",
  )
  // The control: with a drop 10.0 away the same vacuum asks for it.
  let #(near, rules) = holding(drops: [#(stimpack, 3, 10.0)])
  take_support.asks_for(
    state: near,
    rules:,
    message: take_support.vacuum(),
    item2_id: stimpack,
    why: "a vacuum with a drop within 30.0",
  )
}

pub fn a_vacuum_takes_cash_at_any_range_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(held, rules) =
    holding(drops: [#(credits, 1, 500.0), #(stimpack, 3, 500.0)])
  let held =
    take_support.made_cash(
      state: held,
      index: 0,
      currency_type_id: credits,
      amount: 250,
    )
  let far_item = take_support.drop_at(state: held, index: 1)
  let before = currency.credits(currencies: held.currencies)
  let #(asked, outs) =
    take_support.input(state: held, rules:, message: take_support.vacuum())
  let assert Ok(Ask(
    request: store.Items(store.SetCurrency(currency_type_id:, after:, ..)),
    ..,
  )) = list.last(outs)
    as "the cash 500 away is asked for"
  assert #(currency_type_id, after) == #(credits, before + 250)
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.CurrencySet(amount: before + 250)),
    )
  assert loot.ids(outs:) == [0x0919, 0x00DD, 0x08A5]
    as "the total, the gain notice and the answer"
  assert !list.any(outs, loot.is_ask) as "the item 500 away is not asked for"
  assert list.map(done.loot_holder.drops, fn(left) { left.loot_id })
    == [far_item.loot_id]
    as "the cash left the holder and the item beyond 30.0 is the one drop that stays"
}

pub fn the_stand_in_instant_grant_is_gone_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules =
    character_settings.Rules(
      ..rules,
      drops: loot.lists_for(creature: beast, items: [#(stimpack, 3)]),
    )
  let #(after, outs) =
    take_support.inputs(state: entered.character, rules:, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      loot.drawn(<<0:32>>),
    ])
  assert after.items == entered.character.items
    as "the kill leaves the bags as they were"
  assert loot.held_item(state: after) == Ok(stimpack)
    as "the kill puts the drop in the holder"
  assert !list.any(outs, loot.is_ask) as "the kill asks the store for nothing"
  assert !list.contains(loot.ids(outs:), 0x0111) as "no item frame for the kill"
  let lines = list.map(creature_drop.gaps(), fn(entry) { entry.missing })
  assert !list.any(lines, fn(text) {
    string.contains(text, "the take and the vacuum")
  })
    as "the gap list no longer says the take and the vacuum are missing"
  assert !list.any(lines, fn(text) {
    string.contains(text, "what the take does with it is missing")
  })
    as "the gap list no longer says what the take does with a full bag is missing"
}

/// The answer of a refused or lost store to the ask of a take of the stimpack, from the state
/// that waits for it.
fn asked_for_the_stimpack() -> #(
  State,
  character_settings.Rules,
  loot_holder.Drop,
) {
  let #(held, rules) = holding(drops: [#(stimpack, 3, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let #(asked, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  assert loot.asked_item(outs:) == Ok(stimpack) as "the take asks the store"
  #(asked, rules, drop)
}

pub fn a_take_with_a_refused_store_keeps_the_item_in_the_holder_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(asked, rules, drop) = asked_for_the_stimpack()
  let rows = [
    #("a store that changed nothing", loot.answered(store.ItemsNotSaved)),
    #(
      "a store that refused the row",
      loot.answered(store.SaveRefused(constraint: "character_item_is_in_a_slot")),
    ),
    #(
      "a store that is unavailable",
      character_message.Answered(outcome: character_ask.Answered(
        answer: store.Unavailable,
      )),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, message) = row
    let #(after, outs) = take_support.input(state: asked, rules:, message:)
    assert after.loot_holder.drops == [drop]
      as { why <> ": the item stays in the holder" }
    assert after.items == asked.items as { why <> ": the bag is as it was" }
    assert loot.written(outs:) == []
      as { why <> ": no item frame and no answer to the looter" }
    assert list.length(loot.lines(outs:)) == 1
      as { why <> ": exactly one log line says why" }
  })
  // Cash: the pickup stays, and the next take pays.
  let #(held, rules, drop) = money_of_a_kill()
  let before = currency.credits(currencies: held.currencies)
  let take = take_support.take(drop:)
  let #(asked, _) = take_support.input(state: held, rules:, message: take)
  list.each(rows, fn(row) {
    let #(why, message) = row
    let #(after, outs) = take_support.input(state: asked, rules:, message:)
    assert after.loot_holder.drops == [drop]
      as { why <> ": the cash stays in the holder" }
    assert currency.credits(currencies: after.currencies) == before
      && loot.written(outs:) == []
      as { why <> ": nothing is paid or told" }
    let #(again, outs) = take_support.input(state: after, rules:, message: take)
    assert list.count(outs, loot.is_ask) == 1
      as { why <> ": the next take asks again" }
    let #(paid, outs) =
      take_support.input(
        state: again,
        rules:,
        message: loot.answered(store.CurrencySet(amount: before + 400)),
      )
    assert currency.credits(currencies: paid.currencies) == before + 400
      && paid.loot_holder.drops == []
      && list.length(take_support.taken_frames(outs:)) == 1
      as { why <> ": and it pays" }
  })
}

pub fn a_store_that_times_out_ends_the_connection_and_sends_nothing_of_the_take_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(asked, rules, drop) = asked_for_the_stimpack()
  let #(after, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: character_message.Answered(outcome: character_ask.NoAnswerInTime),
    )
  let assert [Ends(level: LogError, text:)] = outs
    as "the connection ends with an error line and sends nothing"
  assert string.contains(text, "the store gave no answer in time")
    as "the line says the store gave no answer in time"
  assert after.loot_holder.drops == [drop]
    as "the holder is not changed, but the connection ends with it, so the drop is lost with the session"
}

pub fn a_gear_item_is_taken_with_its_rolled_random_stat_word_test() -> Nil {
  use <- owned_test.run(10_000)
  let bracer = fixture_tables.root("Item2", 48_169)
  let #(held, rules) = holding(drops: [#(bracer, 1, 1.0)])
  let drop = take_support.drop_at(state: held, index: 0)
  let #(rolling, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  assert list.last(outs) == Ok(Draw(count: 12))
    as "Item2 48169 has three kind-2 entries, so the stack asks for its roll, 12 bytes"
  let #(asked, outs) =
    take_support.input(
      state: rolling,
      rules:,
      message: loot.drawn(bracer_entropy),
    )
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(make: [stack], cost: 0, ..)),
    ..,
  )) = list.last(outs)
    as "the roll is made and the store asked"
  assert stack.words.random_stats == 0x0100000000050401
    as "the word the three fractions pick"
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(
        store.Bought(amount: 0, made: [
          loot.made(item2: bracer, guid: 900, count: 1),
        ]),
      ),
    )
  assert loot.ids(outs:) == [0x0111, 0x08A5]
    as "the item frame, then the answer"
  assert done.loot_holder.drops == [] as "the entry left the holder"
}

fn take_loot_of(drop drop: loot_holder.Drop) -> intent_character.Intent {
  let assert character_message.Forwarded(intent:, ..) = take_support.take(drop:)
    as "a take is a forwarded intent"
  intent
}

fn character_vacuum() -> intent_character.Intent {
  let assert character_message.Forwarded(intent:, ..) = take_support.vacuum()
    as "a vacuum is a forwarded intent"
  intent
}
