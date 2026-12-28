//// The rule of a summoned unit that belongs to its caster: which summons are out, and what
//// each input does to them. A pure module with no player types in it, so another holder, a
//// creature, can hold it later. Its holder carries the effects out
//// (genesis_prime/unit/summon/summoned_unit for a player's unit).
////
//// ```
//// cast rule's go ─▶ Summoned(key, spell, bot) ─▶ rule ─▶ Made(summon)   ─▶ owner's frames, the map's news
////               ─▶ PetSummoned(key, spell, …) ─▶      ─▶ Made(pet)
//// the limiter's cast starts, ends ──────────────▶      ─▶ Gone(summon)   ─▶ the same, taken away
//// death, leave, action set ─────────────────────▶      ─▶ EndCast(id)    ─▶ the cast rule ends the limiter
//// ```
////
//// - **A summon's key** is (cast id, Spell4Effects row id, go phase): each cast has its own
////   id, so the same row cast twice is two summons.
//// - **The end** of a summon is one way, whatever caused it: it is forgotten, its limiter's
////   cast is ended and its unit is taken away. A later input that names it changes nothing.
//// - **A vanity pet** is one summon more, beside the bots and not among them: it counts toward
////   no limit, an action set change leaves it, and another pet replaces it. Its limiter is the
////   cast that summoned it, so ending that cast ends the pet.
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
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import genesis_prime/shared/unit/unit_id_range
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// Which summon: the cast, the Spell4Effects row that made it and the phase of the go.
pub type Key {
  Key(cast_id: Int, effect_id: Spell4EffectsId, phase: Int)
}

/// What a bot row summons: the creature, and its attack, `None` for a creature that is no bot.
pub type Bot {
  Bot(creature_id: Creature2Id, attack: Option(BotAttack))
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

/// The bots and the vanity pet of one owner, and how many unit ids each has taken, which the
/// next is made from.
pub opaque type State {
  State(summons: List(Summon), made: Int, pet: Option(Summon), pets_made: Int)
}

/// What the holder tells the rule.
pub type Input {
  /// A go of the unit `owner` applied a bot row of a cast of the spell `spell4_id` of
  /// `spell4_base`. `alive` is False when the caster is dead at the go.
  Summoned(
    owner: Int,
    key: Key,
    spell4_id: Spell4Id,
    spell4_base: Spell4BaseId,
    bot: Bot,
    alive: Bool,
  )
  /// A go of the unit `owner` applied the pet row of a cast of the spell `spell4_id` of
  /// `spell4_base`, which summons `creature_id`.
  PetSummoned(
    owner: Int,
    key: Key,
    spell4_id: Spell4Id,
    spell4_base: Spell4BaseId,
    creature_id: Creature2Id,
    alive: Bool,
  )
  /// The limiter's cast `limiter` that the cast `cast_id` started has started.
  LimiterStarted(cast_id: Int, limiter: Int)
  /// The cast `limiter` has ended by the cast rule: the owner removed the buff, or a row
  /// took it off.
  LimiterEnded(limiter: Int)
  /// The owner dismissed these units from its pet bar.
  Dismissed(unit_ids: List(Int))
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

/// No summon.
pub fn new() -> State {
  State(summons: [], made: 0, pet: None, pets_made: 0)
}

/// The bots that are out, in the order they were made.
pub fn summons(state state: State) -> List(Summon) {
  state.summons
}

/// The vanity pet that is out.
pub fn pet(state state: State) -> Option(Summon) {
  state.pet
}

/// The bots in the order they were made, then the vanity pet.
pub fn out(state state: State) -> List(Summon) {
  list.append(state.summons, option.values([state.pet]))
}

/// The most summons out at once: the stacks Spell4StackGroup 1189 lets the limiter 56487
/// hold. The rule keeps the limit itself, since Artillerybot tier 4's own caster check
/// (Prerequisite 15375) passes with two out.
const limit = 2

/// Whether no further summon fits, so every bot press is refused.
pub fn full(state state: State) -> Bool {
  list.length(state.summons) >= limit
}

/// The state after one input, and what the holder carries out.
pub fn step(state state: State, input input: Input) -> #(State, List(Effect)) {
  case input {
    Summoned(owner:, key:, spell4_id:, spell4_base:, bot:, alive:) -> {
      use <- bool.guard(
        when: !alive
          || full(state:)
          || list.any(state.summons, fn(one) { one.key == key }),
        return: #(state, []),
      )
      // The same bot again ends the one that is out: a guess, after bezgelor.
      let #(state, replaced) =
        ending(state:, which: fn(one) { one.spell4_base == spell4_base })
      let #(unit_id, made_count) = free_unit_id(state:, owner:)
      let made =
        Summon(key:, unit_id:, spell4_id:, spell4_base:, bot:, limiter: None)
      #(
        State(
          ..state,
          summons: list.append(state.summons, [made]),
          made: made_count,
        ),
        list.append(replaced, [Made(made)]),
      )
    }
    PetSummoned(owner:, key:, spell4_id:, spell4_base:, creature_id:, alive:) -> {
      use <- bool.guard(
        when: !alive || option.map(state.pet, fn(pet) { pet.key }) == Some(key),
        return: #(state, []),
      )
      let #(state, replaced) = ending_pet(state:, which: fn(_) { True })
      let made =
        Summon(
          key:,
          unit_id: unit_id_range.pet_unit_id(owner:, count: state.pets_made),
          spell4_id:,
          spell4_base:,
          bot: Bot(creature_id:, attack: None),
          limiter: Some(key.cast_id),
        )
      #(
        State(..state, pet: Some(made), pets_made: state.pets_made + 1),
        list.append(replaced, [Made(made)]),
      )
    }
    LimiterStarted(cast_id:, limiter:) -> {
      let waits = fn(one: Summon) {
        one.key.cast_id == cast_id && one.limiter == None
      }
      case list.any(state.summons, waits) {
        False -> #(state, [EndCast(limiter)])
        True -> #(
          State(
            ..state,
            summons: list.map(state.summons, fn(one) {
              case waits(one) {
                True -> Summon(..one, limiter: Some(limiter))
                False -> one
              }
            }),
          ),
          [],
        )
      }
    }
    LimiterEnded(limiter:) -> {
      let held = fn(one: Summon) { one.limiter == Some(limiter) }
      let #(ended, kept) = list.partition(state.summons, held)
      let #(pets_ended, pet) = split_pet(state.pet, held)
      #(
        State(..state, summons: kept, pet:),
        list.map(list.append(ended, pets_ended), Gone),
      )
    }
    Dismissed(unit_ids:) ->
      ending_all(state:, which: fn(one) { list.contains(unit_ids, one.unit_id) })
    OwnerDied | OwnerLeft -> ending_all(state:, which: fn(_) { True })
    ActionSetChanged(bases:) ->
      ending(state:, which: fn(one) { !set.contains(bases, one.spell4_base) })
  }
}

