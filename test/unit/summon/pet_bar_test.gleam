//// The pet bars of a player with bots out and what its presses and stances do
//// (genesis_prime/unit/summon/summoned_unit). The client's ActionBarShortcutSet 299 is the
//// command bar and 499 the bar of one pet; the client's button Lua reads a pet's unit id
//// from its bar's value (`0x1406f8230`), and 0x68e and 0x68f carry its stance.

import genesis_prime/data/message/action_bar_shortcuts.{ActionBarShortcuts}
import genesis_prime/data/message/pet_stance_changed.{PetStanceChanged}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/spell/summon
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/shortcut_spell
import genesis_prime/unit/summon/pet_order.{Assist, Passive, Stay}
import genesis_prime/unit/summon/summoned_unit.{
  AttackButton, DismissAllButton, DismissButton, GoToButton, StopButton,
}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/fixture_tables
import support/pet_support
import support/shown_creature_support
import tools/owned_test

pub fn the_pet_bar_sets_hold_the_commands_the_server_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(
    [
      #(1, 0, Ok(AttackButton)),
      #(1, 1, Ok(StopButton)),
      #(1, 2, Ok(DismissAllButton)),
      #(1, 3, Ok(GoToButton(Spell4Id(41_693)))),
      #(1, 4, Error(Nil)),
      #(2, 0, Ok(DismissButton)),
      #(3, 0, Ok(DismissButton)),
      #(2, 1, Error(Nil)),
      #(0, 0, Error(Nil)),
    ],
    fn(row) {
      let #(bar, slot, expected) = row
      assert summoned_unit.button(tables:, bar:, slot:) == expected
    },
  )
}

pub fn the_go_to_spell_plans_from_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let shortcuts = shortcut_spell.shortcuts(tables: fixture_tables.shared())
  let assert Ok(shortcut_spell.Aimed(spell:, aim:)) =
    shortcut_spell.planned_of(shortcuts:, spell4_id: 41_693)
    as "Spell4 41693 plans as a spell placed on the ground"
  assert aim.targeting.kind == target_mechanic.Ground
  assert #(spell.cast_time_ms, spell.cooldown_ms, aim.limits.max, spell.effects)
    == #(0, 500, 45.0, [])
}

/// What the client is told as the bot of `unit_id` appears.
fn made(
  state: summoned_unit.State,
  unit_id: Int,
) -> List(action_bar_shortcuts.ActionBarShortcuts) {
  pet_support.bars(summoned_unit.made_frames(
    state:,
    summon: pet_support.summon(unit_id, 27_002),
    pet: pet_support.pet(),
    server_time_ms: 0,
  ))
}

/// What the client is told as the bot of `unit_id` goes, and the state without it.
fn gone(
  state: summoned_unit.State,
  unit_id: Int,
) -> #(List(action_bar_shortcuts.ActionBarShortcuts), summoned_unit.State) {
  let going = pet_support.summon(unit_id, 27_002)
  #(
    pet_support.bars(summoned_unit.gone_frames(state:, summon: going)),
    summoned_unit.removed(state:, key: going.key),
  )
}

pub fn the_first_bot_shows_the_command_bar_and_the_last_ones_end_clears_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let command_bars = fn(sent: List(action_bar_shortcuts.ActionBarShortcuts)) {
    list.filter(sent, fn(one) { one.bar == 1 })
  }
  assert command_bars(made(pet_support.one_bot(), pet_support.first_bot))
    == [ActionBarShortcuts(1, 299, pet_support.first_bot)]
  assert command_bars(made(pet_support.two_bots(), pet_support.second_bot))
    == []
    as "the second bot leaves the command bar as it is"
  let #(sent, state) = gone(pet_support.two_bots(), pet_support.first_bot)
  assert command_bars(sent) == [] as "a bot is left"
  assert command_bars(gone(state, pet_support.second_bot).0)
    == [ActionBarShortcuts(1, 0, 0)]
}

