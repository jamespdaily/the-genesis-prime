//// The rule of a summoned unit that belongs to its caster: which summons are out, and what
//// each input does to them. A pure module with no player types in it, so another holder, a
//// creature, can hold it later. Its holder carries the effects out
//// (genesis_prime/unit/summon/summoned_unit for a player's unit).
////
//// ```
//// cast rule's go ─▶ Summoned(key, spell, kind, bot) ─▶ rule ─▶ Made(summon) ─▶ the unit is told
//// the limiter's cast starts, ends ────────────────────▶      ─▶ Gone(summon) ─▶ and taken away
//// death, leave, action set ───────────────────────────▶      ─▶ EndCast(id)  ─▶ its cast ends
//// ```
////
//// - **A summon's key** is (cast id, Spell4Effects row id, go phase): each cast has its own
////   id, so the same row cast twice is two summons.
//// - **The end** of a summon is one way, whatever caused it: it is forgotten, the cast that
////   holds it is ended and its unit is taken away. A later input that names it changes nothing.
//// - **One list** holds them all, and each one's kind says the rest. A bot is held by the
////   limiter its cast starts, counts to the limit of two and ends when an action set change
////   drops its spell. Any other is held by its own cast, counts to no limit and outlasts an
////   action set change. A new vanity pet replaces any vanity pet; another summon replaces the
////   one of its own spell (a guess, after bezgelor).
////
//// | What dies | What happens |
//// |---|---|
//// | the owner's unit process | the map sees the player go and takes each summon's id it kept for the owner from every viewer: the client does not remove a pet with its owner |
//// | the map | the units end with it; the new unit starts with no summon, and a press works |
//// | the creature a summon attacks | no answer: the strike's 1 s deadline closes the round without it |
//// | a viewer | nothing: the map relays to no one there |

import genesis_prime/data/table/id.{
  type Creature2Id, type Spell4BaseId, type Spell4EffectsId, type Spell4Id,
}
import genesis_prime/shared/spell/spell_plan.{type BotAttack, type SummonKind}
import genesis_prime/shared/unit/unit_id_range
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// Which summon: the cast, the Spell4Effects row that made it and the phase of the go.
pub type Key {
  Key(cast_id: Int, effect_id: Spell4EffectsId, phase: Int)
}

/// What a row summons: the creature, and its attack, `None` for a creature with none.
pub type Bot {
  Bot(creature_id: Creature2Id, attack: Option(BotAttack))
}

/// One summon that is out: its key, its unit id, the summon spell and its Spell4Base, its kind,
/// what it summons and the cast that holds it, its limiter, `None` for a bot until that cast
/// starts.
pub type Summon {
  Summon(
    key: Key,
    unit_id: Int,
    spell4_id: Spell4Id,
    spell4_base: Spell4BaseId,
    kind: SummonKind,
    bot: Bot,
    limiter: Option(Int),
  )
}

/// The summons of one owner, and how many unit ids the vanity pets and the others have taken,
/// which the next is made from.
pub opaque type State {
  State(out: List(Summon), made: Int, pets_made: Int)
}

/// What the holder tells the rule.
pub type Input {
  /// A go of the unit `owner` applied a summon row of a cast of the spell `spell4_id` of
  /// `spell4_base`. `alive` is False when the caster is dead at the go.
  Summoned(
    owner: Int,
    key: Key,
    spell4_id: Spell4Id,
    spell4_base: Spell4BaseId,
    kind: SummonKind,
    bot: Bot,
    alive: Bool,
  )
  /// The limiter's cast `limiter` that the cast `cast_id` started has started.
  LimiterStarted(cast_id: Int, limiter: Int)
  /// The cast `limiter` has ended by the cast rule: its time was up, the owner removed the
  /// buff, or a row took it off.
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
  /// The cast `cast_id`, which holds a summon, ends.
  EndCast(cast_id: Int)
}

/// No summon.
pub fn new() -> State {
  State(out: [], made: 0, pets_made: 0)
}

/// The bots that are out, in the order they were made.
pub fn summons(state state: State) -> List(Summon) {
  list.filter(state.out, is_bot)
}

/// The vanity pet that is out.
pub fn pet(state state: State) -> Option(Summon) {
  list.find(state.out, fn(one) { one.kind == spell_plan.VanityPet })
  |> option.from_result
}

/// Every summon that is out, in the order they were made.
pub fn out(state state: State) -> List(Summon) {
  state.out
}

