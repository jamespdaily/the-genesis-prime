//// What an area gives an ally, on the whole server: a Warrior's Defense Grid, a field that
//// lingers around the Warrior, where the clients of the Warrior, of a Medic of its group and
//// of a third player read what the field and the Medic's Shield Surge give the other; and an
//// Esper's dash, Projected Spirit, that heals the Esper and the ally it passes; and a
//// Warrior's Power Link, whose bonus and mark the Medic of its group reads while inside.
//// Every wait is settled on the driven clock; the tree, the logins and the players come from
//// `game_wire_support`.

import bots/game_client
import bots/group_bot
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_targets_removed
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_spawn
import gleam/erlang/process
import gleam/list
import pog
import root/ask_support
import shared/creature/spawn_support
import support/client_tables
import support/driven_time
import support/game_connection_support as connection_support
import support/game_wire_support.{
  beast_place, dagun_z, new_player_at_level, read_settled, refusals, send_play,
  started_on, walk_to, world_with_spawns_respawning,
}
import support/login_support
import tools/owned_test
import unitest

/// Defense Grid: Spell4 54475 of Spell4Base 35526, castMethod 10 with an aura of 10000 ms,
/// and its StruckChange row 129039 aimed at the area.
const field_base = 35_526

const field_spell = 54_475

const field_change = 129_039

/// Shield Surge, Spell4Base 16757: its Proxy child 30356 holds the shield heal, the row
/// 55294, which waits 10 ms after its go.
const surge_base = 16_757

const surge_heal = 55_294

/// The level both characters hold both abilities' first tiers at.
const level = 18

/// The `z` of the place the characters enter at (character_support.insert_at_level), and one
/// 30 m from it: outside the field's 15 m, inside sight.
const beside = 3.5

const away = 33.5

/// A player: its connection, the bytes it has read past its last frame, and its unit.
type Player {
  Player(game: game_client.Game, have: BitArray, unit: Int)
}

/// A Warrior and a Medic of one group on one map, standing together, and the Warrior's
/// connection process.
type Pair {
  Pair(
    time: driven_time.Time,
    started: login_support.Started,
    warrior: Player,
    medic: Player,
    warrior_connection: process.Pid,
  )
}

fn read(time: driven_time.Time, player: Player) -> #(List(Frame), Player) {
  let #(frames, have) =
    read_settled(time:, game: player.game, have: player.have)
  #(frames, Player(..player, have:))
}

/// Walks the player to `z` and reads what it is sent before the clock moves again: a walk the
/// server takes only after the next step misses that step's tick of a field.
fn walked(
  time: driven_time.Time,
  player: Player,
  z z: Float,
  clock clock: Int,
) -> #(List(Frame), Player) {
  walk_to(game: player.game, z:, clock:)
  read(time, player)
}

fn loaded(game: game_client.Game) -> Nil {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
    as "0x0000 encodes"
  game_client.send_world(game:, message_id: terrain_loaded.message_id, body:)
}

/// Creates player `number` of the class given, plays it and reads its entry.
fn entered(
  time: driven_time.Time,
  game: game_client.Game,
  character: Int,
) -> Player {
  send_play(game:, character_id: character)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  let unit = game_client.unit_create_player_in(frames: burst).unit_id
  loaded(game)
  read(time, Player(game:, have:, unit:)).1
}

fn grouped_pair() -> Pair {
  let time = driven_time.new()
  let started = started_on(tables: client_tables.shared(), time:)
  grouped_pair_on(time:, started:, warrior_amps: [])
}