/// The unit id of the next summon of `owner`, and how many ids are then taken. An owner's ids
/// come round (`unit_id_range.bot_unit_id`), so one a summon still out holds is passed over.
fn free_unit_id(state state: State, owner owner: Int) -> #(Int, Int) {
  let unit_id = unit_id_range.bot_unit_id(owner:, count: state.made)
  case list.any(state.summons, fn(one) { one.unit_id == unit_id }) {
    True -> free_unit_id(state: State(..state, made: state.made + 1), owner:)
    False -> #(unit_id, state.made + 1)
  }
}

/// Each bot `which` holds for ends the one way there is: it is forgotten, its unit is taken
/// away and its limiter's cast is ended.
fn ending(
  state state: State,
  which which: fn(Summon) -> Bool,
) -> #(State, List(Effect)) {
  let #(ended, kept) = list.partition(state.summons, which)
  #(State(..state, summons: kept), list.flat_map(ended, taken))
}

/// The pet ends as a bot does, when `which` holds for it.
fn ending_pet(
  state state: State,
  which which: fn(Summon) -> Bool,
) -> #(State, List(Effect)) {
  let #(ended, pet) = split_pet(state.pet, which)
  #(State(..state, pet:), list.flat_map(ended, taken))
}

/// `ending` of the bots and of the pet.
fn ending_all(
  state state: State,
  which which: fn(Summon) -> Bool,
) -> #(State, List(Effect)) {
  let #(state, bots) = ending(state:, which:)
  let #(state, pet) = ending_pet(state:, which:)
  #(state, list.append(bots, pet))
}

/// The pet `which` holds for, if any, and the pet that stays out.
fn split_pet(
  pet: Option(Summon),
  which: fn(Summon) -> Bool,
) -> #(List(Summon), Option(Summon)) {
  let #(ended, kept) = list.partition(option.values([pet]), which)
  #(ended, option.from_result(list.first(kept)))
}

fn taken(one: Summon) -> List(Effect) {
  case one.limiter {
    Some(limiter) -> [Gone(one), EndCast(limiter)]
    None -> [Gone(one)]
  }
}
