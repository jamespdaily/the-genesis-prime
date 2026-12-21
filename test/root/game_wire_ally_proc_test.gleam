//// A Spellslinger's Healing Salve on an ally, on the whole server: the ally a creature hurts is
//// healed by the Spellslinger's proc, as the two players' clients read it.
//// Every wait is for bytes the server writes or for a message of the one sender it waits
//// for, with a deadline a passing test never reaches. The tree, the logins and the players
//// come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import support/client_tables
import support/driven_time
import support/game_connection_support as connection_support
import support/game_wire_support.{
  TwoEntered, dagun_attack_interval_ms, dagun_z, health_in,
  read_after_the_map_and_the_creature_took_it, read_settled, refusals,
  two_players_enter_after, unit_of, walk_to, world_with_a_dagun_on,
}
import support/login_support
import support/spell_tables
import tools/owned_test
import unitest

/// The Dagun's attack row, Spell4Effects 184741 (Spell4 5649): the row a blow's description of
/// the 0x7f4 names.
const dagun_attack_effect = 184_741

/// Healing Salve's heal, Spell4 39127, and the child 39386 that holds the proc rows and is the
/// root and the parent of each fire.
const heal = 39_127

const salve_child = 39_386

/// Each description the 0x7f4 of the frames lists on `unit`, in order.
fn descriptions_on(
  frames frames: List(Frame),
  unit unit: Int,
) -> List(game_client.Blow) {
  list.flat_map(game_client.fight_in(frames:), fn(event) {
    case event {
      game_client.Went(targets:, ..) ->
        targets
        |> list.filter(fn(target) { target.0 == unit })
        |> list.flat_map(fn(target) { target.1 })
      _ -> []
    }
  })
}

/// The Dagun's blows among the frames, as the target `unit` reads them: each description of the
/// attack row on that unit, in order.
fn blows_on(
  frames frames: List(Frame),
  unit unit: Int,
) -> List(game_client.Blow) {
  list.filter(descriptions_on(frames:, unit:), fn(blow) {
    blow.effect_id == dagun_attack_effect
  })
}

/// How many times each step of the health the frames give `unit` (starting from `start`) falls
/// and rises, in that order.
fn falls_and_rises(
  start start: Int,
  healths healths: List(Int),
) -> #(Int, Int) {
  list.fold(healths, #(start, #(0, 0)), fn(so_far, health) {
    let #(before, #(falls, rises)) = so_far
    case health < before, health > before {
      True, _ -> #(health, #(falls + 1, rises))
      _, True -> #(health, #(falls, rises + 1))
      False, False -> #(health, #(falls, rises))
    }
  }).1
}

/// The primary target, root, parent and caster of each 0x7ff of the heal 39127 among the frames.
fn heal_starts_in(frames frames: List(Frame)) -> List(#(Int, Int, Int, Int)) {
  list.filter_map(
    connection_support.decoded(
      frames,
      spell_started.message_id,
      spell_started.decode,
    ),
    fn(start) {
      case start.spell4_id == heal {
        True ->
          Ok(#(
            start.primary_target_unit_id,
            start.root_spell4_id,
            start.parent_spell4_id,
            start.caster_unit_id,
          ))
        False -> Error(Nil)
      }
    },
  )
}