/// Whether the summon is one of the Engineer's bots.
pub fn is_bot(summon: Summon) -> Bool {
  summon.kind == spell_plan.EngineerBot
}

/// The most bots out at once: the stacks Spell4StackGroup 1189 lets the limiter 56487
/// hold. The rule keeps the limit itself, since Artillerybot tier 4's own caster check
/// (Prerequisite 15375) passes with two out.
const limit = 2

/// Whether no further bot fits, so every bot press is refused.
pub fn full(state state: State) -> Bool {
  list.length(summons(state:)) >= limit
}

/// The state after one input, and what the holder carries out.
pub fn step(state state: State, input input: Input) -> #(State, List(Effect)) {
  case input {
    Summoned(owner:, key:, spell4_id:, spell4_base:, kind:, bot:, alive:) -> {
      use <- bool.guard(
        when: !alive
          || { kind == spell_plan.EngineerBot && full(state:) }
          || list.any(state.out, fn(one) { one.key == key }),
        return: #(state, []),
      )
      let #(state, replaced) =
        ending(state:, which: fn(one) {
          case kind {
            spell_plan.VanityPet -> one.kind == kind
            spell_plan.EngineerBot | spell_plan.Fights | spell_plan.Stands ->
              one.spell4_base == spell4_base
          }
        })
      let #(unit_id, state) = next_unit_id(state:, owner:, kind:)
      let limiter = case kind {
        spell_plan.EngineerBot -> None
        spell_plan.VanityPet | spell_plan.Fights | spell_plan.Stands ->
          Some(key.cast_id)
      }
      let made =
        Summon(key:, unit_id:, spell4_id:, spell4_base:, kind:, bot:, limiter:)
      #(
        State(..state, out: list.append(state.out, [made])),
        list.append(replaced, [Made(made)]),
      )
    }
    LimiterStarted(cast_id:, limiter:) -> {
      let waits = fn(one: Summon) {
        one.key.cast_id == cast_id && one.limiter == None
      }
      case list.any(state.out, waits) {
        False -> #(state, [EndCast(limiter)])
        True -> #(
          State(
            ..state,
            out: list.map(state.out, fn(one) {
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
      let #(ended, kept) =
        list.partition(state.out, fn(one) { one.limiter == Some(limiter) })
      #(State(..state, out: kept), list.map(ended, Gone))
    }
    Dismissed(unit_ids:) ->
      ending(state:, which: fn(one) { list.contains(unit_ids, one.unit_id) })
    OwnerDied | OwnerLeft -> ending(state:, which: fn(_) { True })
    ActionSetChanged(bases:) ->
      ending(state:, which: fn(one) {
        is_bot(one) && !set.contains(bases, one.spell4_base)
      })
  }
}

/// The unit id of the next summon of `owner` of this kind, and the state with it taken. A
/// vanity pet's is in the upper half of the owner's ids, any other's in the lower.
fn next_unit_id(
  state state: State,
  owner owner: Int,
  kind kind: SummonKind,
) -> #(Int, State) {
  case kind {
    spell_plan.VanityPet -> #(
      unit_id_range.pet_unit_id(owner:, count: state.pets_made),
      State(..state, pets_made: state.pets_made + 1),
    )
    spell_plan.EngineerBot | spell_plan.Fights | spell_plan.Stands ->
      free_unit_id(state:, owner:)
  }
}

/// The next id of the lower half that no summon holds: an owner's ids come round
/// (`unit_id_range.bot_unit_id`), so one a summon still out holds is passed over.
fn free_unit_id(state state: State, owner owner: Int) -> #(Int, State) {
  let unit_id = unit_id_range.bot_unit_id(owner:, count: state.made)
  let state = State(..state, made: state.made + 1)
  case list.any(state.out, fn(one) { one.unit_id == unit_id }) {
    True -> free_unit_id(state:, owner:)
    False -> #(unit_id, state)
  }
}

/// Each summon `which` holds for ends the one way there is: it is forgotten, its unit is taken
/// away and the cast that holds it is ended.
fn ending(
  state state: State,
  which which: fn(Summon) -> Bool,
) -> #(State, List(Effect)) {
  let #(ended, kept) = list.partition(state.out, which)
  #(State(..state, out: kept), list.flat_map(ended, taken))
}

fn taken(one: Summon) -> List(Effect) {
  case one.limiter {
    Some(limiter) -> [Gone(one), EndCast(limiter)]
    None -> [Gone(one)]
  }
}