/// `grouped_pair` on the server given, the Warrior holding the AMPs given.
fn grouped_pair_on(
  time time: driven_time.Time,
  started started: login_support.Started,
  warrior_amps warrior_amps: List(Int),
) -> Pair {
  let #(first, first_character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 1,
      level:,
    )
  // The Warrior's is the only game connection so far.
  let assert [warrior_connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let #(second, second_character) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Ann Qu",
      class_id: 4,
      level:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  list.each(warrior_amps, fn(amp) {
    let assert Ok(_) =
      pog.query(
        "insert into character_action_amp (character_id, action_set, eldan_augmentation_id) values ($1, 0, $2)",
      )
      |> pog.parameter(pog.int(first_character))
      |> pog.parameter(pog.int(amp))
      |> pog.execute(pool)
      as "the Warrior holds the AMP"
  })
  let warrior = entered(time, first, first_character)
  let medic = entered(time, second, second_character)
  group_bot.invite(game: first, name: "ann qu", realm_name: "")
  let #(invite, second_have) =
    group_bot.await(
      game: second,
      have: medic.have,
      message_id: group_invited.message_id,
      decode: group_invited.decode,
    )
  group_bot.accept(game: second, invite_id: invite.invite_id)
  let #(_, medic) = read(time, Player(..medic, have: second_have))
  let #(_, warrior) = read(time, warrior)
  Pair(time:, started:, warrior:, medic:, warrior_connection:)
}

/// Makes player `number` and enters it where the others enter.
fn joined(
  time: driven_time.Time,
  started: login_support.Started,
  number number: Int,
  name name: String,
  class_id class_id: Int,
  level level: Int,
) -> Player {
  let #(game, character) =
    new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id:,
      level:,
    )
  entered(time, game, character)
}

/// A third player that enters beside the two and is in no group.
fn third_player(pair: Pair) -> Player {
  joined(pair.time, pair.started, number: 3, name: "Bo Qu", class_id: 4, level:)
}

fn press(player: Player, class_id class_id: Int, base base: Int) -> Nil {
  game_client.press_ability(
    game: player.game,
    client_cast_id: 1,
    bag_index: connection_support.bag_index_of(
      tables: client_tables.shared(),
      class_id:,
      level:,
      ability: base,
    ),
    target: 0,
  )
}

/// The cast ids of the 0x7ff of Spell4 `spell4_id` among the frames.
fn casts_of(frames: List(Frame), spell4_id: Int) -> List(Int) {
  connection_support.decoded(
    frames,
    spell_started.message_id,
    spell_started.decode,
  )
  |> list.filter(fn(start) { start.spell4_id == spell4_id })
  |> list.map(fn(start) { start.cast_id })
}

/// The cast id and the Spell4Effects rows of each 0x7f4 among the frames that lists `unit`.
fn goes_on(frames: List(Frame), unit: Int) -> List(#(Int, List(Int))) {
  connection_support.decoded(frames, spell_go.message_id, spell_go.decode)
  |> list.flat_map(fn(go) {
    go.targets
    |> list.filter(fn(target) { target.unit_id == unit })
    |> list.map(fn(target) {
      #(
        go.cast_id,
        list.map(target.effects, fn(effect) { effect.spell4_effects_id }),
      )
    })
  })
}

/// Whether a 0x7f4 of the cast `cast_id` among the frames lists `unit` with the field's change.
fn given(frames: List(Frame), cast_id: Int, unit: Int) -> Bool {
  list.any(goes_on(frames, unit), fn(go) {
    go.0 == cast_id && list.contains(go.1, field_change)
  })
}

/// Whether the frames take the cast `cast_id` off `unit`: a 0x811 that names it, or the
/// 0x7fe that ends the whole cast.
fn taken(frames: List(Frame), cast_id: Int, unit: Int) -> Bool {
  list.any(
    connection_support.decoded(
      frames,
      spell_targets_removed.message_id,
      spell_targets_removed.decode,
    ),
    fn(removed) {
      removed.cast_id == cast_id && list.contains(removed.unit_ids, unit)
    },
  )
  || list.any(
    connection_support.decoded(
      frames,
      spell_finished.message_id,
      spell_finished.decode,
    ),
    fn(finished) { finished.cast_id == cast_id },
  )
}

