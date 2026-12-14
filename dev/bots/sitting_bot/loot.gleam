//// What a sitting bot sends to take the loot it kills (`--hunt` with `--loot`): after the
//// first kill it takes one drop with a click's take (0x014F), after the second it vacuums
//// the rest (0x01AD).
////
//// ```
//// the hunt's kills, 0x07F2, 0x0262 of type 18, ─▶ took ─▶ step ─▶ [WalkTo, Take]   after kill 1
//// 0x0355, 0x08A1, 0x08A5, the bot's place                        [Vacuum]          after kill 2
//// ```

import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// A place as the client sends and the server tells it: x, y, z.
pub type Place =
  #(Float, Float, Float)

/// One drop of a loot notice (0x07F2), the fields the rule judges.
pub type Item {
  Item(
    loot_id: Int,
    loot_type: Int,
    item_id: Int,
    can_loot: Int,
    explosion: Int,
  )
}

/// What the server told the rule, and what the hunt did.
pub type Heard {
  /// The hunt killed this unit.
  Killed(unit_id: Int)
  /// 0x07F2: the loot of a corpse; `explosion` is the message's own bit.
  Notified(
    owner_unit_id: Int,
    parent_unit_id: Int,
    explosion: Int,
    items: List(Item),
  )
  /// 0x0262 of type 18: a pickup unit, whose unit id is its loot id.
  PickupShown(loot_id: Int, item_id: Int, place: Place)
  /// 0x0355: a pickup unit is gone.
  PickupGone(loot_id: Int)
  /// 0x08A1: the corpse's loot is gone.
  Removed(owner_unit_id: Int)
  /// 0x08A5: a drop was taken.
  Taken(owner_unit_id: Int, looter_unit_id: Int, loot_id: Int, item_id: Int)
  /// 0x0111: an item was added to the bag for this reason.
  ItemAdded(item_id: Int, item_guid: Int, reason: Int)
  /// 0x017F: the stack of the held item with this guid changed its count for this reason, as
  /// a drop of an item already held does instead of a 0x0111.
  ItemCounted(item_guid: Int, reason: Int)
  /// The bot stands here.
  Placed(place: Place)
  /// The bot's own unit died.
  OwnDied
}

/// What the rule has the bot send.
pub type Send {
  /// 0x0637 to this place, the pickup's.
  WalkTo(place: Place)
  /// 0x014F with the one-item bit clear.
  Take(owner_unit_id: Int, loot_id: Int)
  /// 0x01AD, which takes the drops of these loot ids, in this order.
  Vacuum(loot_ids: List(Int))
}

/// The range of a click's take, in world units: IsUnitLootableInRange (0x1403a6440) refuses a
/// pickup unit further than 5.0 from the player (opcode.0x14f). The bot measures from its own
/// place to the pickup's drawn place in three dimensions, which is stricter than the server's
/// distance on the ground.
pub const take_range = 5.0

/// The range of a vacuum for loot that is not cash, in world units: CanTakeLoot (0x1403a64f0)
/// allows it up to the distance GameFormula 326 gives (its first float, 30.0).
pub const vacuum_range = 30.0

/// The loot type of cash, which a vacuum takes from any range (0x1403a64f0).
pub const cash_loot_type = 2

/// How long the rule waits after the first kill for the take's answer, in milliseconds: a
/// marked guess of this project, since the client sets no such wait; the server's own drop
/// lasts 60 s.
pub const window_ms = 10_000

/// One drop the rule holds: its corpse and its item, and whether a vacuum or a take may name
/// it (can-loot set, no explosion bit on the item or on the notice, 0x1403a64f0).
type Drop {
  Drop(owner_unit_id: Int, item: Item, lootable: Bool)
}

/// How far the first kill's take has come.
type Taking {
  /// Not sent.
  NotTaken
  /// Sent, and not answered by the bot's own 0x08A5.
  TakeSent
  /// Answered, or not to be sent: no drop to take or the bot cannot stand within range.
  TakeOver
}

