//// The player's moves of crafting material between the bags and the supply satchel (the client's
//// 0x012A and 0x0184), not built yet: no move is accepted.

import genesis_prime/character/item/inventory.{type Effect}
import genesis_prime/data/message/supply_satchel_move_in.{
  type SupplySatchelMoveIn,
}
import genesis_prime/data/message/supply_satchel_move_out.{
  type SupplySatchelMoveOut,
}
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type HeldMaterial,
  type ItemsAnswer, type MaterialChange, type SessionEpoch,
}

/// A supply satchel message of the client, read.
pub type Asked {
  /// 0x012A.
  MoveInAsked(request: SupplySatchelMoveIn)
  /// 0x0184.
  MoveOutAsked(request: SupplySatchelMoveOut)
}

/// A move the rule accepted and the store is asked for.
pub type Moving {
  Moving(guid: Int, change: Change)
}

/// What an accepted move saves.
pub type Change {
  /// `count` of the stack `item` goes into the satchel.
  In(item: HeldItem, count: Int, material: MaterialChange)
  /// The material leaves the satchel for the stacks that grow and the stacks that are made.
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

/// What the client's message is answered with: a refusal or the store's ask.
pub fn take(
  items _items: List(HeldItem),
  materials _materials: List(HeldMaterial),
  tables _tables: table_store.Tables,
  now_unix_ms _now_unix_ms: Int,
  asked _asked: Asked,
) -> Result(Taken, inventory.Refusal) {
  Ok(Refused(effects: []))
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

/// The items, the satchel's counts and the effects the store's answer leaves.
pub fn answered(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  moving _moving: Moving,
  answer _answer: ItemsAnswer,
  now_unix_ms _now_unix_ms: Int,
) -> #(List(HeldItem), List(HeldMaterial), List(Effect)) {
  #(items, materials, [])
}
