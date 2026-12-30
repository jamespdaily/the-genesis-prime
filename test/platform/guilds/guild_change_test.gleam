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
//// - GuildPermission row 10 is bEmblemAndStandard, and GameFormula 945's dataint0 is 100, the
////   influence a new standard costs.
//// - The result of each refusal is the server's guess among the client's results, and so are
////   the cap of 500 members and the rank 9 of a new member.

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/table/guild_permission
import genesis_prime/platform/guilds/guild_change.{
  type Facts, type Membership, type Write, BankFacts, Delete, DeleteRank, Facts,
  Insert, InsertRank, InsertTab, Membership, MoveMember, PassLead, Remove,
  SetInfoText, SetMemberNote, SetMessage, SetRank, SetTabName, WriteBanner,
}
import genesis_prime/platform/store/store.{
  type GuildChange, type GuildId, type GuildRank, AddRank, BuyTab, Demote,
  Disband, GuildId, GuildRank, Join, Kick, Leave, MakeLeader, ModifyRank,
  MoveMoney, NameTab, Promote, RemoveRank, RenameRank, SetBanner, SetInfo,
  SetMessageOfTheDay, SetNote, SetRankBank,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import qcheck
import support/client_tables
import support/guilds_rule_support as guilds
import tools/owned_test
import unitest

const ours = GuildId(1)

const theirs = GuildId(2)

/// The bank of a change that reads none.
const no_funds =
  BankFacts(
    money: 0,
    used: None,
    today: 0,
    influence: 0,
    tabs: [],
    items: [],
    perks: [],
  )

/// The facts of a join of the guild `ours` by a character in `memberships` of its kind, with
/// the leader as its inviter.
fn joining(
  kind: guild_kind.Kind,
  actor: Option(Membership),
  memberships: Int,
) -> Facts {
  Facts(
    kind: Some(kind),
    actor:,
    memberships:,
    member_count: 1,
    other: Some(of(ours, 1, 0)),
    ranks: [],
    held_ranks: [],
    bank: no_funds,
  )
}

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

pub fn guild_decide_join_rechecks_inviter_and_room_test() -> Nil {
  use <- owned_test.run(5000)
  let join = Join(guild: ours, inviter: store.character_id(1))
  let facts = fn(actor, member_count, other) {
    Facts(..joining(guild_kind.guild, actor, 0), member_count:, other:)
  }
  let leader = Some(of(ours, 1, 0))
  let joins = Ok(Insert(guild: ours, rank_index: 9))
  guilds.check_decisions([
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
      Facts(..facts(None, 1, leader), memberships: 1),
      join,
      Error(guild_result.CharacterCannotJoinMoreGuilds),
    ),
    #(
      "already in this one",
      Facts(..facts(Some(of(ours, 7, 9)), 2, leader), memberships: 1),
      join,
      Error(guild_result.AlreadyAMember),
    ),
  ])
}

/// Each mask is the rows of the client's GuildPermission table that carry the bit of the
/// kind's guild type (`GuildPermission.circle`), bit n of a mask being row n.
pub fn guild_kind_rights_are_the_rows_of_its_type_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows = guild_permission.all(client_tables.every_table())
  list.each([guild_kind.guild, guild_kind.circle], fn(kind) {
    let type_bit = int.bitwise_shift_left(1, kind.guild_type)
    let mask =
      list.filter(rows, fn(row) {
        int.bitwise_and(row.guild_type_enum_flags, type_bit) != 0
      })
      |> list.fold(0, fn(mask, row) {
        int.bitwise_or(mask, int.bitwise_shift_left(1, row.id))
      })
    assert kind.rights == mask as int.to_string(kind.guild_type)
    list.each([kind.second_rank_rights, kind.lowest_rank_rights], fn(starts) {
      assert int.bitwise_and(starts, mask) == starts
        as "a rank starts with rights of the kind alone"
    })
  })
}

pub fn guild_decide_counts_only_the_kind_it_joins_test() -> Nil {
  use <- owned_test.run(5000)
  let join = Join(guild: ours, inviter: store.character_id(1))
  let joins = Ok(Insert(guild: ours, rank_index: 9))
  let guild = guild_kind.guild
  let circle = guild_kind.circle
  guilds.check_decisions([
    // The store counts the memberships of the named guild's kind alone.
    #("five circles, and a guild joins", joining(guild, None, 0), join, joins),
    #(
      "a guild, and a fifth circle joins",
      joining(circle, None, 4),
      join,
      joins,
    ),
    #(
      "a sixth circle",
      joining(circle, None, 5),
      join,
      Error(guild_result.AtMaxCircleCount),
    ),
    #(
      "a circle that is full at the accept",
      Facts(..joining(circle, None, 4), member_count: 500),
      join,
      Error(guild_result.CannotInviteGuildFull),
    ),
    #(
      "a second guild",
      joining(guild, None, 1),
      join,
      Error(guild_result.CharacterCannotJoinMoreGuilds),
    ),
    #(
      "already in it",
      joining(circle, Some(of(ours, 7, 9)), 3),
      join,
      Error(guild_result.AlreadyAMember),
    ),
  ])
}

