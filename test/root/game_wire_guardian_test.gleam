//// A level 3 Medic fights a difficulty 4 tank Crystal Guardian on the whole server, as the
//// Exile Medic bot does on quest 3486: the Medic stands just outside the guardian's aggro
//// ring and presses the killer of the fight plan (Discharge) until one of them dies. The
//// guardian is Creature2 11925 (difficulty 4, archetype 6, level 3), loaded from the
//// client's rows. Expected values come from these places.
//// - The plan is `fight_plan.plan` over the six Exile classes' rows (`fight_plan_test`): the
////   Medic's killer is Discharge (Spell4Base 38201, bag index 0), a channel whose first go
////   is its channelInitialDelay 410 ms, a cone of 1 to 15 metres, and the Medic stands 10.5
////   metres from its target, just outside the aggro ring of 10.
//// - The guardian strikes by Spell4 5649 (effect 184741) for 68 before mitigation
////   (`damage_test`), and a level 3 Medic holds 942 health and 450 shield (`gear_test`).
//// - The guardian's health is 476, the recorded value of the world database that live spawns
////   carry (`world_data.spawn_health`, a retail record; the client's own Base Health at level
////   3 is 308, `damage_test`'s `loaded` spawn).
//// What this test shows is one guardian against one Medic. On quest 3486 the bot's Medic meets
//// nine guardians (Creature2 11925 at units 292 to 300), so a death there is more than one
//// guardian's punches.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/fight_plan
import bots/game_client
import bots/silence
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/unit/unit_fields
import gleam/list
import shared/creature/spawn_support
import support/driven_time
import support/game_wire_support.{
  beast_place, new_player_at_level, read_settled, send_play,
}
import support/login_support
import support/spell_tables
import tools/owned_test

/// The Medic's bag: the Spell4Base of the level-1 abilities at bag index 0, 1 and 2.
const medics_bag = [#(0, 38_201), #(1, 16_322), #(2, 26_543)]

/// Where the new player stands: the character's place (`new_player_at_level`) is x 1.5, y 2.5 and
/// z 3.5, and the spawn is placed before the player exists, so the test asserts it after entry.
const player_x = 1.5

const player_z = 3.5

/// The server's `aggro_range`, in metres.
const aggro_range_metres = 10.0

/// How a fight of one Medic and one guardian ended.
type Outcome {
  Outcome(guardian_died: Bool, medic_died: Bool, frames: List(Frame))
}

/// The deaths read in the fight, as an outcome.
fn outcome_of(
  frames frames: List(Frame),
  medic medic: Int,
  guardian guardian: Int,
) -> Outcome {
  let deaths = game_client.deaths_in(frames:)
  Outcome(
    guardian_died: list.contains(deaths, #(guardian, True)),
    medic_died: list.contains(deaths, #(medic, True)),
    frames:,
  )
}

// Whole server: the guardian fight is a Medic bot on a real connection to a server of its own, which no layer below holds
pub fn the_medic_plan_kills_a_difficulty_4_tank_guardian_before_it_kills_the_medic_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(plan) =
    fight_plan.plan(
      bag: medics_bag,
      rows: fight_plan.Rows(
        plans: spell_tables.fixture_plans(),
        areas: spell_tables.fixture_areas(),
        aggro_range_metres:,
      ),
    )
    as "the Medic's bag has a plan"
  let killer = plan.killer
  let time = driven_time.new()
  let guardian_z = player_z -. killer.stand_metres
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [
              Spawn(
                ..spawn_support.loaded(creature_id: 11_925, level: 3),
                health: 476,
                max_health: 476,
                health_source: unit_fields.Recorded,
                id: SpawnId(1),
                place: beast_place(x: player_x, z: guardian_z),
              ),
            ],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 3,
    )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.length(game_client.creatures_created_in(frames:)) >= 1
      && game_client.entry_ended(frames)
    })
  let assert [guardian] = game_client.creatures_created_in(frames: entry)
    as "the guardian is in sight"
  let medic = game_client.unit_create_player_in(frames: entry).unit_id
  let own =
    game_client.placed_at(unit: game_client.unit_create_player_in(frames: entry))
  assert own.0 == player_x && own.2 == player_z
    as "the Medic stands where the guardian's place was worked out from"
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(own.0, own.2), target: #(
      player_x,
      guardian_z,
    )),
    clock: 100,
  )
  let fought =
    fight_bot.presses_until_the_target_dies(
      ability: fight_bot.Ability(
        bag_index: killer.bag_index,
        cast_ms: killer.lands_ms,
        lingers_ms: killer.wait_ms - killer.lands_ms,
        strikes_most: killer.strikes_most,
      ),
      aim: fn(_) { Nil },
      reading: fn(game, have) { read_settled(time:, game:, have:) },
      advance: driven_time.advance(time:, ms: _),
      recharge_ms: 0,
      game:,
      have:,
      caster: medic,
      target: guardian.unit_id,
      cast_id: 1,
      seen: [],
      silence: silence.Final,
    )
  let frames = case fought {
    Ok(#(frames, _)) -> frames
    Error(refused) -> refused.frames
  }
  let outcome = outcome_of(frames:, medic:, guardian: guardian.unit_id)
  // The guardian does strike the Medic: a go (0x7f4) of the fight holds blows on the Medic.
  let struck =
    list.any(game_client.fight_in(frames:), fn(event) {
      case event {
        game_client.Went(_, targets) ->
          list.any(targets, fn(target) { target.0 == medic && target.1 != [] })
        _ -> False
      }
    })
  assert struck
    as "the guardian's punches land on the Medic, so the fight is a real one"
  assert outcome.guardian_died && !outcome.medic_died
    as "Discharge takes the guardian to 0 before the guardian's punches take the Medic's 942 health and 450 shield"
}
