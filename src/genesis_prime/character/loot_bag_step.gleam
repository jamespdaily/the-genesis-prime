//// The opening of a loot bag and the salvage of an item.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/loot_bag
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_salvage_request.{type ItemSalvageRequest}
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/creature/creature_drop.{type Drop}
import genesis_prime/shared/item/item_frame
import gleam/int
import gleam/list
import gleam/option
import gleam/string

/// The answer to an ask of this feature (`character_ask.LootBagReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.LootBagReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadOpeningBag(
      bag:,
      bag_after:,
      yields:,
      placed:,
      satchel:,
      answer:,
    ) ->
      loot_bag_answered(
        state:,
        rules:,
        now:,
        bag:,
        bag_after:,
        yields:,
        placed:,
        satchel:,
        answer:,
      )
  }
}

/// The client's salvage request for an item (0x015E), decided by `loot_bag.decide`. A request
/// the client's sender never makes, and an item with nothing to give, are logged and answered
/// with nothing; one the client's own check refuses is answered with the item error; a bag with a
/// record, and gear, asks the host for the roll that picks what it gives; a quest item's yield
/// is fixed, so the store is asked at once.
pub fn loot_bag_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: ItemSalvageRequest,
) -> #(State, List(Out)) {
  let place = request.place
  use <- character_step.unless_offered(
    state:,
    guids: [request.item_guid, ..character_step.guid_at(state:, place:)],
    refused: fn(guid) {
      character_step.writing(state:, frames: [character_step.busy_frame(guid)])
    },
  )
  case
    loot_bag.decide(
      tables: rules.tables,
      items: state.items,
      contents: rules.bag_contents,
      level: state.loaded.level,
      place:,
      item_guid: request.item_guid,
    )
  {
    loot_bag.NotSent -> #(state, [
      Log(
        level: LogWarning,
        text: "the salvage request names the place "
          <> int.to_string(place.location)
          <> "/"
          <> int.to_string(place.bag_index)
          <> " and the item "
          <> int.to_string(request.item_guid)
          <> ", which the client's sender never makes, so it is not acted on",
      ),
    ])
    loot_bag.NoEffect(why:) -> #(state, [
      Log(
        level: LogWarning,
        text: "the salvage request for the item "
          <> int.to_string(request.item_guid)
          <> " is not acted on: "
          <> why,
      ),
    ])
    loot_bag.Refused(item:, code:) ->
      character_step.event_outs(
        state:,
        told: Told(..character_step.quiet, frames: [
          inventory.failed(guid: item.item_guid, code:),
        ]),
      )
    loot_bag.Gives(bag:, yields:) ->
      bag_given(
        state:,
        rules:,
        now:,
        bag:,
        wanted: list.map(yields, fn(yield) { #(Item2Id(yield), 1) }),
        satchel: [],
      )
    loot_bag.Opens(bag:, drops:) ->
      character_step.draws_or(
        state:,
        count: creature_drop.pick_bytes,
        waiting: character.WaitingBagOpen(bag:, drops:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the roll of an opening or a salvage: the item it gives is picked among
/// `drops`. A crafting material goes to the supply satchel first, and what the satchel does not
/// take goes to the bags.
pub fn bag_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  drops drops: List(Drop),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let yield = creature_drop.pick_among(drops:, entropy:)
  let routed =
    supply_satchel.route(
      tables: rules.tables,
      held: state.materials,
      item2_id: Item2Id(yield),
      count: 1,
    )
  bag_given(
    state:,
    rules:,
    now:,
    bag:,
    wanted: [#(Item2Id(yield), routed.returned)],
    satchel: routed.changes,
  )
}

/// The store is asked to remove the bag or the salvaged item (or lower its stack) and give
/// each item of `wanted`, with its amount for the bags, and the satchel's changes, all together.
/// The bag is taken out of the bags first, so one that was the last of its stack frees its slot
/// for what it gives; when any of it has no place the whole is refused with Item_InventoryFull,
/// the bag kept. The growth of the bag's own stack (a bag that yields itself) is in `bag_after`.
fn bag_given(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  wanted wanted: List(#(Item2Id, Int)),
  satchel satchel: List(store.MaterialChange),
) -> #(State, List(Out)) {
  let lowered =
    bag_taken(items: state.items, bag:, bag_after: bag.stack_count - 1)
  case inventory.size(items: lowered, tables: rules.tables) {
    Error(refusal) -> #(state, [
      Ends(
        level: LogError,
        text: "the opening of the item "
          <> int.to_string(bag.item_guid)
          <> ", whose bags are not read: "
          <> inventory.describe(refusal:),
      ),
    ])
    Ok(size) ->
      case
        item_placement.place_all(
          tables: rules.tables,
          items: lowered,
          size:,
          wanted:,
          unix_ms: step.unix_milliseconds(now:),
        )
      {
        Error(#(_, item_placement.NoRoom)) ->
          character_step.event_outs(
            state:,
            told: Told(..character_step.quiet, frames: [
              inventory.failed(
                guid: bag.item_guid,
                code: inventory.inventory_full,
              ),
            ]),
          )
        Error(#(item2_id, item_placement.Unread(text:))) -> #(state, [
          Log(
            level: LogError,
            text: "the opening of the item "
              <> int.to_string(bag.item_guid)
              <> " gives the item "
              <> int.to_string(item2_id.value)
              <> ", which the tables do not read: "
              <> text,
          ),
        ])
        Ok(placed) -> {
          let own = fn(growth: store.StackGrowth) {
            growth.item_guid == bag.item_guid
          }
          let bag_after = case
            list.flat_map(placed, fn(one) { one.grow }) |> list.find(own)
          {
            Ok(growth) -> growth.new_count
            Error(Nil) -> bag.stack_count - 1
          }
          let placed =
            list.map(placed, fn(one) {
              store.Placed(
                ..one,
                grow: list.filter(one.grow, fn(growth) { !own(growth) }),
              )
            })
          character_step.asks_store(
            state:,
            request: store.Items(store.OpenBag(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              bag:,
              bag_after:,
              placed:,
              satchel: option.from_result(list.first(satchel)),
            )),
            kind: character_ask.OpeningBag(
              bag:,
              bag_after:,
              yields: list.map(wanted, fn(want) { { want.0 }.value }),
              placed:,
              satchel:,
            ),
          )
        }
      }
  }
}

/// The items with the bag's stack at `bag_after` (the bag gone when that is 0).
fn bag_taken(
  items items: List(HeldItem),
  bag bag: HeldItem,
  bag_after bag_after: Int,
) -> List(HeldItem) {
  case bag_after {
    0 -> inventory.without(items:, guid: bag.item_guid)
    _ ->
      list.map(items, fn(item) {
        case item.item_guid == bag.item_guid {
          True -> store.HeldItem(..item, stack_count: bag_after)
          False -> item
        }
      })
  }
}

/// The store answered the opening or salvage of `bag`. Saved: the bag is gone or lowered, the
/// satchel holds its new count, the stacks that grew hold their new counts and the made stack
/// (with the guid the store gave it) joins the bags; the client is told the removal or the
/// lowered count, then the satchel's count, then the growth, then the added item, each item
/// change with the Salvage reason. A save the store did not make keeps the bag and
/// tells DbFailure. Any other answer ends the connection, the state kept.
pub fn loot_bag_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  bag_after bag_after: Int,
  yields yields: List(Int),
  placed placed: List(store.Placed),
  satchel satchel: List(store.MaterialChange),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.StacksMade(made:) ->
      bag_saved(
        state:,
        rules:,
        now:,
        bag:,
        bag_after:,
        grow: list.flat_map(placed, fn(one) { one.grow }),
        satchel:,
        made:,
      )
    store.ItemsNotSaved ->
      bag_not_saved(
        state:,
        bag:,
        yields:,
        why: "a later login holds the character, or the bags or the satchel are not as held",
      )
    store.SaveRefused(constraint:) ->
      bag_not_saved(
        state:,
        bag:,
        yields:,
        why: "the store refused it by the constraint " <> constraint,
      )
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the opening of the item " <> int.to_string(bag.item_guid),
        answer:,
        held: "the bag or the bags",
        asked: "an opening of a loot bag",
      )
  }
}

