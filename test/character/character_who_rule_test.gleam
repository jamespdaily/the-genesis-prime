//// What the character's rule tells the who index (`character_rule`, `who_list`) when what the
//// list shows of the player changes. Expected values come from these places.
//// - `opcode.0x95a`: a row the list shows holds the level, the path and the zone.
//// - Design: the index is told the whole row, once for each change.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/experience.{
  Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/friendship/friendship
import genesis_prime/character/guild/guild
import genesis_prime/character/message as character_message
import genesis_prime/character/who_list
import genesis_prime/data/message/friendship_presence
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/store/store
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/who.{type WhoPlayer}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/friendship_support
import support/game_connection_support
import support/guilds_rule_support as guilds
import support/own_status_support
import support/path_change_support
import support/path_unlock_support as unlock_support
import support/who_support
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
  list.map(told_rows(outs:), fn(row) { row.player })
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
  let #(state, saved) =
    unlock_support.answered_and_applied(
      state:,
      rules:,
      answer: store.ItemsSaved,
    )
  let assert [changed] = entered_rows(outs: list.append(asking, saved))
    as "a path change tells one Enter"
  assert changed == who.WhoPlayer(..rose, path: 0)
  // The nickname, the public note and the state the account's friends are shown.
  let told = fn(state, asked) {
    let #(asking, first) = own_status_support.asked(state:, rules:, asked:)
    let #(state, then) =
      own_status_support.answered(
        state: asking,
        rules:,
        answer: store.OwnStatusSaved,
      )
    #(state, entered_rows(outs: list.append(first, then)))
  }
  let #(state, rows) = told(state, own_status_support.nickname("Nick"))
  let named = who.WhoPlayer(..changed, nickname: "Nick")
  assert rows == [named] as "a nickname change tells one Enter"
  let #(state, rows) = told(state, own_status_support.note("about me"))
  let noted = who.WhoPlayer(..named, public_note: "about me")
  assert rows == [noted] as "a public note change tells one Enter"
  let #(_, rows) = told(state, own_status_support.presence(1))
  assert rows == [who.WhoPlayer(..noted, presence: friendship_presence.Away)]
    as "a state change tells one Enter"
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
      ..guilds.player(1),
      connection: rules.connection,
      character_id: held.character_id,
      name: held.loaded.name,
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
          guilds: [
            guilds_rule.Counted(
              guild: guilds.standing(1, guild: 7, rank: 9, members: 2),
              online_count: 1,
            ),
          ],
          enter_number: entered.enter_number,
        ),
      ),
      now_unix_ms: 0,
    )
  assert entry(State(..held, guild: member)) == Some("Guild7")

  // A circle on the nameplate: the row holds the guild's name, never the circle's.
  let in_these = fn(all) {
    guild.delivered(
      state: entered,
      player:,
      addressed: guilds_rule.Addressed(
        to: held.character_id,
        delivery: guilds_rule.Standing(
          guilds: list.map(all, guilds_rule.Counted(guild: _, online_count: 1)),
          enter_number: entered.enter_number,
        ),
      ),
      now_unix_ms: 0,
    ).0
  }
  let circle = guilds.circle(1, guild: 8, rank: 9, members: 2)
  let #(circled, _) =
    guild.picked(
      in_these([circle, guilds.standing(1, guild: 7, rank: 9, members: 2)]),
      store.GuildId(8),
    )
  assert option.map(guild.nameplate(circled), fn(shown) { shown.name })
    == Some("Circle8")
  assert entry(State(..held, guild: circled)) == Some("Guild7")
  let circles = in_these([circle])
  assert option.map(guild.nameplate(circles), fn(shown) { shown.name })
    == Some("Circle8")
  assert entry(State(..held, guild: circles)) == None
}

/// The whole rows the outs tell the index of, in order.
fn told_rows(outs outs: List(Out)) -> List(who_index.WhoRow(WhoPlayer)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Listed(who_list.TellIndex(who_index.Enter(row:))) -> Ok(row)
      _ -> Error(Nil)
    }
  })
}

/// Whom each told row hides from.
fn told_hides(outs outs: List(Out)) -> List(who_index.Hides) {
  list.map(told_rows(outs:), fn(row) { row.hides })
}

