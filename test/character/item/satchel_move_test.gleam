//// The player's moves of crafting material between the bags and the supply satchel
//// (`genesis_prime/character/item/satchel_move`): the client's 0x012A and 0x0184, taken against
//// the held items and the satchel's counts, and the store's answer to the move it asked for.
//// Expected values come from these places.
//// - `opcode.0x12a` and `opcode.0x184`, with the senders `0x140419ef0` and `0x14041a050`: a move
////   in names an item and a count, a move out a material, a count and a place; the client sends
////   a move out only of a count the satchel holds (`0x140419fb0`) and a move in only of an item
////   with a material (`0x140419e70`).
//// - `0x1406d50f0`: the place of a move out is the place of the item the player dropped the
////   material on when it has the same Item2, and location 0, index 0 otherwise; the Lua send
////   uses 300 and 0xffffffff for no place (`0x14041a050`).
//// - `supply_satchel.add` and `supply_satchel.take`: the satchel's cap and the refusal of a take
////   of 0 or of more than is held; the Item2 rows give the material of an item
////   (`0x1404422f0`) and the stack limit of an item.
//// - A refusal is the 0x56A with code 1, Params (`opcode.0x56a`, client-facts
////   "GenericError.codes"): the server's choice for the moves the client never sends, marked a
////   guess in the code. The reader of 0x56A takes no guid, so the guid is the server's choice: the
////   item named by a move in, 0 for a move out.
//// - The three decisions of the issue, each a marked guess: a move in takes what the satchel
////   holds and leaves the rest in the bags; a move out onto a bag slot of the same Item2 stacks
////   there; a move out to 300 or to location 0, index 0 is placed where the server picks.
//// - The reason 14 of the item frames is the move's own, a marked guess
////   (`Item.CodeEnumItemUpdateReason`).
//// The material of Item2 14781 is TradeskillMaterial 11, stack 250 and a satchel limit of 250;
//// material 252 is the item 74275, which stacks to 200. Item2 1039 stacks to 20 and is no
//// material.

import genesis_prime/character/character_frame
import genesis_prime/character/item/inventory.{type Effect, Send}
import genesis_prime/character/item/satchel_move.{
  type Asked, type Moving, Asks, In, MoveInAsked, MoveOutAsked, Out, Refused,
}
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/supply_satchel_move_in.{SupplySatchelMoveIn}
import genesis_prime/data/message/supply_satchel_move_out.{SupplySatchelMoveOut}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldMaterial, HeldMaterial, MaterialChange, StackGrowth,
}
import genesis_prime/shared/item/item_frame
import gleam/list
import support/character_support
import support/character_tables
import support/vendor_support
import tools/owned_test

/// The item of material 11.
const omni_plasm = 14_781

/// The item of material 252, which stacks to 200.
const slim_stack = 74_275

/// A stackable item with no material.
const not_a_material = 1039

/// The reason of the item frames of a move: a marked guess.
const move_reason = 14

/// A move in of `count` of the item `guid`.
fn moving_in(guid guid: Int, count count: Int) -> Asked {
  MoveInAsked(request: SupplySatchelMoveIn(item_guid: guid, count:))
}

/// A move out of `count` of the material to `place`.
fn moving_out(
  material_id material_id: Int,
  count count: Int,
  location location: Int,
  index index: Int,
) -> Asked {
  MoveOutAsked(request: SupplySatchelMoveOut(
    material_id:,
    count:,
    place: ItemPlace(location:, bag_index: index),
  ))
}

/// The rule's decision on a move.
fn taking(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  asked asked: Asked,
) -> satchel_move.Taken {
  let assert Ok(taken) =
    satchel_move.take(
      items:,
      materials:,
      tables: character_tables.shared(),
      now_unix_ms: 0,
      asked:,
    )
    as "the held items all have rows, so the move is decided"
  taken
}

/// The move the rule asks the store for.
fn accepted(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  asked asked: Asked,
) -> Moving {
  let assert Asks(moving:) = taking(items:, materials:, asked:)
    as "the move passes every check, so the store is asked"
  moving
}

/// The effects of a move the rule refuses.
fn refused(
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  asked asked: Asked,
) -> List(Effect) {
  let assert Refused(effects:) = taking(items:, materials:, asked:)
    as "the move breaks a check, so nothing is asked"
  effects
}

