//// What the tests of the unit's taker (genesis_prime/unit/take) share: a Dominion Spellslinger of
//// level 1 started, begun and taken inputs by the committed rows.

import character/world_entry_support
import genesis_prime/character/last_message
import genesis_prime/data/message/client_control_echoed
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/platform/step/step.{type Address, Now}
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_casts.{ViewTarget}
import genesis_prime/shared/unit/unit_news.{type PeerNews}
import genesis_prime/unit/cast/state.{Told} as cast_state
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_life
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/start.{type Arrival, ArrivesFromPlay, UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option
import gleam/set
import shared/quest/prerequisite_support
import tools/open_wait
import unit/cast/cast_support
import unit/life/player_life_support

pub fn the_unit_settings() -> UnitSettings {
  world_entry_support.unit_settings()
}

/// A Dominion Spellslinger of level 1 that is started and not begun.
pub fn entering() -> unit_state.State {
  entering_by(arrival: ArrivesFromPlay)
}

/// The same unit started the way `arrival` says: a play from character select or a join from inside the world.
pub fn entering_by(arrival arrival: Arrival) -> unit_state.State {
  started(class_id: 4, level: 1, arrival:)
}

fn started(
  class_id class_id: Int,
  level level: Int,
  arrival arrival: Arrival,
) -> unit_state.State {
  let #(start, placement) = world_entry_support.start_inputs(class_id:, level:)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, arrival:),
      placement:,
      unit_settings: the_unit_settings(),
    )
    as "the tables hold the level's rows"
  unit
}

/// The quest copy the unit starts with, which a `Begin` here gives it again.
pub fn loaded_quests() -> copy.Quests {
  entering().copies.quests
}

pub fn the_character() -> CharacterAddress {
  let #(start, _) = world_entry_support.start_inputs(class_id: 4, level: 1)
  start.character
}

/// The same unit begun, with no block.
pub fn entered() -> unit_state.State {
  entered_as(class_id: 4, level: 1)
}

/// A Dominion character of this class and level, its unit started by a play from character
/// select and begun with no block.
pub fn entered_as(
  class_id class_id: Int,
  level level: Int,
) -> unit_state.State {
  let #(start, _) = world_entry_support.start_inputs(class_id:, level:)
  let #(unit, _) =
    unit_entry.begin(
      state: started(class_id:, level:, arrival: ArrivesFromPlay),
      from: start.character,
      block: [],
      unit_settings: the_unit_settings(),
      now: world_entry_support.now(),
    )
  unit
}

pub fn take(
  state state: unit_state.State,
  input input: unit_input.Input,
) -> #(unit_state.State, List(Out)) {
  take_at(state:, input:, monotonic_ms: 0)
}

/// The same taken when the unit's monotonic clock reads `monotonic_ms`.
pub fn take_at(
  state state: unit_state.State,
  input input: unit_input.Input,
  monotonic_ms monotonic_ms: Int,
) -> #(unit_state.State, List(Out)) {
  take_under(state:, input:, monotonic_ms:, unit_settings: the_unit_settings())
}

/// The same taken under the settings given, for a test whose rows are the client's own.
pub fn take_under(
  state state: unit_state.State,
  input input: unit_input.Input,
  monotonic_ms monotonic_ms: Int,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  unit_take.take(
    state:,
    unit_settings:,
    now: Now(..world_entry_support.now(), monotonic_ms:),
    input:,
  )
}

/// The unit after the client's echo of the placement's value.
pub fn echoed(
  unit unit: unit_state.State,
  value value: Int,
  unit_settings unit_settings: UnitSettings,
) -> unit_state.State {
  take_under(
    state: unit,
    monotonic_ms: 0,
    unit_settings:,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        movement: intent_unit.ControlEchoed(
          echoed: client_control_echoed.ClientControlEchoed(echo_value: value),
        ),
      ),
    ),
  ).0
}

/// The unit after it takes, one after the other at `monotonic_ms`, the news that creatures' and players' owners sent
/// it, as the map relays it to the viewer.
pub fn with_news(
  state state: unit_state.State,
  news news: List(PeerNews),
  monotonic_ms monotonic_ms: Int,
) -> unit_state.State {
  list.fold(news, state, fn(unit, peer) {
    take_at(
      state: unit,
      input: unit_input.Sent(
        address: unit.address,
        sent: exchange.SentByPeer(news: peer),
      ),
      monotonic_ms:,
    ).0
  })
}