/// A circle has none of the guild's own rights (`GuildPermission.circle`); 39 for what it
/// cannot have is the server's choice.
pub fn guild_decide_circle_refuses_guild_only_changes_test() -> Nil {
  use <- owned_test.run(5000)
  let leader =
    Membership(..of(ours, 1, 0), permissions: guild_kind.circle.rights)
  let facts =
    Facts(
      kind: Some(guild_kind.circle),
      actor: Some(leader),
      memberships: 1,
      member_count: 2,
      other: None,
      ranks: ranks_with([]),
      held_ranks: [],
      bank: BankFacts(..no_funds, money: 100, influence: 1_000_000, tabs: [0]),
    )
  let no = Error(guild_result.UnableToProcess)
  let refused = [
    #("money put in", MoveMoney(guild: ours, amount: -10, held: 100, cap: 100)),
    #("money taken", MoveMoney(guild: ours, amount: 10, held: 0, cap: 100)),
    #(
      "a rank's bank limit",
      SetRankBank(guild: ours, rank_index: 1, value: store.MoneyLimit(5)),
    ),
    #("the tax", store.SetFlags(guild: ours, flags: 1)),
    #("a bank tab", BuyTab(guild: ours, tab: 1, cost: 0)),
    #("a tab's name", NameTab(guild: ours, tab: 0, name: "Ore")),
    #(
      "an item move",
      store.MoveItem(
        guild: ours,
        move: store.WithinBank(
          item_guid: 1,
          from: store.BankPlace(tab: 0, slot: 0),
          to: store.BankPlace(tab: 0, slot: 1),
          count: 0,
          onto_guid: None,
        ),
        limits: store.BankItemLimits(stack: 1, daily: []),
      ),
    ),
    #("a repair", store.PayRepair(guild: ours, worn: [], cost: 1)),
    #(
      "a perk bought",
      store.BuyPerk(
        guild: ours,
        perk: 1,
        cost: 0,
        requires: [],
        needs_achievement: False,
      ),
    ),
    #(
      "a perk activated",
      store.ActivatePerk(guild: ours, perk: 1, cost: 0, lasts_ms: None),
    ),
    #("a banner", SetBanner(guild: ours, banner: store.no_banner, cost: 0)),
    #("the message of the day", SetMessageOfTheDay(guild: ours, text: "Hi")),
    #("the info text", SetInfo(guild: ours, text: "Hi")),
    // Council chat, `permission.bits` 12.
    #(
      "a rank given council chat",
      ModifyRank(guild: ours, rank_index: 1, word: 0x1000),
    ),
  ]
  guilds.check_decisions(
    list.map(refused, fn(row) { #(row.0, facts, row.1, no) }),
  )
  guilds.check_decisions([
    #(
      "a rank given member chat",
      facts,
      ModifyRank(guild: ours, rank_index: 1, word: 0x800),
      Ok(SetRank(
        ours,
        GuildRank(
          rank_index: 1,
          name: "Council",
          permissions: 0x800,
          bank: guild_change.no_bank,
        ),
      )),
    ),
    // A guild that is gone has no kind, and its results stay as they are.
    #(
      "a guild that is gone",
      Facts(..facts, kind: None, actor: None, ranks: []),
      SetMessageOfTheDay(guild: ours, text: "Hi"),
      Error(guild_result.NotInThatGuild),
    ),
  ])
}

