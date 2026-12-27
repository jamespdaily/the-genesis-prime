//// The orders one bot holds from its owner, and from them which creature the bot attacks
//// and where it goes. A pure rule: the owner's unit keeps each bot's `Orders`, changes them
//// by `after` as its owner presses its pet bar, and steps the bot by `turn`.
////
//// ```
//// a press or a stance ─▶ after ─▶ Orders
//// Orders, the bot, what the owner sees ─▶ turn ─▶ pick, spot ─▶ bot_step
//// ```
////
//// What each command and stance does is the client's text of it: Attack (229250), Stop
//// (232141), Go To Location (368986), Assist (563859), Stay (563861), Passive (563863),
//// Defensive (563865) and Aggressive (563867). Where the texts say nothing, an event follows
//// bezgelor's pets (its `zone/pets.ex`). The bot's own movement and attack are
//// genesis_prime/unit/summon/bot_step.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import genesis_prime/unit/summon/bot_step
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result

/// A pet's stance, as the client's bits name it (`GameLib.CodeEnumPetStance`).
pub type Stance {
  Assist
  Stay
  Passive
  Defensive
  Aggressive
}

/// Where an order has sent a bot that is not there yet. A bot on its way attacks nothing.
/// `from` is where the owner stood at the Stop press: a bot that reaches it is back, though
/// its owner has run on.
pub type Way {
  There
  ToSpot
  ToOwner(from: Place)
}

/// The creature of an Attack order, in the life it had.
pub type Ordered {
  Ordered(unit_id: Int, life: Int)
}

/// What one bot holds of its owner's orders: `spot` is where it stays, when it holds one,
/// and `left` the target Stop told it to leave alone.
pub type Orders {
  Orders(
    stance: Stance,
    attack: Option(Ordered),
    spot: Option(Place),
    left: Option(Int),
    way: Way,
  )
}

/// What changes a bot's orders.
pub type Event {
  /// The owner pressed Attack on a creature it may attack.
  AttackPressed(target: Ordered)
  /// The owner pressed Stop while it stood at `owner` and held this target.
  StopPressed(held: Option(Int), owner: Place)
  /// The owner placed Go To: this bot's own place of the point.
  GoToPressed(spot: Place)
  /// The owner picked a stance while the bot stood at `here`.
  StancePicked(stance: Stance, here: Place)
  /// The creature of the Attack order died or is no longer seen.
  OrderTargetGone
  /// The owner holds this target now.
  TargetChanged(held: Option(Int))
  /// The server placed the owner at `owner`.
  OwnerJumped(owner: Place)
}

/// A creature the owner may attack, as a bot reads it: whether it holds the owner on its
/// threat list, and whether it has struck the owner in that fight.
pub type Foe {
  Foe(target: bot_step.Target, fighting: Bool, struck: Bool)
}

/// What a bot's owner sees at one step: its place, whether the server placed it since the
/// last step, the target it holds and the creatures it may attack.
pub type Sight {
  Sight(owner: Place, jumped: Bool, held: Option(Int), foes: List(Foe))
}

/// How far from itself a Defensive or Aggressive bot takes a creature that has struck its
/// owner, in metres. After bezgelor.
const struck_reach = 30.0

/// How far from itself an Aggressive bot takes any creature, in metres. The client's text
/// says "within their agro range" and gives no number; after bezgelor.
const aggro_reach = 15.0

/// How far to the side of the Go To point the second bot stands, in metres. After bezgelor.
const second_beside = 2.5

/// The orders of a new bot.
pub fn new() -> Orders {
  Orders(stance: Assist, attack: None, spot: None, left: None, way: There)
}

/// The orders after one event.
pub fn after(orders orders: Orders, event event: Event) -> Orders {
  case event {
    AttackPressed(target:) ->
      Orders(..orders, attack: Some(target), left: None, way: There)
    StopPressed(held:, owner:) ->
      Orders(
        ..orders,
        attack: None,
        spot: None,
        left: held,
        way: ToOwner(from: owner),
      )
    GoToPressed(spot:) ->
      Orders(..orders, attack: None, spot: Some(spot), way: ToSpot)
    StancePicked(stance:, here:) -> stance_picked(orders:, stance:, here:)
    OrderTargetGone -> Orders(..orders, attack: None)
    TargetChanged(held:) ->
      case orders.left == held {
        True -> orders
        False -> Orders(..orders, left: None)
      }
    // A return ends where the bot is placed; a held bot is not placed.
    OwnerJumped(owner:) ->
      case orders.way {
        ToOwner(..) -> back(orders:, here: owner)
        There | ToSpot -> orders
      }
  }
}

/// Whether the event stops what the bot is doing, its cast and its run, before its next
/// step: Stop, and a pick of Stay or Passive, whose texts keep a bot out of combat.
pub fn halts(event event: Event) -> Bool {
  case event {
    StopPressed(..) -> True
    StancePicked(stance:, ..) ->
      case stance {
        Stay | Passive -> True
        Assist | Defensive | Aggressive -> False
      }
    AttackPressed(..)
    | GoToPressed(..)
    | OrderTargetGone
    | TargetChanged(..)
    | OwnerJumped(..) -> False
  }
}

