//// Whether a change of a guild's members is written. Expected values come from these places.
//// - `permission.bits`: bit n of a rank's permission word is the GuildPermission row n;
////   row 8 is bInvite and row 9 bKick. A lower rank number is a higher rank.
//// - `lua.GuildRoster.OnRosterLeaveYesClick`: the client's leave button sends Disband for the
////   leader and Leave for every other rank.
//// - `0x1400915f0`: every guild operation names its guild by realm and id.
//// - The result of each refusal is the server's guess among the client's results, and so are
////   the cap of 500 members and the rank 9 of a new member.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/guilds/guild_change.{
  type Facts, type Membership, type Write, Delete, Facts, Insert, Membership,
  Remove,
}
import genesis_prime/platform/store/store.{
  type GuildChange, type GuildId, Disband, GuildId, Join, Kick, Leave,
}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import qcheck
import tools/owned_test

const ours = GuildId(1)

const theirs = GuildId(2)

/// The leader's mask, the council's and a member's, by rank.
fn mask(rank rank: Int) -> Int {
  case rank {
    0 -> 0x28003ffc
    1 -> 0x1bc0
    _ -> 0x800
  }
}

fn of(guild: GuildId, number: Int, rank: Int) -> Membership {
  Membership(
    guild:,
    character: store.character_id(number),
    rank_index: rank,
    permissions: mask(rank:),
  )
}

fn check(
  rows: List(#(String, Facts, GuildChange, Result(Write, GuildResult))),
) -> Nil {
  list.each(rows, fn(row) {
    let #(name, facts, change, expected) = row
    assert guild_change.decide(facts:, change:) == expected as name
  })
}

pub fn guild_decide_join_rechecks_inviter_and_room_test() -> Nil {
  use <- owned_test.run(5000)
  let join = Join(guild: ours, inviter: store.character_id(1))
  let facts = fn(actor, member_count, other) {
    Facts(actor:, member_count:, other:)
  }
  let leader = Some(of(ours, 1, 0))
  let joins = Ok(Insert(guild: ours, rank_index: 9))
  check([
    #("an invite of the leader", facts(None, 1, leader), join, joins),
    #(
      "an invite of the council",
      facts(None, 2, Some(of(ours, 1, 1))),
      join,
      joins,
    ),
    #(
      "the inviter is gone",
      facts(None, 1, None),
      join,
      Error(guild_result.PendingInviteExpired),
    ),
    #(
      "the inviter is in another guild now",
      facts(None, 1, Some(of(theirs, 1, 0))),
      join,
      Error(guild_result.PendingInviteExpired),
    ),
    #(
      "the inviter lost the right",
      facts(None, 2, Some(of(ours, 1, 9))),
      join,
      // The joiner reads it, and has no rank to lack a right.
      Error(guild_result.PendingInviteExpired),
    ),
    #("the 500th member", facts(None, 499, leader), join, joins),
    #(
      "the 501st",
      facts(None, 500, leader),
      join,
      Error(guild_result.CannotInviteGuildFull),
    ),
    #(
      "already in another guild",
      facts(Some(of(theirs, 7, 9)), 1, leader),
      join,
      Error(guild_result.CharacterCannotJoinMoreGuilds),
    ),
    #(
      "already in this one",
      facts(Some(of(ours, 7, 9)), 2, leader),
      join,
      Error(guild_result.CharacterCannotJoinMoreGuilds),
    ),
  ])
}

pub fn guild_decide_kick_needs_the_right_and_a_lower_target_test() -> Nil {
  use <- owned_test.run(5000)
  let kick = Kick(guild: ours, name: "Abe Cd")
  let by = fn(actor, target) {
    Facts(actor: Some(actor), member_count: 3, other: target)
  }
  let target = fn(rank) { Some(of(ours, 2, rank)) }
  let removes = Ok(Remove(guild: ours, member: store.character_id(2)))
  let holding = fn(permissions) { Membership(..of(ours, 1, 1), permissions:) }
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let too_high = Error(guild_result.CannotKickHigherOrEqualRankedMember)
  let not_ours = Error(guild_result.CharacterNotInYourGuild)
  check([
    #(
      "the leader kicks the council",
      by(of(ours, 1, 0), target(1)),
      kick,
      removes,
    ),
    #(
      "the council kicks a member",
      by(of(ours, 1, 1), target(9)),
      kick,
      removes,
    ),
    #("row 9 alone is enough", by(holding(0x200), target(9)), kick, removes),
    #(
      "every right but row 9 is not",
      by(holding(0x28003ffc - 0x200), target(9)),
      kick,
      lacks,
    ),
    #("a member kicks a member", by(of(ours, 1, 9), target(9)), kick, lacks),
    #("an equal rank", by(of(ours, 1, 1), target(1)), kick, too_high),
    #("a higher rank", by(of(ours, 1, 1), target(0)), kick, too_high),
    #("oneself", by(of(ours, 1, 1), Some(of(ours, 1, 1))), kick, too_high),
    #("no member has the name", by(of(ours, 1, 0), None), kick, not_ours),
    #(
      "the name is in another guild",
      by(of(ours, 1, 0), Some(of(theirs, 2, 9))),
      kick,
      not_ours,
    ),
  ])
  assert guild_change.may_invite(permissions: 0x100) as "row 8 invites"
  assert !guild_change.may_invite(permissions: 0x28003ffc - 0x100)
    as "no other right does"
}

