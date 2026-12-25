//// Whether a change of a guild's members is written. Expected values come from these places.
//// - `permission.bits`: bit n of a rank's permission word is the GuildPermission row n;
////   row 8 is bInvite and row 9 bKick. A lower rank number is a higher rank.
//// - `lua.GuildRoster.OnRosterLeaveYesClick`: the client's leave button sends Disband for the
////   leader and Leave for every other rank.
//// - `0x1400915f0`: every guild operation names its guild by realm and id.
//// - `permission.bits` rows 2, 3, 5, 7 and 27: bRankCreate, bChangeRankPermissions,
////   bRankRename, bChangeMemberRank and bMessageOfTheDay.
//// - `0x140696f30`: a modify rank request's word has bit 0 set for a valid rank, the other way
////   round from a stored word.
//// - `lua.GuildRoster.permission_gates`: the window adds a rank in the first empty slot, promotes
////   and demotes only a rank below its own, and leaves the default ranks to the server.
//// - `0x1403e0b60.rule_4`, `rule_14`, `rule_15` and `rule_17`: a rank name is 1 to 16 UTF-16
////   units, the message of the day 0 to 200, a note 0 to 32 and the info text 0 to 400; line
////   breaks pass in the message and the info text.
//// - The result of each refusal is the server's guess among the client's results, and so are
////   the cap of 500 members and the rank 9 of a new member.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/guilds/guild_change.{
  type Facts, type Membership, type Write, Delete, DeleteRank, Facts, Insert,
  InsertRank, Membership, MoveMember, PassLead, Remove, SetInfoText,
  SetMemberNote, SetMessage, SetRank,
}
import genesis_prime/platform/store/store.{
  type GuildChange, type GuildId, type GuildRank, AddRank, Demote, Disband,
  GuildId, GuildRank, Join, Kick, Leave, MakeLeader, ModifyRank, Promote,
  RemoveRank, RenameRank, SetInfo, SetMessageOfTheDay, SetNote,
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
    Facts(actor:, member_count:, other:, ranks: [], held_ranks: [])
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
    Facts(
      actor: Some(actor),
      member_count: 3,
      other: target,
      ranks: [],
      held_ranks: [],
    )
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
    Facts(
      actor: Some(of(ours, 1, rank)),
      member_count: 2,
      other: None,
      ranks: [],
      held_ranks: [],
    )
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
          Facts(
            actor: Some(of(ours, 1, 0)),
            member_count: 2,
            other: None,
            ranks: [],
            held_ranks: [],
          ),
          change,
          Error(guild_result.NotInThatGuild),
        ),
        #(
          "a character in no guild: " <> what,
          Facts(
            actor: None,
            member_count: 2,
            other: None,
            ranks: [],
            held_ranks: [],
          ),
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
    _ -> None
  }
  let facts =
    Facts(
      actor: membership(rows, actor),
      member_count: list.count(rows, fn(row) { row.guild == guild }),
      other:,
      ranks: [],
      held_ranks: [],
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
        _ -> rows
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

// ---- ranks and texts ----

/// The guild's ranks: the three of a founding and those `more` adds.
fn ranks_with(more: List(#(Int, String))) -> List(GuildRank) {
  list.append(
    [
      GuildRank(rank_index: 0, name: "Leader", permissions: 0x28003ffc),
      GuildRank(rank_index: 1, name: "Council", permissions: 0x1bc0),
      GuildRank(rank_index: 9, name: "Member", permissions: 0x800),
    ],
    list.map(more, fn(rank) {
      GuildRank(rank_index: rank.0, name: rank.1, permissions: 0x800)
    }),
  )
}

/// Character 1 of the guild at `rank`, holding the permission word `permissions`.
fn holding(rank rank: Int, permissions permissions: Int) -> Option(Membership) {
  Some(Membership(..of(ours, 1, rank), permissions:))
}

/// The facts of a change by `actor` in a guild of these ranks, `held` by members.
fn ranked(
  actor actor: Option(Membership),
  other other: Option(Membership),
  ranks ranks: List(GuildRank),
  held held: List(Int),
) -> Facts {
  Facts(actor:, member_count: 3, other:, ranks:, held_ranks: held)
}

pub fn guild_decide_add_rank_takes_an_empty_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor) {
    ranked(actor:, other: None, ranks: ranks_with([#(5, "Scout")]), held: [0])
  }
  let leader = by(holding(0, 0x28003ffc))
  let add = fn(rank_index, name) { AddRank(guild: ours, rank_index:, name:) }
  let added = fn(rank_index, name) {
    Ok(InsertRank(ours, GuildRank(rank_index:, name:, permissions: 0)))
  }
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let no = Error(guild_result.UnableToProcess)
  let bad = Error(guild_result.InvalidRankName)
  let alike = Error(guild_result.DuplicateRankName)
  check([
    #("the first empty slot", leader, add(2, "Elder"), added(2, "Elder")),
    #("the last slot", leader, add(8, "Elder"), added(8, "Elder")),
    #(
      "row 2 alone is enough",
      by(holding(5, 0x4)),
      add(2, "Elder"),
      added(2, "Elder"),
    ),
    #("the council lacks row 2", by(holding(1, 0x1bc0)), add(2, "Elder"), lacks),
    #("a slot in use", leader, add(5, "Elder"), no),
    #("the leader's slot", leader, add(0, "Elder"), no),
    #("the lowest slot", leader, add(9, "Elder"), no),
    #("past the slots", leader, add(10, "Elder"), no),
    #(
      "16 units",
      leader,
      add(2, string.repeat("a", 16)),
      added(2, string.repeat("a", 16)),
    ),
    #("17 units", leader, add(2, string.repeat("a", 17)), bad),
    #("no name", leader, add(2, ""), bad),
    #("a space first", leader, add(2, " Elder"), bad),
    #("a space last", leader, add(2, "Elder "), bad),
    #("a refused unit", leader, add(2, "El\u{0000}der"), bad),
    #("a name in use, in other case", leader, add(2, "sCOUT"), alike),
    #(
      "a character of another guild",
      by(Some(of(theirs, 1, 0))),
      add(2, "Elder"),
      Error(guild_result.NotInThatGuild),
    ),
    #(
      "a character in no guild",
      by(None),
      add(2, "Elder"),
      Error(guild_result.NotInAGuild),
    ),
  ])
}

