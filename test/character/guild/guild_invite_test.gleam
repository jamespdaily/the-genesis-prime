//// The guild invite and the changes a character asks of its guild, on its connection's rule
//// (`genesis_prime/character/guild/guild` and `guild_invite`). Expected values come from these
//// places.
//// - `opcode.0x491`, `opcode.0x490`: the invite names the guild, the inviter and the guild
////   type (1, a guild); the answer is one bit, 1 to accept.
//// - `lua.GuildAlerts.OnGuildResult`: the result the client shows for each case and the name
////   its text takes. `0x140583a20` and `GuildMain.lua` 232: result 15 closes the invite window.
//// - `permission.bits`: rank 0 and the council hold row 8, the invite; a member's rank does
////   not.
//// - The 120 s of an invite, the cap of 500 members, and the result of each
////   refusal are the server's guesses.

import bots/bot_frames
import genesis_prime/character/guild/guild.{
  type Effect, type Player, type State as Feature, Inviting, Player, Send, Shell,
  TellGuilds,
}
import genesis_prime/character/guild/guild_invite
import genesis_prime/data/message/guild_invite as invite_message
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice
import genesis_prime/platform/guilds/guilds_rule.{
  type Command, type Delivery, Addressed, Change, ChangeRequest, Counted, Done,
  FromCharacter, MemberGone, Roster, RosterRequest, Standing, Unsettled,
}
import genesis_prime/platform/step/step.{ConnectionId, WatchId}
import genesis_prime/platform/store/store.{type GuildStanding, GuildId}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/guild_store_support
import support/guilds_rule_support as guilds
import tools/owned_test

const realm = 3

fn player(number number: Int, name name: String) -> Player {
  Player(..guilds.player(number), name:, level: 12, path: 1)
}

fn inviter() -> Player {
  player(1, "Zed Qu")
}

fn invitee() -> Player {
  player(2, "Abe Cd")
}

fn entered(player: Player) -> Feature {
  guild.entered(state: guild.new(), player:, realm_id: realm).0
}

/// The delivery as the service sends it: a standing answers the feature's last Enter.
fn given(
  state: Feature,
  player: Player,
  delivery: Delivery,
) -> #(Feature, List(Effect)) {
  let delivery = case delivery {
    Standing(guilds:, ..) -> Standing(guilds:, enter_number: state.enter_number)
    _ -> delivery
  }
  guild.delivered(
    state:,
    player:,
    addressed: Addressed(to: player.character_id, delivery:),
    now_unix_ms: guilds.start_unix_ms,
  )
}

/// The standing of character 1 at `rank` in the guild 7 of `members` members.
fn standing_of_7(rank rank: Int, members members: Int) -> GuildStanding {
  store.GuildStanding(
    ..guilds.standing(1, guild: 7, rank:, members:),
    ranks: guild_store_support.ranks(),
  )
}

fn in_guild_7(rank rank: Int, members members: Int) -> Feature {
  let standing =
    Standing(
      guilds: [Counted(guild: standing_of_7(rank:, members:), online_count: 1)],
      enter_number: 1,
    )
  given(entered(inviter()), inviter(), standing).0
}

fn leader() -> Feature {
  in_guild_7(rank: 0, members: 2)
}

/// A character that was told it is in no guild.
fn in_none(player: Player) -> Feature {
  let none = Standing(guilds: [], enter_number: 1)
  given(entered(player), player, none).0
}

fn operated(
  state: Feature,
  operation: GuildOperation,
  name: String,
) -> #(Feature, List(Effect)) {
  asks(state, operation, rank: 0, data: 0, name:, now_ms: 0)
}

/// The leader's 0x4b1 about the guild 7, asked at `now_ms`.
fn asks(
  state: Feature,
  operation: GuildOperation,
  rank rank: Int,
  data data: Int,
  name name: String,
  now_ms now_ms: Int,
) -> #(Feature, List(Effect)) {
  guild.operated(
    state:,
    player: inviter(),
    request: GuildOperationRequest(
      realm_id: realm,
      guild_id: 7,
      rank:,
      name:,
      data:,
      operation:,
    ),
    realm_id: realm,
    now_ms:,
  )
}

/// What the service is told of a change the leader asked at `sent_ms`.
fn change_of(change: store.GuildChange, sent_ms sent_ms: Int) -> Command {
  Change(
    change:,
    guild_name: "Guild7",
    account_id: store.AccountId(1),
    session_epoch: inviter().session_epoch,
    sent_ms:,
  )
}