pub fn guild_decide_kick_needs_the_right_and_a_lower_target_test() -> Nil {
  use <- owned_test.run(5000)
  let kick = Kick(guild: ours, name: "Abe Cd")
  let by = fn(actor, target) {
    Facts(
      kind: Some(guild_kind.guild),
      memberships: 1,
      actor: Some(actor),
      member_count: 3,
      other: target,
      ranks: [],
      held_ranks: [],
      bank: no_funds,
    )
  }
  let target = fn(rank) { Some(of(ours, 2, rank)) }
  let removes =
    Ok(Remove(guild: ours, member: store.character_id(2), kicked: True))
  let holding = fn(permissions) { Membership(..of(ours, 1, 1), permissions:) }
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let too_high = Error(guild_result.CannotKickHigherOrEqualRankedMember)
  let not_ours = Error(guild_result.CharacterNotInYourGuild)
  guilds.check_decisions([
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
      kind: Some(guild_kind.guild),
      memberships: 1,
      actor: Some(of(ours, 1, rank)),
      member_count: 2,
      other: None,
      ranks: [],
      held_ranks: [],
      bank: no_funds,
    )
  }
  let removes =
    Ok(Remove(guild: ours, member: store.character_id(1), kicked: False))
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  guilds.check_decisions([
    #(
      "the leader leaves",
      by(0),
      Leave(guild: ours),
      Error(guild_result.GuildmasterCannotLeaveGuild),
    ),
    #("the council leaves", by(1), Leave(guild: ours), removes),
    #("a member leaves", by(9), Leave(guild: ours), removes),
    #(
      "the leader disbands",
      by(0),
      Disband(guild: ours),
      Ok(Delete(ours, 0, [])),
    ),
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
  guilds.check_decisions(
    list.flat_map(changes, fn(row) {
      let #(what, change) = row
      [
        #(
          "a leader of another guild: " <> what,
          Facts(
            kind: Some(guild_kind.guild),
            memberships: 1,
            actor: Some(of(ours, 1, 0)),
            member_count: 2,
            other: None,
            ranks: [],
            held_ranks: [],
            bank: no_funds,
          ),
          change,
          Error(guild_result.NotInThatGuild),
        ),
        #(
          "a character in no guild: " <> what,
          Facts(
            kind: Some(guild_kind.guild),
            memberships: 0,
            actor: None,
            member_count: 2,
            other: None,
            ranks: [],
            held_ranks: [],
            bank: no_funds,
          ),
          change,
          Error(guild_result.NotInThatGuild),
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

/// The ids from this one on are circles, those below it guilds.
const first_circle = 100

fn kind_of(guild: Int) -> guild_kind.Kind {
  case guild >= first_circle {
    True -> guild_kind.circle
    False -> guild_kind.guild
  }
}

/// The character's row in the guild, as the store reads it for a change of that guild.
fn membership(rows: List(Row), number: Int, guild: Int) -> Option(Membership) {
  list.find(rows, fn(row) { row.character == number && row.guild == guild })
  |> result.map(fn(row) { of(GuildId(row.guild), number, row.rank) })
  |> option.from_result
}

/// How many of the kind the character is in.
fn memberships(rows: List(Row), number: Int, kind: guild_kind.Kind) -> Int {
  list.count(rows, fn(row) {
    row.character == number && kind_of(row.guild) == kind
  })
}

/// One guild's ranks and every guild's members, as the store holds them.
type World {
  World(ranks: List(GuildRank), rows: List(Row))
}

/// The change of `actor` decided on what `world` holds and written to it: what the store's one
/// transaction does. The asker's permissions are those of its rank in `world`.
fn changed(
  world world: World,
  actor actor: Int,
  change change: GuildChange,
) -> #(World, Result(Write, GuildResult)) {
  let GuildId(guild) = change.guild
  let rows = world.rows
  let found = fn(matches: fn(Row) -> Bool) {
    list.find(rows, fn(row) { row.guild == guild && matches(row) })
    |> result.map(fn(row) { row.character })
    |> option.from_result
    |> option.then(membership(rows, _, guild))
  }
  let other = case change {
    Join(inviter:, ..) ->
      found(fn(row) { store.character_id(row.character) == inviter })
    Kick(name:, ..)
    | Promote(name:, ..)
    | Demote(name:, ..)
    | MakeLeader(name:, ..) -> found(fn(row) { named(row.character) == name })
    _ -> None
  }
  let members = list.filter(rows, fn(row) { row.guild == guild })
  let facts =
    Facts(
      kind: Some(kind_of(guild)),
      memberships: memberships(rows, actor, kind_of(guild)),
      actor: membership(rows, actor, guild)
        |> option.map(fn(found) {
          let permissions =
            list.find(world.ranks, fn(rank) {
              rank.rank_index == found.rank_index
            })
            |> result.map(fn(rank) { rank.permissions })
            |> result.unwrap(0)
          Membership(..found, permissions:)
        }),
      member_count: list.length(members),
      other:,
      ranks: world.ranks,
      held_ranks: list.map(members, fn(row) { row.rank }),
      bank: no_funds,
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
  let decided = guild_change.decide(facts:, change:)
  let world = case decided {
    Ok(Insert(guild: GuildId(guild), rank_index:)) ->
      World(..world, rows: [
        Row(guild:, character: actor, rank: rank_index),
        ..rows
      ])
    Ok(Remove(guild: GuildId(guild), member:, ..)) ->
      World(
        ..world,
        rows: list.filter(rows, fn(row) {
          row.guild != guild || store.character_id(row.character) != member
        }),
      )
    Ok(Delete(guild: GuildId(guild), ..)) ->
      World(..world, rows: list.filter(rows, fn(row) { row.guild != guild }))
    Ok(InsertRank(rank:, ..)) -> World(..world, ranks: [rank, ..world.ranks])
    Ok(SetRank(rank:, ..)) ->
      World(..world, ranks: [rank, ..others(rank.rank_index)])
    Ok(DeleteRank(rank_index:, ..)) -> World(..world, ranks: others(rank_index))
    Ok(MoveMember(member:, rank_index:, ..)) ->
      World(..world, rows: moved(rows, member, rank_index))
    Ok(PassLead(member:, former:, ..)) ->
      World(..world, rows: moved(rows, former, 1) |> moved(member, 0))
    _ -> world
  }
  #(world, decided)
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
    Ok(Remove(guild: ours, member: store.character_id(number), kicked: True))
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
      #(Ok(Delete(ours, 0, [])), expired),
      #(inserted, Ok(Delete(ours, 0, []))),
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
        let world = World(ranks: ranks_with([]), rows:)
        let #(world, one) = changed(world:, actor: winner, change: won)
        let #(_, other) = changed(world:, actor: loser, change: lost)
        assert #(one, other) == expected as name
      },
    )
  })
}

/// One step of the property: a founding, or a change of the store.
type Step {
  Found(actor: Int, kind: guild_kind.Kind)
  Changes(actor: Int, change: GuildChange)
}

/// A step of one of a few characters around a guild two short of full.
fn step() -> qcheck.Generator(Step) {
  let character =
    qcheck.from_generators(qcheck.bounded_int(from: 1, to: 3), [
      qcheck.bounded_int(from: 497, to: 503),
    ])
  let guild =
    qcheck.from_generators(qcheck.bounded_int(from: 1, to: 3), [
      qcheck.bounded_int(from: first_circle + 1, to: first_circle + 7),
    ])
    |> qcheck.map(GuildId)
  qcheck.map4(
    qcheck.bounded_int(from: 0, to: 5),
    character,
    character,
    guild,
    fn(kind, actor, other, guild) {
      case kind {
        0 -> Found(actor:, kind: guild_kind.guild)
        5 -> Found(actor:, kind: guild_kind.circle)
        1 -> Changes(actor, Join(guild:, inviter: store.character_id(other)))
        2 -> Changes(actor, Leave(guild:))
        3 -> Changes(actor, Kick(guild:, name: named(other)))
        _ -> Changes(actor, Disband(guild:))
      }
    },
  )
}