pub fn guild_decide_delete_rank_refuses_default_and_held_ranks_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor, held) {
    ranked(
      actor:,
      other: None,
      ranks: ranks_with([#(2, "Scout"), #(3, "Elder")]),
      held:,
    )
  }
  let leader = by(holding(0, 0x28003ffc), [0, 9])
  let delete = fn(rank_index) { RemoveRank(guild: ours, rank_index:) }
  let deleted = Ok(DeleteRank(ours, 2))
  let default = Error(guild_result.CannotDeleteDefaultRanks)
  let above = Error(guild_result.CanOnlyModifyRanksBelowYours)
  let no = Error(guild_result.UnableToProcess)
  check([
    #("an empty rank", leader, delete(2), deleted),
    #("the leader's rank", leader, delete(0), default),
    #("the second rank", leader, delete(1), default),
    #("the lowest rank", leader, delete(9), default),
    #(
      "a rank a member holds",
      by(holding(0, 0x28003ffc), [0, 2]),
      delete(2),
      Error(guild_result.CanOnlyDeleteEmptyRanks),
    ),
    #("an empty slot", leader, delete(5), no),
    #("past the slots", leader, delete(12), no),
    #(
      "a rank without row 2",
      by(holding(1, 0x1bc0), [0]),
      delete(2),
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #("a rank above the asker's", by(holding(3, 0x4), [0]), delete(2), above),
    #("the asker's own rank", by(holding(3, 0x4), [0]), delete(3), above),
    #(
      "a rank below the asker's",
      by(holding(2, 0x4), [0]),
      delete(3),
      Ok(DeleteRank(ours, 3)),
    ),
  ])
}

pub fn guild_decide_modify_rank_needs_a_lower_rank_and_guild_bits_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor) {
    ranked(actor:, other: None, ranks: ranks_with([]), held: [0])
  }
  let leader = by(holding(0, 0x28003ffc))
  let modify = fn(rank_index, word) {
    ModifyRank(guild: ours, rank_index:, word:)
  }
  let set = fn(rank_index, name, permissions) {
    Ok(SetRank(ours, GuildRank(rank_index:, name:, permissions:)))
  }
  let above = Error(guild_result.CanOnlyModifyRanksBelowYours)
  let no = Error(guild_result.UnableToProcess)
  check([
    #(
      "guild chat and invite",
      leader,
      modify(1, 0x901),
      set(1, "Council", 0x900),
    ),
    #(
      "every guild bit",
      leader,
      modify(9, 0x28003ffd),
      set(9, "Member", 0x28003ffc),
    ),
    #("no bit but valid", leader, modify(9, 1), set(9, "Member", 0)),
    #("a rank marked not valid", leader, modify(9, 0x800), no),
    #("row 1, a community's", leader, modify(9, 0x3), no),
    #("row 28, a community's", leader, modify(9, 0x10000001), no),
    #("a bit past 32", leader, modify(9, 0x100000001), no),
    #("the leader's rank", leader, modify(0, 0x801), above),
    #("the asker's own rank", by(holding(1, 0x8)), modify(1, 0x801), above),
    #(
      "a rank below the asker's",
      by(holding(1, 0x8)),
      modify(9, 0x1),
      set(9, "Member", 0),
    ),
    #(
      "a rank without row 3",
      by(holding(1, 0x1bc0)),
      modify(9, 0x801),
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #("an empty slot", leader, modify(5, 0x801), no),
    #("past the slots", leader, modify(10, 0x801), no),
  ])
}

