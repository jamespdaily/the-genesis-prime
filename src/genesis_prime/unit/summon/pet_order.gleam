//// The orders one bot holds from its owner: its stance, an Attack order, a Go To spot and the
//// target Stop left alone.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/summon/bot_step
import gleam/option.{type Option, None}

/// A pet's stance, as the client's bits name it (`GameLib.CodeEnumPetStance`).
pub type Stance {
  Assist
  Stay
  Passive
  Defensive
  Aggressive
}

/// Where an order has sent a bot that is not there yet.
pub type Way {
  There
  ToSpot
  ToOwner
}

/// The creature of an Attack order, in the life it had.
pub type Ordered {
  Ordered(unit_id: Int, life: Int)
}

/// What one bot holds of its owner's orders.
pub type Orders {
  Orders(
    stance: Stance,
    attack: Option(Ordered),
    spot: Option(Place),
    left: Option(Int),
    way: Way,
  )
}

/// What an event of the owner changes.
pub type Event {
  AttackPressed(target: Ordered)
  StopPressed(held: Option(Int))
  GoToPressed(spot: Place)
  StancePicked(stance: Stance, here: Place)
  OrderTargetGone
  TargetChanged(held: Option(Int))
  OwnerJumped(owner: Place)
}

/// A creature the owner may attack, as a bot reads it.
pub type Foe {
  Foe(target: bot_step.Target, fighting: Bool, struck: Bool)
}

/// What a bot's owner sees at one step.
pub type Sight {
  Sight(owner: Place, jumped: Bool, held: Option(Int), foes: List(Foe))
}

/// The orders of a new bot.
pub fn new() -> Orders {
  Orders(stance: Assist, attack: None, spot: None, left: None, way: There)
}

pub fn after(orders orders: Orders, event _event: Event) -> Orders {
  orders
}

pub fn pick(
  orders _orders: Orders,
  sight _sight: Sight,
  here _here: Place,
  casting_at _casting_at: Option(Int),
  reach _reach: fn(Float) -> Float,
) -> Option(bot_step.Target) {
  None
}

pub fn go_to_places(point _point: Place, count _count: Int) -> List(Place) {
  []
}

pub fn turn(
  orders orders: Orders,
  bot bot: bot_step.Bot,
  attack _attack: Option(spell_plan.BotAttack),
  halt _halt: Bool,
  sight _sight: Sight,
  speed _speed: Float,
  cast_id _cast_id: Int,
  now_ms _now_ms: Int,
) -> #(Orders, bot_step.Bot, List(bot_step.Effect)) {
  #(orders, bot, [])
}
