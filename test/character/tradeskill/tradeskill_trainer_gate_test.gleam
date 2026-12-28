//// The character's trainer window and the gate a learn (0x0857) passes: the window is held only
//// between a kind 43 click the rule takes and the next interaction, and a learn goes on to the
//// learn rule only from an open window that lists the tradeskill. Expected values come from
//// these places.
//// - `0x1403a71f0`: a click stores the new interaction before the old one is dropped, so one
////   result sets the vendor's window and the trainer's together and they are never open together;
////   the client opens its own trainer window and the server answers a click with nothing.
//// - `0x14042f0b0` (`Event_CancelTradeskillTraining`), `0x1403e85d0.interaction_check` and the
////   Lua `TradeskillTrainer.lua` lines 209-210 and 225-226: the client ends the window itself
////   with 0x07EA {0, 0x65} after each Learn and each Swap, when the unit is out of range or
////   Hostile, and with the 0x07EA of another click. The server does not close the window on a
////   learn.
//// - `0x140479560.trainer_kinds` and `0x14045edd0.refresh_offers`: the level test is at the
////   client's marking, which follows the level stat; the server reads the level the character
////   holds now.
//// - `opcode.0x857` and `0x140593db0`: the client's sender of a learn (`CraftingLib.LearnTradeskill`)
////   sends no unit and tests no trainer, so the server's gate is its own: an open window that
////   lists the tradeskill (`TradeskillTrainer.lua` lines 64-87 build the list, 203-227 send).
//// - A death does not close the vendor's window (the rule's own change of window comes only from
////   an interaction result and a map change), and the trainer's follows it.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered, Tradeskilling}
import genesis_prime/character/character_out.{type Out, Log, ToLink}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/experience.{Credited, LevelRose, Progress}
import genesis_prime/character/interaction
import genesis_prime/character/message as character_message
import genesis_prime/character/tradeskill/tradeskill_trainer.{Opened}
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/link/message as link_message
import genesis_prime/platform/step/step.{LogDebug, LogWarning}
import genesis_prime/platform/store/store.{ForTradeskills, TradeskillsSaved}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/game_connection_support as connection_support
import support/tradeskill_learn_support as learning
import support/trainer_support as trainers
import tools/owned_test
import unit/life/player_life_support

const the_nine = [1, 12, 13, 14, 15, 16, 17, 18, 21]

/// The client's own end of an interaction: 0x07EA {0, 0x65}.
const end_unit = 0

const end_kind = 0x65

const seq = 5

fn ids(ids ids: List(Int)) -> List(id.TradeskillId) {
  list.map(ids, TradeskillId)
}

/// The window the click on the trainer (unit 40) opens, for a trainer that lists `listed`.
fn window(listed listed: List(Int)) -> option.Option(interaction.OpenWindow) {
  Some(
    interaction.Trainer(Opened(unit_id: trainers.unit, listed: ids(ids: listed))),
  )
}

/// A Dominion character of level 10 that rules the picture's vendor, and the picture: Adjutant
/// Trixion (Friendly to it, trainer column -1) as unit 40 and Dorian Walker (a vendor) as unit
/// 41, both in reach.
fn a_player_at_the_trainer() -> #(State, Rules, shown.Picture) {
  let #(entered, rules) = driver.a_medic_at(level: 10)
  assert !trainers.hostile_to(faction_id: trainers.faction_of(
    creature_id: trainers.trixion,
  )).dominion
    as "precondition: Adjutant Trixion is not Hostile to a Dominion player"
  #(
    entered.character,
    trainers.rules_with_the_vendor(rules:),
    trainers.picture_with_the_vendor(creature_id: trainers.trixion, gap: 1.0),
  )
}

pub fn a_trainer_click_after_the_level_rises_to_10_opens_the_window_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_medic_at(level: 9)
  let picture =
    trainers.picture(creature_id: trainers.trixion, gap: 1.0, alive: True)
  let refused =
    trainers.clicked_state(
      state: entered.character,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture:,
    )
  assert refused.window == None as "a character of level 9 is refused"
  // The step that sets the level the character holds: the gain that carries the rise to 10.
  let assert Ok(ten) =
    experience.entering(
      tables: character_tables.shared(),
      level: 10,
      saved: None,
    )
    as "the tables hold the experience of level 10"
  let #(risen, _) =
    character_rule.step(
      state: refused,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Credited(
        credited: Credited(
          progress: Progress(experience: ten, level: 10, rest_experience: 0),
          effects: [LevelRose(level: 10)],
        ),
      ),
    )
  assert risen.loaded.level == 10 as "the character holds level 10 now"
  let opened =
    trainers.clicked_state(
      state: risen,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture:,
    )
  assert opened.window == window(listed: the_nine)
    as "the same click opens the window: the rule reads the level the character holds now, not the level at login"
}