/// The 0x56A of code 1 that names `guid`.
fn params_refusal(guid guid: Int) -> Effect {
  let assert Ok(body) =
    item_action_failed.encode(ItemActionFailed(unread_1: guid, code: 1))
  Send(frame: Frame(message_id: item_action_failed.message_id, body:))
}

fn answered(
  moving moving: Moving,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  answer answer: store.ItemsAnswer,
) -> #(List(HeldItem), List(HeldMaterial), List(Effect)) {
  satchel_move.answered(
    tables: character_tables.shared(),
    items:,
    materials:,
    moving:,
    answer:,
    now_unix_ms: 0,
  )
}

fn sends(frames: List(Frame)) -> List(Effect) {
  list.map(frames, Send)
}

fn satchel_frame(material_id: Int, count: Int) -> Frame {
  character_frame.supply_satchel_update_frame(material_id:, stack_count: count)
}

/// A made stack of Item2 `item2_id` at the bag slot `index`, its guid from the store.
fn made(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
  count count: Int,
) -> HeldItem {
  vendor_support.in_bag(guid:, item2_id:, index:, count:)
}

pub fn a_move_in_of_a_material_stack_lowers_the_stack_or_deletes_the_item_and_adds_the_count_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 1, item2_id: omni_plasm, index: 0, count: 100),
    vendor_support.in_bag(guid: 2, item2_id: omni_plasm, index: 1, count: 30),
  ]
  let materials = [HeldMaterial(material_id: 11, count: 20)]
  // Part of the stack: the item stays with the lower count.
  let part = accepted(items:, materials:, asked: moving_in(guid: 1, count: 40))
  assert part.guid == 1
  assert part.change
    == In(
      item: vendor_support.in_bag(
        guid: 1,
        item2_id: omni_plasm,
        index: 0,
        count: 100,
      ),
      count: 40,
      material: MaterialChange(material_id: 11, held: 20, after: 60),
    )
  assert satchel_move.request(
      moving: part,
      account_id: store.AccountId(1),
      character_id: store.character_id(1),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(store.MoveToSatchel(
      account_id: store.AccountId(1),
      character_id: store.character_id(1),
      session_epoch: character_support.epoch(1),
      item: vendor_support.in_bag(
        guid: 1,
        item2_id: omni_plasm,
        index: 0,
        count: 100,
      ),
      count: 40,
      material: MaterialChange(material_id: 11, held: 20, after: 60),
    ))
    as "the store is asked for the item as held, the count and the material's counts"
  assert answered(moving: part, items:, materials:, answer: store.ItemsSaved)
    == #(
      [
        vendor_support.in_bag(
          guid: 1,
          item2_id: omni_plasm,
          index: 0,
          count: 60,
        ),
        vendor_support.in_bag(
          guid: 2,
          item2_id: omni_plasm,
          index: 1,
          count: 30,
        ),
      ],
      [HeldMaterial(material_id: 11, count: 60)],
      sends([
        item_frame.count_changed_frame(guid: 1, count: 60, reason: move_reason),
        satchel_frame(11, 60),
      ]),
    )
    as "the stack's new count, then the satchel's new count"
  // The whole stack: the item goes.
  let whole = accepted(items:, materials:, asked: moving_in(guid: 2, count: 30))
  assert answered(moving: whole, items:, materials:, answer: store.ItemsSaved)
    == #(
      [
        vendor_support.in_bag(
          guid: 1,
          item2_id: omni_plasm,
          index: 0,
          count: 100,
        ),
      ],
      [HeldMaterial(material_id: 11, count: 50)],
      sends([
        item_frame.item_removed_frame(guid: 2, reason: move_reason),
        satchel_frame(11, 50),
      ]),
    )
    as "a stack moved whole is removed from the bags"
  // A material with no row holds none.
  let first =
    accepted(items:, materials: [], asked: moving_in(guid: 2, count: 5))
  assert first.change
    == In(
      item: vendor_support.in_bag(
        guid: 2,
        item2_id: omni_plasm,
        index: 1,
        count: 30,
      ),
      count: 5,
      material: MaterialChange(material_id: 11, held: 0, after: 5),
    )
  Nil
}