pub fn each_bot_gets_a_dismiss_bar_with_its_own_unit_id_and_keeps_it_when_the_other_goes_test() -> Nil {
  use <- owned_test.run(10_000)
  let own = fn(sent: List(action_bar_shortcuts.ActionBarShortcuts)) {
    list.filter(sent, fn(one) { one.bar != 1 })
  }
  assert own(made(pet_support.one_bot(), pet_support.first_bot))
    == [ActionBarShortcuts(2, 499, pet_support.first_bot)]
  assert own(made(pet_support.two_bots(), pet_support.second_bot))
    == [ActionBarShortcuts(3, 499, pet_support.second_bot)]
  let #(sent, state) = gone(pet_support.two_bots(), pet_support.first_bot)
  assert own(sent) == [ActionBarShortcuts(2, 0, 0)]
  assert own(gone(state, pet_support.second_bot).0)
    == [ActionBarShortcuts(3, 0, 0)]
    as "the bot that is left keeps its bar"
}

/// The answers to a stance pick, each a unit and its stance.
fn answered(frames: List(Frame)) -> List(#(Int, Int)) {
  list.map(frames, fn(sent) {
    let assert Frame(0x68f, body) = sent as "each answer is a 0x68f"
    let assert Ok(PetStanceChanged(unit_id:, stance:)) =
      pet_stance_changed.decode(body)
      as "a 0x68f of the client's layout"
    #(unit_id, stance)
  })
}

fn stances(state: summoned_unit.State) -> List(pet_order.Stance) {
  list.map(summoned_unit.bots(state:), fn(running) { running.orders.stance })
}

fn choose(
  state: summoned_unit.State,
  unit_id: Int,
  bits: Int,
) -> #(summoned_unit.State, List(#(Int, Int))) {
  let #(state, frames, _) =
    summoned_unit.stance_picked(state:, unit_id:, bits:, now_ms: 0)
  #(state, answered(frames))
}

pub fn a_new_bot_starts_in_assist_whatever_the_others_hold_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = choose(pet_support.one_bot(), pet_support.first_bot, 0x04)
  let state =
    summoned_unit.added(
      state:,
      summon: pet_support.summon(pet_support.second_bot, 26_998),
      pet: pet_support.pet(),
    )
  assert stances(state) == [Passive, Assist]
}

pub fn a_stance_for_all_pets_sets_each_bot_and_answers_each_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, sent) = choose(pet_support.two_bots(), 0, 0x02)
  assert stances(state) == [Stay, Stay]
  assert sent
    == [#(pet_support.first_bot, 0x02), #(pet_support.second_bot, 0x02)]
}

pub fn a_stance_for_another_unit_or_of_no_single_bit_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("another unit", 999, 0x04, Assist, []),
      #("no bit", pet_support.first_bot, 0, Assist, [
        #(pet_support.first_bot, 0x01),
      ]),
      #("two bits", pet_support.first_bot, 0x06, Assist, [
        #(pet_support.first_bot, 0x01),
      ]),
      #("a bit that is no stance", pet_support.first_bot, 0x20, Assist, [
        #(pet_support.first_bot, 0x01),
      ]),
      #("one bit", pet_support.first_bot, 0x04, Passive, [
        #(pet_support.first_bot, 0x04),
      ]),
    ],
    fn(row) {
      let #(name, unit_id, bits, stance, answers) = row
      let #(state, sent) = choose(pet_support.one_bot(), unit_id, bits)
      assert pet_support.orders_of(state, pet_support.first_bot).stance
        == stance
        as name
      assert sent == answers as name
    },
  )
}

pub fn two_bots_keep_their_own_stances_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    choose(pet_support.two_bots(), pet_support.first_bot, 0x10)
  let #(state, second) = choose(state, pet_support.second_bot, 0x08)
  assert stances(state) == [pet_order.Aggressive, pet_order.Defensive]
  assert list.append(first, second)
    == [#(pet_support.first_bot, 0x10), #(pet_support.second_bot, 0x08)]
}

pub fn dismiss_from_the_command_bar_ends_every_bot_and_from_a_bots_bar_that_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert summoned_unit.command(
      state: pet_support.two_bots(),
      tables:,
      bar: 1,
      slot: 2,
    )
    == Ok(DismissAllButton)
  list.each(
    [#(2, pet_support.first_bot), #(3, pet_support.second_bot)],
    fn(row) {
      let #(bar, unit_id) = row
      assert summoned_unit.own_dismiss(
          state: pet_support.two_bots(),
          tables:,
          bar:,
          slot: 0,
        )
        == Ok(unit_id)
    },
  )
}