/// What the unit does after an input it has taken (`unit_take.settled`): the casts whose
/// persistence stopped holding end, and each creature is told.
pub fn settled(
  state state: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  settled_at(state:, monotonic_ms: world_entry_support.now().monotonic_ms)
}

/// `settled` at the monotonic time `monotonic_ms`.
pub fn settled_at(
  state state: unit_state.State,
  monotonic_ms monotonic_ms: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take.settled(
    state:,
    unit_settings: the_unit_settings(),
    now: Now(..world_entry_support.now(), monotonic_ms:),
  )
}

/// The life of a player that enters at the health a save kept (`saved`), at the maximum of a
/// level-1 Spellslinger.
pub fn life_entering(saved saved: option.Option(Int)) -> player_life.Life {
  player_life.entering(
    saved:,
    max_health: 736,
    shield: 450,
    regeneration: player_life_support.regeneration,
    place: player_life_support.place(),
  ).0
}

/// A prerequisite of the unit's world that fails while the player is stealthed (type 116,
/// comparison 2 passes for a unit that is not: `Prerequisite.prerequisiteTypeId.116`).
pub const sight_planted = 900_001

/// The creature the planted record says was told the player's cast.
pub const creature_told_of_the_cast = 9

/// The rules with the planted prerequisite on the unit's world.
pub fn unit_settings_with_sight(unit unit: unit_state.State) -> UnitSettings {
  UnitSettings(
    ..the_unit_settings(),
    visibility: dict.from_list([
      #(unit.map.world_id, [
        visibility.of_no_unit(
          prerequisite_support.single(id: sight_planted, condition: #(
            116,
            2,
            0,
            0,
          )),
        ),
      ]),
    ]),
  )
}

/// `unit` holding a hiding cast whose persistence (in combat) has stopped holding, a creature
/// told its view of that cast, and the sight the cast's stealth hid it from: the cast's id and
/// the unit. The creature's record and the hidden sight are planted: the rule makes neither
/// from a self-only stealth cast, and the order of the after leaves needs both to show. Its
/// after leaves end the cast, tell the creature, and recheck the sight.
pub fn hiding_past_its_persistence(
  unit unit: unit_state.State,
) -> #(Int, unit_state.State) {
  let #(casting, pressed) =
    cast_support.press_by(
      plans: cast_support.plans_of([cast_support.hiding_while_in_combat()]),
      state: cast_state.new(),
      caster: cast_support.caster_in_combat(in_combat: True),
      bag: 11,
      at: 1000,
    )
  let buff = cast_support.pressed_id(effects: pressed)
  let told =
    Told(
      life: 1,
      target: ViewTarget(
        unit_id: creature_told_of_the_cast,
        count: 1,
        effects: [],
      ),
    )
  #(
    buff,
    unit_state.State(
      ..unit,
      cast: cast_state.State(
        ..casting,
        creature_told: dict.from_list([
          #(#(buff, creature_told_of_the_cast), told),
        ]),
      ),
      hidden: set.from_list([
        visibility.EveryUnit(PrerequisiteId(sight_planted)),
      ]),
    ),
  )
}

/// The mail that begins the unit of `the_character`, with no block and the loaded quests.
pub fn begin_mail() -> Mail {
  mail.FromHost(
    unit_message.FromCharacterTold(unit_message.Begin(
      from: the_character(),
      block: [],
      quests: loaded_quests(),
    )),
  )
}

/// The mail with which the host of `the_character` ends the unit's stay.
pub fn leave_mail() -> Mail {
  mail.FromHost(
    unit_message.FromCharacterTold(unit_message.Leave(from: the_character())),
  )
}

/// The first message a unit sends its character that is a unit's last (`last_message.Last`),
/// taken from `sink` in the order the unit sent them.
pub fn last_message_in(sink sink: Subject(#(Address, Outgoing))) -> Outgoing {
  let #(_, sent) =
    open_wait.received(from: sink, what: "the unit's last message")
  case sent {
    mail.ToCharacter(message:, ..) ->
      case last_message.for_link(message:) {
        Ok(last_message.Last(..)) -> sent
        Ok(last_message.Took(..)) | Error(Nil) -> last_message_in(sink:)
      }
    _ -> last_message_in(sink:)
  }
}