/// Whether no character has two guilds or six circles, or two places in one, and each guild
/// and circle has one leader and is not above the cap.
fn holds(rows: List(Row)) -> Bool {
  let places = list.map(rows, fn(row) { #(row.character, row.guild) })
  list.length(list.unique(places)) == list.length(places)
  && list.all(
    dict.values(list.group(rows, fn(row) { row.character })),
    fn(held) {
      let circles =
        list.count(held, fn(row) { kind_of(row.guild) == guild_kind.circle })
      circles <= 5 && list.length(held) - circles <= 1
    },
  )
  && list.all(dict.values(list.group(rows, fn(row) { row.guild })), fn(members) {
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
      // Four circles of the characters 1 and 2, so that a fifth and a sixth are reached.
      let circles =
        list.flat_map([101, 102, 103, 104], fn(guild) {
          [
            Row(guild:, character: 1, rank: 0),
            Row(guild:, character: 2, rank: 9),
          ]
        })
      let start = #(list.append(guild_of(498), circles), 2, 105)
      let _last_world =
        list.fold(steps, start, fn(world, step) {
          let #(rows, next_guild, next_circle) = world
          let world = case step {
            // The founding of the store, which counts the founder's of the kind.
            Found(actor:, kind:) ->
              case memberships(rows, actor, kind) < kind.memberships {
                False -> world
                True -> {
                  let #(guild, next_guild, next_circle) = case
                    kind == guild_kind.circle
                  {
                    True -> #(next_circle, next_guild, next_circle + 1)
                    False -> #(next_guild, next_guild + 1, next_circle)
                  }
                  #(
                    [Row(guild:, character: actor, rank: 0), ..rows],
                    next_guild,
                    next_circle,
                  )
                }
              }
            Changes(actor:, change:) -> {
              let after = World(ranks: ranks_with([]), rows:)
              #(
                { changed(world: after, actor:, change:).0 }.rows,
                next_guild,
                next_circle,
              )
            }
          }
          assert holds(world.0) as string.inspect(step)
          world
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
      GuildRank(
        rank_index: 0,
        name: "Leader",
        permissions: 0x28003ffc,
        bank: guild_change.no_bank,
      ),
      GuildRank(
        rank_index: 1,
        name: "Council",
        permissions: 0x1bc0,
        bank: guild_change.no_bank,
      ),
      GuildRank(
        rank_index: 9,
        name: "Member",
        permissions: 0x800,
        bank: guild_change.no_bank,
      ),
    ],
    list.map(more, fn(rank) {
      GuildRank(
        rank_index: rank.0,
        name: rank.1,
        permissions: 0x800,
        bank: guild_change.no_bank,
      )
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
  Facts(
    kind: Some(guild_kind.guild),
    memberships: case actor {
      Some(_) -> 1
      None -> 0
    },
    actor:,
    member_count: 3,
    other:,
    ranks:,
    held_ranks: held,
    bank: no_funds,
  )
}

pub fn guild_decide_add_rank_takes_an_empty_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor) {
    ranked(actor:, other: None, ranks: ranks_with([#(5, "Scout")]), held: [0])
  }
  let leader = by(holding(0, 0x28003ffc))
  let add = fn(rank_index, name) { AddRank(guild: ours, rank_index:, name:) }
  let added = fn(rank_index, name) {
    Ok(InsertRank(
      ours,
      GuildRank(rank_index:, name:, permissions: 0, bank: guild_change.no_bank),
    ))
  }
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let no = Error(guild_result.UnableToProcess)
  let bad = Error(guild_result.InvalidRankName)
  let alike = Error(guild_result.DuplicateRankName)
  guilds.check_decisions([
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
      Error(guild_result.NotInThatGuild),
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
  guilds.check_decisions([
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
    Ok(SetRank(
      ours,
      GuildRank(rank_index:, name:, permissions:, bank: guild_change.no_bank),
    ))
  }
  let above = Error(guild_result.CanOnlyModifyRanksBelowYours)
  let no = Error(guild_result.UnableToProcess)
  guilds.check_decisions([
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
    // The client sends a new rank's word with bit 0 clear (`0x140696f30`, `GuildRoster.lua`
    // `OnAddRankBtnSignal`).
    #(
      "a rank marked not valid",
      leader,
      modify(9, 0x800),
      set(9, "Member", 0x800),
    ),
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
    Ok(SetRank(
      ours,
      GuildRank(
        rank_index: 9,
        name:,
        permissions: 0x800,
        bank: guild_change.no_bank,
      ),
    ))
  }
  let above = Error(guild_result.CanOnlyModifyRanksBelowYours)
  let bad = Error(guild_result.InvalidRankName)
  let alike = Error(guild_result.DuplicateRankName)
  guilds.check_decisions([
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
  guilds.check_decisions([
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
  guilds.check_decisions([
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
  guilds.check_decisions([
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
      Error(guild_result.NotInThatGuild),
    ),
  ])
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
          let next = changed(world:, actor: step.0, change: step.1).0
          assert ranked_holds(next) as string.inspect(step)
          next
        })
      // Whatever came before, the leader can still pass the lead on.
      let assert Ok(leader) = list.find(world.rows, fn(row) { row.rank == 0 })
      let assert Ok(heir) = list.find(world.rows, fn(row) { row.rank != 0 })
      let #(passed, _) =
        changed(
          world:,
          actor: leader.character,
          change: MakeLeader(guild: ours, name: named(heir.character), data: 1),
        )
      assert list.contains(passed.rows, Row(..heir, rank: 0))
        && list.contains(passed.rows, Row(..leader, rank: 1))
      Nil
    },
  )
}

// ---- the bank ----

const no_limit = 0x7FFFFFFFFFFFFFFF

const today = 20_000

/// The guild's ranks with these daily money limits: the leader's, the council's and a member's.
fn limited(
  leader leader: Int,
  council council: Int,
  member member: Int,
) -> List(GuildRank) {
  list.map(ranks_with([]), fn(rank) {
    let limit = case rank.rank_index {
      0 -> leader
      1 -> council
      _ -> member
    }
    GuildRank(
      ..rank,
      bank: store.RankBank(..guild_change.no_bank, money_limit: limit),
    )
  })
}

/// The facts of a move by character 1 at `rank`, whose day's count is `used`, with `money` in
/// the bank.
fn banking(
  rank rank: Int,
  ranks ranks: List(GuildRank),
  money money: Int,
  used used: Option(#(Int, Int)),
) -> Facts {
  Facts(
    kind: Some(guild_kind.guild),
    memberships: 1,
    actor: Some(of(ours, 1, rank)),
    member_count: 3,
    other: None,
    ranks:,
    held_ranks: [],
    bank: BankFacts(
      money:,
      used: option.map(used, counted),
      today:,
      influence: 0,
      tabs: [],
      items: [],
      perks: [],
    ),
  )
}

/// A day's count as the store reads it, of the credits taken alone.
fn counted(count: #(Int, Int)) -> #(Int, store.BankUse) {
  #(count.0, store.BankUse(..store.no_bank_use, money_taken: count.1))
}

/// The client's move: a positive `amount` is taken from the bank, a negative one is put in.
fn move(amount amount: Int, held held: Int) -> GuildChange {
  MoveMoney(guild: ours, amount:, held:, cap: no_limit)
}

fn taken(amount: Int, held held: Int) -> Result(Write, GuildResult) {
  Ok(guild_change.MoveMoney(ours, held, held + amount, 0 - amount))
}

fn put(amount: Int, held held: Int) -> Result(Write, GuildResult) {
  Ok(guild_change.MoveMoney(ours, held, held - amount, amount))
}

/// A bank and its members' purses, and what each took on which day.
type Purses {
  Purses(
    bank: Int,
    held: Dict(Int, Int),
    used: Dict(Int, #(Int, Int)),
    day: Int,
    accepted: Int,
  )
}

/// A move by one of three members, or the end of the day.
type Banked {
  Moves(member: Int, amount: Int)
  Midnight
}

fn banked() -> qcheck.Generator(Banked) {
  let amount =
    qcheck.from_generators(qcheck.bounded_int(from: -200, to: 200), [
      qcheck.return(0),
      qcheck.bounded_int(from: -2000, to: 2000),
    ])
  qcheck.map3(
    qcheck.bounded_int(from: 0, to: 9),
    qcheck.bounded_int(from: 1, to: 3),
    amount,
    fn(kind, member, amount) {
      case kind {
        0 -> Midnight
        _ -> Moves(member:, amount:)
      }
    },
  )
}

/// What the rule must answer a move, worked out apart from it: member 1 leads with no limit,
/// member 2 takes 150 a day and member 3 takes 50.
fn expected(
  purses: Purses,
  member: Int,
  amount: Int,
) -> Result(Write, GuildResult) {
  let assert Ok(held) = dict.get(purses.held, member)
  let limit = case member {
    1 -> no_limit
    2 -> 150
    _ -> 50
  }
  let today = taken_today(purses, member)
  case amount {
    0 -> Error(guild_result.UnableToProcess)
    _ if amount < 0 && held < 0 - amount ->
      Error(guild_result.InsufficientMoneyOnCharacter)
    _ if amount < 0 -> put(0 - amount, held:)
    _ if limit != no_limit && today + amount > limit ->
      Error(guild_result.ExceededMoneyWithdrawLimitToday)
    _ if amount > purses.bank -> Error(guild_result.InsufficientMoneyInGuild)
    _ -> taken(amount, held:)
  }
}

/// What `member` took on the day the purses are at.
fn taken_today(purses: Purses, member: Int) -> Int {
  case dict.get(purses.used, member) {
    Ok(#(day, taken)) if day == purses.day -> taken
    _ -> 0
  }
}

fn moved_money(purses: Purses, step: Banked) -> Purses {
  case step {
    Midnight -> Purses(..purses, day: purses.day + 1)
    Moves(member:, amount:) -> {
      let assert Ok(held) = dict.get(purses.held, member)
      let ranks = limited(leader: no_limit, council: 150, member: 50)
      let rank = case member {
        1 -> 0
        2 -> 1
        _ -> 9
      }
      let facts =
        Facts(
          kind: Some(guild_kind.guild),
          memberships: 1,
          actor: Some(of(ours, member, rank)),
          member_count: 3,
          other: None,
          ranks:,
          held_ranks: [],
          bank: BankFacts(
            money: purses.bank,
            used: dict.get(purses.used, member)
              |> option.from_result
              |> option.map(counted),
            today: purses.day,
            influence: 0,
            tabs: [],
            items: [],
            perks: [],
          ),
        )
      let decided = guild_change.decide(facts:, change: move(amount, held:))
      assert decided == expected(purses, member, amount)
        as string.inspect(#(purses, step))
      case decided {
        Ok(guild_change.MoveMoney(after:, delta:, ..)) -> {
          let used = taken_today(purses, member)
          Purses(
            ..purses,
            bank: purses.bank + delta,
            held: dict.insert(purses.held, member, after),
            used: dict.insert(purses.used, member, #(
              purses.day,
              used + int.max(0, 0 - delta),
            )),
            accepted: purses.accepted + 1,
          )
        }
        _ -> purses
      }
    }
  }
}

fn sum(purses: Purses) -> Int {
  list.fold(dict.values(purses.held), purses.bank, int.add)
}

pub fn guild_bank_decide_money_in_and_out_changes_both_purses_by_the_amount_test() -> Nil {
  use <- owned_test.run(60_000)
  let start =
    Purses(
      bank: 0,
      held: dict.from_list([#(1, 1000), #(2, 500), #(3, 40)]),
      used: dict.new(),
      day: today,
      accepted: 0,
    )
  // A move each way is accepted, so the property cannot pass on refusals alone.
  let both = list.fold([Moves(1, -100), Moves(3, 30)], start, moved_money)
  assert both.accepted == 2 && sum(both) == sum(start)
  assert dict.get(both.held, 3) == Ok(70) && both.bank == 70
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(300),
    qcheck.list_from(banked()),
    fn(steps) {
      let end = list.fold(steps, start, moved_money)
      assert sum(end) == sum(start)
      assert end.bank >= 0
      assert list.all(dict.values(end.held), fn(held) { held >= 0 })
      Nil
    },
  )
}

pub fn guild_bank_decide_takes_no_more_than_the_ranks_daily_limit_test() -> Nil {
  use <- owned_test.run(5000)
  let ranks = limited(leader: no_limit, council: no_limit, member: 100)
  let member = fn(used) { banking(rank: 9, ranks:, money: 1000, used:) }
  let over = Error(guild_result.ExceededMoneyWithdrawLimitToday)
  let huge = no_limit - 1
  guilds.check_decisions([
    #("60 of 100", member(None), move(60, held: 0), taken(60, held: 0)),
    #(
      "41 more is past it",
      member(Some(#(today, 60))),
      move(41, held: 60),
      over,
    ),
    #(
      "40 more reaches it",
      member(Some(#(today, 60))),
      move(40, held: 60),
      taken(40, held: 60),
    ),
    #("101 at once", member(None), move(101, held: 0), over),
    #(
      "the next day starts at 0",
      member(Some(#(today - 1, 100))),
      move(100, held: 0),
      taken(100, held: 0),
    ),
    #(
      "money put in is not counted",
      member(Some(#(today, 100))),
      move(-500, held: 500),
      put(500, held: 500),
    ),
    #(
      "no limit passes any sum the bank holds",
      banking(rank: 0, ranks:, money: huge, used: Some(#(today, huge))),
      move(huge, held: 0),
      taken(huge, held: 0),
    ),
    #(
      "a limit of 0 takes nothing",
      banking(
        rank: 9,
        ranks: limited(leader: no_limit, council: 0, member: 0),
        money: 10,
        used: None,
      ),
      move(1, held: 0),
      over,
    ),
  ])
}

pub fn guild_bank_decide_refuses_what_the_guild_or_the_purse_does_not_hold_test() -> Nil {
  use <- owned_test.run(5000)
  let ranks = limited(leader: no_limit, council: no_limit, member: 100)
  let facts = banking(rank: 0, ranks:, money: 50, used: None)
  let no = Error(guild_result.UnableToProcess)
  let guild_lacks = Error(guild_result.InsufficientMoneyInGuild)
  let purse_lacks = Error(guild_result.InsufficientMoneyOnCharacter)
  guilds.check_decisions([
    #("all the bank holds", facts, move(50, held: 0), taken(50, held: 0)),
    #("one more", facts, move(51, held: 0), guild_lacks),
    #("all the purse holds", facts, move(-7, held: 7), put(7, held: 7)),
    #("one more than that", facts, move(-8, held: 7), purse_lacks),
    #("nothing", facts, move(0, held: 7), no),
    #(
      "the smallest i64, which no purse holds",
      facts,
      move(-0x8000000000000000, held: no_limit),
      purse_lacks,
    ),
    #(
      "below the smallest i64",
      facts,
      move(-0x8000000000000001, held: no_limit),
      no,
    ),
    #(
      "past what a purse may hold",
      facts,
      MoveMoney(guild: ours, amount: 50, held: 10, cap: 59),
      no,
    ),
    #(
      "past what the bank may hold",
      banking(rank: 0, ranks:, money: no_limit, used: None),
      move(-1, held: 1),
      no,
    ),
    #(
      "not a member",
      Facts(..facts, actor: None),
      move(1, held: 0),
      Error(guild_result.NotInThatGuild),
    ),
    #(
      "a member of another guild",
      Facts(..facts, actor: Some(of(theirs, 1, 0))),
      move(1, held: 0),
      Error(guild_result.NotInThatGuild),
    ),
  ])
}

pub fn guild_bank_decide_rank_limits_need_a_lower_rank_and_the_right_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(actor) {
    ranked(actor:, other: None, ranks: ranks_with([]), held: [0])
  }
  let leader = by(holding(0, 0x28003ffc))
  let set = fn(rank_index, value) {
    SetRankBank(guild: ours, rank_index:, value:)
  }
  let all_rights = 0xFFFFFFFFFFFFFFF
  let written = fn(rank_index, name, permissions, bank) {
    Ok(guild_change.SetRankBank(
      ours,
      GuildRank(rank_index:, name:, permissions:, bank:),
    ))
  }
  let empty = guild_change.no_bank
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let above = Error(guild_result.CanOnlyModifyRanksBelowYours)
  let no = Error(guild_result.UnableToProcess)
  guilds.check_decisions([
    #(
      "sixty bits of tab rights",
      leader,
      set(9, store.TabRights(all_rights)),
      written(
        9,
        "Member",
        0x800,
        store.RankBank(..empty, tab_rights: all_rights),
      ),
    ),
    #(
      "a money limit",
      leader,
      set(9, store.MoneyLimit(5000)),
      written(9, "Member", 0x800, store.RankBank(..empty, money_limit: 5000)),
    ),
    #(
      "a repair limit of none",
      leader,
      set(1, store.RepairLimit(no_limit)),
      written(
        1,
        "Council",
        0x1bc0,
        store.RankBank(..empty, repair_limit: no_limit),
      ),
    ),
    #("a 61st bit", leader, set(9, store.TabRights(all_rights + 1)), no),
    #(
      "a money limit of 2^63",
      leader,
      set(9, store.MoneyLimit(no_limit + 1)),
      no,
    ),
    #(
      "a repair limit of 2^63",
      leader,
      set(9, store.RepairLimit(no_limit + 1)),
      no,
    ),
    #("an empty slot", leader, set(5, store.MoneyLimit(1)), no),
    #("past the slots", leader, set(12, store.MoneyLimit(1)), no),
    #("the leader's rank", leader, set(0, store.MoneyLimit(1)), above),
    #(
      "a rank without the right to change ranks",
      by(holding(1, 0x1bc0)),
      set(9, store.MoneyLimit(1)),
      lacks,
    ),
    #(
      "the leader's rank by a lower one",
      by(holding(1, 0x8)),
      set(0, store.TabRights(0)),
      above,
    ),
    #(
      "the asker's own rank",
      by(holding(1, 0x8)),
      set(1, store.MoneyLimit(no_limit)),
      above,
    ),
    #(
      "a rank below the asker's",
      by(holding(1, 0x8)),
      set(9, store.MoneyLimit(1)),
      written(9, "Member", 0x800, store.RankBank(..empty, money_limit: 1)),
    ),
  ])
}

// ---- the bank's tabs ----

/// The five tabs' costs in influence, GuildPerk rows 36, 3, 7, 8 and 9, each of which needs the
/// one before it.
const tab_costs = [100_000, 250_000, 500_000, 750_000, 1_000_000]

/// The facts of a tab's purchase or naming by character 1 with the rank bits `permissions`, in
/// a guild that holds `influence` and has the tabs `tabs`.
fn with_tabs(
  permissions permissions: Int,
  influence influence: Int,
  tabs tabs: List(Int),
) -> Facts {
  Facts(
    kind: Some(guild_kind.guild),
    memberships: 1,
    actor: holding(rank: 1, permissions:),
    member_count: 2,
    other: None,
    ranks: ranks_with([]),
    held_ranks: [],
    bank: BankFacts(..no_funds, influence:, tabs:),
  )
}

/// `permission.bits` 4, the client's bSpendInfluence, and 13, bBankTabRename.
const spend_influence = 0x10

const rename_tab = 0x2000

pub fn guild_decide_buys_tabs_in_order_with_the_right_and_the_influence_test() -> Nil {
  use <- owned_test.run(5000)
  list.index_map(tab_costs, fn(cost, tab) {
    let bought = list.take([0, 1, 2, 3, 4], tab)
    let buy = BuyTab(guild: ours, tab:, cost:)
    let by = fn(permissions, influence, tabs) {
      with_tabs(permissions:, influence:, tabs:)
    }
    guilds.check_decisions([
      #(
        "bought with all it costs",
        by(spend_influence, cost, bought),
        buy,
        Ok(InsertTab(guild: ours, tab:, cost:)),
      ),
      #(
        "one short",
        by(spend_influence, cost - 1, bought),
        buy,
        Error(guild_result.InsufficientInfluence),
      ),
      #(
        "every right but bSpendInfluence",
        by(0x28003ffc - spend_influence, cost, bought),
        buy,
        Error(guild_result.RankLacksSufficientPermissions),
      ),
      #(
        "bought already",
        by(spend_influence, cost, list.take([0, 1, 2, 3, 4], tab + 1)),
        buy,
        Error(guild_result.PerkIsAlreadyUnlocked),
      ),
      #(
        "no member",
        Facts(..by(spend_influence, cost, bought), actor: None),
        buy,
        Error(guild_result.NotInThatGuild),
      ),
    ])
    case tab {
      0 -> Nil
      _ ->
        guilds.check_decisions([
          #(
            "the tab before it is missing",
            by(spend_influence, cost, list.take([0, 1, 2, 3, 4], tab - 1)),
            buy,
            Error(guild_result.RequiresPrereq),
          ),
        ])
    }
  })
  Nil
}