/// Whether the bot's next step may take a creature that nothing names, so that its sight
/// must hold every creature the owner may attack: only an Aggressive bot does, when that
/// step finds it on no way, having taken a `halt` and then arrived or not (`turn`).
pub fn takes_any_foe(
  orders orders: Orders,
  bot bot: bot_step.Bot,
  halt halt: Bool,
  owner owner: Place,
  now_ms now_ms: Int,
) -> Bool {
  case orders.stance {
    Aggressive -> {
      let #(bot, _) = halted_first(bot:, halt:, now_ms:)
      arrived(orders:, bot:, owner:, now_ms:).way == There
    }
    Assist | Stay | Passive | Defensive -> False
  }
}

/// The bot as its turn steps it: stopped where it is first, when it is to halt.
fn halted_first(
  bot bot: bot_step.Bot,
  halt halt: Bool,
  now_ms now_ms: Int,
) -> #(bot_step.Bot, List(bot_step.Effect)) {
  case halt {
    True -> bot_step.halted(bot:, now_ms:)
    False -> #(bot, [])
  }
}

/// The orders after the owner picked a stance. Which of Assist, Defensive and Aggressive
/// keep an Attack order and the left target is bezgelor's; that a pick ends a bot's way is
/// this server's guess.
fn stance_picked(
  orders orders: Orders,
  stance stance: Stance,
  here here: Place,
) -> Orders {
  let orders = Orders(..orders, stance:, way: There)
  case stance {
    Stay -> Orders(..orders, attack: None, spot: Some(here))
    Passive -> Orders(..orders, attack: None, spot: None)
    Assist | Defensive | Aggressive -> Orders(..orders, spot: None)
  }
}

/// A bot back at its owner: a Stay bot holds where it arrived.
fn back(orders orders: Orders, here here: Place) -> Orders {
  let spot = case orders.stance {
    Stay -> Some(here)
    Assist | Passive | Defensive | Aggressive -> orders.spot
  }
  Orders(..orders, spot:, way: There)
}

/// The creature the bot attacks, by the first that holds: nothing for a bot with no spot
/// whose owner the server placed; the creature of its Attack order, whatever its stance;
/// nothing while it is on its way; else what its stance takes, never the left target, and of
/// a bot that holds a spot only what it reaches from there. `here` is where the bot stands,
/// `casting_at` the unit of its open cast and `reach` how near a creature of a hit radius it
/// casts from.
pub fn pick(
  orders orders: Orders,
  sight sight: Sight,
  here here: Place,
  casting_at casting_at: Option(Int),
  reach reach: fn(Float) -> Float,
) -> Option(bot_step.Target) {
  use <- bool.guard(when: sight.jumped && orders.spot == None, return: None)
  case ordered(orders:, sight:), orders.way {
    Ok(foe), _ -> Some(foe.target)
    Error(Nil), There ->
      by_stance(orders:, sight:, here:, casting_at:, reach:)
      |> option.from_result
      |> option.map(fn(foe) { foe.target })
    Error(Nil), ToSpot | Error(Nil), ToOwner(..) -> None
  }
}

/// The creature of the Attack order, while the owner may attack it in the life it had.
fn ordered(orders orders: Orders, sight sight: Sight) -> Result(Foe, Nil) {
  case orders.attack {
    Some(Ordered(unit_id:, life:)) ->
      list.find(sight.foes, fn(foe) {
        foe.target.unit_id == unit_id && foe.target.life == life
      })
    None -> Error(Nil)
  }
}

/// What a bot's stance takes of the creatures it may pick. A creature of `held_first` is
/// taken over any other when it is the owner's held target, and one of `any` by itself,
/// the nearest first. The creature of the open cast comes before both while the stance may
/// still take it (a guess), so a new target of the owner's does not drop the cast.
fn by_stance(
  orders orders: Orders,
  sight sight: Sight,
  here here: Place,
  casting_at casting_at: Option(Int),
  reach reach: fn(Float) -> Float,
) -> Result(Foe, Nil) {
  let eligible =
    list.filter(sight.foes, fn(foe) {
      orders.left != Some(foe.target.unit_id)
      && case orders.spot {
        Some(spot) ->
          far(spot, foe.target.place) <=. reach(foe.target.hit_radius)
        None -> True
      }
    })
  let is_held = fn(foe: Foe) { sight.held == Some(foe.target.unit_id) }
  let taken = fn(held_first: fn(Foe) -> Bool, any: fn(Foe) -> Bool) {
    let held = fn(foe) { is_held(foe) && held_first(foe) }
    list.find(eligible, fn(foe) {
      casting_at == Some(foe.target.unit_id) && { held(foe) || any(foe) }
    })
    |> result.lazy_or(fn() { list.find(eligible, held) })
    |> result.lazy_or(fn() { nearest(foes: list.filter(eligible, any), here:) })
  }
  let near = fn(foe: Foe, within: Float) {
    far(here, foe.target.place) <=. within
  }
  let fighting = fn(foe: Foe) { foe.fighting }
  let struck_near = fn(foe: Foe) { foe.struck && near(foe, struck_reach) }
  case orders.stance {
    Stay | Passive -> Error(Nil)
    Assist -> taken(fighting, fighting)
    Defensive -> taken(fn(foe) { foe.struck }, struck_near)
    Aggressive ->
      taken(fn(foe) { foe.fighting || near(foe, aggro_reach) }, fn(foe) {
        near(foe, aggro_reach) || struck_near(foe)
      })
  }
}

