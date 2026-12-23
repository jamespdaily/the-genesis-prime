//// The player's moves of crafting material between the bags and the supply satchel (the client's
//// 0x012A and 0x0184): what the rule makes of each message against the held items and the
//// satchel's counts, the store's request for an accepted move, and the items, the counts and the
//// frames the store's answer leaves.
////
//// The client sends no move wait for either message (`opcode.0x12a`, `opcode.0x184`), and tests
//// neither the satchel's room nor the bags' (`0x140419ef0`, `0x14041a050`), so every check here is
//// the server's own. A message the client's own code would not send is refused with the
//// GenericError code 1, Params, a guess: the reader of 0x56A takes the code and an unread word, and
//// the word holds the guid of the item a move in names and 0 for a move out.

import genesis_prime/character/character_frame
import genesis_prime/character/item/inventory.{type Effect, Log, Send}
import genesis_prime/character/item/item_placement
import genesis_prime/character/item/supply_satchel
import genesis_prime/data/gap
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/supply_satchel_move_in.{
  type SupplySatchelMoveIn,
}
import genesis_prime/data/message/supply_satchel_move_out.{
  type SupplySatchelMoveOut,
}
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type HeldMaterial,
  type ItemsAnswer, type MaterialChange, type SessionEpoch, MaterialChange,
  StackGrowth,
}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_refund
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The reason 0x17F, 0x148 and 0x111 carry for the items of a move between the bags and the
/// satchel: a guess, 14 (`Item.CodeEnumItemUpdateReason`), for both directions, because the
/// client's own code names no reason for a move of material.
const move_reason = 14

/// The location of the bags (`opcode.0x182`).
const in_bags = 1

/// A supply satchel message of the client, read.
pub type Asked {
  /// 0x012A.
  MoveInAsked(request: SupplySatchelMoveIn)
  /// 0x0184.
  MoveOutAsked(request: SupplySatchelMoveOut)
}

/// A move the rule accepted and the store is asked for: `guid` is the item the player named, which
/// a refusal's 0x56A names (0 for a move out, which names a material).
pub type Moving {
  Moving(guid: Int, change: Change)
}

/// What an accepted move saves, with the rows as they are held, which fence the store's
/// statements.
pub type Change {
  /// `count` of the stack `item` goes into the satchel: the stack lowers by it, or goes when none
  /// of it is left, and the material's count changes as `material` says.
  In(item: HeldItem, count: Int, material: MaterialChange)
  /// The material leaves the satchel as `material` says, for the stacks of `item2_id` that grow
  /// and the stacks that are made.
  Out(
    material: MaterialChange,
    item2_id: Item2Id,
    grow: List(store.StackGrowth),
    make: List(store.NewStack),
  )
}

/// What the rule makes of a move the client sent.
pub type Taken {
  /// The move breaks a check: the effects answer it and nothing is asked.
  Refused(effects: List(Effect))
  /// The move passes every check: the store is asked for it.
  Asks(moving: Moving)
}

/// What a message of the client is answered with: a refusal, or the ask of the store. The error is
/// the server's own state broken, which ends the connection.
///
/// A move in takes as much of the count as the item holds and the satchel has room for, and the
/// rest stays in the bags; a move in that moves nothing is refused (a guess). A move out is made
/// whole or refused. Where it puts the material is the server's guess (the stock window's own
/// choice is not in the client's data): the stack at the bag slot the place names when that holds
/// the same Item2 and has room, which grows first; then, for the rest, a held stack of the same
/// Item2 that has room grows before a new stack is made, as the server's own placement does
/// (`item_placement.place`, `joins: True`, which a vendor's buy does not do), else the places the
/// server picks; the place 300 and index 0xffffffff (`0x14041a050`) and the place 0, 0
/// (`0x1406d50f0`) name no slot.
pub fn take(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  asked asked: Asked,
) -> Result(Taken, inventory.Refusal) {
  case asked {
    MoveInAsked(request:) -> Ok(take_in(items:, materials:, tables:, request:))
    MoveOutAsked(request:) ->
      take_out(items:, materials:, tables:, now_unix_ms:, request:)
  }
}