pub fn guild_decide_names_only_a_bought_tab_test() -> Nil {
  use <- owned_test.run(5000)
  let facts = with_tabs(permissions: rename_tab, influence: 0, tabs: [0, 1])
  let name = fn(tab, name) { NameTab(guild: ours, tab:, name:) }
  let named = fn(tab, name) { Ok(SetTabName(guild: ours, tab:, name:)) }
  let bad = Error(guild_result.InvalidBankTabName)
  let longest = string.repeat("a", 20)
  let no_tab = Error(guild_result.NotABankTab)
  guilds.check_decisions([
    #("a bought tab", facts, name(1, "Herbs"), named(1, "Herbs")),
    #("20 units", facts, name(0, longest), named(0, longest)),
    #("an inner space", facts, name(0, "a b"), named(0, "a b")),
    #(
      "every right but bBankTabRename",
      with_tabs(permissions: 0x28003ffc - rename_tab, influence: 0, tabs: [0]),
      name(0, "Herbs"),
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #("a tab not bought", facts, name(2, "Herbs"), no_tab),
    #("below the first", facts, name(-100, "Herbs"), no_tab),
    #("past the last", facts, name(5, "Herbs"), no_tab),
    #("empty", facts, name(0, ""), bad),
    #("21 units", facts, name(0, longest <> "a"), bad),
    #("a space first", facts, name(0, " Herbs"), bad),
    #("a space last", facts, name(0, "Herbs "), bad),
    #("a line break", facts, name(0, "He\nrbs"), bad),
    #("a refused unit", facts, name(0, "He\u{00A0}rbs"), bad),
  ])
}