// Whole server: the spellslinger's cast, the creature's hit and the heal on the ally need the map, the unit, the cast flow and two connections under a listener
pub fn a_spellslinger_pressing_healing_salve_has_the_ally_in_range_healed_when_a_creature_hurts_it_once_in_two_seconds_on_the_whole_server_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  let time = driven_time.new()
  let tables = client_tables.shared()
  // The sources of the fires (Spell4Effects 86457's window and count, the Dagun's interval),
  // pinned from the tables before anything runs: blows one interval apart, the first at one
  // interval, fire at the first and the third and not at the second or the fourth when all
  // four land. A player deflects a blow by chance (BaseAvoidChance 0.05, CreatureLevel row
  // 101), and a deflected blow raises no TakesDamage, so the test reads which blows landed
  // and expects a fire at each landed blow with no fire in the window before it.
  let row = spell_tables.effect_row_in(tables:, id: 86_457)
  let interval_ms = dagun_attack_interval_ms()
  assert row.effect_type == 14 && row.data_bits05 == 1
    as "Spell4Effects 86457 is a Proc row that fires once in its window (effectType.14.limits)"
  assert interval_ms < row.data_bits04 && 2 * interval_ms >= row.data_bits04
    as "the Dagun's blows are one interval apart: the second blow is inside the window of the first fire and the third is outside it, so blows 1 and 3 fire and 2 and 4 do not"
  let started = world_with_a_dagun_on(tables:, blow: Some(100), time:)
  let TwoEntered(
    first: caster,
    second: ally,
    first_burst:,
    first_acted:,
    second_burst:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) =
    two_players_enter_after(
      started:,
      first_class: 7,
      level: 10,
      // The Dagun's 0x262 is in the burst when the map's notice reached the unit before its
      // entry (genesis_prime/unit/entry), and after it otherwise.
      first_acts: fn(game, have) { read_settled(time:, game:, have:) },
    )
  let assert [dagun] =
    game_client.creatures_created_in(frames: list.append(
      first_burst,
      first_acted,
    ))
  let caster_unit =
    game_client.unit_create_player_in(frames: first_burst).unit_id
  let ally_unit = unit_of(seen_second)
  let entry_health = health_in(frames: second_burst)
  assert entry_health > 4 * 100
    as "the ally enters with far more health than four planted blows of 100 take"
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
  game_client.send_world(
    game: caster,
    message_id: terrain_loaded.message_id,
    body:,
  )
  game_client.send_world(
    game: ally,
    message_id: terrain_loaded.message_id,
    body:,
  )
  // The press: Healing Salve (Spell4 39121, Spell4Base 23468, castTime 1000) with the ally
  // standing beside the caster, inside its 20 m; the go and the ally's own listing of it come
  // before the ally walks, so no blow can fall before the proc rows are held on the ally.
  let bag_index =
    connection_support.bag_index_of(
      tables:,
      class_id: 7,
      level: 10,
      ability: 23_468,
    )
  game_client.press_ability(
    game: caster,
    client_cast_id: 1,
    bag_index:,
    target: 0,
  )
  let #(pressed, first_have) =
    read_settled(time:, game: caster, have: first_have)
  assert refusals(frames: pressed) == []
    as "opcode.0x7fc: Healing Salve is planned, so the press is not refused"
  let #(_, second_have) = read_settled(time:, game: ally, have: second_have)
  driven_time.advance(time:, ms: 1000)
  let #(_, second_have) =
    game_client.read_until(game: ally, have: second_have, found: fn(frames) {
      list.any(game_client.casts_in(frames:), fn(event) {
        case event {
          game_client.CastWent(..) -> True
          _ -> False
        }
      })
    })
  // The ally walks into the Dagun's ring (9 m, inside its aggro range): the Dagun's blows fall
  // at one interval, two, three and four after this moment on the driven clock.
  walk_to(game: ally, z: dagun_z +. 9.0, clock: 100)
  let #(walked, second_have) =
    read_after_the_map_and_the_creature_took_it(
      game: ally,
      have: second_have,
      started:,
      dagun: dagun.unit_id,
      pongs: #(1, 2),
    )
  // A fire's heal go lists the ally only when the ally's answer to the heal strike reaches the
  // caster inside the round's 1000 ms deadline on the driven clock (strike_tell.deadline_ms).
  // The driven clock waits for the map's participants before each advance, so the answer is in
  // time unless a process outside the clock (the scratch delay on the map's sends) holds it
  // past the deadline. The test reads the heal's go before it advances the clock to the next
  // blow, and the go's listing of the ally is left to the amount assertion at the end.
  let #(ally_read, second_have, landed, fired) =
    list.fold([1, 2, 3, 4], #(walked, second_have, [], []), fn(so_far, number) {
      let #(read, second_have, landed, fired) = so_far
      let landed_before = list.length(blows_on(frames: read, unit: ally_unit))
      let missed_before = list.length(game_client.missed_in(frames: read))
      let goes_before = heal_goes_in(frames: read)
      driven_time.advance(time:, ms: interval_ms)
      let #(more, second_have) =
        game_client.read_until(game: ally, have: second_have, found: fn(frames) {
          let seen = list.append(read, frames)
          list.length(blows_on(frames: seen, unit: ally_unit)) > landed_before
          || list.length(game_client.missed_in(frames: seen)) > missed_before
        })
      let read = list.append(read, more)
      let blows_now = list.length(blows_on(frames: read, unit: ally_unit))
      let missed_now = list.length(game_client.missed_in(frames: read))
      let blow_landed = blows_now > landed_before
      let fired_before = result.unwrap(list.last(fired), False)
      let fires = blow_landed && !fired_before
      let #(go, second_have) = case fires {
        True ->
          game_client.read_until(
            game: ally,
            have: second_have,
            found: fn(frames) {
              let seen = list.append(read, frames)
              heal_goes_in(frames: seen) > goes_before
              || list.length(blows_on(frames: seen, unit: ally_unit))
              > blows_now
              || list.length(game_client.missed_in(frames: seen)) > missed_now
            },
          )
        False -> #([], second_have)
      }
      let read = list.append(read, go)
      let unfired =
        "opcode.0x7f4: blow "
        <> int.to_string(number)
        <> " landed with no heal in the window before it, so the proc fires, and its heal's go is read before the next blow's frames"
      assert !fires || heal_goes_in(frames: read) > goes_before as unfired
      #(
        read,
        second_have,
        list.append(landed, [blow_landed]),
        list.append(fired, [fires]),
      )
    })
  let blows = blows_on(frames: ally_read, unit: ally_unit)
  let landed_count = list.count(landed, fn(blow_landed) { blow_landed })
  let fire_count = list.count(fired, fn(fires) { fires })
  let deflected_count = list.length(game_client.missed_in(frames: ally_read))
  assert landed_count + deflected_count == 4
    as "the Dagun strikes the ally at each of its four ticks: a blow is read as a description or as a deflect (0x7fb), and each tick gave one of them"
  assert list.length(blows) == landed_count
    as "each landed tick is one description of the attack row on the ally"
  assert fire_count >= 1
    as "at least one blow landed, so the proc fired at the first landed blow: a heal missing here is the proc's, not a deflect's (four deflects of 0.05 are 6 in a million)"
  assert list.all(blows, fn(blow) { blow.health_damage > 0 })
    as "opcode.0x7f4: each blow that landed took health from the ally, so each raised TakesDamage"
  // The caster reads up to the ally's health news of blow 4 falling: the ally's connection
  // sends the news before the event tell of the same blow, so the fall of blow 4 follows the
  // event tell of blow 3 and the caster has by then taken every tell of blows 1 to 3.
  let ally_health_in = fn(frames) {
    falls_and_rises(
      start: health_in(frames: [seen_second]),
      healths: game_client.health_of(
        events: game_client.fight_in(frames:),
        unit: ally_unit,
      ),
    )
  }
  let #(caster_read, _) =
    game_client.read_until(game: caster, have: first_have, found: fn(frames) {
      ally_health_in(frames).0 >= landed_count
      && list.length(heal_starts_in(frames:)) >= fire_count
    })
  assert heal_starts_in(frames: caster_read)
    == list.repeat(
      #(ally_unit, salve_child, salve_child, caster_unit),
      fire_count,
    )
    as "opcode.0x7ff: the caster reads exactly one child cast of 39127 for each fire (the first landed blow and each landed blow two intervals after the last fire), each naming the ally as its primary target and 39386 as its root and parent"
  assert game_client.casts_in(frames: list.append(pressed, caster_read))
    |> list.filter(fn(event) {
      case event {
        game_client.CastConfirmed(..) -> True
        _ -> False
      }
    })
    |> list.length
    == 1
    as "opcode.0x7fd: only the press is answered; a proc's child cast has no press to answer"
  // The ally reads its health rise once for each fire.
  let #(ally_rest, _) =
    game_client.read_until(game: ally, have: second_have, found: fn(frames) {
      let healths =
        game_client.own_health_of(
          events: game_client.fight_in(frames: list.append(ally_read, frames)),
          unit: ally_unit,
        )
      falls_and_rises(start: entry_health, healths:).1 >= fire_count
    })
  let ally_frames = list.append(ally_read, ally_rest)
  let healths =
    game_client.own_health_of(
      events: game_client.fight_in(frames: ally_frames),
      unit: ally_unit,
    )
  assert falls_and_rises(start: entry_health, healths:)
    == #(landed_count, fire_count)
    as "opcode.0x92f: the ally's health fell at each blow that landed and rose at each heal"
  assert list.map(heal_starts_in(frames: ally_frames), fn(start) { start.3 })
    == list.repeat(caster_unit, fire_count)
    as "opcode.0x7ff: the ally's client reads each heal as a cast of the Spellslinger"
  let amounts = heal_amounts_on(frames: ally_frames, unit: ally_unit)
  assert list.length(amounts) == fire_count
    && list.all(amounts, fn(amount) { amount > 0 })
    as "opcode.0x7f4: the ally's client reads each heal's go listing an amount above 0"
  game_client.close(game: caster)
  game_client.close(game: ally)
  login_support.stop(started)
}

/// How many goes (0x7f4) the frames hold for the casts the frames start of the heal 39127.
fn heal_goes_in(frames frames: List(Frame)) -> Int {
  let events = game_client.fight_in(frames:)
  let heal_casts =
    list.filter_map(events, fn(event) {
      case event {
        game_client.Started(cast_id:, spell4_id:, ..) if spell4_id == heal ->
          Ok(cast_id)
        _ -> Error(Nil)
      }
    })
  list.count(events, fn(event) {
    case event {
      game_client.Went(cast_id:, ..) -> list.contains(heal_casts, cast_id)
      _ -> False
    }
  })
}

/// The amount of each description of the heal 39127's go the frames list on `unit`: every
/// description that is not the Dagun's blow.
fn heal_amounts_on(frames frames: List(Frame), unit unit: Int) -> List(Int) {
  descriptions_on(frames:, unit:)
  |> list.filter(fn(blow) { blow.effect_id != dagun_attack_effect })
  |> list.map(fn(blow) { blow.raw_damage })
}
