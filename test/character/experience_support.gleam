//// What the experience tests share: a player of a level and experience in the world,
//// the credit of a kill told to it, and what a step writes of the credit. The
//// expected values are in the tests, each from the client's rows.

import genesis_prime/character/experience.{
  type Credited, type Progress, GainSent,
}
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/experience_gained.{type ExperienceGained}
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed
import genesis_prime/data/message/unit_stat_level.{UnitStatLevel}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/map/message.{Left}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange.{AskStore, FromGame} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/unit/exchange.{type Request, FromMap, SentByKill}
import gleam/list
import gleam/option.{type Option}
import shared/creature/spawn_support
import support/character_tables
import support/game_connection_support as support
import support/kill_credit_support
import support/place_support

/// The unit id of the creature the credits name.
pub const creature_unit_id = 7

/// What the rule credits a player holding this progress for a kill of a creature of this Creature2
/// row and level, the creature with no faction (Faction2 0), which no experience rule reads.
pub fn credited_by_rule(
  progress progress: Progress,
  creature_id creature_id: Int,
  creature_level creature_level: Int,
) -> Credited {
  let tables = character_tables.shared()
  experience.credited(
    progress:,
    base: experience.kill_gain(
      credit: Credit(
        unit_id: creature_unit_id,
        creature_id: Creature2Id(creature_id),
        faction_id: Faction2Id(0),
        level: creature_level,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit_support.paid_in_full(),
        checklist_index: 0,
      ),
      player_level: progress.level,
      tables:,
      numbers: spawn_support.numbers,
    ),
    unit_id: creature_unit_id,
    tables:,
  )
}

/// The 0x1ac effect of a kill: `gain` in all, `rest` of it taken from the pool, kind 2 (a kill)
/// and the creature's unit as the source.
pub fn kill_effect(gain gain: Int, rest rest: Int) -> experience.Effect {
  GainSent(gain:, rest:, kind: 2, unit_id: creature_unit_id)
}

/// The tests' player as a character of this level, in the world with the
/// experience its last save kept (`None` for none: the least of its level).
pub fn entered_at(
  level level: Int,
  saved_experience saved_experience: Option(Int),
) -> game_connection.State {
  support.entered_holding(
    in_character_select: support.in_select(),
    character: store.Character(..support.world_character(), level:),
    saved_experience:,
  ).0
}

/// The credit of a kill of a creature of this Creature2 row and level, told to the
/// unit `address`. The creature has no faction (Faction2 0), which
/// no experience rule reads.
pub fn credited_in(
  state state: game_connection.State,
  address address: UnitAddress,
  creature_id creature_id: Int,
  level level: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  credited_of_faction(state:, address:, creature_id:, faction_id: 0, level:)
}

/// The credit of a kill of a creature of this Creature2 row, Faction2 and level,
/// told to the unit `address`.
pub fn credited_of_faction(
  state state: game_connection.State,
  address address: UnitAddress,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
  level level: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.feed(
    state:,
    event: support.for_unit(
      address:,
      sent: SentByKill(Credit(
        unit_id: creature_unit_id,
        creature_id: Creature2Id(creature_id),
        faction_id: Faction2Id(faction_id),
        level:,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit_support.paid_in_full(),
        checklist_index: 0,
      )),
    ),
  )
}

/// The credit told for the player's own first stay.
pub fn credited(
  state state: game_connection.State,
  creature_id creature_id: Int,
  level level: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  credited_in(state:, address: support.own_address(), creature_id:, level:)
}

/// The player camping out of the world: the state in character select, and the
/// experience and level the camp's save asks the store to keep.
pub fn camped(
  state state: game_connection.State,
) -> #(game_connection.State, Int, Int) {
  let #(state, request) = camped_saving(state:)
  let store.SavePlace(experience:, level:, ..) = request
  #(state, experience, level)
}

/// The player camping out of the world: the state in character select, and the move
/// the camp's end asks the store to make.
pub fn camped_saving(
  state state: game_connection.State,
) -> #(game_connection.State, store.MoveRequest) {
  let #(state, _) =
    support.read(state:, bytes: support.camp_request_message(True))
  let #(state, taken) =
    support.read(state:, bytes: support.camp_finished_message())
  let assert AskStore(store.Move(request)) = support.ask_request(taken)
    as "the camp's end asks the store to save the place"
  let #(state, taken) =
    support.answer(state:, taken:, outcome: support.place_saved())
  let #(state, _) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  #(state, request)
}

/// The 0x1ac messages a step writes to the player's client, in order.
pub fn gains(taken taken: ConnectionStep(Request)) -> List(ExperienceGained) {
  support.decoded(
    support.heard(taken, support.keyed()),
    experience_gained.message_id,
    experience_gained.decode,
  )
}

/// The levels a step writes to the player's client as 0x938 of stat 10, each
/// with the unit it names.
pub fn level_writes(taken taken: ConnectionStep(Request)) -> List(#(Int, Int)) {
  support.decoded(
    support.heard(taken, support.keyed()),
    0x0938,
    unit_stat_changed.decode,
  )
  |> list.filter_map(fn(message: unit_stat_changed.UnitStatChanged) {
    case message.change {
      unit_stat_change.Level(UnitStatLevel(value:)) ->
        Ok(#(message.unit_id, value))
      unit_stat_change.Shield(..)
      | unit_stat_change.InterruptArmor(..)
      | unit_stat_change.Absorption(..)
      | unit_stat_change.Sheathed(..) -> Error(Nil)
    }
  })
}
