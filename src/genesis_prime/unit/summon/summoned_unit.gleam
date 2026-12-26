//// A player unit's side of its summons: each bot that is out, its step
//// (genesis_prime/unit/summon/bot_step) and its timer, and the frames the owner's client is
//// told of a pet. The summon rule (genesis_prime/shared/spell/summon) says which are out.
////
//// ```
//// Made(summon) ─▶ added ─▶ 0x262 (type 24), 0x68      Gone(summon) ─▶ removed ─▶ 0x77f, 0x355
//// ```

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/shared/spell/summon.{type Key, type Summon}
import genesis_prime/shared/unit/unit_news.{type Pet}
import genesis_prime/unit/summon/bot_step

/// One bot that is out: its summon, its step and the slot its timer is kept in.
pub type Running {
  Running(summon: Summon, bot: bot_step.Bot, slot: Int)
}

/// The bots that are out, and how many casts the unit's bots have made, which the next cast
/// id is made from.
pub opaque type State {
  State(bots: List(Running), casts: Int)
}

/// No bot.
pub fn new() -> State {
  State(bots: [], casts: 0)
}

/// The state with the bot of `summon`, which stands at `place`.
pub fn added(
  state state: State,
  summon _summon: Summon,
  place _place: Place,
) -> State {
  state
}

/// The state without the bot of the summon `key`.
pub fn removed(state state: State, key _key: Key) -> State {
  state
}

/// The bot whose timer `timer` is, and none for a timer of no bot that is out.
pub fn timer_bot(
  state _state: State,
  timer _timer: TimerId,
) -> Result(Running, Nil) {
  Error(Nil)
}

/// What the owner's client is told when a bot appears: the unit and then the pet.
pub fn made_frames(summon _summon: Summon, pet _pet: Pet) -> List(Frame) {
  []
}

/// What the owner's client is told when a bot goes: the pet and then the unit.
pub fn gone_frames(summon _summon: Summon) -> List(Frame) {
  []
}
