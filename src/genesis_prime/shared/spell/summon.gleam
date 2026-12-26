//// The rule of a summoned unit that belongs to its caster: which summons are out, and what
//// each input does to them. A pure module with no player types in it, so another holder, a
//// creature, can hold it later. Its holder carries the effects out
//// (genesis_prime/unit/summon/summoned_unit for a player's unit).
////
//// ```
//// cast rule's go ─▶ Summoned(key, spell, bot) ─▶ rule ─▶ Made(summon)   ─▶ owner's frames, the map's news
//// the limiter's cast starts, ends ──────────────▶      ─▶ Gone(summon)   ─▶ the same, taken away
//// death, leave, action set, an end of one ──────▶      ─▶ EndCast(id)    ─▶ the cast rule ends the limiter
//// ```
////
//// - **A summon's key** is (cast id, Spell4Effects row id, go phase): each cast has its own
////   id, so the same row cast twice is two summons.
//// - **The end** of a summon is one way, whatever caused it: it is forgotten, its limiter's
////   cast is ended and its unit is taken away. A later input that names it changes nothing.
////
//// | What dies | What happens |
//// |---|---|
//// | the owner's unit process | the map sees the player go and takes each bot id it kept for the owner from every viewer: the client does not remove a pet with its owner |
//// | the map | the units end with it; the new unit starts with no summon, and a press works |
//// | the creature a bot attacks | no answer: the strike's 1 s deadline closes the round without it |
//// | a viewer | nothing: the map relays to no one there |

import genesis_prime/data/table/id.{
  type Creature2Id, type Spell4BaseId, type Spell4EffectsId, type Spell4Id,
}
import genesis_prime/shared/spell/spell_area.{type DamageEffect}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// Which summon: the cast, the Spell4Effects row that made it and the phase of the go.
pub type Key {
  Key(cast_id: Int, effect_id: Spell4EffectsId, phase: Int)
}

/// The attack of a bot that attacks: its spell, the one damage row of that spell, the time
/// from one cast's start to the next, the cast time and the range.
pub type Attack {
  Attack(
    spell4_id: Spell4Id,
    blow: DamageEffect,
    period_ms: Int,
    cast_ms: Int,
    range: Float,
  )
}

/// What a bot row summons: the creature, and its attack, `None` for a bot whose attack is not
/// built.
pub type Bot {
  Bot(creature_id: Creature2Id, attack: Option(Attack))
}

/// One summon that is out: its key, its unit id, the summon spell and its Spell4Base (one bot
/// for each), the bot and the cast of its limiter, `None` until that cast starts.
pub type Summon {
  Summon(
    key: Key,
    unit_id: Int,
    spell4_id: Spell4Id,
    spell4_base: Spell4BaseId,
    bot: Bot,
    limiter: Option(Int),
  )
}

/// The summons of one owner, and how many it has made, which the next unit id is made from.
pub opaque type State {
  State(owner: Int, summons: List(Summon), made: Int)
}

/// What the holder tells the rule.
pub type Input {
  /// A go applied a bot row of a cast of the spell `spell4_id` of `spell4_base`. `alive` is
  /// False when the caster is dead at the go.
  Summoned(
    key: Key,
    spell4_id: Spell4Id,
    spell4_base: Spell4BaseId,
    bot: Bot,
    alive: Bool,
  )
  /// The limiter's cast `limiter` that the cast `cast_id` started has started.
  LimiterStarted(cast_id: Int, limiter: Int)
  /// The cast `limiter` has ended by the cast rule: the owner removed the buff, or a row
  /// took it off.
  LimiterEnded(limiter: Int)
  /// The one summon of `key` ends.
  Ended(key: Key)
  /// The owner died: every summon ends.
  OwnerDied
  /// The owner leaves the map: every summon ends.
  OwnerLeft
  /// The owner's action set is now one that holds `bases`: a bot whose summon is not among
  /// them ends.
  ActionSetChanged(bases: Set(Spell4BaseId))
}

/// What the holder carries out, in order.
pub type Effect {
  /// The summon is out: its owner is told the unit and then the pet, and the map its news.
  Made(summon: Summon)
  /// The summon is over: its owner is told the pet and the unit are gone, and the map.
  Gone(summon: Summon)
  /// The cast `cast_id`, a limiter, ends.
  EndCast(cast_id: Int)
}

/// No summon, of the owner whose unit is `owner`.
pub fn new(owner owner: Int) -> State {
  State(owner:, summons: [], made: 0)
}

/// The summons that are out, in the order they were made.
pub fn summons(state state: State) -> List(Summon) {
  state.summons
}
