//// An ability with charges on the whole server: what a player is told and refused as it
//// presses an ability that holds charges (0x0914, 0x07FC), over a real connection.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.
//// Evidence: Spell4 29888 (Medic Triage, base 16336) holds 2 charges, a recharge step of
//// 20 000 ms giving 2, no cooldown and no cast time (its row's `abilityChargeCount`,
//// `abilityRechargeTime`, `abilityRechargeCount`); the client refuses a press at none with
//// result 182 (`0x14039a040` CastAbilityBagSpell) and takes the held count from 0x914
//// (`0x1405a6c90` SetAbilityCharges).
//// The client's count is its own (`AddAbilityBookEntry` 0x1403ba550 fills it to the most at
//// the add of an entry, at every entry), so each entry of the world tells the number held
//// after the book's 0x01A0: a relog tells the most, and a map change tells the number the
//// player held when it left (a marked guess, the step of the recharge starting again in full).

import bots/game_client
import genesis_prime/data/message/ability_charges
import genesis_prime/data/message/recall_action.{RecallBind}
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import root/game_wire_bind_support
import support/ability_charges_support
import support/character_tables
import support/driven_time
import support/fixture_tables
import support/game_connection_support
import support/game_wire_support.{
  TwoEntered, await_settled, in_select, new_player_at_level, read_settled,
  send_play, started_on, two_players_enter,
}
import support/login_support
import support/path_unlock_support.{account_of}
import support/planted_table.{Integer}
import tools/owned_test

const triage_base = 16_336

/// The bag index of Triage for a level 9 Medic, read from the tables: it depends on which of
/// the class's abilities the test rows hold.
fn bag_of_triage() -> Int {
  game_connection_support.bag_index_of(
    tables: character_tables.shared(),
    class_id: 4,
    level: 9,
    ability: triage_base,
  )
}

/// The message id of the book's tier frame, which the entry writes before the charges.
const tier_frame = 0x01A0