/// The opening of `bag` was not saved: the bag is kept, the client is told DbFailure and the log
/// says why.
fn bag_not_saved(
  state state: State,
  bag bag: HeldItem,
  yields yields: List(Int),
  why why: String,
) -> #(State, List(Out)) {
  let #(state, told) =
    character_step.event_outs(
      state:,
      told: Told(..character_step.quiet, frames: [
        inventory.failed(guid: bag.item_guid, code: inventory.db_failure),
      ]),
    )
  #(state, [
    Log(
      level: LogWarning,
      text: "the opening of the item "
        <> int.to_string(bag.item_guid)
        <> " that gives the item "
        <> string.join(list.map(yields, int.to_string), with: " and ")
        <> " was not saved, so the bag is kept: "
        <> why,
    ),
    ..told
  ])
}

/// The saved opening or salvage of `bag`: the items and the satchel change, the client is told
/// in order and the objectives are read over what is held now.
fn bag_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  bag_after bag_after: Int,
  grow grow: List(store.StackGrowth),
  satchel satchel: List(store.MaterialChange),
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let before = state.items
  let items =
    list.append(
      inventory.grown(items: bag_taken(items: before, bag:, bag_after:), grow:),
      made,
    )
  let state =
    State(
      ..state,
      items:,
      materials: supply_satchel.after(held: state.materials, changes: satchel),
    )
  let #(state, copied, _) =
    holding_step.items_copied(state:, items:, before: [])
  let unix_ms = step.unix_milliseconds(now:)
  let reason = item_frame.salvage
  let lowered = bag.stack_count - 1
  let frames =
    list.flatten([
      [
        case lowered {
          0 -> item_frame.item_removed_frame(guid: bag.item_guid, reason:)
          _ ->
            item_frame.count_changed_frame(
              guid: bag.item_guid,
              count: lowered,
              reason:,
            )
        },
      ],
      case lowered > 0 && bag_after != lowered {
        True -> [
          item_frame.count_changed_frame(
            guid: bag.item_guid,
            count: bag_after,
            reason:,
          ),
        ]
        False -> []
      },
      character_frame.supply_satchel_frames(changes: satchel),
      item_frame.grown_then_made_frames(
        tables: rules.tables,
        grow:,
        made:,
        now_unix_ms: unix_ms,
        reason:,
      ),
    ])
  let #(state, told) =
    character_step.event_outs(
      state:,
      told: Told(..character_step.quiet, frames:),
    )
  let #(state, counted) =
    character_step.fired(state:, trigger: character_message.HeldChange)
  #(
    state,
    list.flatten([
      copied,
      told,
      holding_step.items_timer(before:, after: items, now:),
      counted,
    ]),
  )
}