pub fn a_move_in_of_a_non_material_is_refused_with_params_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 1, item2_id: not_a_material, index: 0, count: 5),
  ]
  assert refused(items:, materials: [], asked: moving_in(guid: 1, count: 5))
    == [params_refusal(guid: 1)]
    as "0x140419e70: the satchel takes only an item with a material"
}

pub fn a_move_in_of_an_item_not_held_or_a_count_of_zero_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 1, item2_id: omni_plasm, index: 0, count: 10),
  ]
  assert refused(items:, materials: [], asked: moving_in(guid: 99, count: 1))
    == [params_refusal(guid: 99)]
    as "an item the character does not hold"
  assert refused(items:, materials: [], asked: moving_in(guid: 1, count: 0))
    == [params_refusal(guid: 1)]
    as "a count of 0 moves nothing"
}

pub fn a_move_in_takes_at_most_what_fits_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 1, item2_id: omni_plasm, index: 0, count: 30),
  ]
  // Room for 10 of the 30 asked: 10 move and 20 stay.
  let partly =
    accepted(
      items:,
      materials: [HeldMaterial(material_id: 11, count: 240)],
      asked: moving_in(guid: 1, count: 30),
    )
  assert partly.change
    == In(
      item: vendor_support.in_bag(
        guid: 1,
        item2_id: omni_plasm,
        index: 0,
        count: 30,
      ),
      count: 10,
      material: MaterialChange(material_id: 11, held: 240, after: 250),
    )
  assert answered(
      moving: partly,
      items:,
      materials: [HeldMaterial(material_id: 11, count: 240)],
      answer: store.ItemsSaved,
    )
    == #(
      [
        vendor_support.in_bag(
          guid: 1,
          item2_id: omni_plasm,
          index: 0,
          count: 20,
        ),
      ],
      [HeldMaterial(material_id: 11, count: 250)],
      sends([
        item_frame.count_changed_frame(guid: 1, count: 20, reason: move_reason),
        satchel_frame(11, 250),
      ]),
    )
  // A full satchel takes nothing: the move is refused.
  assert refused(
      items:,
      materials: [HeldMaterial(material_id: 11, count: 250)],
      asked: moving_in(guid: 1, count: 30),
    )
    == [params_refusal(guid: 1)]
  // A count above the stack, above 65535, never moves more than the stack holds.
  let big =
    accepted(items:, materials: [], asked: moving_in(guid: 1, count: 70_000))
  assert big.change
    == In(
      item: vendor_support.in_bag(
        guid: 1,
        item2_id: omni_plasm,
        index: 0,
        count: 30,
      ),
      count: 30,
      material: MaterialChange(material_id: 11, held: 0, after: 30),
    )
}

pub fn a_move_out_of_more_than_held_or_zero_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let materials = [HeldMaterial(material_id: 11, count: 20)]
  assert refused(
      items: [],
      materials:,
      asked: moving_out(material_id: 11, count: 21, location: 300, index: 0),
    )
    == [params_refusal(guid: 0)]
    as "0x140419fb0: more than the satchel holds"
  assert refused(
      items: [],
      materials:,
      asked: moving_out(material_id: 11, count: 0, location: 300, index: 0),
    )
    == [params_refusal(guid: 0)]
    as "a count of 0"
  assert refused(
      items: [],
      materials: [],
      asked: moving_out(material_id: 11, count: 1, location: 300, index: 0),
    )
    == [params_refusal(guid: 0)]
    as "a material with no row holds none"
}

pub fn a_move_out_of_an_id_without_a_material_row_or_from_512_up_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The satchel is planted with counts for the ids so that the id, not the count, refuses.
  let materials = [
    HeldMaterial(material_id: 189, count: 5),
    HeldMaterial(material_id: 600, count: 5),
    HeldMaterial(material_id: 16_383, count: 5),
  ]
  list.each([189, 600, 16_383], fn(material_id) {
    assert refused(
        items: [],
        materials:,
        asked: moving_out(material_id:, count: 1, location: 300, index: 0),
      )
      == [params_refusal(guid: 0)]
      as "an id with no TradeskillMaterial row, or from 512 up, has no item to make"
  })
}