pub fn a_press_on_a_bar_or_slot_not_shown_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let none = summoned_unit.new()
  let command = fn(state, bar, slot) {
    summoned_unit.command(state:, tables:, bar:, slot:)
  }
  assert command(none, 1, 0) == Error(Nil) as "no bot"
  assert command(pet_support.one_bot(), 2, 0) == Error(Nil) as "a bot's bar"
  assert command(pet_support.one_bot(), 1, 3) == Error(Nil)
    as "Go To is a placed press"
  assert command(pet_support.one_bot(), 1, 11) == Error(Nil) as "an empty slot"
  assert command(pet_support.one_bot(), 1, 0) == Ok(AttackButton)
  let dismiss = fn(state, bar, slot) {
    summoned_unit.own_dismiss(state:, tables:, bar:, slot:)
  }
  assert dismiss(none, 2, 0) == Error(Nil)
  assert dismiss(pet_support.one_bot(), 3, 0) == Error(Nil)
    as "no bot on that bar"
  assert dismiss(pet_support.one_bot(), 1, 0) == Error(Nil) as "the command bar"
  assert dismiss(pet_support.one_bot(), 2, 1) == Error(Nil) as "an empty slot"
  assert dismiss(pet_support.one_bot(), 2, 0) == Ok(pet_support.first_bot)
  let placed = fn(state, bar, slot) {
    summoned_unit.go_to_spell(state:, tables:, bar:, slot:)
  }
  assert placed(none, 1, 3) == Error(Nil)
  assert placed(pet_support.one_bot(), 1, 0) == Error(Nil)
    as "Attack is not placed"
  assert placed(pet_support.one_bot(), 1, 3) == Ok(Spell4Id(41_693))
}

/// The summon rule with one bot out, and the pet bar's side of it with an Attack order held.
fn ordered() -> #(summon.State, summoned_unit.State) {
  let going = pet_support.summon(pet_support.first_bot, 27_002)
  let #(rule, _) =
    summon.step(state: summon.new(), input: summoned(going, going.key.cast_id))
  let assert [out] = summon.summons(state: rule) as "the bot is out"
  let held =
    summoned_unit.added(
      state: summoned_unit.new(),
      summon: out,
      pet: pet_support.pet(),
    )
  let assert shown.ShownCreature(..) as creature =
    shown_creature_support.a_creature(
      at: pet_support.here(5.0, 0.0),
      face: None,
      faced_yaw: None,
    )
  let state =
    summoned_unit.attack_pressed(
      state: held,
      held: Some(50),
      picture: dict.from_list([#(50, shown.ShownCreature(..creature, life: 1))]),
      faction: player_faction.Exile,
      owner_unit_id: pet_support.owner_unit_id,
    )
  assert pet_support.orders_of(state, out.unit_id).attack
    == Some(pet_order.Ordered(50, 1))
    as "the order is held while the bot is out"
  #(rule, state)
}

fn summoned(bot: summon.Summon, cast_id: Int) -> summon.Input {
  summon.Summoned(
    owner: pet_support.owner_unit_id,
    key: summon.Key(..bot.key, cast_id:),
    spell4_id: bot.spell4_id,
    spell4_base: bot.spell4_base,
    kind: bot.kind,
    bot: bot.bot,
    alive: True,
  )
}

pub fn an_order_ends_with_its_bot_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(rule, _) = ordered()
  let assert [out] = summon.summons(state: rule)
  list.each(
    [
      #("dismissed", summon.Dismissed([out.unit_id])),
      #("replaced", summoned(out, 2)),
      #("action set", summon.ActionSetChanged(set.new())),
      #("owner death", summon.OwnerDied),
      #("left the map", summon.OwnerLeft),
    ],
    fn(row) {
      let #(name, input) = row
      let #(rule, state) = ordered()
      let #(_, effects) = summon.step(state: rule, input:)
      assert list.contains(effects, summon.Gone(out)) as name
      let after =
        list.fold(effects, state, fn(state, effect) {
          case effect {
            summon.Gone(one) -> summoned_unit.removed(state:, key: one.key)
            summon.Made(one) ->
              summoned_unit.added(state:, summon: one, pet: pet_support.pet())
            summon.EndCast(..) -> state
          }
        })
      assert list.all(summoned_unit.bots(state: after), fn(running) {
        running.orders == pet_order.new()
      })
        as name
    },
  )
}