pub fn guild_decide_rename_rank_refuses_leader_duplicate_and_bad_name_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor) {
    ranked(actor:, other: None, ranks: ranks_with([]), held: [0])
  }
  let leader = by(holding(0, 0x28003ffc))
  let rename = fn(rank_index, name) {
    RenameRank(guild: ours, rank_index:, name:)
  }
  let renamed = fn(name) {
    Ok(SetRank(ours, GuildRank(rank_index: 9, name:, permissions: 0x800)))
  }
  let above = Error(guild_result.CanOnlyModifyRanksBelowYours)
  let bad = Error(guild_result.InvalidRankName)
  let alike = Error(guild_result.DuplicateRankName)
  check([
    #("a new name", leader, rename(9, "Recruit"), renamed("Recruit")),
    #(
      "its own name in other case",
      leader,
      rename(9, "MEMBER"),
      renamed("MEMBER"),
    ),
    #("the leader's rank", leader, rename(0, "King"), above),
    #(
      "the leader's rank by the second",
      by(holding(1, 0x20)),
      rename(0, "King"),
      above,
    ),
    #("the leader's name", leader, rename(9, "leader"), alike),
    #("no name", leader, rename(9, ""), bad),
    #("17 units", leader, rename(9, string.repeat("a", 17)), bad),
    #("a space last", leader, rename(9, "Recruit "), bad),
    #(
      "a rank without row 5",
      by(holding(1, 0x1bc0)),
      rename(9, "Recruit"),
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #(
      "an empty slot",
      leader,
      rename(5, "Recruit"),
      Error(guild_result.UnableToProcess),
    ),
  ])
}

pub fn guild_decide_promote_and_demote_move_one_existing_rank_test() -> Nil {
  use <- owned_test.run(5000)
  let guild_ranks = ranks_with([#(2, "Scout"), #(5, "Elder")])
  let by = fn(actor, target) {
    ranked(actor:, other: target, ranks: guild_ranks, held: [0])
  }
  let leader = fn(rank) { by(holding(0, 0x28003ffc), Some(of(ours, 2, rank))) }
  let second = fn(actor_rank, rank) {
    by(holding(actor_rank, 0x80), Some(of(ours, 2, rank)))
  }
  let up = Promote(guild: ours, name: "Abe Cd")
  let down = Demote(guild: ours, name: "Abe Cd")
  let moved = fn(rank) { Ok(MoveMember(ours, store.character_id(2), rank)) }
  let too_high = Error(guild_result.CannotPromoteMemberAboveYourRank)
  let not_lower = Error(guild_result.CanOnlyDemoteLowerRankedMembers)
  let lowest = Error(guild_result.MemberIsAlreadyLowestRank)
  let not_ours = Error(guild_result.CharacterNotInYourGuild)
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  check([
    #("promote from the lowest", leader(9), up, moved(5)),
    #("promote over an empty slot", leader(5), up, moved(2)),
    #("promote to the second rank", leader(2), up, moved(1)),
    #("never to the leader's rank", leader(1), up, too_high),
    #("to the asker's own rank", second(2, 5), up, moved(2)),
    #("of the asker's own rank", second(2, 2), up, too_high),
    #("demote the second rank", leader(1), down, moved(2)),
    #("demote over empty slots", leader(5), down, moved(9)),
    #("demote the lowest", leader(9), down, lowest),
    #("demote the asker's own rank", second(2, 2), down, not_lower),
    #("demote a higher rank", second(2, 1), down, not_lower),
    #(
      "without row 7 up",
      by(holding(1, 0x800), Some(of(ours, 2, 9))),
      up,
      lacks,
    ),
    #(
      "without row 7 down",
      by(holding(1, 0x800), Some(of(ours, 2, 5))),
      down,
      lacks,
    ),
    #("target removed, up", by(holding(0, 0x28003ffc), None), up, not_ours),
    #("target removed, down", by(holding(0, 0x28003ffc), None), down, not_ours),
    #(
      "a target of another guild",
      by(holding(0, 0x28003ffc), Some(of(theirs, 2, 9))),
      up,
      not_ours,
    ),
  ])
}