pub fn the_trainer_window_ends_with_the_clients_close_or_any_other_interaction_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, picture) = a_player_at_the_trainer()
  let opened =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture:,
    )
  assert opened.window == window(listed: the_nine)
    as "a kind 43 click the rule takes opens the window"
  assert interaction.vendor_of(window: opened.window) == None
    as "and opens no vendor window"
  list.each(
    [
      #(end_unit, end_kind, "the client's own end {0, 0x65} (its OnClose)"),
      #(trainers.vendor_unit, 37, "a request to talk to another unit"),
      #(trainers.unit, 5, "a kind the server does not take"),
      #(99, trainers.kind, "a trainer click the rule refuses"),
    ],
    fn(row) {
      let #(unit_id, kind, what) = row
      let after =
        trainers.clicked_state(state: opened, rules:, unit_id:, kind:, picture:)
      assert after.window == None as { what <> " closes the trainer window" }
    },
  )
  let after_a_vendor_click =
    trainers.clicked_state(
      state: opened,
      rules:,
      unit_id: trainers.vendor_unit,
      kind: 0x31,
      picture:,
    )
  assert interaction.trainer_of(window: after_a_vendor_click.window) == None
    as "a vendor request closes the trainer window"
  assert option.map(
      interaction.vendor_of(window: after_a_vendor_click.window),
      fn(window) { window.unit_id },
    )
    == Some(trainers.vendor_unit)
    as "and opens the vendor's"
  // The dialog's responses shown (0x0356) is not a new interaction: the window is kept.
  let #(kept, _) =
    character_rule.step(
      state: opened,
      rules:,
      now: world_entry_support.now(),
      message: trainers.forwarded_responses_shown(picture:),
    )
  assert kept.window == opened.window as "0x0356 keeps the window"
  // A map change starts a character with no window (world entry).
  assert driver.a_medic_at(level: 10).0.character.window == None
    as "a character entering a map holds no trainer window"
  assert interaction.vendor_of(
      window: driver.a_medic_at(level: 10).0.character.window,
    )
    == None
    as "and no vendor window"
  // The player's death changes neither window: the vendor's does not close either, so the
  // trainer's follows it.
  let vendor_open =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.vendor_unit,
      kind: 0x31,
      picture:,
    )
  let dead_facts =
    shown.facts(
      picture:,
      addresses: dict.new(),
      life: player_life_support.dead(),
      control: facts_support.free(),
      place: connection_support.entry_place(),
      own_unit_id: facts_support.own_unit_id,
      now_ms: 0,
    )
  let from = driver.a_medic_at(level: 10).0.unit.address
  list.each([opened, vendor_open], fn(open) {
    let #(died, _) =
      character_rule.step(
        state: open,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Event(
          from:,
          facts: dead_facts,
          event: character_message.Moved,
        ),
      )
    assert died.window == open.window
      as "a death leaves the vendor window and the trainer window as they were"
  })
}

pub fn a_vendor_window_and_a_trainer_window_are_never_open_together_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, picture) = a_player_at_the_trainer()
  let vendor_open =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.vendor_unit,
      kind: 0x31,
      picture:,
    )
  assert interaction.vendor_of(window: vendor_open.window) != None
    as "the vendor's window is open"
  let trainer_click =
    trainers.clicked_state(
      state: vendor_open,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture:,
    )
  assert trainer_click.window == window(listed: the_nine)
    as "a trainer click opens the trainer's window"
  assert interaction.vendor_of(window: trainer_click.window) == None
    as "and closes the vendor's"
  let vendor_click =
    trainers.clicked_state(
      state: trainer_click,
      rules:,
      unit_id: trainers.vendor_unit,
      kind: 0x31,
      picture:,
    )
  assert interaction.vendor_of(window: vendor_click.window) != None
    as "a vendor click opens the vendor's window"
  assert interaction.trainer_of(window: vendor_click.window) == None
    as "and closes the trainer's"
}