fn close(pair: Pair) -> Nil {
  game_client.close(game: pair.medic.game)
  login_support.stop(pair.started)
}

/// Projected Spirit, Spell4Base 21812: its Proxy child 36696 dashes and starts the heal's
/// child 37052, whose row 78454 heals, on the caster and on each ally it passes.
const dash_base = 21_812

const dash_heal = 78_454

/// The level an Esper holds Projected Spirit's first tier at.
const dash_level = 9

// Whole server: the dash's gos, the heal's children and the ally's own healing, read by both clients
pub fn a_dash_heals_its_caster_and_the_ally_it_passes_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let time = driven_time.new()
  let started = started_on(tables: client_tables.shared(), time:)
  let esper =
    joined(
      time,
      started,
      number: 1,
      name: "Zed Qu",
      class_id: 3,
      level: dash_level,
    )
  let ally =
    joined(
      time,
      started,
      number: 2,
      name: "Ann Qu",
      class_id: 4,
      level: dash_level,
    )
  let #(_, esper) = read(time, esper)
  let #(_, ally) = read(time, ally)

  game_client.press_ability(
    game: esper.game,
    client_cast_id: 1,
    bag_index: connection_support.bag_index_of(
      tables: client_tables.shared(),
      class_id: 3,
      level: dash_level,
      ability: dash_base,
    ),
    target: 0,
  )
  // The dash's five gos are 200 ms apart (SpellPhase of Spell4 36696): a read after each,
  // and one more for the last heal to come back.
  let #(esper_first, esper) = read(time, esper)
  let #(ally_first, ally) = read(time, ally)
  let #(esper_read, ally_read, esper, ally) =
    list.fold(
      list.repeat(Nil, 6),
      #(esper_first, ally_first, esper, ally),
      fn(so_far, _) {
        let #(esper_read, ally_read, esper, ally) = so_far
        driven_time.advance(time:, ms: 200)
        let #(esper_more, esper) = read(time, esper)
        let #(ally_more, ally) = read(time, ally)
        #(
          list.append(esper_read, esper_more),
          list.append(ally_read, ally_more),
          esper,
          ally,
        )
      },
    )
  let heals_of = fn(frames, unit) {
    list.count(goes_on(frames, unit), fn(go) { list.contains(go.1, dash_heal) })
  }
  list.each([#("the Esper", esper_read), #("the ally", ally_read)], fn(reader) {
    let #(who, frames) = reader
    assert heals_of(frames, esper.unit) == 1
      as { "opcode.0x7f4: " <> who <> " reads the dash heal the Esper once" }
    assert heals_of(frames, ally.unit) == 1
      as { "opcode.0x7f4: " <> who <> " reads the dash heal the ally once" }
  })

  game_client.close(game: ally.game)
  game_client.close(game: esper.game)
  login_support.stop(started)
}

type Way {
  Crashes
  Camps
}