/// The place of the message id among the frames, or -1.
/// The frames a player's entry writes: the burst up to its end and what settles after it.
fn entry_of(
  time time: driven_time.Time,
  game game: game_client.Game,
) -> #(List(Frame), BitArray) {
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  #(list.append(entry, settled), have)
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
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(one, have) = read_settled(time:, game: first, have: first_have)
  assert game_wire_support.refusals(frames: one) == []
    as "the first press of Triage is accepted"
  assert ability_charges_support.told(frames: one) == [#(triage_base, 1)]
    as "opcode.0x914: the spend is told, one of two held"
  driven_time.advance(time:, ms: 2000)
  game_client.press_ability(
    game: first,
    client_cast_id: 2,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(two, have) = read_settled(time:, game: first, have:)
  assert game_wire_support.refusals(frames: two) == []
    as "the second press is accepted"
  assert ability_charges_support.told(frames: two) == [#(triage_base, 0)]
    as "the last charge is spent and told"
  driven_time.advance(time:, ms: 2000)
  game_client.press_ability(
    game: first,
    client_cast_id: 3,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(three, have) = read_settled(time:, game: first, have:)
  assert game_wire_support.refusals(frames: three) == [182]
    as "0x14039a040: a press at none held is refused with 0xB6"
  assert ability_charges_support.told(frames: three) == []
    as "a refused press tells no count"
  driven_time.advance(time:, ms: 20_000)
  let #(later, have) = read_settled(time:, game: first, have:)
  assert ability_charges_support.told(frames: later) == [#(triage_base, 2)]
    as "the step of 20 000 ms gives back the row's 2, up to the most"
  game_client.press_ability(
    game: first,
    client_cast_id: 4,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(four, _) = read_settled(time:, game: first, have:)
  assert game_wire_support.refusals(frames: four) == []
    as "after the recharge the press passes again"
  assert ability_charges_support.told(frames: four) == [#(triage_base, 1)]
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

// Whole server: the entry's burst and the unit's tell are written to one socket, in the order the client reads
pub fn an_entry_tells_triage_at_its_most_after_the_books_0x1a0_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = started_on(tables: character_tables.shared(), time:)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  send_play(game:, character_id: character)
  let #(entry, _) = entry_of(time:, game:)
  assert ability_charges_support.told(frames: entry) == [#(triage_base, 2)]
    as "opcode.0x914: the Medic holds Triage and the entry tells its 2, so the client's count agrees"
  assert game_wire_support.position_of(
      frames: entry,
      message_id: ability_charges.message_id,
    )
    > game_wire_support.position_of(frames: entry, message_id: tier_frame)
    as "the number follows the book's 0x01A0"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a relog builds the unit again from the store, which holds no charges, and the client's own fill agrees
pub fn held_charges_are_not_saved_across_a_relog_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = started_on(tables: character_tables.shared(), time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  send_play(game:, character_id: character)
  let #(_, have) = entry_of(time:, game:)
  game_client.press_ability(
    game:,
    client_cast_id: 1,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(one, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 2000)
  game_client.press_ability(
    game:,
    client_cast_id: 2,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(two, _) = read_settled(time:, game:, have:)
  assert ability_charges_support.told(frames: one) == [#(triage_base, 1)]
  assert ability_charges_support.told(frames: two) == [#(triage_base, 0)]
    as "the player holds none before it leaves"
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  send_play(game: again, character_id: character)
  let #(entry, have) = entry_of(time:, game: again)
  assert ability_charges_support.told(frames: entry) == [#(triage_base, 2)]
    as "a relog starts full: the store holds no count, and the client's book fill gives the most"
  game_client.press_ability(
    game: again,
    client_cast_id: 1,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(pressed, _) = read_settled(time:, game: again, have:)
  assert game_wire_support.refusals(frames: pressed) == []
    as "so the press passes"
  assert ability_charges_support.told(frames: pressed) == [#(triage_base, 1)]
  game_client.close(game: again)
  login_support.stop(started)
}

// Whole server: the leave of a map change and the join of the next map end and start the unit, which no layer below holds with the connection that carries the count between them
pub fn a_map_change_carries_the_numbers_held_and_runs_the_recharge_again_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let bound = game_wire_bind_support.bind_at_the_terminal(time:)
  let game = bound.game
  let assert [#(bag_index, _), ..] =
    list.filter(
      game_client.loadout_in(frames: bound.entered).abilities,
      fn(slot) { slot.1 == triage_base },
    )
    as "the Medic's bag holds Triage"
  game_client.press_ability(game:, client_cast_id: 2, bag_index:, target: 0)
  let #(one, have) = read_settled(time:, game:, have: bound.have)
  driven_time.advance(time:, ms: 2000)
  game_client.press_ability(game:, client_cast_id: 3, bag_index:, target: 0)
  let #(two, have) = read_settled(time:, game:, have:)
  assert ability_charges_support.told(frames: one) == [#(triage_base, 1)]
  assert ability_charges_support.told(frames: two) == [#(triage_base, 0)]
    as "the player holds none before the recall"
  // The recall's cast of 10 000 ms ends in a leave and a join of the map's own: the unit is
  // built again.
  let assert Ok(recall) =
    stuck_recall.encode(StuckRecall(action: RecallBind, client_cast_id: 4))
  game_client.send_world(
    game:,
    message_id: stuck_recall.message_id,
    body: recall,
  )
  let #(_, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the recall cast's 0x07FD",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x07FD })
      },
    )
  driven_time.advance(time:, ms: 10_000)
  let #(moved, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at the bind place",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x0262 })
      },
    )
  assert ability_charges_support.told(frames: moved) == [#(triage_base, 0)]
    as "the join tells the number the player held when it left, not a refill: the client keeps its own count across the join (0x1403ba550 fills only an entry added) and the server's has to match it"
  assert game_wire_support.position_of(
      frames: moved,
      message_id: ability_charges.message_id,
    )
    > game_wire_support.position_of(frames: moved, message_id: tier_frame)
    as "after the book's 0x01A0"
  game_client.press_ability(game:, client_cast_id: 5, bag_index:, target: 0)
  let #(refused, have) = read_settled(time:, game:, have:)
  assert game_wire_support.refusals(frames: refused) == [182]
    as "0x14039a040: the press at none is refused in the new map"
  driven_time.advance(time:, ms: 20_000)
  let #(later, _) = read_settled(time:, game:, have:)
  assert ability_charges_support.told(frames: later) == [#(triage_base, 2)]
    as "the step of 20 000 ms the join started gives the row's 2 back"
  game_client.close(game:)
  login_support.stop(bound.started)
}

// Whole server: a give raises the count the spend lowered, so the unit's rule, the shell's step cancel and the written 0x914 are judged on one socket under the driven clock, which no layer below holds
pub fn a_give_of_a_player_cast_tells_the_new_number_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  // The type 90 rows of the client sit behind casts no row starts (Deja Vu's 228968 behind
  // Prerequisite 44174, a cast of Spell4 87333 or 87334 that no Spell4Effects row names; 145891
  // on Spell4 54652 and 173632 on 69319, which no row names either), so the row of 145891 is
  // copied onto Triage (Spell4 29888): 1 charge of Triage's own base, in every phase, aimed at the
  // caster, no delay (`Spell4Effects.effectType.90`).
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 145_891,
    id: 999_203,
    with: [
      #("spellId", Integer(29_888)),
      #("dataBits00", Integer(triage_base)),
      #("dataBits01", Integer(1)),
    ],
  )
  let time = driven_time.new()
  let started = started_on(tables:, time:)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  send_play(game:, character_id: character)
  let #(_, have) = entry_of(time:, game:)
  game_client.press_ability(
    game:,
    client_cast_id: 1,
    bag_index: bag_of_triage(),
    target: 0,
  )
  let #(pressed, have) = read_settled(time:, game:, have:)
  assert game_wire_support.refusals(frames: pressed) == []
    as "the press is accepted"
  assert ability_charges_support.told(frames: pressed)
    == [#(triage_base, 1), #(triage_base, 2)]
    as "opcode.0x914: the spend is told (1 of 2 held), then the go's give of 1 is told as the number held, 2"
  driven_time.advance(time:, ms: 20_000)
  let #(later, _) = read_settled(time:, game:, have:)
  assert ability_charges_support.told(frames: later) == []
    as "0x1405a6c90: the give reached the most and cancelled the recharge step the spend started, so the step of 20 000 ms tells nothing"
  game_client.close(game:)
  login_support.stop(started)
}
