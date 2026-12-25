//// What the character's rule tells the who index (`character_rule`, `who_list`) when what the
//// list shows of the player changes. Expected values come from these places.
//// - `opcode.0x95a`: a row the list shows holds the level, the path and the zone.
//// - Design: the index is told the whole row, once for each change.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/experience.{
  Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/guild/guild
import genesis_prime/character/message as character_message
import genesis_prime/character/who_list
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/store/store
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/who.{type WhoPlayer}
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/guilds_rule_support as guilds
import support/path_change_support
import support/path_unlock_support as unlock_support
import tools/owned_test

fn taken(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

/// The rows the outs tell the who index of, in order.
fn entered_rows(outs outs: List(Out)) -> List(WhoPlayer) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.Listed(who_list.TellIndex(who_index.Enter(row:))) ->
        Ok(row.player)
      _ -> Error(Nil)
    }
  })
}

pub fn a_level_zone_or_path_change_tells_one_enter_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let held = player.character
  // A player of path 3 that holds paths 0, 2 and 3 and has made no change, so the change is free.
  let state =
    State(
      ..held,
      loaded: store.Character(..held.loaded, path: 3),
      unlocked_paths: 0b1101,
      path_changed_at: None,
    )
  let #(state, outs) =
    taken(state:, rules:, message: character_message.WhoEntered)
  let assert [first] = entered_rows(outs:) as "the entry tells the row"
  // The zone: another one than the row holds.
  let zone = case first.world_zone_id {
    1304 -> 6009
    _ -> 1304
  }
  let message = driver.a_zone_changed(zone, from: state.unit)
  let #(state, outs) = taken(state:, rules:, message:)
  let assert [moved] = entered_rows(outs:) as "a zone change tells one Enter"
  assert moved == who.WhoPlayer(..first, world_zone_id: zone)
  let #(state, outs) = taken(state:, rules:, message:)
  assert entered_rows(outs:) == [] as "the same zone again changes nothing"
  // The level.
  let gain = fn(effects, level) {
    character_message.Credited(credited: Credited(
      progress: Progress(experience: 3000, level:, rest_experience: 0),
      effects:,
    ))
  }
  let sent = GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7)
  let #(state, outs) = taken(state:, rules:, message: gain([sent], first.level))
  assert entered_rows(outs:) == [] as "a gain with no rise changes nothing"
  let #(state, outs) =
    taken(state:, rules:, message: gain([sent, LevelRose(level: 4)], 4))
  let assert [rose] = entered_rows(outs:) as "a level change tells one Enter"
  assert rose == who.WhoPlayer(..moved, level: 4)
  // The path: asked, then saved.
  let #(state, asking) =
    path_change_support.requested(
      state:,
      rules:,
      now: world_entry_support.now(),
      seq: 1,
      path: 0,
      pays: False,
      in_combat: False,
      place: path_change_support.zone_of_episodes(),
    )
  let #(_, saved) =
    unlock_support.answered_and_applied(
      state:,
      rules:,
      answer: store.ItemsSaved,
    )
  let assert [changed] = entered_rows(outs: list.append(asking, saved))
    as "a path change tells one Enter"
  assert changed == who.WhoPlayer(..rose, path: 0)
}

pub fn the_who_row_holds_the_name_of_the_characters_guild_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(medic, rules) = driver.a_medic_at(level: 3)
  let held = medic.character
  let entry = fn(state) {
    let #(_, outs) =
      taken(state:, rules:, message: character_message.WhoEntered)
    let assert [row] = entered_rows(outs:)
    row.guild_name
  }
  assert entry(held) == None
  let player =
    guild.Player(
      connection: rules.connection,
      character_id: held.character_id,
      name: held.loaded.name,
      faction_id: held.loaded.faction_id,
      account_id: rules.account_id,
      session_epoch: held.saves.session_epoch,
      level: 3,
      path: held.loaded.path,
    )
  let entered = guild.entered(state: held.guild, player:, realm_id: 1).0
  let #(member, _) =
    guild.delivered(
      state: entered,
      player:,
      addressed: guilds_rule.Addressed(
        to: held.character_id,
        delivery: guilds_rule.Standing(
          guild: Some(guilds.standing(1, guild: 7, rank: 9, members: 2)),
          online_count: 1,
          enter_number: entered.enter_number,
        ),
      ),
      now_unix_ms: 0,
    )
  assert entry(State(..held, guild: member)) == Some("Guild7")
}