fn hides(invisible: Bool, ignored: List(Int)) -> who_index.Hides {
  who_index.Hides(
    invisible:,
    ignored: dict.from_list(list.map(ignored, fn(id) { #(id, Nil) })),
  )
}

/// The store's answer to the write of this change of the list.
fn listed(
  state state: State,
  rules rules: Rules,
  change change: friendship.Change,
) -> #(State, List(Out)) {
  friendship_support.answered(
    state: State(..state, asking: Some(character_ask.Listing(change:))),
    rules:,
    answer: store.FriendshipSaved(friendship_id: friendship_support.first_id),
  )
}

pub fn the_index_is_told_again_when_whom_the_player_hides_from_changes_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, rules) = friendship_support.a_player()
  let #(state, outs) =
    taken(state:, rules:, message: character_message.WhoEntered)
  assert told_hides(outs:) == [hides(False, [])]

  // A rival hides nothing; an ignore and its removal each tell the index once.
  let request = fn(number) {
    friendship_support.request(
      name: "Zed",
      row: friendship_support.row_of(number),
      note: "",
    )
  }
  let add = fn(number) {
    friendship.Add(
      request: request(number),
      other: store.character_id(number: 777),
    )
  }
  let #(_, outs) = listed(state:, rules:, change: add(3))
  assert told_hides(outs:) == [] as "a rival tells nothing"
  let #(ignoring, outs) = listed(state:, rules:, change: add(1))
  assert told_hides(outs:) == [hides(False, [777])] as "an ignore"
  let #(_, outs) = taken(state: ignoring, rules:, message: resend_timer())
  assert told_hides(outs:) == [hides(False, [777])] as "the resend"
  let #(_, outs) =
    listed(
      state: ignoring,
      rules:,
      change: friendship.Remove(
        request: request(1),
        friendship_id: friendship_support.first_id,
      ),
    )
  assert told_hides(outs:) == [hides(False, [])] as "an unignore"

  // Invisible (3) hides from everyone; visible (0), away (1) and busy (2) from no one.
  let presence = fn(state, number) {
    own_status_support.asked(
      state:,
      rules:,
      asked: own_status_support.presence(number),
    )
  }
  let #(invisible, outs) = presence(state, 3)
  assert told_hides(outs:) == [hides(True, [])] as "invisible"
  let #(_, outs) = presence(invisible, 0)
  assert told_hides(outs:) == [hides(False, [])] as "visible"
  // Away and busy change the state an account friend is shown, so the row is told again.
  list.each([1, 2], fn(number) {
    let #(_, outs) = presence(state, number)
    assert told_hides(outs:) == [hides(False, [])]
      as "away and busy hide from no one"
  })

  // The entry of a play stored as invisible carries it from the load.
  let tables = character_tables.shared()
  let played =
    world_entry_support.entry_with_status(
      tables:,
      character: world_entry_support.character(class: 5, faction: 166, level: 3),
      status: store.OwnStatus(
        social: store.AccountSocial(
          ..own_status_support.social(),
          presence: friendship_presence.Invisible,
        ),
        friend_requests_blocked: False,
        holomark: store.no_holomark_choice,
        nameplate_guild: None,
      ),
    )
  let #(_, outs) =
    taken(
      state: played.character,
      rules: world_entry_support.character_rules(
        character: played.character,
        tables:,
      ),
      message: character_message.WhoEntered,
    )
  assert told_hides(outs:) == [hides(True, [])] as "from the load"

  // And the ignores of the load.
  let #(_, entry) =
    game_connection_support.entered_holding_friendships([
      friendship_support.entry(id: 1, other: 777, number: 1, note: ""),
      friendship_support.entry(id: 2, other: 778, number: 3, note: ""),
    ])
  let assert [who_index.Enter(row:)] = who_support.index_tells(entry)
  assert row.hides == hides(False, [777])

  // A map change keeps it: the resend on the new map carries what the old one told.
  let medic = driver.a_medic_at(level: 3).0
  let #(changed, _) =
    taken(state: medic.character, rules:, message: character_message.WhoEntered)
  let #(changed, _) = listed(state: changed, rules:, change: add(1))
  let #(rejoined, _, _) =
    world_entry_support.rejoined(character: changed, entered: medic.unit)
  let #(_, outs) = taken(state: rejoined, rules:, message: resend_timer())
  assert told_hides(outs:) == [hides(False, [777])] as "a map change"
}

fn resend_timer() -> character_message.Message {
  character_message.Timer(timer: character_message.WhoResendTimer)
}