/// The nearest of the creatures, a tie to the lower unit id (a guess).
fn nearest(foes foes: List(Foe), here here: Place) -> Result(Foe, Nil) {
  // The greatest under the reversed order is the nearest.
  list.max(foes, fn(first, second) {
    float.compare(far(here, second.target.place), far(here, first.target.place))
    |> order.break_tie(int.compare(second.target.unit_id, first.target.unit_id))
  })
}

fn far(from: Place, to: Place) -> Float {
  creature_path.distance(from:, to:)
}

/// The places of `count` bots sent to `point`, which faces as their owner does: the first
/// on it and the next to its side, square to that facing.
pub fn go_to_places(point point: Place, count count: Int) -> List(Place) {
  let side =
    area.origin_of(
      centre: area.pose_of(place: point),
      ahead: 0.0,
      aside: second_beside,
    )
  let second =
    start_place.moved(
      place: point,
      x: side.x,
      y: start_place.y(point),
      z: side.z,
    )
  list.take([point, second], count)
}

/// One step of a bot under its orders. An order whose creature is gone is dropped and a new
/// target of the owner's ends the leaving of the old one. A `halt` stops the bot where it is
/// first. A bot with no spot whose owner was placed is placed beside them, else it is stepped
/// with the creature picked for it and the spot it holds.
pub fn turn(
  orders orders: Orders,
  bot bot: bot_step.Bot,
  attack attack: Option(BotAttack),
  halt halt: Bool,
  sight sight: Sight,
  speed speed: Float,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> #(Orders, bot_step.Bot, List(bot_step.Effect)) {
  let orders = seen(orders:, sight:)
  let #(bot, halted) = halted_first(bot:, halt:, now_ms:)
  case sight.jumped && orders.spot == None {
    True -> {
      let #(bot, placed) = bot_step.beside(bot:, owner: sight.owner)
      let orders = after(orders:, event: OwnerJumped(sight.owner))
      #(orders, bot, list.append(halted, placed))
    }
    False -> {
      let orders = arrived(orders:, bot:, owner: sight.owner, now_ms:)
      let target =
        pick(
          orders:,
          sight:,
          here: bot_step.place(bot:, now_ms:),
          casting_at: bot_step.casting_at(bot:),
          reach: fn(hit_radius) {
            case attack {
              Some(attack) -> bot_step.reach(attack:, hit_radius:)
              None -> 0.0
            }
          },
        )
      let #(bot, stepped) =
        bot_step.step(
          bot:,
          attack:,
          seen: bot_step.Seen(
            owner: sight.owner,
            speed:,
            target:,
            spot: orders.spot,
            cast_id:,
            now_ms:,
          ),
        )
      #(orders, bot, list.append(halted, stepped))
    }
  }
}

/// The orders after what the owner sees now.
fn seen(orders orders: Orders, sight sight: Sight) -> Orders {
  let orders = case orders.attack, ordered(orders:, sight:) {
    Some(_), Error(Nil) -> after(orders:, event: OrderTargetGone)
    _, _ -> orders
  }
  after(orders:, event: TargetChanged(sight.held))
}

/// The orders once the bot is where an order sent it: it stands on its spot, or it is back
/// within `bot_step.beside_owner` of its owner or of where its owner stood at Stop, whether
/// or not it still runs, so that an owner who runs on does not keep it on its way.
fn arrived(
  orders orders: Orders,
  bot bot: bot_step.Bot,
  owner owner: Place,
  now_ms now_ms: Int,
) -> Orders {
  let here = bot_step.place(bot:, now_ms:)
  case orders.way, orders.spot {
    ToSpot, Some(spot) ->
      case
        result.is_ok(bot_step.standing(bot:, now_ms:))
        && bot_step.on_spot(here:, spot:)
      {
        True -> Orders(..orders, way: There)
        False -> orders
      }
    ToOwner(from:), _ ->
      case
        bot_step.beside_owner(here:, owner:)
        || bot_step.beside_owner(here:, owner: from)
      {
        True -> back(orders:, here:)
        False -> orders
      }
    There, _ | ToSpot, None -> orders
  }
}
