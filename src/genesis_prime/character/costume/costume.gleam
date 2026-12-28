//// The rule of a player's costumes: the looks an account unlocks from held items, the costumes a
//// character saves from them and the costume it wears.

import genesis_prime/character/item/currency
import genesis_prime/character/item/equip_requirement
import genesis_prime/data/message/costume_save_request.{type CostumeSaveRequest}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type CurrencyChange, type HeldCostume, type HeldItem, type HeldWardrobe,
}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}
import gleam/set.{type Set}

/// What the character process keeps of the player's costumes.
pub type Wardrobe {
  Wardrobe(
    /// The Item2 ids of the looks the account has unlocked.
    looks: Set(Int),
    /// The costumes the character saved, by index.
    costumes: Dict(Int, HeldCostume),
    /// The index of the costume worn.
    worn: Option(Int),
    /// The monotonic time of the last change of the worn index since the play, in milliseconds.
    changed_at_ms: Option(Int),
  )
}

/// One change of the wardrobe the store is asked to keep.
pub type Change {
  /// The look of this held item, which gains the bits `flags_set` and costs `paid`.
  Unlocked(item: HeldItem, flags_set: Int, paid: Option(CurrencyChange))
  Forgot(item2_id: Int)
  Saved(costume: HeldCostume)
  Wore(index: Option(Int))
}

/// Why an ask changes nothing.
pub type Refusal {
  /// An unlock of a place the client's own lookup never finds an item at.
  NotSent
  /// An unlock or a forget, refused with the client's result of 0x0259.
  LookRefused(result: Int, item2_id: Int)
  /// A save, refused with the client's result of 0x0257.
  CostumeRefused(result: Int, index: Int, kind: Int)
  /// A wear the client's own check refuses; it is answered with nothing.
  WearRefused(why: String)
  /// The index is the one worn already.
  WornAlready
}

/// The wardrobe of a player with nothing stored.
pub fn new() -> Wardrobe {
  Wardrobe(
    looks: set.new(),
    costumes: dict.new(),
    worn: None,
    changed_at_ms: None,
  )
}

/// The wardrobe a play loads.
pub fn loaded(held _held: HeldWardrobe) -> Wardrobe {
  new()
}

/// The costume the player wears, `None` for none and for an index with none saved.
pub fn worn_costume(wardrobe _wardrobe: Wardrobe) -> Option(HeldCostume) {
  None
}

pub fn unlock(
  tables _tables: table_store.Tables,
  wardrobe _wardrobe: Wardrobe,
  items _items: List(HeldItem),
  offered _offered: Set(Int),
  currencies _currencies: currency.Currencies,
  level _level: Int,
  extra_looks _extra_looks: Int,
  place _place: ItemPlace,
) -> Result(Change, Refusal) {
  Error(NotSent)
}

pub fn forget(
  wardrobe _wardrobe: Wardrobe,
  item2_id _item2_id: Int,
) -> Result(Change, Refusal) {
  Error(NotSent)
}

pub fn save(
  tables _tables: table_store.Tables,
  wardrobe _wardrobe: Wardrobe,
  wearer _wearer: equip_requirement.Wearer,
  open _open: Int,
  request _request: CostumeSaveRequest,
) -> Result(Change, Refusal) {
  Error(NotSent)
}

/// A wear of the index as the client sends it, at `now_ms`: the wardrobe it leaves, with the time
/// of the change, and the change.
pub fn wear(
  wardrobe _wardrobe: Wardrobe,
  index _index: Int,
  open _open: Int,
  in_combat _in_combat: Bool,
  now_ms _now_ms: Int,
) -> Result(#(Wardrobe, Change), Refusal) {
  Error(WornAlready)
}

/// The wardrobe once the store has kept the change.
pub fn applied(
  wardrobe wardrobe: Wardrobe,
  change _change: Change,
) -> Wardrobe {
  wardrobe
}

/// The frames that answer a change the store has kept.
pub fn answer_frames(change _change: Change) -> List(Frame) {
  []
}

/// The frames that answer a refused ask; none for one the client is told nothing about.
pub fn refusal_frames(refusal _refusal: Refusal) -> List(Frame) {
  []
}

/// The frames a play sends of the player's costumes and looks.
pub fn play_frames(wardrobe _wardrobe: Wardrobe) -> List(Frame) {
  []
}
