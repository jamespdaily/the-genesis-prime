//// An ability with charges on the whole server: what a player is told and refused as it
//// presses an ability that holds charges (0x0914, 0x07FC), over a real connection.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.
//// Evidence: Spell4 29888 (Medic Triage, base 16336) holds 2 charges, a recharge step of
//// 20 000 ms giving 2, no cooldown and no cast time (its row's `abilityChargeCount`,
//// `abilityRechargeTime`, `abilityRechargeCount`); the client refuses a press at none with
//// result 182 (`0x14039a040` CastAbilityBagSpell) and takes the held count from 0x914
//// (`0x1405a6c90` SetAbilityCharges).

import bots/game_client
import genesis_prime/data/message/ability_charges
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  TwoEntered, read_settled, started_on, two_players_enter,
}
import support/login_support
import tools/owned_test

/// The bag index of Triage for a level 9 Medic: three level 1 abilities, the innate one and
/// the recall item come first, then the abilities its levels grant in order.
const bag_of_triage = 11

const triage_base = 16_336

/// The 0x914 messages among the frames, as (base, held) in order.
fn told(frames frames: List(Frame)) -> List(#(Int, Int)) {
  frames
  |> list.filter(fn(frame) { frame.message_id == ability_charges.message_id })
  |> list.map(fn(frame) {
    let assert Ok(ability_charges.AbilityCharges(spell4_base_id:, charges:)) =
      ability_charges.decode(frame.body)
    #(spell4_base_id, charges)
  })
}

// Whole server: a press at no charges is refused with 182 and a recharge step lets it pass again, over a real connection with the driven clock moving the step, which no layer below holds
pub fn a_charged_ability_is_refused_at_none_and_passes_after_one_recharge_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, first_have:, ..) =
    two_players_enter(
      started: started_on(tables: character_tables.shared(), time:),
      first_class: 4,
      level: 9,
    )
  game_client.press_ability(
    game: first,
    client_cast_id: 1,
    bag_index: bag_of_triage,
    target: 0,
  )
  let #(one, have) = read_settled(time:, game: first, have: first_have)
  assert game_wire_support.refusals(frames: one) == []
    as "the first press of Triage is accepted"
  assert told(frames: one) == [#(triage_base, 1)]
    as "opcode.0x914: the spend is told, one of two held"
  driven_time.advance(time:, ms: 2000)
  game_client.press_ability(
    game: first,
    client_cast_id: 2,
    bag_index: bag_of_triage,
    target: 0,
  )
  let #(two, have) = read_settled(time:, game: first, have:)
  assert game_wire_support.refusals(frames: two) == []
    as "the second press is accepted"
  assert told(frames: two) == [#(triage_base, 0)]
    as "the last charge is spent and told"
  driven_time.advance(time:, ms: 2000)
  game_client.press_ability(
    game: first,
    client_cast_id: 3,
    bag_index: bag_of_triage,
    target: 0,
  )
  let #(three, have) = read_settled(time:, game: first, have:)
  assert game_wire_support.refusals(frames: three) == [182]
    as "0x14039a040: a press at none held is refused with 0xB6"
  assert told(frames: three) == [] as "a refused press tells no count"
  driven_time.advance(time:, ms: 20_000)
  let #(later, have) = read_settled(time:, game: first, have:)
  assert told(frames: later) == [#(triage_base, 2)]
    as "the step of 20 000 ms gives back the row's 2, up to the most"
  game_client.press_ability(
    game: first,
    client_cast_id: 4,
    bag_index: bag_of_triage,
    target: 0,
  )
  let #(four, _) = read_settled(time:, game: first, have:)
  assert game_wire_support.refusals(frames: four) == []
    as "after the recharge the press passes again"
  assert told(frames: four) == [#(triage_base, 1)]
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