pub fn guild_decide_make_leader_swaps_leader_and_council_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor, target) {
    ranked(actor:, other: target, ranks: ranks_with([]), held: [0])
  }
  let leader = holding(0, 0x28003ffc)
  let pass = fn(data) { MakeLeader(guild: ours, name: "Abe Cd", data:) }
  let passed =
    Ok(PassLead(
      ours,
      member: store.character_id(2),
      former: store.character_id(1),
    ))
  let not_ours = Error(guild_result.CharacterNotInYourGuild)
  check([
    #("to a member", by(leader, Some(of(ours, 2, 9))), pass(1), passed),
    #("to the second rank", by(leader, Some(of(ours, 2, 1))), pass(1), passed),
    #("to itself", by(leader, Some(of(ours, 1, 0))), pass(1), not_ours),
    #("not a member", by(leader, Some(of(theirs, 2, 9))), pass(1), not_ours),
    #("the target is gone", by(leader, None), pass(1), not_ours),
    #(
      "asked by the second rank",
      by(holding(1, 0x28003ffc), Some(of(ours, 2, 9))),
      pass(1),
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #(
      "a data value the client never sends",
      by(leader, Some(of(ours, 2, 9))),
      pass(0),
      Error(guild_result.UnableToProcess),
    ),
  ])
}

pub fn guild_decide_texts_need_the_right_and_the_length_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor) {
    ranked(actor:, other: None, ranks: ranks_with([]), held: [0])
  }
  let leader = by(holding(0, 0x28003ffc))
  let allowed = by(holding(9, 0x8000000))
  let council = by(holding(1, 0x1bc0))
  let member = by(holding(9, 0x800))
  let motd = fn(text) { SetMessageOfTheDay(guild: ours, text:) }
  let info = fn(text) { SetInfo(guild: ours, text:) }
  let note = fn(note) { SetNote(guild: ours, note:) }
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let long = fn(units) { string.repeat("a", units) }
  let noted = fn(note) { Ok(SetMemberNote(ours, store.character_id(1), note)) }
  check([
    #(
      "day message",
      leader,
      motd("Raid\nat 8"),
      Ok(SetMessage(ours, "Raid\nat 8")),
    ),
    #("day message, row 27 alone", allowed, motd(""), Ok(SetMessage(ours, ""))),
    #(
      "day message, 200 units",
      leader,
      motd(long(200)),
      Ok(SetMessage(ours, long(200))),
    ),
    #(
      "day message, 201 units",
      leader,
      motd(long(201)),
      Error(guild_result.InvalidMessageOfTheDay),
    ),
    // A character above U+FFFF is two UTF-16 units.
    #(
      "day message, 101 pairs",
      leader,
      motd(string.repeat("\u{1F600}", 101)),
      Error(guild_result.InvalidMessageOfTheDay),
    ),
    #(
      "day message, a refused unit",
      leader,
      motd("a\u{0000}b"),
      Error(guild_result.InvalidMessageOfTheDay),
    ),
    #("day message without row 27", council, motd("Hi"), lacks),
    #("info", leader, info(long(400)), Ok(SetInfoText(ours, long(400)))),
    #(
      "info, 401 units",
      leader,
      info(long(401)),
      Error(guild_result.InvalidGuildInfo),
    ),
    #("info without row 27", council, info("Hi"), lacks),
    #("note of any member", member, note(long(32)), noted(long(32))),
    #("note, empty", member, note(""), noted("")),
    #(
      "note, 33 units",
      member,
      note(long(33)),
      Error(guild_result.InvalidMemberNote),
    ),
    #(
      "note with a line break",
      member,
      note("a\nb"),
      Error(guild_result.InvalidMemberNote),
    ),
    #(
      "note of a character in no guild",
      by(None),
      note("Tank"),
      Error(guild_result.NotInAGuild),
    ),
  ])
}

/// One guild as the store holds it: its ranks and its members.
type World {
  World(ranks: List(GuildRank), rows: List(Row))
}

