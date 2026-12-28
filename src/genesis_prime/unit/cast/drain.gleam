//// The pay back of a drain attack: what a Transference row's blow gives its caster.

import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription,
}
import genesis_prime/data/table/id.{type Spell4Id}
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/spell/spell_plan.{type Counted, type Drain}
import genesis_prime/unit/cast/state.{
  type Caster, type Dealt, type Effect, type State, type Struck,
} as _cast_state

/// The blows of Transference rows among those the struck units took.
pub fn dealt_in(
  drains _drains: List(Drain),
  struck _struck: List(Struck),
) -> List(Dealt) {
  []
}

/// The damage of the blow that counts as dealt.
pub fn counted(
  counts _counts: Counted,
  damage _damage: SpellDamageDescription,
) -> Int {
  0
}

/// What the row pays back of the blow.
pub fn share(
  drain _drain: Drain,
  damage _damage: SpellDamageDescription,
) -> Int {
  0
}

/// The log entry and the heal of each blow, at once.
pub fn paid(
  dealt _dealt: List(Dealt),
  caster _caster: Caster,
  cast_id _cast_id: Int,
  spell4_id _spell4_id: Spell4Id,
) -> List(Effect) {
  []
}

/// The blows paid now or after their rows' delays.
pub fn landing(
  cast cast: State,
  dealt _dealt: List(Dealt),
  caster _caster: Caster,
  cast_id _cast_id: Int,
  spell _spell: proc_event.EventSpell,
  fired _fired: Bool,
) -> #(State, List(Effect)) {
  #(cast, [])
}