/// The service ends the change told to it, with `result` to show.
fn finished(
  state: Feature,
  result: Option(GuildResult),
) -> #(Feature, List(Effect)) {
  let done =
    Done(
      ends: ChangeRequest,
      guild: GuildId(7),
      name: "",
      result:,
      rank_index: 0,
    )
  given(state, inviter(), done)
}

/// The results written (`Ok`) and the commands told (`Error`), in the order of the effects.
fn course(effects: List(Effect)) -> List(Result(GuildResult, Command)) {
  list.filter_map(effects, fn(effect) {
    case results([effect]), commands([effect]) {
      [#(result, _)], _ -> Ok(Ok(result))
      [], [command] -> Ok(Error(command))
      _, _ -> Error(Nil)
    }
  })
}

fn invites(state: Feature) -> #(Feature, List(Effect)) {
  operated(state, guild_operation.Invite, "Abe Cd")
}

/// The commands the effects tell the service.
fn commands(effects: List(Effect)) -> List(Command) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(TellGuilds(message: FromCharacter(command:, ..), ..)) -> Ok(command)
      _ -> Error(Nil)
    }
  })
}

/// What the effects ask of the shell for an invite.
fn asked_of_shell(effects: List(Effect)) -> List(guild_invite.ShellEffect) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(Inviting(effect:)) -> Ok(effect)
      _ -> Error(Nil)
    }
  })
}

/// The tells the effects send another connection.
fn tells(effects: List(Effect)) -> List(Tell) {
  list.filter_map(asked_of_shell(effects), fn(effect) {
    case effect {
      guild_invite.TellWatched(tell:, ..) | guild_invite.Tell(tell:, ..) ->
        Ok(tell)
      _ -> Error(Nil)
    }
  })
}

/// Each 0x4C9 the effects write: its result and the name it is about.
fn results(effects: List(Effect)) -> List(#(GuildResult, String)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
  |> bot_frames.decoded(
    guild_result_notice.message_id,
    guild_result_notice.decode,
  )
  |> list.map(fn(notice) { #(notice.result, notice.name) })
}

/// The leader's invite told to `invitee`, which ignores `ignores`.
fn reaching(
  state state: Feature,
  invitee invitee: Player,
  ignores ignores: List(Int),
) -> #(Feature, List(Effect)) {
  let assert [tell] = tells(invites(leader()).1) as "the invite is told"
  guild.told(state:, player: invitee, tell:, ignores:)
}

/// The invitee holding the leader's invite.
fn holding() -> Feature {
  reaching(state: in_none(invitee()), invitee: invitee(), ignores: []).0
}

fn answers(state: Feature, accepted: Bool) -> #(Feature, List(Effect)) {
  guild.invite_answered(state:, player: invitee(), accepted:, now_ms: 0)
}

/// What the inviter shows of a tell that comes back to it.
fn back(state: Feature, effects: List(Effect)) -> #(Feature, List(Effect)) {
  let assert [tell] = tells(effects) as "one tell comes back"
  guild.told(state:, player: inviter(), tell:, ignores: [])
}

