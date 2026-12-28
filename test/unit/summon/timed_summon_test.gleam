//// A summon with a time: the Esper's Geist (Spell4 36155, tier 9 55895), the Stalker's False
//// Retreat marker (39246) and the Esper's Fade Out illusion (54324), from the press to the
//// unit's end. How long each lives is its row's delayTime and durationTime (Spell4Effects
//// 74415, 133406, 85571 and 134428).

import character/world_entry_support
import genesis_prime/data/message/pet_added
import genesis_prime/data/table/id.{Creature2Id, Spell4BaseId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{LogError, Now, TimerId}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/summon.{type Summon}
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/bot_step
import genesis_prime/unit/summon/drive
import genesis_prime/unit/summon/summoned_unit
import genesis_prime/unit/tell as unit_tell
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/game_connection_support as connection_support
import support/pet_support
import support/spell_tables
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support as support

/// A summon spell, its Spell4Base and the time its unit lives.
type Timed {
  Timed(spell4_id: Int, base: Int, life_ms: Int)
}

const geist = Timed(36_155, 21_743, 15_000)

const geist_tier_9 = Timed(55_895, 21_743, 15_050)

const marker = Timed(39_246, 23_587, 5000)

const illusion = Timed(54_324, 19_190, 4010)

const all = [geist, geist_tier_9, marker, illusion]

/// The Geist's buff, "less damage taken".
const geist_buff = 70_277

fn caster(timed: Timed) -> cast_state.Caster {
  let bases = [Spell4BaseId(timed.base)]
  cast_state.Caster(..support.caster(), abilities: bases, book: bases)
}

/// The spell's plan with no cooldown. The client's cooldowns of 25 and 30 s are longer than
/// the units live, so only a reset would bring a second cast while the first unit is out:
/// they are taken off to show what the rule does then.
fn plans(timed: Timed) -> spell_plan.Plans {
  let spell = spell_tables.client_spell(timed.spell4_id)
  support.plans_of([
    spell_plan.Spell(..spell, cooldown_ms: 0, cooldown_groups: []),
  ])
}

fn press(
  state: cast_state.State,
  timed: Timed,
  at ms: Int,
) -> #(cast_state.State, List(cast_state.Effect)) {
  support.press_as(
    plans: plans(timed),
    state:,
    caster: caster(timed),
    bag: 0,
    at: ms,
  )
}

fn made(effects: List(cast_state.Effect)) -> List(Summon) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.SummonMade(summon:) -> Ok(summon)
      _ -> Error(Nil)
    }
  })
}

fn gone(effects: List(cast_state.Effect)) -> List(Summon) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.SummonGone(summon:) -> Ok(summon)
      _ -> Error(Nil)
    }
  })
}

/// Whether a cast of the spell is on the caster.
fn holds(state: cast_state.State, spell4_id: Int) -> Bool {
  list.any(cast_state.views(cast: state, caster_unit_id: 7), fn(view) {
    view.spell4_id.value == spell4_id
  })
}

/// The state and the one summon of a press at 1 s.
fn summoned(timed: Timed) -> #(cast_state.State, Summon) {
  let #(state, effects) = press(cast_state.new(), timed, at: 1000)
  let assert [one] = made(effects)
    as { "Spell4 " <> int.to_string(timed.spell4_id) <> " makes one unit" }
  #(state, one)
}

/// What the unit does at the end of each input: the summons and persistences whose casts are
/// over end (`cast.persisted`).
fn persisted(
  state: cast_state.State,
  timed: Timed,
  at ms: Int,
) -> #(cast_state.State, List(cast_state.Effect)) {
  cast.persisted(
    cast: state,
    caster: caster(timed),
    now: support.at(ms:),
    place_of: fn(_) { Error(Nil) },
  )
}