/// What the rule has decided and been told.
pub opaque type Loot {
  Loot(
    own_unit_id: Int,
    place: Option(Place),
    dead: Bool,
    /// The units the hunt killed, in order, and the time of the first.
    kills: List(Int),
    first_kill_ms: Int,
    /// The corpses whose notice (0x07F2) was read.
    noticed: Set(Int),
    drops: Dict(Int, Drop),
    pickups: Dict(Int, Place),
    taking: Taking,
    /// A walk onto the pickup was sent and the bot has not yet said where it stands.
    walking: Bool,
    walked: Bool,
    /// How many of the kills after the first have had their vacuum looked at.
    vacuums: Int,
  )
}

/// The rule of the bot with this own unit id.
pub fn new(own_unit_id own_unit_id: Int) -> Loot {
  Loot(
    own_unit_id:,
    place: None,
    dead: False,
    kills: [],
    first_kill_ms: 0,
    noticed: set.new(),
    drops: dict.new(),
    pickups: dict.new(),
    taking: NotTaken,
    walking: False,
    walked: False,
    vacuums: 0,
  )
}

/// The rule after it was told something at `at_ms` since the sitting began.
pub fn took(loot loot: Loot, heard heard: Heard, at_ms at_ms: Int) -> Loot {
  case heard {
    Killed(unit_id:) ->
      case list.contains(loot.kills, unit_id) {
        True -> loot
        False ->
          Loot(
            ..loot,
            kills: list.append(loot.kills, [unit_id]),
            first_kill_ms: case loot.kills {
              [] -> at_ms
              _ -> loot.first_kill_ms
            },
          )
      }
    Notified(owner_unit_id:, explosion:, items:, ..) ->
      Loot(
        ..loot,
        noticed: set.insert(loot.noticed, owner_unit_id),
        drops: list.fold(items, loot.drops, fn(drops, item) {
          dict.insert(
            drops,
            item.loot_id,
            Drop(
              owner_unit_id:,
              item:,
              lootable: item.can_loot != 0
                && item.explosion == 0
                && explosion == 0,
            ),
          )
        }),
      )
    PickupShown(loot_id:, place:, ..) ->
      Loot(..loot, pickups: dict.insert(loot.pickups, loot_id, place))
    PickupGone(loot_id:) -> forgotten(loot, loot_id)
    Removed(owner_unit_id:) ->
      Loot(
        ..loot,
        drops: dict.filter(loot.drops, fn(_, drop) {
          drop.owner_unit_id != owner_unit_id
        }),
      )
    Taken(looter_unit_id:, loot_id:, ..) -> {
      let loot = forgotten(loot, loot_id)
      case looter_unit_id == loot.own_unit_id {
        True -> Loot(..loot, taking: TakeOver)
        False -> loot
      }
    }
    ItemAdded(..) | ItemCounted(..) -> loot
    Placed(place:) ->
      Loot(
        ..loot,
        place: Some(place),
        walking: False,
        walked: loot.walked || loot.walking,
      )
    OwnDied -> Loot(..loot, dead: True)
  }
}

/// The rule without a drop and its pickup unit.
fn forgotten(loot: Loot, loot_id: Int) -> Loot {
  Loot(
    ..loot,
    drops: dict.delete(loot.drops, loot_id),
    pickups: dict.delete(loot.pickups, loot_id),
  )
}

/// What the rule sends at `at_ms`, and the rule after it. A dead bot sends nothing
/// (CanPlayerCollect, 0x1403ad600).
pub fn step(loot loot: Loot, at_ms at_ms: Int) -> #(Loot, List(Send)) {
  case loot.dead, loot.place {
    True, _ | _, None -> #(loot, [])
    False, Some(place) -> {
      let #(loot, take) = take_step(loot, place, at_ms)
      let #(loot, vacuum) = vacuum_step(loot, place)
      #(loot, list.append(take, vacuum))
    }
  }
}