// ---- the guild's banner ----

/// `permission.bits` 10, the client's bEmblemAndStandard.
const emblem_and_standard = 0x400

pub fn guild_decide_banner_needs_the_right_and_100_influence_test() -> Nil {
  use <- owned_test.run(5000)
  let banner = store.no_banner
  let change = SetBanner(guild: ours, banner:, cost: 100)
  let by = fn(permissions, influence) {
    with_tabs(permissions:, influence:, tabs: [])
  }
  guilds.check_decisions([
    #(
      "the right and 100 influence",
      by(emblem_and_standard, 100),
      change,
      Ok(WriteBanner(guild: ours, banner:, cost: 100)),
    ),
    #(
      "99 influence",
      by(emblem_and_standard, 99),
      change,
      Error(guild_result.InsufficientInfluence),
    ),
    #(
      "every right but bEmblemAndStandard",
      by(0x28003ffc - emblem_and_standard, 100),
      change,
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #(
      "no member",
      Facts(..by(emblem_and_standard, 100), actor: None),
      change,
      Error(guild_result.NotInThatGuild),
    ),
    #(
      "another guild's banner",
      by(emblem_and_standard, 100),
      SetBanner(guild: theirs, banner:, cost: 100),
      Error(guild_result.NotInThatGuild),
    ),
  ])
  assert guild_result.to_value(guild_result.RankLacksSufficientPermissions) == 5
  assert guild_result.to_value(guild_result.InsufficientInfluence) == 82
}