/// A press at 1 s, the timers it starts run to `until_ms` and the unit's last step there.
fn run(
  timed: Timed,
  until_ms until_ms: Int,
) -> #(cast_state.State, List(cast_state.Effect)) {
  let #(state, effects) = press(cast_state.new(), timed, at: 1000)
  let #(state, _) =
    support.run_timers_until_as(
      caster: caster(timed),
      state:,
      effects:,
      from_ms: 1000,
      until_ms:,
    )
  persisted(state, timed, at: until_ms)
}

pub fn a_timed_summon_ends_with_its_cast_its_owners_death_leaving_and_the_same_spell_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use timed <- list.each(all)
  let why = "Spell4 " <> int.to_string(timed.spell4_id)
  let #(state, one) = summoned(timed)
  // Its cast ends at its time, and no sooner.
  let #(_, effects) = run(timed, until_ms: 999 + timed.life_ms)
  assert gone(effects) == [] as why
  let #(over, effects) = run(timed, until_ms: 1000 + timed.life_ms)
  assert gone(effects) == [one] as why
  // The unit, whose casts are all over, takes it from its owner.
  let #(unit, outs) =
    casting.persisted(
      entered: unit_state.State(..holding([one]), cast: over_cast(timed)),
      unit_settings: world_entry_support.unit_settings(),
      now: support.at(ms: 1000 + timed.life_ms),
    )
  assert summoned_unit.out(unit.summoned) == [] as why
  assert summon.out(cast_state.summons(over)) == [] as why
  assert list.filter_map(outs, fn(each) {
      case each {
        out.Write(frame: Frame(message_id, _)) -> Ok(message_id)
        _ -> Error(Nil)
      }
    })
    == [0x77f, 0x355]
    as why
  // The owner dies, or leaves the map.
  list.each(
    [
      cast.died(cast: state, caster: caster(timed), now: support.at(ms: 2000)),
      cast.owner_left(cast: state, now: support.at(ms: 2000)),
    ],
    fn(ended) {
      let #(after, effects) = ended
      assert gone(effects) == [one] as why
      assert summon.out(cast_state.summons(after)) == [] as why
      assert !holds(after, timed.spell4_id) as why
    },
  )
  // The same spell again, past the global cooldown.
  again(state, timed, one)
}

/// The same button with the unit out. The same spell replaces its unit (a guess, as for a
/// bot). The client's rows give the second press of False Retreat to its return, Spell4
/// 39252, so the marker is neither replaced nor taken.
fn again(state: cast_state.State, timed: Timed, one: Summon) -> Nil {
  let why = "Spell4 " <> int.to_string(timed.spell4_id)
  let #(after, effects) = press(state, timed, at: 3000)
  case timed == marker {
    True -> {
      let assert [#(39_252, _, _), ..] = support.started_told(effects:) as why
      assert gone(effects) == [] as why
      assert made(effects) == [] as why
      assert summon.out(cast_state.summons(after)) == [one] as why
    }
    False -> {
      assert gone(effects) == [one] as why
      let assert [second] = made(effects) as why
      assert summon.out(cast_state.summons(after)) == [second] as why
    }
  }
}

pub fn a_timed_summon_outlasts_an_action_set_change_test() -> Nil {
  use <- owned_test.run(60_000)
  use timed <- list.each(all)
  let #(state, one) = summoned(timed)
  let #(after, effects) =
    cast.action_set_changed(
      cast: state,
      caster: caster(timed),
      bases: set.new(),
      now: support.at(ms: 2000),
    )
  assert gone(effects) == []
  assert summon.out(cast_state.summons(after)) == [one]
}

pub fn the_geists_buff_lasts_its_15_s_with_no_foe_struck_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 70277 stays only while a spell of Spell4Group 487 is on its caster
  // (Prerequisite 29516), and the Geist's summon is one.
  let #(state, _) = press(cast_state.new(), geist, at: 1000)
  let #(state, _) = persisted(state, geist, at: 1000)
  assert holds(state, geist_buff)
    as "the press struck nobody and the buff stays"
  let #(late, _) = run(geist, until_ms: 15_999)
  assert holds(late, geist_buff)
  let #(over, _) = run(geist, until_ms: 16_000)
  assert !holds(over, geist_buff)
}