pub fn a_move_out_to_location_300_grows_a_held_stack_of_the_same_item_before_making_one_test() -> Nil {
  use <- owned_test.run(10_000)
  // Index 0 holds another item, so the new stack is made at the lowest empty slot, 1.
  let items = [
    vendor_support.in_bag(guid: 1, item2_id: not_a_material, index: 0, count: 5),
  ]
  let materials = [HeldMaterial(material_id: 11, count: 100)]
  let moving =
    accepted(
      items:,
      materials:,
      asked: moving_out(
        material_id: 11,
        count: 30,
        location: 300,
        index: 0xffffffff,
      ),
    )
  assert moving.guid == 0
  assert moving.change
    == Out(
      material: MaterialChange(material_id: 11, held: 100, after: 70),
      item2_id: Item2Id(omni_plasm),
      grow: [],
      make: [character_support.plain_stack(index: 1, count: 30)],
    )
  assert satchel_move.request(
      moving:,
      account_id: store.AccountId(1),
      character_id: store.character_id(1),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(
      store.MoveFromSatchel(
        account_id: store.AccountId(1),
        character_id: store.character_id(1),
        session_epoch: character_support.epoch(1),
        material: MaterialChange(material_id: 11, held: 100, after: 70),
        item2_id: Item2Id(omni_plasm),
        grow: [],
        make: [character_support.plain_stack(index: 1, count: 30)],
      ),
    )
  let stack = made(guid: 7, item2_id: omni_plasm, index: 1, count: 30)
  assert answered(
      moving:,
      items:,
      materials:,
      answer: store.Bought(amount: 70, made: [stack]),
    )
    == #(
      [
        vendor_support.in_bag(
          guid: 1,
          item2_id: not_a_material,
          index: 0,
          count: 5,
        ),
        stack,
      ],
      [HeldMaterial(material_id: 11, count: 70)],
      sends([
        item_frame.held_item_frame(
          tables: character_tables.shared(),
          item: stack,
          now_unix_ms: 0,
          reason: move_reason,
        ),
        satchel_frame(11, 70),
      ]),
    )
    as "the made stack's item, then the satchel's new count"
  // A held stack of the same Item2 with room, at index 2 while index 1 is empty: the server's own
  // placement (`joins: True`) grows it, where a vendor's buy would make a new stack at index 1.
  let held_same = [
    vendor_support.in_bag(guid: 1, item2_id: not_a_material, index: 0, count: 5),
    vendor_support.in_bag(guid: 2, item2_id: omni_plasm, index: 2, count: 60),
  ]
  let joined =
    accepted(
      items: held_same,
      materials:,
      asked: moving_out(
        material_id: 11,
        count: 30,
        location: 300,
        index: 0xffffffff,
      ),
    )
  assert joined.change
    == Out(
      material: MaterialChange(material_id: 11, held: 100, after: 70),
      item2_id: Item2Id(omni_plasm),
      grow: [StackGrowth(item_guid: 2, held_count: 60, new_count: 90)],
      make: [],
    )
    as "the held stack of the same item grows"
}