// ---- the guild's repairs, flags and tax ----

/// The guild's ranks, each with this daily repair limit.
fn repair_limited(limit: Int) -> List(GuildRank) {
  list.map(ranks_with([]), fn(rank) {
    GuildRank(
      ..rank,
      bank: store.RankBank(..guild_change.no_bank, repair_limit: limit),
    )
  })
}

/// The limit is what the client shows and sends of it: the rank's daily repair limit less what
/// was spent on repairs today (`opcode.0x14c`). The client compares no cost with it or with the
/// bank, so the two refusals are the server's choice.
pub fn guild_bank_decide_repair_keeps_to_the_ranks_daily_limit_test() -> Nil {
  use <- owned_test.run(5000)
  let worn = [store.DurabilityChange(item_guid: 60, lost: 5)]
  let repair = fn(cost) { store.PayRepair(guild: ours, worn:, cost:) }
  let pays = fn(cost) { Ok(guild_change.PayRepair(ours, worn, cost)) }
  let by = fn(limit, money, day, spent) {
    let facts =
      banking(rank: 1, ranks: repair_limited(limit), money:, used: None)
    let day_use = store.BankUse(..store.no_bank_use, repair_spent: spent)
    Facts(..facts, bank: BankFacts(..facts.bank, used: Some(#(day, day_use))))
  }
  let over = Error(guild_result.ExceededMoneyWithdrawLimitToday)
  let short = Error(guild_result.InsufficientMoneyInGuild)
  guilds.check_decisions([
    #("the whole of the limit", by(100, 1000, today, 0), repair(100), pays(100)),
    #("what is left of it", by(100, 1000, today, 40), repair(60), pays(60)),
    #("one over what is left", by(100, 1000, today, 40), repair(61), over),
    #("yesterday's use", by(100, 1000, today - 1, 100), repair(100), pays(100)),
    #("a rank that repairs nothing", by(0, 1000, today, 0), repair(1), over),
    #("the last of the bank", by(1000, 100, today, 0), repair(100), pays(100)),
    #("too little in the bank", by(1000, 99, today, 0), repair(100), short),
    #(
      "no limit, after much use",
      by(no_limit, 1000, today, 5_000_000),
      repair(1000),
      pays(1000),
    ),
    #(
      "no limit, too little in the bank",
      by(no_limit, 999, today, 0),
      repair(1000),
      short,
    ),
    #(
      "money taken today is its own count",
      banking(
        rank: 1,
        ranks: repair_limited(100),
        money: 1000,
        used: Some(#(today, 100)),
      ),
      repair(100),
      pays(100),
    ),
    #(
      "no longer a member",
      Facts(..by(100, 1000, today, 0), actor: None),
      repair(1),
      Error(guild_result.NotInThatGuild),
    ),
    #(
      "a member of another guild now",
      Facts(..by(100, 1000, today, 0), actor: Some(of(theirs, 1, 0))),
      repair(1),
      Error(guild_result.NotInThatGuild),
    ),
  ])
}

