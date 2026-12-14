//// What each ability of a class's bag must do, read from the client's raw rows: the cast time
//// and the cooldown of the tier-1 Spell4 row, whom the Spell4TargetMechanics row says it is
//// cast at, and the effect types of its Spell4Effects rows. The server's spell plan is never
//// read, so a plan that disagrees with the client's tables shows as a difference.

import bots/sitting_bot/ability.{type Choice}
import genesis_prime/data/message/cast_result.{type CastResult}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/target_mechanic.{type Kind}
import gleam/option.{type Option}

/// One ability of a class, as the client's rows give it.
pub type Expected {
  Expected(
    class_id: Int,
    level: Int,
    spell4_base_id: Int,
    spell4_id: Int,
    name: String,
    cast_time_ms: Int,
    cooldown_ms: Int,
    kind: Kind,
    effect_types: List(Int),
    second_press: Option(CastResult),
  )
}

/// Why an ability has no expectation.
pub type Failure {
  NoTierOneRow(spell4_base_id: Int)
  NoTargetMechanic(spell4_base_id: Int)
}

/// The expectation of each choice, or the first row the tables lack.
pub fn of_choices(
  tables _tables: table_store.Tables,
  choices _choices: List(Choice),
) -> Result(List(Expected), Failure) {
  panic as "the expectation is built from the raw rows in a later commit"
}

/// How many slots the bag of the abilities at this level holds: each ability the level has
/// given, and the Recall item.
pub fn bag_slots(
  abilities _abilities: List(Expected),
  level _level: Int,
) -> Int {
  panic as "the bag count is built in a later commit"
}

/// How long the bot waits after a press before the next: the longest cast time and cooldown
/// of the class's raw rows, so no cooldown of the class still runs.
pub fn recovery_ms(abilities _abilities: List(Expected)) -> Int {
  panic as "the wait is built in a later commit"
}