// Whole server: the field's owner, the ally's connection and the map's news of a unit that is gone must agree, over two real connections
pub fn a_caster_that_leaves_takes_its_field_off_the_allies_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each([Crashes, Camps], fn(way) {
    let pair = grouped_pair()
    let time = pair.time
    // The Medic is outside at the go and walks in, so it holds the buff from a later look.
    walk_to(game: pair.medic.game, z: away, clock: 100)
    let #(_, medic) = read(time, pair.medic)
    let #(_, warrior) = read(time, pair.warrior)
    press(warrior, class_id: 1, base: field_base)
    let #(_, warrior) = read(time, warrior)
    let #(at_the_go, medic) = read(time, medic)
    let assert [cast_id] = casts_of(at_the_go, field_spell)
      as "opcode.0x7ff: the Medic sees the Warrior start the field"
    walk_to(game: medic.game, z: beside, clock: 200)
    let #(_, medic) = read(time, medic)
    let #(_, warrior) = read(time, warrior)
    driven_time.advance(time:, ms: 500)
    let #(_, warrior) = read(time, warrior)
    let #(walked_in, medic) = read(time, medic)
    assert given(walked_in, cast_id, medic.unit)
      as "opcode.0x7f4: the Medic that walks in is given the field's change"
    let after = case way {
      Crashes -> {
        // A killed process tells each of its watchers in turn, and the unit's turn may come
        // after any other's. No settled read sees a notice that is not sent yet, so this read
        // waits for the frame itself.
        process.kill(pair.warrior_connection)
        let #(after, _) =
          game_client.read_until(
            game: medic.game,
            have: medic.have,
            found: fn(frames) { taken(frames, cast_id, medic.unit) },
          )
        after
      }
      Camps -> {
        game_client.send_world(game: warrior.game, message_id: 0x00BF, body: <<
          1,
        >>)
        let #(_, warrior_have) =
          game_client.read_message(
            game: warrior.game,
            have: warrior.have,
            message_id: 0x0092,
          )
        game_client.send_world(
          game: warrior.game,
          message_id: 0x00C0,
          body: <<>>,
        )
        let #(_, _) =
          game_client.read_message(
            game: warrior.game,
            have: warrior_have,
            message_id: 0x0594,
          )
        let #(after, _) = read(time, medic)
        after
      }
    }
    assert taken(after, cast_id, medic.unit)
      as "opcode.0x811 or 0x7fe: the field leaves the Medic with its caster"
    game_client.close(game: warrior.game)
    close(pair)
  })
}

// Whole server: the field's looks, the map's moves and the group must agree, and each of three clients reads what the two players give each other
pub fn a_warriors_field_and_a_medics_shield_reach_an_ally_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let pair = grouped_pair()
  let time = pair.time
  let watcher = third_player(pair)
  let #(_, warrior) = read(time, pair.warrior)
  let #(_, medic) = read(time, pair.medic)

  press(warrior, class_id: 1, base: field_base)
  let #(_, warrior) = read(time, warrior)
  let #(medic_read, medic) = read(time, medic)
  let #(watcher_read, watcher) = read(time, watcher)
  let assert [cast_id] = casts_of(medic_read, field_spell)
    as "opcode.0x7ff: the Medic sees the Warrior start the field"
  assert given(medic_read, cast_id, medic.unit)
    as "opcode.0x7f4: the field gives the Medic beside it its change"
  assert given(watcher_read, cast_id, medic.unit)
    as "opcode.0x7f4: and the third player reads the same"

  walk_to(game: medic.game, z: away, clock: 100)
  let #(_, medic) = read(time, medic)
  let #(_, warrior) = read(time, warrior)
  driven_time.advance(time:, ms: 500)
  let #(_, warrior) = read(time, warrior)
  let #(medic_read, medic) = read(time, medic)
  let #(watcher_read, watcher) = read(time, watcher)
  assert taken(medic_read, cast_id, medic.unit)
    as "opcode.0x811: the Medic that walks out loses the change"
  assert taken(watcher_read, cast_id, medic.unit)
    as "opcode.0x811: and the third player reads the same"

  walk_to(game: medic.game, z: beside, clock: 200)
  let #(_, medic) = read(time, medic)
  let #(_, warrior) = read(time, warrior)
  driven_time.advance(time:, ms: 500)
  let #(_, warrior) = read(time, warrior)
  let #(medic_read, medic) = read(time, medic)
  let #(watcher_read, watcher) = read(time, watcher)
  assert given(medic_read, cast_id, medic.unit)
    as "opcode.0x7f4: the Medic that is back is given the change again"
  assert given(watcher_read, cast_id, medic.unit)
    as "opcode.0x7f4: and the third player reads the same"

  press(medic, class_id: 4, base: surge_base)
  let #(_, medic) = read(time, medic)
  // Shield Surge's cast takes 1500 ms (Spell4 30354 castTime); its heal's child goes then.
  driven_time.advance(time:, ms: 1500)
  let #(_, medic) = read(time, medic)
  let #(warrior_read, warrior) = read(time, warrior)
  let #(watcher_read, watcher) = read(time, watcher)
  let healed = fn(frames) {
    list.any(goes_on(frames, warrior.unit), fn(go) {
      list.contains(go.1, surge_heal)
    })
  }
  assert healed(warrior_read)
    as "opcode.0x7f4: Shield Surge's go lists the Warrior with its shield heal"
  assert healed(watcher_read)
    as "opcode.0x7f4: and the third player reads the same"

  game_client.close(game: watcher.game)
  game_client.close(game: warrior.game)
  game_client.close(game: medic.game)
  login_support.stop(pair.started)
}

