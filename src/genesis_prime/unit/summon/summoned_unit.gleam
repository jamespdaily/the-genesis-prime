//// A player unit's side of its summons: each bot that is out, its step
//// (genesis_prime/unit/summon/bot_step) and its timer, and what the owner's client is told
//// of a pet. The summon rule (genesis_prime/shared/spell/summon) says which are out.
////
//// ```
//// Made(summon) ─▶ added ─▶ 0x262 (type 24), 0x68      Gone(summon) ─▶ removed ─▶ 0x77f, 0x355
//// ```
////
//// The client adds a pet by 0x68 alone and only when its unit exists, and takes one from its
//// pets by 0x77f alone (`opcode.0x68`, `0x1403b6de0.pets`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/pet_added.{PetAdded}
import genesis_prime/data/message/pet_removed.{PetRemoved}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/summon.{type Key, type Summon}
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{type Pet, Pet}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/summon/bot_step
import genesis_prime/unit/summon/pet_order
import gleam/list
import gleam/option.{type Option, None}
import gleam/result
import gleam/set.{type Set}

/// One bot that is out: its summon, the pet it was made as, whose level and health it keeps,
/// its step, the slot its timer is kept in, its orders and whether its next step first stops
/// it where it is.
pub type Running {
  Running(
    summon: Summon,
    pet: Pet,
    bot: bot_step.Bot,
    slot: Int,
    orders: pet_order.Orders,
    halt: Bool,
  )
}

/// What a button of a pet bar does.
pub type Button {
  AttackButton
  StopButton
  DismissAllButton
  DismissButton
  GoToButton(spell4_id: Spell4Id)
}

/// The bots that are out, how many casts the unit's bots have made, which the next cast id
/// is made from, and whether the server placed the owner since the bots last stepped.
pub opaque type State {
  State(bots: List(Running), casts: Int, jumped: Bool)
}

/// The timer of the bot in slot 0; the slot 1's is the next id. The numbers are none of the
/// connection's (genesis_prime/connection/state), since the test driver runs both processes'
/// timers side by side.
const first_timer = 50

/// The stances a pet may take and the one it starts in. A guess: no record holds what the
/// client's server sends.
const valid_stances = 0x1f

const first_stance = 0x01

/// No bot.
pub fn new() -> State {
  State(bots: [], casts: 0, jumped: False)
}

/// The bots that are out, in the order they were made.
pub fn bots(state state: State) -> List(Running) {
  state.bots
}

/// The state with the bot of `summon`, made as `pet`, which stands at the pet's place.
pub fn added(state state: State, summon summon: Summon, pet pet: Pet) -> State {
  let slot = case list.any(state.bots, fn(one) { one.slot == 0 }) {
    False -> 0
    True -> 1
  }
  let running =
    Running(
      summon:,
      pet:,
      bot: bot_step.new(place: pet.place),
      slot:,
      orders: pet_order.new(),
      halt: False,
    )
  State(..state, bots: list.append(state.bots, [running]))
}

/// The state without the bot of the summon `key`.
pub fn removed(state state: State, key key: Key) -> State {
  State(
    ..state,
    bots: list.filter(state.bots, fn(one) { one.summon.key != key }),
  )
}

/// The bot of the unit `unit_id`, when one is out.
pub fn bot(state state: State, unit_id unit_id: Int) -> Result(Running, Nil) {
  list.find(state.bots, fn(one) { one.summon.unit_id == unit_id })
}

/// The timer of a bot.
pub fn timer(running running: Running) -> TimerId {
  TimerId(first_timer + running.slot)
}

/// Whether the timer is one a bot waits on.
pub fn owns(timer timer: TimerId) -> Bool {
  timer == TimerId(first_timer) || timer == TimerId(first_timer + 1)
}

/// The state with this bot's step replaced.
pub fn stepped(
  state state: State,
  running running: Running,
  bot bot: bot_step.Bot,
) -> State {
  State(
    ..state,
    bots: list.map(state.bots, fn(one) {
      case one.summon.key == running.summon.key {
        True -> Running(..one, bot:)
        False -> one
      }
    }),
  )
}

/// The id the next cast of a bot of the unit `owner` takes.
pub fn next_cast_id(state state: State, owner owner: Int) -> Int {
  unit_id_range.bot_cast_id(owner:, count: state.casts)
}

/// The state once a bot's cast took the next id.
pub fn cast_taken(state state: State) -> State {
  State(..state, casts: state.casts + 1)
}

/// The server placed the owner: each bot is placed beside them at its next step.
pub fn jumped(state state: State) -> State {
  State(..state, jumped: state.bots != [])
}

/// Whether the owner was placed since the last step, and the state that has taken it.
pub fn jump_taken(state state: State) -> #(State, Bool) {
  #(State(..state, jumped: False), state.jumped)
}