pub fn guild_character_second_change_is_refused_while_one_is_pending_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(leaving, effects) = operated(leader(), guild_operation.Leave, "")
  assert commands(effects)
    == [change_of(store.Leave(guild: GuildId(7)), sent_ms: 0)]
  let busy = [#(guild_result.UnableToProcess, "")]
  list.each(
    [
      invites(leaving),
      // An invite out holds the same one request.
      operated(invites(leader()).0, guild_operation.Leave, ""),
    ],
    fn(second) {
      assert results(second.1) == busy
      assert commands(second.1) == [] && tells(second.1) == []
    },
  )
  // The watch on the service ends: the change will have no Done.
  let assert Ok(#(again, _)) =
    guild.watch_ended(
      state: leaving,
      player: inviter(),
      watch: guild.service_watch,
      end: step.Crashed,
    )
  let standing =
    Standing(
      guilds: [
        Counted(guild: standing_of_7(rank: 0, members: 2), online_count: 1),
      ],
      enter_number: 2,
    )
  let #(settled, _) = given(again, inviter(), standing)
  assert list.length(commands(operated(settled, guild_operation.Disband, "").1))
    == 1
}

pub fn guild_character_changes_wait_their_turn_test() -> Nil {
  use <- owned_test.run(10_000)
  let guild = GuildId(7)
  let add = #(
    fn(state, now_ms) {
      asks(
        state,
        guild_operation.AddRank,
        rank: 2,
        data: 0,
        name: "Scout",
        now_ms:,
      )
    },
    store.AddRank(guild:, rank_index: 2, name: "Scout"),
  )
  let modify = #(
    fn(state, now_ms) {
      asks(
        state,
        guild_operation.ModifyRank,
        rank: 2,
        data: 0x900,
        name: "",
        now_ms:,
      )
    },
    store.ModifyRank(guild:, rank_index: 2, word: 0x900),
  )
  let rename = #(
    fn(state, now_ms) {
      asks(
        state,
        guild_operation.RenameRank,
        rank: 9,
        data: 0,
        name: "Recruit",
        now_ms:,
      )
    },
    store.RenameRank(guild:, rank_index: 9, name: "Recruit"),
  )
  // The two one Save of the client's rank window sends (`GuildRoster.lua`
  // `OnRankSettingsSaveBtn`). The second is told on the first's Done, after its result.
  let alike = guild_result.DuplicateRankName
  list.each(
    [
      #("add then modify", add, modify, None, []),
      #("rename then modify", rename, modify, None, []),
      #("the first refused", add, modify, Some(alike), [Ok(alike)]),
    ],
    fn(row) {
      let #(name, first, second, result, shown) = row
      let #(out, effects) = first.0(leader(), 10)
      assert commands(effects) == [change_of(first.1, sent_ms: 10)] as name
      let #(waiting, effects) = second.0(out, 20)
      assert effects == [] as name
      let #(next, effects) = finished(waiting, result)
      assert course(effects)
        == list.append(shown, [Error(change_of(second.1, sent_ms: 20))])
        as name
      // Nothing waits behind the second, and the next asked is told at once.
      let #(free, effects) = finished(next, None)
      assert effects == [] as name
      assert commands(add.0(free, 30).1) == [change_of(add.1, sent_ms: 30)]
        as name
    },
  )

  // One is told and three wait, a guess the server makes; one more is refused.
  let full =
    list.fold(
      [#(add, 1), #(modify, 2), #(rename, 3), #(add, 4)],
      leader(),
      fn(state, row) { row.0.0(state, row.1).0 },
    )
  let #(same, effects) = modify.0(full, 5)
  assert same == full
  assert course(effects) == [Ok(guild_result.UnableToProcess)]
  let last =
    list.fold([#(modify, 2), #(rename, 3), #(add, 4)], full, fn(state, row) {
      let #(state, effects) = finished(state, None)
      assert course(effects) == [Error(change_of(row.0.1, sent_ms: row.1))]
      state
    })
  assert finished(last, None).1 == []

  // A change that waits keeps the guild's name of the moment it was asked.
  let waiting = modify.0(add.0(leader(), 1).0, 2).0
  let none = Standing(guilds: [], enter_number: 1)
  let #(gone, _) = given(waiting, inviter(), none)
  assert commands(finished(gone, None).1) == [change_of(modify.1, sent_ms: 2)]

  // The watch on the service ends, once or again before any delivery: no Done comes, so
  // nothing waits any more.
  let ended = fn(state) {
    let assert Ok(#(state, _)) =
      guild.watch_ended(
        state:,
        player: inviter(),
        watch: guild.service_watch,
        end: step.Crashed,
      )
    state
  }
  let once = ended(waiting)
  let twice = guild.retry_due(state: ended(once), player: inviter()).0
  list.each([once, twice], fn(again) {
    let standing =
      Standing(
        guilds: [
          Counted(guild: standing_of_7(rank: 0, members: 2), online_count: 1),
        ],
        enter_number: 1,
      )
    let #(settled, _) = given(again, inviter(), standing)
    let #(asked, effects) = rename.0(settled, 6)
    assert commands(effects) == [change_of(rename.1, sent_ms: 6)]
    assert commands(finished(asked, None).1) == []
  })
}

pub fn guild_character_kick_names_a_member_the_store_can_read_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert [Change(change:, ..)] =
    commands(operated(leader(), guild_operation.Kick, "Abe Cd").1)
  assert change == store.Kick(guild: GuildId(7), name: "Abe Cd")
  // The database holds no text with the unit 0.
  let #(_, effects) = operated(leader(), guild_operation.Kick, "Abe\u{0000}")
  assert results(effects)
    == [#(guild_result.CharacterNotInYourGuild, "Abe\u{0000}")]
  assert commands(effects) == []
}

pub fn guild_character_operation_of_another_realm_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x4b1 names the guild by realm and id (`0x1400915f0`).
  list.each(
    [
      guild_operation.Invite,
      guild_operation.Leave,
      guild_operation.Kick,
      guild_operation.Disband,
    ],
    fn(operation) {
      let #(_, effects) =
        guild.operated(
          state: leader(),
          player: inviter(),
          request: GuildOperationRequest(
            realm_id: realm + 1,
            guild_id: 7,
            rank: 0,
            name: "Abe Cd",
            data: 0,
            operation:,
          ),
          realm_id: realm,
          now_ms: 0,
        )
      assert results(effects) == [#(guild_result.NotInThatGuild, "")]
      assert commands(effects) == [] && tells(effects) == []
    },
  )
}

pub fn guild_character_invite_reaches_the_named_player_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sent, effects) = invites(leader())
  let assert [
    guild_invite.Watch(watch:, target:),
    guild_invite.TellWatched(watch: through, ..),
  ] = asked_of_shell(effects)
    as "a watch on the named player, then the invite through it"
  assert target == step.CharacterNamed(folded_name: "abe cd")
  assert watch == through && results(effects) == []

  let #(held, effects) =
    reaching(state: in_none(invitee()), invitee: invitee(), ignores: [])
  let assert [shown] =
    list.filter_map(effects, fn(effect) {
      case effect {
        Send(frame:) -> Ok(frame)
        _ -> Error(Nil)
      }
    })
    |> bot_frames.decoded(invite_message.message_id, invite_message.decode)
    as "0x491"
  assert shown
    == invite_message.GuildInvite(
      guild_name: "Guild7",
      inviter_name: "Zed Qu",
      flags: 0,
      guild_type: 1,
      field_5: 0,
    )
  let assert [
    guild_invite.StartsTimer(after_ms: 120_000, ..),
    guild_invite.Tell(to:, ..),
  ] = asked_of_shell(effects)
  assert to == ConnectionId(1)

  let #(heard, effects_back) = back(sent, effects)
  assert results(effects_back) == [#(guild_result.InviteSent, "Abe Cd")]
  assert asked_of_shell(effects_back) == [guild_invite.Unwatch(watch:)]
  assert list.length(tells(invites(heard).1)) == 1
    as "the inviter keeps nothing about the invite"

  let #(_, effects) = answers(held, True)
  let assert [guild_invite.CancelsTimer(..)] = asked_of_shell(effects)
  assert commands(effects)
    == [
      Change(
        change: store.Join(guild: GuildId(7), inviter: guilds.character(1)),
        guild_name: "Guild7",
        account_id: store.AccountId(2),
        session_epoch: invitee().session_epoch,
        sent_ms: 0,
      ),
    ]
}