/// The tax buttons show for a rank that may change rank rights (`GuildInfo.lua`,
/// PopulateInfoPane), and the tax is flag 1 of the guild's word, the only one built.
pub fn guild_decide_flags_need_the_right_to_change_ranks_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(membership) {
    Facts(
      kind: Some(guild_kind.guild),
      memberships: 1,
      actor: membership,
      member_count: 3,
      other: None,
      ranks: ranks_with([]),
      held_ranks: [],
      bank: no_funds,
    )
  }
  let holding = fn(permissions) {
    by(Some(Membership(..of(ours, 1, 1), permissions:)))
  }
  let sets = fn(flags) { store.SetFlags(guild: ours, flags:) }
  let written = fn(flags) { Ok(guild_change.SetGuildFlags(ours, flags)) }
  let leader = by(Some(of(ours, 1, 0)))
  let lacks = Error(guild_result.RankLacksSufficientPermissions)
  let unknown = Error(guild_result.UnableToProcess)
  guilds.check_decisions([
    #("the leader turns the tax on", leader, sets(1), written(1)),
    #("and off", leader, sets(0), written(0)),
    #("row 3 alone is enough", holding(0x8), sets(1), written(1)),
    #("every right but row 3 is not", holding(0x28003ffc - 0x8), sets(1), lacks),
    #("a member", by(Some(of(ours, 1, 9))), sets(1), lacks),
    #("the next bit", leader, sets(2), unknown),
    #("the tax and another", leader, sets(3), unknown),
    #("every bit", leader, sets(0xFFFFFFFF), unknown),
    #("no guild", by(None), sets(1), Error(guild_result.NotInThatGuild)),
    #(
      "another guild",
      by(Some(of(theirs, 1, 0))),
      sets(1),
      Error(guild_result.NotInThatGuild),
    ),
  ])
}

/// 5% of looted money (texts 634078 and 620531). The rounding has no source: the server rounds
/// the guild's part down, a guess.
pub fn guild_loot_tax_takes_five_in_a_hundred_rounded_down_test() -> Nil {
  use <- owned_test.run(10_000)
  let largest = no_limit
  list.each(
    [
      #(0, 0, 0),
      #(19, 19, 0),
      #(20, 19, 1),
      #(39, 38, 1),
      #(100, 95, 5),
      #(largest, largest - 461_168_601_842_738_790, 461_168_601_842_738_790),
    ],
    fn(row) {
      let #(sum, purse, bank) = row
      assert guild_change.taxed(sum:) == #(purse, bank)
    },
  )
  let sums =
    qcheck.from_generators(qcheck.bounded_int(from: 0, to: 2000), [
      qcheck.bounded_int(from: 0, to: largest),
    ])
  use sum <- qcheck.run(qcheck.default_config(), sums)
  let #(purse, bank) = guild_change.taxed(sum:)
  assert purse + bank == sum
  assert bank * 20 <= sum && sum < { bank + 1 } * 20
}