/// Power Link, Spell4 53599 of Spell4Base 35146: its child 79790 is a field without an end,
/// whose Fluff row 210628 marks an ally, and its tick casts 79787, whose row 210445 is the
/// damage bonus. EldanAugmentation 98 unlocks it (SpellLevel 928, Prerequisite 24580).
const power_link_base = 35_146

/// AMP 98 is of its category's third tier, which opens after 3 points in the first and 11 in
/// the first two (EldanAugmentationCategory 1): these spend 13 of a level 18 player's 15.
const power_link_amps = [84, 85, 86, 83, 91, 98]

const power_link_mark = 210_628

const power_link_bonus = 210_445

/// Relentless Strikes (Spell4Base 18309): a strike on a foe gives 180 Kinetic Energy, and
/// Power Link needs 250 of it and drains it.
const strikes_base = 18_309

/// The cast ids of the 0x7f4 among the frames that list `unit` with the row `row`.
fn casts_giving(frames: List(Frame), unit: Int, row: Int) -> List(Int) {
  list.filter_map(goes_on(frames, unit), fn(go) {
    case list.contains(go.1, row) {
      True -> Ok(go.0)
      False -> Error(Nil)
    }
  })
}

/// Advances the clock in steps of 250 ms, the tick of Power Link, and reads both clients
/// after each.
fn over(
  time: driven_time.Time,
  pair: #(Player, Player),
  steps steps: Int,
) -> #(List(Frame), List(Frame), #(Player, Player)) {
  list.fold(list.repeat(Nil, steps), #([], [], pair), fn(so_far, _) {
    let #(warrior_read, medic_read, #(warrior, medic)) = so_far
    driven_time.advance(time:, ms: 250)
    let #(warrior_more, warrior) = read(time, warrior)
    let #(medic_more, medic) = read(time, medic)
    #(
      list.append(warrior_read, warrior_more),
      list.append(medic_read, medic_more),
      #(warrior, medic),
    )
  })
}

/// A world with one Dagun that does no harm, that the strikes do not kill and that does not
/// walk up to whoever hurts it, so that each strike's cone of 1 to 7 keeps it in front of the
/// Warrior (planted test data).
fn world_with_a_standing_dagun(
  time: driven_time.Time,
) -> login_support.Started {
  let dagun =
    spawn_support.spawn_dealing(
      spawn: spawn_support.dagun(number: 1, x: 0.0),
      damage: 0,
    )
  let attack = dagun.combat.attack
  world_with_spawns_respawning(
    spawns: [
      creature_spawn.Spawn(
        ..dagun,
        place: beast_place(x: 1.5, z: dagun_z),
        health: 100_000,
        max_health: 100_000,
        combat: creature_combat.Combat(
          ..dagun.combat,
          attack: creature_combat.Attack(..attack, run_speed: 0.0),
        ),
      ),
    ],
    respawn_ms: 60_000,
    tables: client_tables.shared(),
    time:,
  )
}