pub fn guild_decide_leader_cannot_leave_and_only_leader_disbands_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(rank) {
    Facts(actor: Some(of(ours, 1, rank)), member_count: 2, other: None)
  }
  let removes = Ok(Remove(guild: ours, member: store.character_id(1)))
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  check([
    #(
      "the leader leaves",
      by(0),
      Leave(guild: ours),
      Error(guild_result.GuildmasterCannotLeaveGuild),
    ),
    #("the council leaves", by(1), Leave(guild: ours), removes),
    #("a member leaves", by(9), Leave(guild: ours), removes),
    #("the leader disbands", by(0), Disband(guild: ours), Ok(Delete(ours))),
    #("the council cannot", by(1), Disband(guild: ours), lacks),
    #("nor a member", by(9), Disband(guild: ours), lacks),
  ])
}

pub fn guild_decide_refuses_another_guild_or_realm_test() -> Nil {
  use <- owned_test.run(5000)
  let changes = [
    #("leave", Leave(guild: theirs)),
    #("kick", Kick(guild: theirs, name: "Abe Cd")),
    #("disband", Disband(guild: theirs)),
  ]
  check(
    list.flat_map(changes, fn(row) {
      let #(what, change) = row
      [
        #(
          "a leader of another guild: " <> what,
          Facts(actor: Some(of(ours, 1, 0)), member_count: 2, other: None),
          change,
          Error(guild_result.NotInThatGuild),
        ),
        #(
          "a character in no guild: " <> what,
          Facts(actor: None, member_count: 2, other: None),
          change,
          Error(guild_result.NotInAGuild),
        ),
      ]
    }),
  )
}

/// A guild member as the store holds it.
type Row {
  Row(guild: Int, character: Int, rank: Int)
}

/// The name of the character `number`, as a kick gives it.
fn named(number: Int) -> String {
  int.to_string(number)
}

fn membership(rows: List(Row), number: Int) -> Option(Membership) {
  list.find(rows, fn(row) { row.character == number })
  |> result.map(fn(row) { of(GuildId(row.guild), number, row.rank) })
  |> option.from_result
}

/// The change of `actor` decided on what `rows` hold and written to them: what the store's
/// one transaction does.
fn changed(
  rows rows: List(Row),
  actor actor: Int,
  change change: GuildChange,
) -> #(List(Row), Result(Write, GuildResult)) {
  let GuildId(guild) = change.guild
  let other = case change {
    Join(inviter:, ..) ->
      list.find(rows, fn(row) { store.character_id(row.character) == inviter })
      |> result.map(fn(row) { row.character })
      |> option.from_result
      |> option.then(membership(rows, _))
    Kick(name:, ..) ->
      list.find(rows, fn(row) {
        row.guild == guild && named(row.character) == name
      })
      |> result.map(fn(row) { row.character })
      |> option.from_result
      |> option.then(membership(rows, _))
    Leave(..) | Disband(..) -> None
  }
  let facts =
    Facts(
      actor: membership(rows, actor),
      member_count: list.count(rows, fn(row) { row.guild == guild }),
      other:,
    )
  let decided = guild_change.decide(facts:, change:)
  let rows =
    result.map(decided, fn(write) {
      case write {
        Insert(guild: GuildId(guild), rank_index:) -> [
          Row(guild:, character: actor, rank: rank_index),
          ..rows
        ]
        Remove(guild: GuildId(guild), member:) ->
          list.filter(rows, fn(row) {
            row.guild != guild || store.character_id(row.character) != member
          })
        Delete(guild: GuildId(guild)) ->
          list.filter(rows, fn(row) { row.guild != guild })
      }
    })
    |> result.unwrap(rows)
  #(rows, decided)
}

/// The guild 1 with its leader 1, its council 2 and members up to `count` characters.
fn guild_of(count: Int) -> List(Row) {
  int.range(from: 1, to: count + 1, with: [], run: fn(rows, number) {
    let rank = case number {
      1 -> 0
      2 -> 1
      _ -> 9
    }
    [Row(guild: 1, character: number, rank:), ..rows]
  })
}

