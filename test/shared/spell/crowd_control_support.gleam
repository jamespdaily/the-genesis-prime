//// The crowd-control effects the tests' strikes carry, as the client's rows hold them
//// (`table_rows -- Spell4Effects 140382 83827 100836`): every row removes 1 Interrupt
//// Armor (dataBits03), and each takes the instance id a caster gave it.

import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, Knockdown, Stun,
}
import genesis_prime/shared/combat/strike_tell.{ControlLanded, ControlTell}
import genesis_prime/shared/spell/crowd_control.{Row}
import genesis_prime/shared/spell/lasts
import gleam/option.{None}

/// Kick's Knockdown, Spell4Effects 140382: delayTime 166, durationTime 3000, state 8.
pub fn kick_knockdown(instance_id instance_id: Int) -> strike_tell.ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 140_382,
    instance_id:,
    row: Row(
      state: Knockdown,
      delay_ms: 166,
      lasts: lasts.For(duration_ms: 3000),
      armor_removed: 1,
    ),
    throw: None,
  )
}

/// Stagger's Stun, Spell4Effects 83827: delayTime 0, durationTime 2500, state 0.
pub fn stagger_stun(instance_id instance_id: Int) -> strike_tell.ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 83_827,
    instance_id:,
    row: Row(
      state: Stun,
      delay_ms: 0,
      lasts: lasts.For(duration_ms: 2500),
      armor_removed: 1,
    ),
    throw: None,
  )
}

/// Gate's Stun, Spell4Effects 100836: delayTime 0, durationTime 3250, state 0.
pub fn gate_stun(instance_id instance_id: Int) -> strike_tell.ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 100_836,
    instance_id:,
    row: Row(
      state: Stun,
      delay_ms: 0,
      lasts: lasts.For(duration_ms: 3250),
      armor_removed: 1,
    ),
    throw: None,
  )
}

/// The Stun of the creature attack Spell4 54595, Spell4Effects 129426
/// (`table_rows -- Spell4Effects 129426`): delayTime 0, durationTime 2500, state 0;
/// dataBits03 is 1, here `removes`.
pub fn beast_stun(
  instance_id instance_id: Int,
  removes removes: Int,
) -> strike_tell.ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 129_426,
    instance_id:,
    row: Row(
      state: Stun,
      delay_ms: 0,
      lasts: lasts.For(duration_ms: 2500),
      armor_removed: removes,
    ),
    throw: None,
  )
}

/// That Stun as a player's rule proposed it, the instance id 4097.
pub fn beast_stun_landed(removes removes: Int) -> strike_tell.ControlLanded {
  ControlLanded(
    tell: beast_stun(instance_id: 4097, removes:),
    ends_at_ms: lasts.EndsAtMs(ms: 2500),
    interrupted: None,
  )
}

/// A Kick Knockdown with the instance id 28673 (unit 7's first) that a creature holds
/// until `ends_at_ms`.
pub fn kick_landed(ends_at_ms ends_at_ms: Int) -> strike_tell.ControlLanded {
  ControlLanded(
    tell: kick_knockdown(instance_id: 28_673),
    ends_at_ms: lasts.EndsAtMs(ms: ends_at_ms),
    interrupted: None,
  )
}

/// The same Knockdown held with no timer, until its cast's node ends.
pub fn kick_landed_until_removed() -> strike_tell.ControlLanded {
  ControlLanded(
    ..kick_landed(ends_at_ms: 0),
    ends_at_ms: lasts.EndsUntilRemoved,
  )
}

/// A state of any kind a test strike carries, held for `duration_ms` from its landing:
/// the row is made up for the kind (no kit row names it), so a test takes what the
/// creature does from the client's tables, never from this row. The effect id is 0.
pub fn holding(
  state state: CrowdControlState,
  duration_ms duration_ms: Int,
  instance_id instance_id: Int,
) -> strike_tell.ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 0,
    instance_id:,
    row: Row(
      state:,
      delay_ms: 0,
      lasts: lasts.For(duration_ms:),
      armor_removed: 1,
    ),
    throw: None,
  )
}

/// The same state of any kind with a row that lasts until removed (no timer, flags bit 2).
pub fn holding_until_removed(
  state state: CrowdControlState,
  instance_id instance_id: Int,
) -> strike_tell.ControlTell {
  let tell = holding(state:, duration_ms: 0, instance_id:)
  ControlTell(..tell, row: Row(..tell.row, lasts: lasts.UntilRemoved))
}
