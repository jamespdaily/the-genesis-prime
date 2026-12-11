//// The client's request for the fanfare of a level on the game connection
//// (genesis_prime/unit/spell/level_up): the rule decides, and this starts the cast of the level's
//// tier of the Level Up spell from the player's own unit, written to the player and told to
//// its viewers as any cast of the cast rule is (genesis_prime/unit/spell/casting), or
//// writes a debug line for a level with no fanfare. A refusal ends the connection with the
//// sentence the rule gives.

import genesis_prime/data/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/platform/step/step.{type Now, LogDebug}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/level_up
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/option.{None}

/// What the 0x07A5 taken from inside 0x038C with the player in the world does.
pub fn take_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: ReplayLevelUp,
) -> #(unit_state.State, List(Out)) {
  case
    level_up.take(
      fanfares: unit_settings.level_ups(unit_settings:),
      player_level: unit_state.level_of(entered:),
      asked:,
    )
  {
    Ok(level_up.NoFanfare(level:)) -> #(entered, [
      out.Log(level: LogDebug, text: level_up.describe_no_fanfare(level:)),
    ])
    Ok(level_up.Fanfare(spell:)) -> {
      let #(started, decided) =
        cast.level_up_started(
          cast: entered.cast,
          caster: connection_casting.caster_of(
            tables: unit_settings.tables,
            entered:,
          ),
          spell:,
          now:,
        )
      connection_casting.cast_effects(
        entered: connection_casting.with_cast(entered:, cast: started),
        unit_settings:,
        now:,
        effects: decided,
      )
    }
    Error(refusal) -> #(entered, [
      out.End(text: level_up.describe(refusal:), notice: None),
    ])
  }
}