pub fn a_taken_learn_leaves_the_window_for_the_clients_own_close_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, picture) = a_player_at_the_trainer()
  let opened =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture:,
    )
  assert opened.window == window(listed: the_nine)
    as "the click opens the window"
  // A learn the rule takes: the ask is out, then the store saves it. The window stays.
  let #(asking, outs) =
    learning.clicked_from(
      state: opened,
      rules:,
      seq:,
      learn_id: 13,
      replaced_id: 0,
    )
  assert asking.asking
    == Some(Tradeskilling(
      changes: [learning.held_active(13, 0)],
      facts: facts_support.none(),
      seq: Some(seq),
    ))
    as "the learn is taken: the store is asked"
  assert asks(outs) == 1 as "one ask"
  assert asking.window == opened.window
    as "the window stays while the ask is out"
  let #(saved, _) =
    learning.answered(
      state: asking,
      rules:,
      outcome: Answered(ForTradeskills(TradeskillsSaved)),
    )
  assert saved.tradeskills == [learning.held_active(13, 0)]
    as "the book holds the entry after the save"
  assert saved.window == opened.window
    as "the server does not close the window after a learn: the client's own close does"
  // A learn the rule refuses (a tradeskill the window does not list): the window stays too.
  let #(refused, _) =
    learning.clicked_from(
      state: saved,
      rules:,
      seq:,
      learn_id: 2,
      replaced_id: 0,
    )
  assert refused.window == opened.window as "a refused learn leaves the window"
  // The client's close ends it.
  let closed =
    trainers.clicked_state(
      state: refused,
      rules:,
      unit_id: end_unit,
      kind: end_kind,
      picture:,
    )
  assert closed.window == None as "the client's {0, 0x65} closes the window"
}

fn asks(outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      character_out.Ask(..) -> True
      _ -> False
    }
  })
}

type Row {
  Row(
    window: option.Option(interaction.OpenWindow),
    learn_id: Int,
    refused_with: option.Option(String),
    why: String,
  )
}

pub fn a_learn_request_is_taken_only_from_an_open_window_for_a_listed_tradeskill_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_medic_at(level: 10)
  let nine = window(listed: the_nine)
  let archie = window(listed: [17])
  let no_window =
    "the learn of the tradeskill 1 is refused: the character holds no tradeskill trainer window"
  list.each(
    [
      Row(None, 1, Some(no_window), "no window: {1, 0} is refused"),
      Row(
        nine,
        13,
        None,
        "a window of a -1 trainer lists 13: handed to the learn rule",
      ),
      Row(
        nine,
        2,
        Some(not_listed(2)),
        "2 is a hobby (flags 9), the window does not list it",
      ),
      Row(
        nine,
        19,
        Some(not_listed(19)),
        "19 is a hobby (flags 3), the window does not list it",
      ),
      Row(
        nine,
        22,
        Some(not_listed(22)),
        "22 is learned at once (flags 16), the window does not list it",
      ),
      Row(
        nine,
        99,
        Some(not_listed(99)),
        "99 has no row, the window does not list it",
      ),
      Row(
        archie,
        1,
        Some(not_listed(1)),
        "Archie's window lists only 17, so 1 is refused",
      ),
      Row(
        archie,
        17,
        None,
        "Archie's window lists 17: handed to the learn rule",
      ),
    ],
    fn(row) {
      let state =
        character.State(
          ..entered.character,
          tradeskills: [],
          window: row.window,
        )
      let #(after, outs) =
        learning.clicked_from(
          state:,
          rules:,
          seq:,
          learn_id: row.learn_id,
          replaced_id: 0,
        )
      assert driver.written_ids(outs) == []
        as { row.why <> ": no frame goes out at the ask or the refusal" }
      assert after.window == row.window
        as { row.why <> ": the window is not changed" }
      case row.refused_with {
        Some(text) -> {
          assert after.asking == None as { row.why <> ": no ask is out" }
          assert outs
            == [
              Log(level: LogWarning, text:),
              ToLink(link_message.Settled(seq:, frames: [])),
            ]
            as {
              row.why
              <> ": a warning, and the intent settles at once with no frame"
            }
        }
        None -> {
          assert after.asking
            == Some(Tradeskilling(
              changes: [learning.held_active(row.learn_id, 0)],
              facts: facts_support.none(),
              seq: Some(seq),
            ))
            as { row.why <> ": the learn rule asks the store" }
          assert asks(outs) == 1 as { row.why <> ": one ask" }
        }
      }
    },
  )
  // A reason is a warning the first time it is met on the connection and a debug line after.
  let none_open = character.State(..entered.character, window: None)
  let #(once, outs) =
    learning.clicked_from(
      state: none_open,
      rules:,
      seq:,
      learn_id: 1,
      replaced_id: 0,
    )
  assert driver.warnings(outs) == [no_window] as "the first refusal warns"
  let #(_, outs) =
    learning.clicked_from(
      state: once,
      rules:,
      seq:,
      learn_id: 1,
      replaced_id: 0,
    )
  assert outs
    == [
      Log(level: LogDebug, text: no_window),
      ToLink(link_message.Settled(seq:, frames: [])),
    ]
    as "the same reason a second time is a debug line"
}

fn not_listed(learn_id: Int) -> String {
  "the learn of the tradeskill "
  <> int.to_string(learn_id)
  <> " is refused: the open trainer window does not list it"
}