/// The cast state of a press at 1 s once its timers have run past its time, before the unit's
/// last step.
fn over_cast(timed: Timed) -> cast_state.State {
  let #(state, effects) = press(cast_state.new(), timed, at: 1000)
  support.run_timers_until_as(
    caster: caster(timed),
    state:,
    effects:,
    from_ms: 1000,
    until_ms: 1000 + timed.life_ms,
  ).0
}

/// An Engineer's unit standing where it entered, on which the summon rule's effects are
/// carried out as a go's are.
fn unit() -> unit_state.State {
  let #(entered, _, _, _) =
    connection_support.entered_burst_with_spell_trees(
      class_id: 2,
      level: 50,
      ability: 27_002,
    )
  let assert Some(unit) = unit_driver.unit_of(entered)
  unit
}

fn carried(
  unit: unit_state.State,
  effect: cast_state.Effect,
) -> #(unit_state.State, List(Out)) {
  casting.cast_effects(
    entered: unit,
    unit_settings: world_entry_support.unit_settings(),
    now: support.at(ms: 1000),
    effects: [effect],
  )
}

/// The unit with each summon made on it.
fn holding(summons: List(Summon)) -> unit_state.State {
  list.fold(summons, unit(), fn(unit, summon) {
    carried(unit, cast_state.SummonMade(summon:)).0
  })
}

/// The place `metres` along x from `from`.
fn along(from: Place, metres: Float) -> Place {
  start_place.moved(
    place: from,
    x: start_place.x(from) +. metres,
    y: start_place.y(from),
    z: start_place.z(from),
  )
}

/// The unit whose owner stands at `place`.
fn standing_at(unit: unit_state.State, place: Place) -> unit_state.State {
  unit_state.State(
    ..unit,
    movement: movement.placed(state: unit.movement, place:),
  )
}

/// The unit whose owner the server placed at `place`.
fn placed_by_the_server(
  unit: unit_state.State,
  place: Place,
) -> unit_state.State {
  let unit = standing_at(unit, place)
  unit_state.State(..unit, summoned: summoned_unit.jumped(unit.summoned))
}

/// The turn of the unit's summons at `ms`.
fn settled(
  unit: unit_state.State,
  at ms: Int,
) -> #(unit_state.State, List(Out)) {
  drive.settled(
    entered: unit,
    unit_settings: world_entry_support.unit_settings(),
    now: Now(monotonic_ms: ms, filetime: 0),
  )
}

/// Where the summoned unit `unit_id` stands.
fn place_of(unit: unit_state.State, unit_id: Int) -> Place {
  let assert Ok(running) = summoned_unit.running(state: unit.summoned, unit_id:)
    as "the unit is out"
  bot_step.place(bot: running.bot, now_ms: 2000)
}

pub fn a_geist_and_a_vanity_pet_keep_their_own_timers_and_a_standing_unit_has_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, geist_out) = summoned(geist)
  // A second press on the same state, so that the marker takes the next unit id.
  let #(_, effects) = press(state, marker, at: 2000)
  let assert [marker_out] = made(effects)
  let unit = holding([geist_out, support.vind_pup_summon(), marker_out])
  // The owner runs off, so each unit that follows runs after it and asks to be woken.
  let away = along(movement.place(unit.movement), 10.0)
  let #(_, outs) = settled(standing_at(unit, away), at: 2000)
  let timers =
    list.filter_map(outs, fn(each) {
      case each {
        out.StartTimer(timer:, ..) -> Ok(timer)
        _ -> Error(Nil)
      }
    })
  assert list.sort(timers, fn(one, other) {
      int.compare(timer_number(one), timer_number(other))
    })
    == [TimerId(52), TimerId(53)]
    as "the vanity pet's and the Geist's; the marker waits on none"
  assert list.all(timers, fn(timer) { summoned_unit.owns(timer:) })
}