pub fn a_move_out_onto_a_bag_stack_of_the_same_item_stacks_there_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 4, item2_id: not_a_material, index: 0, count: 5),
    vendor_support.in_bag(guid: 5, item2_id: omni_plasm, index: 3, count: 100),
    vendor_support.in_bag(guid: 6, item2_id: omni_plasm, index: 4, count: 240),
  ]
  let materials = [HeldMaterial(material_id: 11, count: 100)]
  // The place names the stack of guid 5, which has room, though the stack at index 4 holds the
  // same item: the move stacks onto the named place.
  let onto =
    accepted(
      items:,
      materials:,
      asked: moving_out(material_id: 11, count: 30, location: 1, index: 3),
    )
  assert onto.change
    == Out(
      material: MaterialChange(material_id: 11, held: 100, after: 70),
      item2_id: Item2Id(omni_plasm),
      grow: [StackGrowth(item_guid: 5, held_count: 100, new_count: 130)],
      make: [],
    )
  assert answered(
      moving: onto,
      items:,
      materials:,
      answer: store.Bought(amount: 70, made: []),
    )
    == #(
      [
        vendor_support.in_bag(
          guid: 4,
          item2_id: not_a_material,
          index: 0,
          count: 5,
        ),
        vendor_support.in_bag(
          guid: 5,
          item2_id: omni_plasm,
          index: 3,
          count: 130,
        ),
        vendor_support.in_bag(
          guid: 6,
          item2_id: omni_plasm,
          index: 4,
          count: 240,
        ),
      ],
      [HeldMaterial(material_id: 11, count: 70)],
      sends([
        item_frame.count_changed_frame(guid: 5, count: 130, reason: move_reason),
        satchel_frame(11, 70),
      ]),
    )
  // A target with room for part: it fills to the limit and the rest is placed where the server
  // picks.
  let partly =
    accepted(
      items: [
        vendor_support.in_bag(
          guid: 6,
          item2_id: omni_plasm,
          index: 4,
          count: 240,
        ),
      ],
      materials:,
      asked: moving_out(material_id: 11, count: 30, location: 1, index: 4),
    )
  assert partly.change
    == Out(
      material: MaterialChange(material_id: 11, held: 100, after: 70),
      item2_id: Item2Id(omni_plasm),
      grow: [StackGrowth(item_guid: 6, held_count: 240, new_count: 250)],
      make: [character_support.plain_stack(index: 0, count: 20)],
    )
}

pub fn a_move_out_to_location_zero_places_like_300_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 1, item2_id: not_a_material, index: 0, count: 5),
  ]
  let materials = [HeldMaterial(material_id: 11, count: 100)]
  let at_300 =
    taking(
      items:,
      materials:,
      asked: moving_out(
        material_id: 11,
        count: 30,
        location: 300,
        index: 0xffffffff,
      ),
    )
  assert at_300
    == taking(
      items:,
      materials:,
      asked: moving_out(material_id: 11, count: 30, location: 0, index: 0),
    )
    as "decision 3: location 0, index 0 is the client's default for no place"
  let assert Asks(..) = at_300
  Nil
}

pub fn a_move_out_splits_by_the_item_stack_limit_and_refuses_when_the_bags_are_full_test() -> Nil {
  use <- owned_test.run(10_000)
  // One stack: 250 of Item2 14781, which stacks to 250.
  let one =
    accepted(
      items: [],
      materials: [HeldMaterial(material_id: 11, count: 250)],
      asked: moving_out(
        material_id: 11,
        count: 250,
        location: 300,
        index: 0xffffffff,
      ),
    )
  assert one.change
    == Out(
      material: MaterialChange(material_id: 11, held: 250, after: 0),
      item2_id: Item2Id(omni_plasm),
      grow: [],
      make: [character_support.plain_stack(index: 0, count: 250)],
    )
  // Two stacks: material 252 is an item that stacks to 200, so 250 make 200 and 50.
  let two =
    accepted(
      items: [],
      materials: [HeldMaterial(material_id: 252, count: 250)],
      asked: moving_out(
        material_id: 252,
        count: 250,
        location: 300,
        index: 0xffffffff,
      ),
    )
  assert two.change
    == Out(
      material: MaterialChange(material_id: 252, held: 250, after: 0),
      item2_id: Item2Id(slim_stack),
      grow: [],
      make: [
        character_support.plain_stack(index: 0, count: 200),
        character_support.plain_stack(index: 1, count: 50),
      ],
    )
  // No room: the bags hold 16 stacks of another item, and the satchel keeps its count.
  assert refused(
      items: vendor_support.full_bag(not_a_material),
      materials: [HeldMaterial(material_id: 11, count: 250)],
      asked: moving_out(
        material_id: 11,
        count: 250,
        location: 300,
        index: 0xffffffff,
      ),
    )
    == [params_refusal(guid: 0)]
  // Room for one of two stacks is no room: nothing moves.
  let items =
    list.filter(vendor_support.full_bag(not_a_material), fn(item) {
      item.bag_index != 0
    })
  assert refused(
      items:,
      materials: [HeldMaterial(material_id: 252, count: 250)],
      asked: moving_out(
        material_id: 252,
        count: 250,
        location: 300,
        index: 0xffffffff,
      ),
    )
    == [params_refusal(guid: 0)]
}