pub fn guild_decide_races_read_the_truth_in_both_orders_test() -> Nil {
  use <- owned_test.run(10_000)
  let join = fn(inviter) {
    Join(guild: ours, inviter: store.character_id(inviter))
  }
  let inserted = Ok(Insert(guild: ours, rank_index: 9))
  let removed = fn(number) {
    Ok(Remove(guild: ours, member: store.character_id(number)))
  }
  let expired = Error(guild_result.PendingInviteExpired)
  // Each race is its two changes and what each is answered in each order.
  let races = [
    #(
      "two joins at 499",
      guild_of(499),
      #(600, join(1)),
      #(601, join(2)),
      #(inserted, Error(guild_result.CannotInviteGuildFull)),
      #(inserted, Error(guild_result.CannotInviteGuildFull)),
    ),
    #(
      "a kick of the inviter and a join",
      guild_of(3),
      #(1, Kick(guild: ours, name: named(2))),
      #(600, join(2)),
      #(removed(2), expired),
      #(inserted, removed(2)),
    ),
    #(
      "a kick of a player and that player's join",
      guild_of(3),
      #(1, Kick(guild: ours, name: named(600))),
      #(600, join(1)),
      #(Error(guild_result.CharacterNotInYourGuild), inserted),
      #(inserted, removed(600)),
    ),
    #(
      "a disband and an accept",
      guild_of(3),
      #(1, Disband(guild: ours)),
      #(600, join(1)),
      #(Ok(Delete(ours)), expired),
      #(inserted, Ok(Delete(ours))),
    ),
    #(
      "an accept and another join of the same player",
      list.append(guild_of(3), [Row(guild: 2, character: 700, rank: 0)]),
      #(600, join(1)),
      #(600, Join(guild: theirs, inviter: store.character_id(700))),
      #(inserted, Error(guild_result.CharacterCannotJoinMoreGuilds)),
      #(
        Ok(Insert(guild: theirs, rank_index: 9)),
        Error(guild_result.CharacterCannotJoinMoreGuilds),
      ),
    ),
  ]
  list.each(races, fn(race) {
    let #(name, rows, first, second, first_wins, second_wins) = race
    list.each(
      [#(first, second, first_wins), #(second, first, second_wins)],
      fn(order) {
        let #(#(winner, won), #(loser, lost), expected) = order
        let #(rows, one) = changed(rows:, actor: winner, change: won)
        let #(_, other) = changed(rows:, actor: loser, change: lost)
        assert #(one, other) == expected as name
      },
    )
  })
}

/// One step of the property: a founding, or a change of the store.
type Step {
  Found(actor: Int)
  Changes(actor: Int, change: GuildChange)
}

/// A step of one of a few characters around a guild two short of full.
fn step() -> qcheck.Generator(Step) {
  let character =
    qcheck.from_generators(qcheck.bounded_int(from: 1, to: 3), [
      qcheck.bounded_int(from: 497, to: 503),
    ])
  let guild = qcheck.bounded_int(from: 1, to: 3) |> qcheck.map(GuildId)
  qcheck.map4(
    qcheck.bounded_int(from: 0, to: 4),
    character,
    character,
    guild,
    fn(kind, actor, other, guild) {
      case kind {
        0 -> Found(actor:)
        1 -> Changes(actor, Join(guild:, inviter: store.character_id(other)))
        2 -> Changes(actor, Leave(guild:))
        3 -> Changes(actor, Kick(guild:, name: named(other)))
        _ -> Changes(actor, Disband(guild:))
      }
    },
  )
}

/// Whether no character has two guilds, each guild has one leader and none is above the cap.
fn holds(rows: List(Row)) -> Bool {
  let characters = list.map(rows, fn(row) { row.character })
  list.length(list.unique(characters)) == list.length(characters)
  && list.all(list.unique(list.map(rows, fn(row) { row.guild })), fn(guild) {
    let members = list.filter(rows, fn(row) { row.guild == guild })
    list.count(members, fn(row) { row.rank == 0 }) == 1
    && list.length(members) <= 500
  })
}

pub fn guild_decide_membership_holds_under_any_order_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.list_from(step()),
    fn(steps) {
      let _last_world =
        list.fold(steps, #(guild_of(498), 2), fn(world, step) {
          let #(rows, next_guild) = world
          let #(rows, next_guild) = case step {
            // The founding of the store, which refuses a founder that has a guild.
            Found(actor:) ->
              case membership(rows, actor) {
                Some(_) -> #(rows, next_guild)
                None -> #(
                  [Row(guild: next_guild, character: actor, rank: 0), ..rows],
                  next_guild + 1,
                )
              }
            Changes(actor:, change:) -> #(
              changed(rows:, actor:, change:).0,
              next_guild,
            )
          }
          assert holds(rows) as string.inspect(step)
          #(rows, next_guild)
        })
      Nil
    },
  )
}