/// The 0x56A of Params that names `guid`.
fn params_refusal(guid guid: Int) -> Taken {
  Refused(effects: [
    Send(frame: inventory.failed(guid:, code: inventory.params)),
  ])
}

/// A move in: the item must be held and have a material (`0x140419e70`), and the satchel must
/// take some of the count.
fn take_in(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  tables tables: table_store.Tables,
  request request: SupplySatchelMoveIn,
) -> Taken {
  let moving = {
    use item <- result.try(
      list.find(items, fn(item) { item.item_guid == request.item_guid }),
    )
    use material_id <- result.try(supply_satchel.material_of(
      tables:,
      item2_id: item.item2_id,
    ))
    use <- bool.guard(when: request.count < 1, return: Error(Nil))
    let held = supply_satchel.held_of(held: materials, material_id:)
    let wanted = int.min(request.count, item.stack_count)
    let added =
      supply_satchel.add(
        held:,
        count: wanted,
        limit: supply_satchel.limit(tables:),
      )
    let moved = wanted - added.returned
    use <- bool.guard(when: moved < 1, return: Error(Nil))
    Ok(Moving(
      guid: item.item_guid,
      change: In(
        item:,
        count: moved,
        material: MaterialChange(material_id:, held:, after: added.stored),
      ),
    ))
  }
  case moving {
    Ok(moving) -> Asks(moving:)
    Error(Nil) -> params_refusal(guid: request.item_guid)
  }
}

/// A move out: the material must have a row and an item, the count must be one the satchel holds
/// (`0x140419fb0`), and the bags must have room for all of it.
fn take_out(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  request request: SupplySatchelMoveOut,
) -> Result(Taken, inventory.Refusal) {
  let refused = Ok(params_refusal(guid: 0))
  case supply_satchel.item_of(tables:, material_id: request.material_id) {
    Error(Nil) -> refused
    Ok(item2_id) -> {
      let held =
        supply_satchel.held_of(
          held: materials,
          material_id: request.material_id,
        )
      case supply_satchel.take(held:, count: request.count) {
        Error(Nil) -> refused
        Ok(after) ->
          placed_out(
            items:,
            tables:,
            now_unix_ms:,
            request:,
            item2_id:,
            material: MaterialChange(
              material_id: request.material_id,
              held:,
              after:,
            ),
          )
      }
    }
  }
}

/// The move out of the material `material` as Item2 `item2_id`, once the satchel holds the count:
/// the ask of the store when the bags have room for all of it, else the refusal.
fn placed_out(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  request request: SupplySatchelMoveOut,
  item2_id item2_id: Item2Id,
  material material: MaterialChange,
) -> Result(Taken, inventory.Refusal) {
  use size <- result.try(inventory.size(items:, tables:))
  case
    placed(
      tables:,
      items:,
      size:,
      now_unix_ms:,
      item2_id:,
      count: request.count,
      place: request.place,
    )
  {
    Ok(#(grow, make)) ->
      Ok(
        Asks(moving: Moving(
          guid: 0,
          change: Out(material:, item2_id:, grow:, make:),
        )),
      )
    Error(item_placement.NoRoom) -> Ok(params_refusal(guid: 0))
    Error(item_placement.Unread(..)) -> Error(inventory.NoItemRow(item2_id:))
  }
}

/// The stacks that grow and the stacks that are made for `count` of the Item2: the stack at the
/// slot `place` names first, then the places the server picks for the rest.
fn placed(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  size size: Int,
  now_unix_ms now_unix_ms: Int,
  item2_id item2_id: Item2Id,
  count count: Int,
  place place: ItemPlace,
) -> Result(
  #(List(store.StackGrowth), List(store.NewStack)),
  item_placement.Failure,
) {
  use onto <- result.try(onto_named(
    tables:,
    items:,
    size:,
    now_unix_ms:,
    item2_id:,
    count:,
    place:,
  ))
  let #(first, left) = case onto {
    Some(growth) -> #(
      [growth],
      count - { growth.new_count - growth.held_count },
    )
    None -> #([], count)
  }
  use <- bool.guard(when: left == 0, return: Ok(#(first, [])))
  use #(placed, _) <- result.map(item_placement.place(
    tables:,
    items: inventory.grown(items:, grow: first),
    size:,
    item2_id:,
    amount: left,
    item_flags: 0,
    unix_ms: now_unix_ms,
  ))
  #(list.append(first, placed.grow), placed.make)
}