fn timer_number(timer: step.TimerId) -> Int {
  let TimerId(number) = timer
  number
}

pub fn a_timed_summon_is_told_by_0x262_then_0x68_with_no_stance_and_no_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  use timed <- list.each([geist, marker])
  let #(_, one) = summoned(timed)
  let state =
    summoned_unit.added(
      state: summoned_unit.new(),
      summon: one,
      pet: pet_support.pet(),
    )
  let assert [Frame(0x262, _), Frame(0x68, added)] =
    summoned_unit.made_frames(
      state:,
      summon: one,
      pet: pet_support.pet(),
      server_time_ms: 90_000,
    )
    as "the create and then 0x68 (`opcode.0x68`), with no action bar"
  assert pet_added.decode(added)
    == Ok(pet_added.PetAdded(
      unit_id: one.unit_id,
      spell4_id: timed.spell4_id,
      valid_stances: 0,
      stance: 0x01,
    ))
  assert support.ids(summoned_unit.gone_frames(state:, summon: one))
    == [0x77f, 0x355]
}

pub fn a_standing_unit_stays_where_its_owner_pressed_test() -> Nil {
  use <- owned_test.run(60_000)
  use timed <- list.each([marker, illusion])
  let #(_, one) = summoned(timed)
  let unit = holding([one])
  let pressed_at = movement.place(unit.movement)
  // The owner's client reports a place 30 m on, as after a leap, and then the server
  // places the owner.
  let #(walked, moved) =
    settled(standing_at(unit, along(pressed_at, 30.0)), at: 1500)
  let #(jumped, placed) =
    settled(placed_by_the_server(walked, along(pressed_at, 100.0)), at: 2000)
  assert list.append(moved, placed) == [] as "the unit is told no move"
  assert place_of(jumped, one.unit_id) == pressed_at
}

pub fn a_geist_is_placed_beside_its_owner_after_a_server_jump_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, one) = summoned(geist)
  let unit = holding([one])
  let far = along(movement.place(unit.movement), 100.0)
  let #(jumped, outs) = settled(placed_by_the_server(unit, far), at: 2000)
  assert place_of(jumped, one.unit_id) == far
  assert list.any(outs, fn(each) {
    case each {
      out.TellMap(request:) ->
        case unit_tell.told_to_the_map(request:) {
          Ok(map_message.OwnedNews(
            news: unit_news.PeerNews(
              unit_id:,
              news: unit_news.CreaturePlaced(..),
            ),
            ..,
          )) -> unit_id == one.unit_id
          _ -> False
        }
      _ -> False
    }
  })
    as "its viewers are told where it is"
}

pub fn a_timed_summon_that_cannot_be_made_ends_its_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  use timed <- list.each([geist, marker, illusion])
  let #(state, one) = summoned(timed)
  // A creature id above every row of Creature2.
  let no_creature = summon.Bot(..one.bot, creature_id: Creature2Id(9_999_999))
  let #(unit, outs) =
    carried(
      unit_state.State(..unit(), cast: state),
      cast_state.SummonMade(summon: summon.Summon(..one, bot: no_creature)),
    )
  assert summon.out(cast_state.summons(unit.cast)) == []
    as "no unit is held out that nobody sees"
  assert !holds(unit.cast, timed.spell4_id) as "its cast is over"
  // The Geist's buff needs that cast, so it goes at the unit's last step.
  let #(after, _) = persisted(unit.cast, timed, at: 1000)
  assert cast_state.views(cast: after, caster_unit_id: 7) == []
  assert list.count(outs, fn(each) {
      case each {
        out.Log(level: LogError, ..) -> True
        _ -> False
      }
    })
    == 1
}