// Whole server: the Warrior's Kinetic Energy from a creature, the field's looks, the ticking casts and the group must agree, and the Medic's client reads what it holds
pub fn power_link_reaches_a_party_member_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let time = driven_time.new()
  let started = world_with_a_standing_dagun(time)
  let pair = grouped_pair_on(time:, started:, warrior_amps: power_link_amps)
  // 4 m short of the Dagun, the Medic 1 m behind the Warrior.
  let near = dagun_z +. 4.0
  walk_to(game: pair.warrior.game, z: near, clock: 100)
  walk_to(game: pair.medic.game, z: near +. 1.0, clock: 100)
  let #(_, warrior) = read(time, pair.warrior)
  let #(_, medic) = read(time, pair.medic)
  // Six strikes fill the Warrior's 1000 Kinetic Energy.
  let players =
    list.fold([1, 2, 3, 4, 5, 6], #(warrior, medic), fn(players, number) {
      game_client.press_ability(
        game: { players.0 }.game,
        client_cast_id: number,
        bag_index: connection_support.bag_index_of(
          tables: client_tables.shared(),
          class_id: 1,
          level:,
          ability: strikes_base,
        ),
        target: 0,
      )
      over(time, players, steps: 3).2
    })

  press(players.0, class_id: 1, base: power_link_base)
  let #(pressed, warrior) = read(time, players.0)
  let #(at_the_go, medic) = read(time, players.1)
  assert refusals(frames: pressed) == []
    as "opcode.0x7fc: Power Link is accepted"
  let #(_, inside, players) = over(time, #(warrior, medic), steps: 2)
  let inside = list.append(at_the_go, inside)
  let unit = medic.unit
  let assert [mark, ..] = casts_giving(inside, unit, power_link_mark)
    as "opcode.0x7f4: 79790's field marks the Medic"
  assert casts_giving(inside, unit, power_link_bonus) != []
    as "opcode.0x7f4: the Medic is given the damage bonus"

  // The Medic walks 30 m from the Warrior, outside the 25 m of the area.
  let #(walking, medic) = walked(time, players.1, z: near +. 30.0, clock: 200)
  let #(_, more, players) = over(time, #(players.0, medic), steps: 2)
  let walking = list.append(walking, more)
  assert taken(walking, mark, unit)
    as "opcode.0x811: the Medic that walks out loses the mark"
  let held = list.append(inside, walking)
  let assert Ok(bonus) = list.last(casts_giving(held, unit, power_link_bonus))
    as "the last cast that gave the Medic the bonus"
  let #(_, outside, players) = over(time, players, steps: 1)
  assert casts_giving(outside, unit, power_link_bonus) == []
    as "opcode.0x7f4: outside, no more bonus"
  assert taken(list.append(held, outside), bonus, unit)
    as "opcode.0x811 or 0x7fe: and the one it held is taken off"

  let #(back, medic) = walked(time, players.1, z: near +. 1.0, clock: 300)
  let #(_, more, players) = over(time, #(players.0, medic), steps: 2)
  let back = list.append(back, more)
  assert casts_giving(back, unit, power_link_mark) != []
    as "opcode.0x7f4: back inside, the Medic is marked again"
  let assert Ok(bonus) = list.last(casts_giving(back, unit, power_link_bonus))
    as "opcode.0x7f4: and given the bonus again"

  press(players.0, class_id: 1, base: power_link_base)
  let #(_, warrior) = read(time, players.0)
  let #(off, medic) = read(time, players.1)
  assert taken(off, mark, unit)
    as "opcode.0x811 or 0x7fe: switched off, the mark leaves the Medic"
  assert taken(off, bonus, unit) as "and the bonus"
  let #(_, later, #(warrior, medic)) = over(time, #(warrior, medic), steps: 2)
  assert casts_giving(later, unit, power_link_bonus) == []
    as "and no bonus starts again"

  game_client.close(game: warrior.game)
  game_client.close(game: medic.game)
  login_support.stop(pair.started)
}