/// The growth of the stack at the bag slot `place` names, when it holds the same Item2, has room
/// and may be joined (`item_refund.joinable`, as the server's own placement asks), by as much of
/// `count` as it takes.
fn onto_named(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  size size: Int,
  now_unix_ms now_unix_ms: Int,
  item2_id item2_id: Item2Id,
  count count: Int,
  place place: ItemPlace,
) -> Result(Option(store.StackGrowth), item_placement.Failure) {
  use <- bool.guard(when: place.location != in_bags, return: Ok(None))
  let target =
    list.find(items, fn(item) {
      item.location == in_bags
      && item.bag_index == place.bag_index
      && item.bag_index < size
      && item.item2_id == item2_id
    })
  case target {
    Error(Nil) -> Ok(None)
    Ok(target) -> {
      use limit <- result.map(item_placement.stack_limit(tables:, item2_id:))
      let room = limit - target.stack_count
      case
        room > 0
        && item_refund.joinable(
          first: target.words,
          second: store.plain_words,
          now_unix_ms:,
        )
      {
        False -> None
        True ->
          Some(StackGrowth(
            item_guid: target.item_guid,
            held_count: target.stack_count,
            new_count: target.stack_count + int.min(count, room),
          ))
      }
    }
  }
}

/// The store's request for an accepted move, fenced by the login's epoch.
pub fn request(
  moving moving: Moving,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.Items(case moving.change {
    In(item:, count:, material:) ->
      store.MoveToSatchel(
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        count:,
        material:,
      )
    Out(material:, item2_id:, grow:, make:) ->
      store.MoveFromSatchel(
        account_id:,
        character_id:,
        session_epoch:,
        material:,
        item2_id:,
        grow:,
        make:,
      )
  })
}

/// The items, the satchel's counts and the effects the store's answer leaves: a move in is
/// answered ItemsSaved and a move out Bought, whose made stacks are the items made; a move the
/// store did not save changes nothing, is logged and is answered with the 0x56A of DbFailure.
pub fn answered(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  moving moving: Moving,
  answer answer: ItemsAnswer,
  now_unix_ms now_unix_ms: Int,
) -> #(List(HeldItem), List(HeldMaterial), List(Effect)) {
  case answer {
    store.ItemsSaved ->
      case moving.change {
        In(item:, count:, material:) ->
          moved_in(items:, materials:, item:, count:, material:)
        Out(..) -> panic as "the store answers a move out with Bought"
      }
    store.Bought(made:, ..) ->
      case moving.change {
        Out(material:, grow:, ..) ->
          moved_out(
            tables:,
            items:,
            materials:,
            material:,
            grow:,
            made:,
            now_unix_ms:,
          )
        In(..) -> panic as "the store answers a move in with ItemsSaved"
      }
    store.ItemsNotSaved -> #(items, materials, [
      Log(
        level: LogWarning,
        text: not_done(change: moving.change)
          <> ": a later login holds the character, or the items or the satchel are not as the connection holds them",
      ),
      refusal(moving:),
    ])
    store.SaveRefused(constraint:) -> #(items, materials, [
      Log(
        level: LogError,
        text: not_done(change: moving.change)
          <> ": the store refused the change by the constraint "
          <> constraint,
      ),
      refusal(moving:),
    ])
    store.ItemMade(..)
    | store.StacksMade(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.CurrencySet(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      panic as "the store answers a move of material with ItemsSaved, Bought, ItemsNotSaved or SaveRefused"
  }
}