/// The change of `actor` decided on the guild and written to it.
fn applied(world: World, actor: Int, change: GuildChange) -> World {
  let other = case change {
    Promote(name:, ..) | Demote(name:, ..) | MakeLeader(name:, ..) ->
      list.find(world.rows, fn(row) { named(row.character) == name })
      |> result.map(fn(row) { row.character })
      |> option.from_result
      |> option.then(membership(world.rows, _))
    _ -> None
  }
  let facts =
    Facts(
      actor: membership(world.rows, actor)
        |> option.map(fn(found) {
          let permissions =
            list.find(world.ranks, fn(rank) {
              rank.rank_index == found.rank_index
            })
            |> result.map(fn(rank) { rank.permissions })
            |> result.unwrap(0)
          Membership(..found, permissions:)
        }),
      member_count: list.length(world.rows),
      other:,
      ranks: world.ranks,
      held_ranks: list.map(world.rows, fn(row) { row.rank }),
    )
  let moved = fn(rows: List(Row), member, rank) {
    list.map(rows, fn(row) {
      case store.character_id(row.character) == member {
        True -> Row(..row, rank:)
        False -> row
      }
    })
  }
  let others = fn(rank_index) {
    list.filter(world.ranks, fn(rank) { rank.rank_index != rank_index })
  }
  case guild_change.decide(facts:, change:) {
    Ok(InsertRank(rank:, ..)) -> World(..world, ranks: [rank, ..world.ranks])
    Ok(SetRank(rank:, ..)) ->
      World(..world, ranks: [rank, ..others(rank.rank_index)])
    Ok(DeleteRank(rank_index:, ..)) -> World(..world, ranks: others(rank_index))
    Ok(MoveMember(member:, rank_index:, ..)) ->
      World(..world, rows: moved(world.rows, member, rank_index))
    Ok(PassLead(member:, former:, ..)) ->
      World(..world, rows: moved(world.rows, former, 1) |> moved(member, 0))
    _ -> world
  }
}

/// A rank or leader operation by one of four characters.
fn rank_step() -> qcheck.Generator(#(Int, GuildChange)) {
  let character = qcheck.bounded_int(from: 1, to: 4)
  qcheck.map4(
    qcheck.bounded_int(from: 0, to: 6),
    character,
    character,
    qcheck.bounded_int(from: 0, to: 10),
    fn(kind, actor, target, rank_index) {
      let guild = ours
      let name = named(target)
      let change = case kind {
        0 ->
          AddRank(
            guild:,
            rank_index:,
            name: "Rank" <> int.to_string(rank_index),
          )
        1 -> RemoveRank(guild:, rank_index:)
        // Every right, so ranks below the leader come to manage ranks too.
        2 -> ModifyRank(guild:, rank_index:, word: 0x28003ffd)
        3 -> Promote(guild:, name:)
        4 -> Demote(guild:, name:)
        5 -> MakeLeader(guild:, name:, data: 1)
        _ -> RenameRank(guild:, rank_index:, name: "New" <> name)
      }
      #(actor, change)
    },
  )
}

/// Whether every member holds a rank of the guild, one member leads it and no default rank is
/// gone.
fn ranked_holds(world: World) -> Bool {
  let slots = list.map(world.ranks, fn(rank) { rank.rank_index })
  list.all(world.rows, fn(row) { list.contains(slots, row.rank) })
  && list.count(world.rows, fn(row) { row.rank == 0 }) == 1
  && list.all([0, 1, 9], list.contains(slots, _))
  && list.length(list.unique(slots)) == list.length(slots)
}

pub fn guild_decide_ranks_hold_under_any_order_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(300),
    qcheck.list_from(rank_step()),
    fn(steps) {
      let start = World(ranks: ranks_with([]), rows: guild_of(4))
      let world =
        list.fold(steps, start, fn(world, step) {
          let next = applied(world, step.0, step.1)
          assert ranked_holds(next) as string.inspect(step)
          next
        })
      // Whatever came before, the leader can still pass the lead on.
      let assert Ok(leader) = list.find(world.rows, fn(row) { row.rank == 0 })
      let assert Ok(heir) = list.find(world.rows, fn(row) { row.rank != 0 })
      let passed =
        applied(
          world,
          leader.character,
          MakeLeader(guild: ours, name: named(heir.character), data: 1),
        )
      assert list.contains(passed.rows, Row(..heir, rank: 0))
        && list.contains(passed.rows, Row(..leader, rank: 1))
      Nil
    },
  )
}
