//// The unit's taker tells the number held of each charged ability of the book
//// (`genesis_prime/unit/take`): at the entry after the character's 0x1A0, and after a
//// copy of the bars that changes a held tier. Expected values come from these places:
//// - `0x1405a6c90` SetAbilityCharges (message 0x914): the only write of the client's count
////   besides the fill to the most at the add of a book entry (`0x1403ba550`), made with the
////   tier-1 row; so a player whose count can differ from the server's is told it.
//// - Spell4 rows of Spell4Base 16336 (Medic Triage, `table_rows -- Spell4
////   spell4BaseIdBaseSpell=16336`): tiers 1 to 4 hold 2 charges and tiers 5 to 9 hold 3,
////   each a step of 20 000 ms giving 2. A Medic of level 9 holds Triage.
//// - The 0x1A0 of a tier save is the character's frame in the copy's `before`: the tell
////   follows it, so the client reads the new tier first.

import character/world_entry_support
import genesis_prime/data/message/ability_charges
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/copies
import genesis_prime/unit/start.{ArrivesFromPlay, UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/list
import root/unit_take_support
import support/client_tables
import tools/owned_test
import unitest

const triage = 16_336

/// The message id of the book's tier frame (`opcode.0x1A0`).
const tier_frame = 0x01A0

/// A Medic of level 9, started and not begun, holding the tiers given.
fn entering_holding(tiers tiers: List(#(Int, Int))) -> unit_state.State {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 9)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, arrival: ArrivesFromPlay),
      placement:,
      unit_settings: unit_take_support.the_unit_settings(),
    )
    as "the tables hold the level's rows"
  let bars = unit.copies.bars
  unit_state.State(
    ..unit,
    copies: copies.Copies(
      ..unit.copies,
      bars: copy.Bars(
        ..bars,
        held_tiers: list.map(tiers, fn(held) { #(Spell4BaseId(held.0), held.1) }),
      ),
    ),
  )
}

/// The settings with the client's own tables: the committed rows hold no row of Triage
/// above tier 1.
fn real_settings() -> UnitSettings {
  UnitSettings(
    ..unit_take_support.the_unit_settings(),
    tables: client_tables.shared(),
  )
}

fn begun(
  state state: unit_state.State,
  settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state:,
    monotonic_ms: 0,
    unit_settings:,
    input: unit_input.FromCharacter(message: unit_message.Begin(
      from: unit_take_support.the_character(),
      block: [Frame(message_id: tier_frame, body: <<>>)],
      quests: state.copies.quests,
    )),
  )
}

fn told(outs outs: List(Out)) -> List(#(Int, Int)) {
  out.frames(outs:)
  |> list.filter(fn(frame) { frame.message_id == ability_charges.message_id })
  |> list.map(fn(frame: Frame) {
    let assert Ok(ability_charges.AbilityCharges(spell4_base_id:, charges:)) =
      ability_charges.decode(frame.body)
    #(spell4_base_id, charges)
  })
}

fn ids(outs outs: List(Out)) -> List(Int) {
  list.map(out.frames(outs:), fn(frame) { frame.message_id })
}

fn position_of(ids ids: List(Int), id id: Int) -> Int {
  case list.key_find(list.index_map(ids, fn(found, at) { #(found, at) }), id) {
    Ok(at) -> at
    Error(Nil) -> -1
  }
}

fn started_steps(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(each) {
    case each {
      out.StartTimer(after_ms:, ..) -> Ok(after_ms)
      _ -> Error(Nil)
    }
  })
}

pub fn an_entry_tells_triage_at_its_most_after_the_books_0x1a0_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, outs) =
    begun(
      state: entering_holding(tiers: []),
      settings: unit_take_support.the_unit_settings(),
    )
  assert told(outs:) == [#(triage, 2)]
    as "opcode.0x914: a Medic of level 9 at tier 1 of Triage holds the 2 of its row"
  let ids = ids(outs:)
  assert position_of(ids:, id: ability_charges.message_id)
    > position_of(ids:, id: tier_frame)
    as "the number follows the character's 0x1A0 of the entry"
  assert started_steps(outs:) == [] as "an ability at its most runs no step"
}

pub fn an_entry_holding_tier_5_of_triage_tells_the_most_of_that_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(_, outs) =
    begun(
      state: entering_holding(tiers: [#(triage, 5)]),
      settings: real_settings(),
    )
  assert told(outs:) == [#(triage, 3)]
    as "the client reads the row of the tier held (0x1403bad30): 3, not the 2 of tier 1"
}

pub fn a_tier_save_that_raises_triage_tells_the_number_held_after_the_0x1a0_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(entered, _) =
    begun(state: entering_holding(tiers: []), settings: real_settings())
  let bars = entered.copies.bars
  let #(_, outs) =
    unit_take_support.take_under(
      state: entered,
      monotonic_ms: 0,
      unit_settings: real_settings(),
      input: unit_input.FromCharacter(
        message: unit_message.Copy(
          from: unit_take_support.the_character(),
          revision: entered.copies.revisions.bars + 1,
          change: copy.BarsChanged(
            bars: copy.Bars(..bars, held_tiers: [#(Spell4BaseId(triage), 5)]),
          ),
          before: [Frame(message_id: tier_frame, body: <<>>)],
        ),
      ),
    )
  assert told(outs:) == [#(triage, 2)]
    as "the client's 2 stays and is told: the tier does not refill, and the new most is 3"
  assert started_steps(outs:) == [20_000]
    as "2 is below the new most of 3, so a step of the row's 20 000 ms starts"
  let ids = ids(outs:)
  assert position_of(ids:, id: ability_charges.message_id)
    > position_of(ids:, id: tier_frame)
    as "the number follows the 0x1A0 of the save"
}

pub fn a_bars_copy_that_changes_no_tier_tells_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, _) =
    begun(
      state: entering_holding(tiers: []),
      settings: unit_take_support.the_unit_settings(),
    )
  let #(_, outs) =
    unit_take_support.take(
      state: entered,
      input: unit_input.FromCharacter(
        message: unit_message.Copy(
          from: unit_take_support.the_character(),
          revision: entered.copies.revisions.bars + 1,
          change: copy.BarsChanged(bars: entered.copies.bars),
          before: [],
        ),
      ),
    )
  assert told(outs:) == [] as "no held tier changed, so no count can differ"
}
