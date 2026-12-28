//// The bots and creatures the pet bar's tests are built from.

import genesis_prime/data/message/action_bar_shortcuts
import genesis_prime/data/table/id.{
  Creature2Id, Spell4BaseId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import genesis_prime/shared/spell/summon.{type Summon, Summon}
import genesis_prime/shared/unit/unit_news.{type Pet, Pet}
import genesis_prime/unit/summon/bot_step.{type Effect, CastStarted, Ran, Target}
import genesis_prime/unit/summon/pet_order.{type Foe, type Orders, Foe, Orders}
import genesis_prime/unit/summon/summoned_unit
import gleam/list
import gleam/option.{type Option, None}
import support/place_support
import support/spell_tables

/// The Artillerybot's summon spell.
pub const artillery = 42_814

/// The Diminisherbot's summon spell.
pub const diminisher = 42_833

/// The owner's unit id.
pub const owner_unit_id = 7

/// The unit id of the first and second bot of the tests.
pub const first_bot = 1_073_748_992

pub const second_bot = 1_073_748_993

/// A place on the flat ground of the tests.
pub fn here(x x: Float, z z: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 1, x:, y: 0.0, z:)
}

/// A creature the owner may attack, of hit radius 0.5, at x metres along the ground.
pub fn foe(
  unit_id unit_id: Int,
  x x: Float,
  fighting fighting: Bool,
  struck struck: Bool,
) -> Foe {
  Foe(
    target: Target(unit_id:, life: 1, place: here(x, 0.0), hit_radius: 0.5),
    fighting:,
    struck:,
  )
}

/// The orders of a new bot in the stance.
pub fn in_stance(stance stance: pet_order.Stance) -> Orders {
  Orders(..pet_order.new(), stance:)
}

/// The unit a bot with these orders picks, standing at `here(0, 0)` with no cast open, its
/// attack reaching 30 m.
pub fn picked(
  orders orders: Orders,
  held held: Option(Int),
  foes foes: List(Foe),
) -> Option(Int) {
  picked_from(
    orders:,
    sight: pet_order.Sight(owner: here(0.0, 0.0), jumped: False, held:, foes:),
    casting_at: None,
  )
}

/// `picked` with what the owner sees and the cast the bot holds open.
pub fn picked_from(
  orders orders: Orders,
  sight sight: pet_order.Sight,
  casting_at casting_at: Option(Int),
) -> Option(Int) {
  pet_order.pick(
    orders:,
    sight:,
    here: here(0.0, 0.0),
    casting_at:,
    reach: fn(_) { 30.0 },
  )
  |> option.map(fn(target) { target.unit_id })
}

/// The attack the plan of the client's summon spell holds for its bot.
pub fn attack_of(spell4_id spell4_id: Int) -> Option(BotAttack) {
  let assert [bot, ..] =
    list.filter_map(spell_tables.client_spell(spell4_id).effects, fn(planned) {
      spell_plan.as_summon(planned.kind)
    })
    as "the summon spell's plan holds a bot row"
  bot.attack
}

/// The summon of a bot as `unit_id`, of its own Spell4Base.
pub fn summon(unit_id unit_id: Int, base base: Int) -> Summon {
  Summon(
    key: summon.Key(
      cast_id: unit_id,
      effect_id: Spell4EffectsId(97_661),
      phase: 0,
    ),
    unit_id:,
    spell4_id: Spell4Id(artillery),
    spell4_base: Spell4BaseId(base),
    kind: spell_plan.EngineerBot,
    bot: summon.Bot(creature_id: Creature2Id(42_683), attack: None),
    limiter: None,
  )
}

/// The pet a bot of the tests is made as.
pub fn pet() -> Pet {
  Pet(
    owner_unit_id:,
    creature_id: Creature2Id(42_683),
    health: 512,
    level: 50,
    display_info_id: 31_000,
    faction_id: 167,
    place: here(0.0, 0.0),
  )
}

/// The state with the first bot out.
pub fn one_bot() -> summoned_unit.State {
  summoned_unit.added(
    state: summoned_unit.new(),
    summon: summon(first_bot, 27_002),
    pet: pet(),
  )
}

/// The state with both bots out.
pub fn two_bots() -> summoned_unit.State {
  summoned_unit.added(
    state: one_bot(),
    summon: summon(second_bot, 26_998),
    pet: pet(),
  )
}

/// The orders of the bot of `unit_id`.
pub fn orders_of(
  state state: summoned_unit.State,
  unit_id unit_id: Int,
) -> Orders {
  let assert Ok(running) = summoned_unit.bot(state:, unit_id:)
    as "the bot is out"
  running.orders
}

/// The paths a bot's step ran.
pub fn runs(effects: List(Effect)) -> List(creature_path.Path) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Ran(path:) -> Ok(path)
      _ -> Error(Nil)
    }
  })
}

/// The casts a bot's step started, each its id and the unit it is at.
pub fn started(effects: List(Effect)) -> List(#(Int, Option(Int))) {
  list.filter_map(effects, fn(effect) {
    case effect {
      CastStarted(cast_id:, target:, ..) -> Ok(#(cast_id, target))
      _ -> Error(Nil)
    }
  })
}

/// The bars the frames put on the client's action bars.
pub fn bars(
  frames: List(Frame),
) -> List(action_bar_shortcuts.ActionBarShortcuts) {
  list.filter_map(frames, fn(sent) {
    case sent {
      Frame(0x16c, body) -> {
        let assert Ok(bar) = action_bar_shortcuts.decode(body)
          as "a 0x16c of the client's layout"
        Ok(bar)
      }
      _ -> Error(Nil)
    }
  })
}