/// Why the create of a bot's unit cannot be made from its creature's rows.
pub type PetError {
  NoCreatureRow
  NoHealthAtLevel
  NoDisplay
}

/// The row a bot's create lacks, for its log line.
pub fn pet_error_text(error error: PetError) -> String {
  case error {
    NoCreatureRow -> "Creature2 holds no row of it"
    NoHealthAtLevel -> "it has no health at this level"
    NoDisplay -> "its display group holds no display"
  }
}

/// The bot of `summon` as its create needs it, at `place`, at its owner's level: its
/// creature's own health at that level and the first display of its creature's group. It
/// takes its owner's faction, a guess.
pub fn pet_of(
  tables tables: table_store.Tables,
  summon summon: Summon,
  owner_unit_id owner_unit_id: Int,
  level level: Int,
  faction_id faction_id: Int,
  place place: Place,
) -> Result(Pet, PetError) {
  let creature_id = summon.bot.creature_id
  use row <- result.try(
    creature2.get(tables, creature_id)
    |> result.replace_error(NoCreatureRow),
  )
  use health <- result.try(
    spawn.health_at(tables:, row:, level:)
    |> result.replace_error(NoHealthAtLevel),
  )
  use display_info_id <- result.map(
    spawn.group_display(tables:, group: row.creature2_display_group_id)
    |> result.replace_error(NoDisplay),
  )
  Pet(
    owner_unit_id:,
    creature_id:,
    health:,
    level:,
    display_info_id:,
    faction_id:,
    place:,
  )
}

/// The button of the set the server puts on the bar, in this slot.
pub fn button(
  tables _tables: table_store.Tables,
  bar _bar: Int,
  slot _slot: Int,
) -> Result(Button, Nil) {
  Error(Nil)
}

/// The command of a press of a pet command button (0x73).
pub fn command(
  state _state: State,
  tables _tables: table_store.Tables,
  bar _bar: Int,
  slot _slot: Int,
) -> Result(Button, Nil) {
  Error(Nil)
}

/// The bot a press of its own button dismisses (0x68a).
pub fn own_dismiss(
  state _state: State,
  tables _tables: table_store.Tables,
  bar _bar: Int,
  slot _slot: Int,
) -> Result(Int, Nil) {
  Error(Nil)
}

/// The spell of a press of a button that places it on the ground (0x96).
pub fn go_to_spell(
  state _state: State,
  tables _tables: table_store.Tables,
  bar _bar: Int,
  slot _slot: Int,
) -> Result(Spell4Id, Nil) {
  Error(Nil)
}

/// The creatures the owner may attack.
pub fn foes(
  picture _picture: shown.Picture,
  faction _faction: PlayerFaction,
  owner_unit_id _owner_unit_id: Int,
  fighters _fighters: List(#(Int, Int)),
  strikers _strikers: Set(Int),
  now_ms _now_ms: Int,
) -> List(pet_order.Foe) {
  []
}

/// The owner pressed Attack with `held` as its target.
pub fn attack_pressed(
  state state: State,
  held _held: Option(Int),
  foes _foes: List(pet_order.Foe),
) -> State {
  state
}

/// The owner pressed Stop with `held` as its target.
pub fn stop_pressed(state state: State, held _held: Option(Int)) -> State {
  state
}

/// The owner placed Go To at `point`.
pub fn go_to(state state: State, point _point: Place) -> State {
  state
}

/// The owner picked a stance for the pet `unit_id`, or for all of them for 0.
pub fn stance_picked(
  state state: State,
  unit_id _unit_id: Int,
  bits _bits: Int,
  now_ms _now_ms: Int,
) -> #(State, List(Frame), Option(String)) {
  #(state, [], None)
}

/// What the owner's client is told when a bot appears: the unit and then the pet.
pub fn made_frames(
  state _state: State,
  summon summon: Summon,
  pet pet: Pet,
  server_time_ms server_time_ms: Int,
) -> List(Frame) {
  let added =
    bit_stream.must(
      PetAdded(
        unit_id: summon.unit_id,
        spell4_id: summon.spell4_id.value,
        valid_stances:,
        stance: first_stance,
      ),
      pet_added.encode,
    )
  [
    pet_unit.create_frame(unit_id: summon.unit_id, pet:, server_time_ms:),
    Frame(message_id: pet_added.message_id, body: added),
  ]
}

/// What the owner's client is told when a bot goes: the pet and then the unit.
pub fn gone_frames(state _state: State, summon summon: Summon) -> List(Frame) {
  let removed =
    bit_stream.must(PetRemoved(unit_id: summon.unit_id), pet_removed.encode)
  [
    Frame(message_id: pet_removed.message_id, body: removed),
    unit_frame.unit_removed_frame(unit_id: summon.unit_id),
  ]
}