/// The first kill's take: of its lootable drops the lowest loot id, once its pickup unit is
/// shown, after a walk onto it when it is further than the click's range.
fn take_step(loot: Loot, place: Place, at_ms: Int) -> #(Loot, List(Send)) {
  case loot.kills, loot.taking {
    [corpse, ..], NotTaken if at_ms < loot.first_kill_ms + window_ms ->
      case lowest_lootable(loot, corpse) {
        Error(Nil) -> #(loot, [])
        Ok(drop) ->
          case dict.get(loot.pickups, drop.item.loot_id) {
            Error(Nil) -> #(loot, [])
            Ok(pickup) ->
              case within(place, pickup, take_range) {
                True -> #(Loot(..loot, taking: TakeSent), [
                  Take(owner_unit_id: corpse, loot_id: drop.item.loot_id),
                ])
                False ->
                  case loot.walking, loot.walked {
                    True, _ -> #(loot, [])
                    False, True -> #(Loot(..loot, taking: TakeOver), [])
                    False, False -> #(Loot(..loot, walking: True), [
                      WalkTo(place: pickup),
                    ])
                  }
              }
          }
      }
    _, _ -> #(loot, [])
  }
}

/// The lowest loot id of the corpse's drops that a take may name.
fn lowest_lootable(loot: Loot, corpse: Int) -> Result(Drop, Nil) {
  dict.values(loot.drops)
  |> list.filter(fn(drop) { drop.owner_unit_id == corpse && drop.lootable })
  |> list.sort(fn(a, b) { int.compare(a.item.loot_id, b.item.loot_id) })
  |> list.first
}

/// The vacuum of the next kill after the first whose notice and pickup units are read: the
/// drops held that CanTakeLoot allows, in loot id order, none when none qualifies.
fn vacuum_step(loot: Loot, place: Place) -> #(Loot, List(Send)) {
  case list.drop(loot.kills, 1 + loot.vacuums) {
    [corpse, ..] ->
      case read_in_full(loot, corpse) {
        False -> #(loot, [])
        True -> {
          let loot = Loot(..loot, vacuums: loot.vacuums + 1)
          let ids =
            dict.values(loot.drops)
            |> list.filter(fn(drop) { vacuumable(loot, drop, place) })
            |> list.map(fn(drop) { drop.item.loot_id })
            |> list.sort(int.compare)
          case ids {
            [] -> #(loot, [])
            _ -> #(loot, [Vacuum(loot_ids: ids)])
          }
        }
      }
    [] -> #(loot, [])
  }
}

/// Whether the corpse's notice is read and each lootable drop of it has its pickup unit.
fn read_in_full(loot: Loot, corpse: Int) -> Bool {
  set.contains(loot.noticed, corpse)
  && list.all(dict.values(loot.drops), fn(drop) {
    drop.owner_unit_id != corpse
    || !drop.lootable
    || dict.has_key(loot.pickups, drop.item.loot_id)
  })
}

/// Whether a vacuum takes the drop: lootable, its pickup unit shown, and cash or within the
/// vacuum's range.
fn vacuumable(loot: Loot, drop: Drop, place: Place) -> Bool {
  case drop.lootable, dict.get(loot.pickups, drop.item.loot_id) {
    True, Ok(pickup) ->
      drop.item.loot_type == cash_loot_type
      || within(place, pickup, vacuum_range)
    _, _ -> False
  }
}

/// Whether the two places are at most `range` apart, in three dimensions.
fn within(from: Place, to: Place, range: Float) -> Bool {
  let #(x1, y1, z1) = from
  let #(x2, y2, z2) = to
  let dx = x2 -. x1
  let dy = y2 -. y1
  let dz = z2 -. z1
  dx *. dx +. dy *. dy +. dz *. dz <=. range *. range
}

/// Whether the hunt waits for the loot of its first kill: the take is not answered, one may
/// still come and its window has not passed.
pub fn waiting(loot loot: Loot, at_ms at_ms: Int) -> Bool {
  case loot.kills, loot.dead, loot.taking {
    [], _, _ | _, True, _ | _, _, TakeOver -> False
    [corpse, ..], False, _ ->
      at_ms < loot.first_kill_ms + window_ms
      && case lowest_lootable(loot, corpse) {
        Ok(_) -> True
        Error(Nil) -> !set.contains(loot.noticed, corpse)
      }
  }
}