pub fn guild_character_invite_refusals_test() -> Nil {
  use <- owned_test.run(10_000)
  // What the inviter's own view refuses: nothing is told to anyone.
  let other = given(entered(inviter()), inviter(), Unsettled).0
  list.each(
    [
      #(
        "full",
        in_guild_7(rank: 0, members: 500),
        // LocalizedText row 470457: "Can't invite $1n. The $2n has too many members."
        #(guild_result.CannotInviteGuildFull, "Abe Cd"),
      ),
      #(
        "no right",
        in_guild_7(rank: 9, members: 2),
        #(guild_result.RankLacksSufficientPermissions, ""),
      ),
      #("an unsettled view", other, #(guild_result.UnableToProcess, "")),
      #("no guild", in_none(inviter()), #(guild_result.NotInAGuild, "")),
    ],
    fn(row) {
      let #(name, state, result) = row
      let #(_, effects) = invites(state)
      assert results(effects) == [result] as name
      assert asked_of_shell(effects) == [] as name
    },
  )

  // What the invited connection refuses, which frees the inviter's one request.
  let holder = holding()
  let member = in_guild_7(rank: 9, members: 3)
  let other_guild =
    given(
      entered(invitee()),
      invitee(),
      Standing(
        guilds: [
          Counted(
            guild: guilds.standing(2, guild: 8, rank: 9, members: 3),
            online_count: 1,
          ),
        ],
        enter_number: 1,
      ),
    ).0
  let free = in_none(invitee())
  list.each(
    [
      #(
        "unknown: the connection plays another",
        free,
        player(2, "Other Name"),
        [],
        guild_result.UnknownCharacter,
      ),
      #("in this guild", member, invitee(), [], guild_result.AlreadyAMember),
      #(
        "in another guild",
        other_guild,
        invitee(),
        [],
        guild_result.CharacterCannotJoinMoreGuilds,
      ),
      #(
        "pending",
        holder,
        invitee(),
        [],
        guild_result.CharacterAlreadyHasAGuildInvite,
      ),
      #("ignored", free, invitee(), [1], guild_result.UnknownCharacter),
      #(
        "ignored, in a guild",
        member,
        invitee(),
        [1],
        guild_result.UnknownCharacter,
      ),
      #(
        "ignored, pending",
        holder,
        invitee(),
        [1],
        guild_result.UnknownCharacter,
      ),
      #(
        "no standing yet",
        entered(invitee()),
        invitee(),
        [],
        guild_result.UnableToProcess,
      ),
    ],
    fn(row) {
      let #(name, state, invitee, ignores, result) = row
      let #(after, effects) = reaching(state:, invitee:, ignores:)
      assert after == state as name
      assert results(effects) == [] as name
      let #(freed, effects) = back(invites(leader()).0, effects)
      assert results(effects) == [#(result, "Abe Cd")] as name
      assert list.length(tells(invites(freed).1)) == 1 as name
    },
  )

  // No connection plays the name: the watch ends.
  let #(sent, effects) = invites(leader())
  let assert [guild_invite.Watch(watch:, ..), ..] = asked_of_shell(effects)
  let assert Ok(#(freed, effects)) =
    guild.watch_ended(state: sent, player: inviter(), watch:, end: step.Crashed)
  assert results(effects) == [#(guild_result.UnknownCharacter, "Abe Cd")]
  assert list.length(tells(invites(freed).1)) == 1
  assert guild.watch_ended(
      state: sent,
      player: inviter(),
      watch: WatchId(1),
      end: step.Crashed,
    )
    == Error(Nil)
}

/// The name each refusal of an accept is about, by the client's text of the result:
/// LocalizedText rows 470405 "$1n can't join another $2n.", 470457 "Can't invite $1n. The $2n
/// has too many members." and 470417 "Your pending invite to $1n has expired.".
pub fn guild_character_refused_accept_names_who_the_text_is_about_test() -> Nil {
  use <- owned_test.run(10_000)
  let accepted = answers(holding(), True).0
  list.each(
    [
      #(guild_result.CharacterCannotJoinMoreGuilds, "Abe Cd"),
      #(guild_result.CannotInviteGuildFull, "Abe Cd"),
      #(guild_result.PendingInviteExpired, "Guild7"),
    ],
    fn(row) {
      let #(result, name) = row
      let refused =
        Done(
          ends: ChangeRequest,
          guild: GuildId(7),
          name: "Guild7",
          result: Some(result),
          rank_index: 0,
        )
      assert results(given(accepted, invitee(), refused).1) == [#(result, name)]
    },
  )
}

pub fn guild_character_invite_expiry_closes_the_window_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert [guild_invite.StartsTimer(invite: number, ..), ..] =
    asked_of_shell(
      reaching(state: in_none(invitee()), invitee: invitee(), ignores: []).1,
    )

  // It runs out.
  let #(after, effects) = guild.invite_due(state: holding(), number:)
  assert results(effects) == [#(guild_result.PendingInviteExpired, "Guild7")]
  let #(_, effects_back) = back(leader(), effects)
  assert results(effects_back)
    == [#(guild_result.PendingInviteExpired, "Abe Cd")]
  // An accept after it is told there is none, since a circle's window stays open
  // (`lua.CirclesMain.invite_window`).
  let #(still, late) = answers(after, True)
  assert still == after && commands(late) == []
  assert results(late) == [#(guild_result.NoPendingInvites, "")]

  // The old timer after an answer does nothing.
  list.each([True, False], fn(accepted) {
    let answered = answers(holding(), accepted).0
    assert guild.invite_due(state: answered, number:) == #(answered, [])
  })
}

pub fn guild_character_decline_tells_the_inviter_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(declined, effects) = answers(holding(), False)
  let assert [guild_invite.CancelsTimer(..), guild_invite.Tell(..)] =
    asked_of_shell(effects)
  assert commands(effects) == []
  assert answers(declined, False) == #(declined, [])

  let #(_, effects_back) = back(leader(), effects)
  assert results(effects_back) == [#(guild_result.InviteDeclined, "Abe Cd")]
  // The connection plays another character by now.
  let assert [tell] = tells(effects)
  assert guild.told(
      state: leader(),
      player: player(9, "Other Name"),
      tell:,
      ignores: [],
    ).1
    == []
}

pub fn guild_character_camp_ends_the_invites_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, effects) =
    guild.left(
      state: holding(),
      connection: ConnectionId(2),
      character_id: guilds.character(2),
    )
  let assert [guild_invite.CancelsTimer(..), guild_invite.Tell(..)] =
    asked_of_shell(effects)
  let #(_, effects_back) = back(leader(), effects)
  assert results(effects_back)
    == [#(guild_result.PendingInviteExpired, "Abe Cd")]

  let #(sent, effects) = invites(leader())
  let assert [guild_invite.Watch(watch:, ..), ..] = asked_of_shell(effects)
  let #(after, effects) =
    guild.left(
      state: sent,
      connection: ConnectionId(1),
      character_id: guilds.character(1),
    )
  assert asked_of_shell(effects) == [guild_invite.Unwatch(watch:)]
  assert guild.next_invite(state: after) == guild.next_invite(state: sent)
    as "the numbers count for the connection's life"
}

pub fn guild_character_each_done_frees_its_own_request_test() -> Nil {
  use <- owned_test.run(10_000)
  let roster = fn(state) { operated(state, guild_operation.RequestRoster, "") }
  let change = fn(state) { operated(state, guild_operation.Disband, "") }
  let both = change(roster(leader()).0).0
  let done = fn(ends) {
    given(
      both,
      inviter(),
      Done(ends:, guild: GuildId(7), name: "", result: None, rank_index: 0),
    ).0
  }
  // A roster's end with a change out.
  let freed = done(RosterRequest)
  assert commands(roster(freed).1) == [Roster(GuildId(7), sent_ms: 0)]
  assert commands(change(freed).1) == []
  // A change's end with a roster out.
  let freed = done(ChangeRequest)
  assert list.length(commands(change(freed).1)) == 1
  assert commands(roster(freed).1) == []
}

pub fn guild_character_member_counts_follow_the_notices_test() -> Nil {
  use <- owned_test.run(10_000)
  let full = in_guild_7(rank: 0, members: 500)
  assert tells(invites(full).1) == []
  let gone =
    MemberGone(
      guild: GuildId(7),
      member: guilds.character(5),
      member_count: 499,
      online_count: 1,
    )
  let room = given(full, inviter(), gone).0
  assert list.length(tells(invites(room).1)) == 1
  let joined =
    guilds_rule.MemberChanged(
      guild: GuildId(7),
      member: guilds_rule.Member(
        row: guilds.member(6, rank: 9),
        last_online_days: 0.0,
      ),
      member_count: 500,
      online_count: 2,
    )
  assert tells(invites(given(room, inviter(), joined).0).1) == []
}

pub fn guild_character_save_of_five_tabs_and_two_limits_all_pass_test() -> Nil {
  use <- owned_test.run(10_000)
  // One Save of the client's rank window (`GuildBank.lua`): the rank's whole rights word once
  // for each tab changed, then each limit.
  let words = [8, 0x208, 0x8208, 0x208208, 0x8208208]
  let saved =
    list.append(
      list.map(words, fn(word) { #(guild_operation.SetBankTabRights, word) }),
      [
        #(guild_operation.SetBankMoneyLimit, 5000),
        #(guild_operation.SetBankRepairLimit, 100),
      ],
    )
  let #(state, effects) =
    list.fold(saved, #(leader(), []), fn(acc, row) {
      let #(state, effects) = acc
      let #(state, more) =
        asks(state, row.0, rank: 9, data: row.1, name: "", now_ms: 0)
      #(state, list.append(effects, more))
    })
  // Each Done sends the next that waits.
  let #(_, effects) =
    list.fold(saved, #(state, effects), fn(acc, _) {
      let #(state, effects) = acc
      let #(state, more) = finished(state, None)
      #(state, list.append(effects, more))
    })
  assert results(effects) == [] as "none is refused"
  let set = fn(value) {
    change_of(
      store.SetRankBank(guild: GuildId(7), rank_index: 9, value:),
      sent_ms: 0,
    )
  }
  assert commands(effects)
    == [
      set(store.TabRights(8)),
      set(store.TabRights(0x8208208)),
      set(store.MoneyLimit(5000)),
      set(store.RepairLimit(100)),
    ]
    as "at most four reach the service, and the last word is the stored one"
}