/// The stack lowered, or gone when none of it is left, then the satchel's new count.
fn moved_in(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  item item: HeldItem,
  count count: Int,
  material material: MaterialChange,
) -> #(List(HeldItem), List(HeldMaterial), List(Effect)) {
  let left = item.stack_count - count
  let #(held, frame) = case left {
    0 -> #(
      inventory.without(items:, guid: item.item_guid),
      item_frame.item_removed_frame(guid: item.item_guid, reason: move_reason),
    )
    _ -> #(
      inventory.restacked(items:, guid: item.item_guid, count: left),
      item_frame.count_changed_frame(
        guid: item.item_guid,
        count: left,
        reason: move_reason,
      ),
    )
  }
  #(held, supply_satchel.after(held: materials, changes: [material]), [
    Send(frame:),
    ..satchel_effects(material:)
  ])
}

/// The stacks that grew and the stacks that were made, then the satchel's new count.
fn moved_out(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  material material: MaterialChange,
  grow grow: List(store.StackGrowth),
  made made: List(HeldItem),
  now_unix_ms now_unix_ms: Int,
) -> #(List(HeldItem), List(HeldMaterial), List(Effect)) {
  #(
    list.append(inventory.grown(items:, grow:), made),
    supply_satchel.after(held: materials, changes: [material]),
    list.flatten([
      list.map(grow, fn(growth) {
        Send(item_frame.count_changed_frame(
          guid: growth.item_guid,
          count: growth.new_count,
          reason: move_reason,
        ))
      }),
      list.map(made, fn(item) {
        Send(item_frame.held_item_frame(
          tables:,
          item:,
          now_unix_ms:,
          reason: move_reason,
        ))
      }),
      satchel_effects(material:),
    ]),
  )
}

/// The 0x0199 of the material's new count.
fn satchel_effects(material material: MaterialChange) -> List(Effect) {
  list.map(character_frame.supply_satchel_frames(changes: [material]), Send)
}

/// The 0x56A of DbFailure that names the item the player named.
fn refusal(moving moving: Moving) -> Effect {
  Send(frame: inventory.failed(guid: moving.guid, code: inventory.db_failure))
}

/// What a move that was not saved did not do, for the log.
pub fn not_done(change change: Change) -> String {
  case change {
    In(..) -> "the material was not moved into the satchel"
    Out(..) -> "the material was not moved out of the satchel"
  }
}

/// What the two moves leave undone or guess, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Supply satchel moves",
      missing: "the two moves, 0x12A in and 0x184 out, are handled; a drag of a satchel item to a slot whose id is 256 or more reaches the server as the id less 256, and what sets that id was not read, so such a drop names another material or none",
    ),
    gap.Entry(
      area: "Supply satchel moves",
      missing: "a move in takes as much as the satchel holds and the rest stays in the bags, a move in that moves nothing is refused with code 1 (Params), and a move out onto a bag slot of the same Item2 stacks there, else grows a held stack of the same item that has room first and makes new stacks for the rest (the server's own placement, which a vendor's buy does not use), the place 0, 0 and the place 300 meaning the server picks: all three are the server's guesses, since the client sends no refusal and reads none of them and the stock window's own placement is not in the client's data",
    ),
    gap.Entry(
      area: "Supply satchel moves",
      missing: "a move out that fits the bags only in part is refused whole with code 1 (Params) and nothing moves, while a move in takes what fits; the stock satchel window sends the satchel's whole count on a double-click (`SupplySatchel.lua:363`), so a player with room for part of it gets nothing moved: this is the server's guess",
    ),
    gap.Entry(
      area: "Supply satchel moves",
      missing: "the item-update reason 14 that the moved items carry in both directions is a guess: the client's own code names no reason for a move of material",
    ),
  ]
}
