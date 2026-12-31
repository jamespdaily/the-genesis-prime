//// A character's side of its circles beside its guild (`genesis_prime/character/guild/guild`,
//// `founding` and `guild_invite`). Expected values come from these places.
//// - `opcode.0x497`, `opcode.0x497.no_nameplate`, `opcode.0x493`, `opcode.0x495`: the list,
////   the index that flags the guild's nameplate, a guild joined and one removed.
//// - `0x140584490.circle`, `GuildLib.circle_cost_and_level`: a circle is founded with no
////   registrar, standard, level or cost.
//// - `GuildPermission.circle`: a circle's rights.
//// - `lua.CirclesMain.rosters`, `lua.CirclesMain.invite_window`, `lua.GuildMain.invite_expired`,
////   `GuildResult.circle_full`.
//// - That 39 answers what a circle does not have, and 33 an invite that ran out while the
////   inviter holds one itself, are the server's choices.
//// - `opcode.0x4ac`, `opcode.0x4d4`, `lua.GuildInfo.nameplate_line`: the message that moves the
////   nameplate flag, the unit's list of guild ids and the chat line a newly set flag writes.
//// - `lua.Character.guild_tag`: the holomark's switches show only while the nameplate shows the
////   guild. That no holomark is drawn otherwise is a guess.
//// - That the nameplate shows the guild before a circle is the server's choice; that it shows
////   another group when the picked one is left is bezgelor's.

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out, Guilded}
import genesis_prime/character/character_rule
import genesis_prime/character/guild/guild.{
  type Effect, type Player, type State as Feature, JoinChannel, Send, Shell,
  Shows, TellGuilds,
}
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_invite as invite_message
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_nameplate_change
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_register.{
  type GuildRegister, GuildRegister,
}
import genesis_prime/data/message/guild_removed
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule.{
  type Delivery, Counted, Done, Earned, Enter, FromCharacter, GuildAdded,
  GuildGone, News, Roster, RosterRequest, Unsettled,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type GuildStanding, GuildId}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import genesis_prime/shared/unit/copy.{GuildChanged, Nameplate}
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import support/character_rule_driver_support as driver
import support/character_tables
import support/guild_founding_support as founding
import support/guilds_rule_support as guilds
import support/mail_support
import support/path_unlock_support
import support/trainer_support as trainers
import tools/owned_test

const realm = 3

const now_unix_ms = 1_700_000_000_000

fn own() -> Player {
  guilds.named_player(1, "Zed Qu")
}

/// The circle `guild`, of which the character `number` is the leader.
fn ring(number: Int, guild: Int) -> GuildStanding {
  store.GuildStanding(
    ..guilds.circle(number, guild:, rank: 0, members: 2),
    ranks: [
      store.GuildRank(
        rank_index: 0,
        name: "Leader",
        permissions: guild_kind.circle.rights,
        bank: guild_change.no_bank,
      ),
    ],
  )
}

/// The guild 7, of which the character `number` is the leader, with all rights.
fn oak(number: Int) -> GuildStanding {
  store.GuildStanding(
    ..guilds.standing(number, guild: 7, rank: 0, members: 2),
    ranks: [
      store.GuildRank(
        rank_index: 0,
        name: "Leader",
        permissions: guild_kind.guild.rights,
        bank: guild_change.full_bank,
      ),
    ],
  )
}

fn given(
  state: Feature,
  player: Player,
  delivery: Delivery,
) -> #(Feature, List(Effect)) {
  guilds.given(state:, player:, delivery:, now_unix_ms:)
}

/// The character in these guilds, as it was told after its world entry.
fn member_of(player: Player, guilds: List(GuildStanding)) -> Feature {
  given(guilds.entered(player, realm), player, guilds.standing_of(guilds)).0
}

/// The ids of the guilds of the view, in its order.
fn ids(state: Feature) -> List(Int) {
  list.map(state.guilds, fn(one) {
    let GuildId(id) = one.guild_id
    id
  })
}

/// Each 0x495 (`Error`) and 0x493 (`Ok`, with the nameplate flag) of the effects, in order.
fn changes(effects: List(Effect)) -> List(Result(#(Int, Int), Int)) {
  list.filter_map(guilds.frames(effects), fn(frame) {
    let joined =
      bot_frames.decoded([frame], guild_joined.message_id, guild_joined.decode)
    let removed =
      bot_frames.decoded(
        [frame],
        guild_removed.message_id,
        guild_removed.decode,
      )
    case joined, removed {
      [one], _ -> Ok(Ok(#(one.guild.guild_id, one.nameplate_flag)))
      _, [one] -> Ok(Error(one.guild_id))
      _, _ -> Error(Nil)
    }
  })
}

fn lists(effects: List(Effect)) -> List(guild_list.GuildList) {
  bot_frames.decoded(
    guilds.frames(effects),
    guild_list.message_id,
    guild_list.decode,
  )
}

fn channels(effects: List(Effect)) -> List(store.GuildId) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(JoinChannel(guild)) -> Ok(guild)
      _ -> Error(Nil)
    }
  })
}

pub fn circle_world_entry_lists_each_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let all = [ring(1, 100), oak(1), ring(1, 101)]
  let #(state, effects) =
    given(guilds.entered(own(), realm), own(), guilds.standing_of(all))
  let assert [sent] = lists(effects) as "one 0x497"
  assert list.map(sent.guilds, fn(one) { #(one.guild_id, one.guild_type) })
    == [#(100, 2), #(7, 1), #(101, 2)]
  assert sent.nameplate_guild_index == 1 as "the guild's place"
  assert list.map(sent.guilds, fn(one) { one.bonus_influence_remaining > 0 })
    == [False, True, False]
    as "a circle has no influence"
  assert list.length(sent.members) == 3 && list.length(sent.bank_states) == 3
  assert channels(effects) == [GuildId(100), GuildId(7), GuildId(101)]

  let #(_, effects) =
    given(
      guilds.entered(own(), realm),
      own(),
      guilds.standing_of([ring(1, 100), ring(1, 101)]),
    )
  let assert [sent] = lists(effects)
  assert sent.nameplate_guild_index == 0 as "circles alone: the first"
  assert channels(effects) == [GuildId(100), GuildId(101)]

  let unsettled = given(state, own(), Unsettled).0
  let #(_, effects) = given(unsettled, own(), guilds.standing_of(all))
  let told = changes(effects)
  assert list.filter(told, result.is_error) == [Error(7)]
    as "the client drops the guild alone"
  assert list.filter(told, result.is_ok)
    == [Ok(#(100, 0)), Ok(#(7, 1)), Ok(#(101, 0))]
  assert list.filter(told, fn(one) { one == Error(7) || one == Ok(#(7, 1)) })
    == [Error(7), Ok(#(7, 1))]
    as "0x495 goes before 0x493"

  let #(added, effects) =
    given(
      state,
      own(),
      GuildAdded(Counted(guild: ring(1, 102), online_count: 1)),
    )
  assert changes(effects) == [Ok(#(102, 0))]
  assert ids(added) == [100, 7, 101, 102] as "the one added stands last"
}

/// A guild's request with the type of a circle, and no unit (`0x140584490.circle`).
fn a_circle_request() -> GuildRegister {
  GuildRegister(
    ..guilds.a_request(),
    unit_id: 0,
    guild_type: guild_kind.circle.guild_type,
    name: "The Dawn Ring",
  )
}

/// The character of `state` with the view `view` founds the circle 102, and what it is then
/// told.
fn founds(view: Feature) -> #(State, List(Out), List(Frame)) {
  let #(state, rules) = founding.a_founder(level: 1, credits: 0)
  let #(state, outs) =
    founding.registered(
      state: State(..state, guild: view),
      rules:,
      register: a_circle_request(),
      gap: 1.0,
    )
  let assert [store.Guilds(store.FoundGuild(..))] =
    path_unlock_support.asked(outs)
    as "one ask of the store"
  let #(state, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(
        Answered(store.ForGuilds(store.GuildFounded(guild_id: GuildId(102)))),
      ),
    )
  let #(state, applied) = driver.applied_each(state:, rules:, outs:)
  #(
    state,
    outs,
    list.append(mail_support.written(outs), mail_support.written(applied)),
  )
}

pub fn circle_is_founded_without_a_registrar_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = founding.a_founder(level: 1, credits: 0)
  let none = guilds.of_none
  let state =
    State(..state, guild: given(guilds.entered(own(), realm), own(), none).0)
  let #(_, outs) =
    founding.registered(state:, rules:, register: a_circle_request(), gap: 1.0)
  let assert [
    store.Guilds(store.FoundGuild(kind:, ranks:, cost: 0, banner:, ..)),
  ] = path_unlock_support.asked(outs)
    as "level 1, with no credits"
  assert kind == guild_kind.circle && banner == store.no_banner
  assert list.map(ranks, fn(rank) {
      #(rank.rank_index, rank.permissions, rank.bank)
    })
    == [
      #(0, 0xBEC, guild_change.no_bank),
      #(1, 0xBC0, guild_change.no_bank),
      #(9, 0x800, guild_change.no_bank),
    ]

  let five = list.map([100, 101, 103, 104, 105], ring(1, _))
  let part = GuildStandardPart(part_id: 1, color_1: 0, color_2: 0, color_3: 0)
  list.each(
    [
      #(
        GuildRegister(..a_circle_request(), unit_id: trainers.unit),
        state,
        guild_result.UnableToProcess,
      ),
      #(
        GuildRegister(
          ..a_circle_request(),
          standard: GuildStandard(
            ..a_circle_request().standard,
            scan_lines: part,
          ),
        ),
        state,
        guild_result.UnableToProcess,
      ),
      #(
        a_circle_request(),
        State(..state, guild: member_of(own(), five)),
        guild_result.AtMaxCircleCount,
      ),
    ],
    fn(row) {
      let #(register, state, result) = row
      let #(_, outs) = founding.registered(state:, rules:, register:, gap: 1.0)
      assert path_unlock_support.asked(outs) == []
      assert guilds.results(mail_support.written(outs)) == [result]
    },
  )

  let #(founded, outs, frames) = founds(member_of(own(), [oak(1)]))
  assert changes(list.map(frames, Send)) == [Ok(#(102, 0))]
  assert guilds.results(frames) == [guild_result.YouCreated]
  assert !list.any(frames, fn(frame) { frame.message_id == 0x0919 })
    as "no purse message"
  assert currency.credits(currencies: founded.currencies) == 0
  assert ids(founded.guild) == [7, 102]
  let assert [
    JoinChannel(GuildId(102)),
    TellGuilds(message: FromCharacter(command: Enter(..), ..), ..),
  ] =
    list.filter_map(outs, fn(out) {
      case out {
        Guilded(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    })
    as "the circle's channel, and an Enter"

  // On a view that does not hold the circle is added, and the view still does not hold.
  let unsettled = given(member_of(own(), [oak(1)]), own(), Unsettled).0
  let #(founded, _, frames) = founds(unsettled)
  assert changes(list.map(frames, Send)) == [Ok(#(102, 0))]
  assert ids(founded.guild) == [7, 102] && !founded.guild.settled
  list.each(
    [
      GuildAdded(Counted(guild: ring(1, 103), online_count: 1)),
      GuildGone(GuildId(7)),
    ],
    fn(delivery) {
      let #(after, effects) = given(unsettled, own(), delivery)
      assert after.guilds == unsettled.guilds && guilds.frames(effects) == []
    },
  )

  // A standing read after the founding can come before the founding's own answer.
  let #(founded, _, frames) = founds(member_of(own(), [oak(1), ring(1, 102)]))
  assert ids(founded.guild) == [7, 102] as "the circle is in the view once"
  assert changes(list.map(frames, Send)) == []
    as "the standing's 0x493 brought it"

  // Before 0x497 went, it brings the circle: no 0x493 goes before it.
  let #(founded, _, frames) = founds(guilds.entered(own(), realm))
  assert changes(list.map(frames, Send)) == []
  assert !founded.guild.settled && !founded.guild.listed
}

fn operated(
  state: Feature,
  player: Player,
  operation: GuildOperation,
  guild_id: Int,
  name: String,
) -> #(Feature, List(Effect)) {
  guild.operated(
    state:,
    player:,
    request: GuildOperationRequest(
      realm_id: realm,
      guild_id:,
      rank: 0,
      name:,
      data: 0,
      operation:,
    ),
    realm_id: realm,
    now_ms: 0,
  )
}

/// The guild of each roster the effects ask of the service.
fn rosters(effects: List(Effect)) -> List(store.GuildId) {
  list.filter_map(guilds.told(effects), fn(command) {
    case command {
      Roster(guild:, ..) -> Ok(guild)
      _ -> Error(Nil)
    }
  })
}

pub fn circle_and_guild_rosters_are_out_together_test() -> Nil {
  use <- owned_test.run(5000)
  let asks = fn(state, guild_id) {
    operated(state, own(), guild_operation.RequestRoster, guild_id, "")
  }
  let #(state, effects) = asks(member_of(own(), [ring(1, 100), oak(1)]), 7)
  assert rosters(effects) == [GuildId(7)]
  let #(state, effects) = asks(state, 100)
  assert rosters(effects) == [GuildId(100)] as "one out for each"
  let #(state, effects) = asks(state, 7)
  assert rosters(effects) == []
  let done =
    Done(
      ends: RosterRequest,
      guild: GuildId(100),
      name: "",
      result: None,
      rank_index: 0,
    )
  let state = given(state, own(), done).0
  assert rosters(asks(state, 100).1) == [GuildId(100)]
  assert rosters(asks(state, 7).1) == [] as "the guild's is still out"
}

pub fn circle_never_stands_for_the_guild_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let none = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  let banner =
    GuildStandard(
      background_icon: GuildStandardPart(..none, part_id: 1),
      foreground_icon: none,
      scan_lines: none,
    )
  let perk =
    store.GuildPerkHeld(perk_id: 6, active_until_ms: Some(now_unix_ms * 2))
  let guilds_oak =
    store.GuildStanding(
      ..oak(1),
      flags: 1,
      perks: [perk],
      bank_tabs: ["Herbs"],
      banner:,
    )
  let both = member_of(own(), [ring(1, 100), guilds_oak])
  let alone = member_of(own(), [guilds_oak])

  assert guild.taxing_guild(state: both) == Some(GuildId(7))
  assert guild.bonus(state: both, tables:, now_unix_ms:)
    == guild.bonus(state: alone, tables:, now_unix_ms:)
  assert guild.bonus(state: both, tables:, now_unix_ms:)
    != guild.bonus(state: guilds.entered(own(), realm), tables:, now_unix_ms:)
  let bank = fn(state, guild_id) {
    guild.bank_asked(state:, realm_id: realm, guild_id:)
  }
  assert bank(both, 7) == Ok(GuildId(7))
  assert bank(both, 100) == Error(guild_result.UnableToProcess)
  assert bank(both, 9) == Error(guild_result.NotInThatGuild)
  assert guild.tab_count(state: both) == 1
  let #(_, effects) =
    guild.tab_opened(
      state: both,
      player: own(),
      location: store.first_bank_location,
      now_ms: 0,
    )
  assert guilds.told(effects)
    == [guilds_rule.BankTab(guild: GuildId(7), tab: 0, sent_ms: 0)]
  // A loaded tab is judged by the guild's rank alone, so no standing is asked again.
  let read = guilds_rule.TabRead(guild: GuildId(7), tab: 0, read: Ok([]))
  let #(loaded, effects) = given(both, own(), read)
  assert dict.has_key(loaded.loaded, 0) && loaded.settled
  assert guilds.told(effects) == []
  let news = fn(guild_id) {
    operated(both, own(), guild_operation.RequestEventLog, guild_id, "").1
  }
  assert guilds.told(news(7)) == [News(guild: GuildId(7), sent_ms: 0)]
  assert guilds.results(guilds.frames(news(100)))
    == [guild_result.UnableToProcess]
  // With nothing picked the unit shows the guild.
  assert guild.nameplate(both) == Some(Nameplate("Guild7", 1, [100, 7]))
  assert guild.banner(both) == Some(banner)
  let group = [own().character_id, guilds.character(2)]
  let #(_, effects) =
    guild.earned(state: both, player: own(), experience: 100, group:)
  assert guilds.told(effects)
    == [Earned(experience: 100, group:, guild: GuildId(7))]

  // With circles alone there is no guild.
  let circles = member_of(own(), [ring(1, 100)])
  assert guild.taxing_guild(state: circles) == None
  assert guild.tab_count(state: circles) == 0
  assert guild.nameplate(circles) == Some(Nameplate("Circle100", 2, [100]))
  assert bank(circles, 100) == Error(guild_result.UnableToProcess)
  assert bank(circles, 7) == Error(guild_result.NotInAGuild)
}

/// The invite of the character `inviter`, the leader of the circle `circle`, to the character
/// `name`, as it reaches that one.
fn invite_to(inviter: Player, circle: Int, name: String) -> Tell {
  let number = store.character_id_number(inviter.character_id)
  let state = member_of(inviter, [ring(number, circle)])
  let #(_, effects) =
    operated(state, inviter, guild_operation.Invite, circle, name)
  let assert [tell] = guilds.tells(effects) as "the invite is told"
  tell
}

fn told(
  state: Feature,
  player: Player,
  tell: Tell,
) -> #(Feature, List(Effect)) {
  guild.told(state:, player:, tell:, ignores: [])
}

fn shown(effects: List(Effect)) -> List(Int) {
  bot_frames.decoded(
    guilds.frames(effects),
    invite_message.message_id,
    invite_message.decode,
  )
  |> list.map(fn(invite) { invite.guild_type })
}

pub fn circle_invite_counts_the_invitees_circles_test() -> Nil {
  use <- owned_test.run(10_000)
  let invitee = guilds.named_player(2, "Abe Cd")
  let invite = invite_to(own(), 100, "Abe Cd")

  // In a guild: held and shown as a circle's.
  let #(_, effects) = told(member_of(invitee, [oak(2)]), invitee, invite)
  assert shown(effects) == [2]
  let assert [guild_tell.Held(..)] = guilds.tells(effects)

  // In five circles: the inviter is told 7.
  let five = list.map([101, 102, 103, 104, 105], ring(2, _))
  let #(_, effects) = told(member_of(invitee, five), invitee, invite)
  assert shown(effects) == []
  let assert [
    guild_tell.Refused(result: guild_result.CharacterCannotJoinMoreGuilds, ..),
  ] = guilds.tells(effects)

  // An accept with nothing held: 14.
  let #(_, effects) =
    guild.invite_answered(
      state: member_of(invitee, []),
      player: invitee,
      accepted: True,
      now_ms: 0,
    )
  assert guilds.results(guilds.frames(effects))
    == [guild_result.NoPendingInvites]

  // The invite it sent ran out.
  let expired =
    guild_tell.Expired(
      inviter: own().character_id,
      invitee: "Abe Cd",
      guild: GuildId(100),
    )
  let free = member_of(own(), [ring(1, 100)])
  let #(_, effects) = told(free, own(), expired)
  assert guilds.results(guilds.frames(effects))
    == [guild_result.PendingInviteExpired]
  let other = guilds.named_player(3, "Cy Dee")
  let holding = told(free, own(), invite_to(other, 102, "Zed Qu")).0
  let #(_, effects) = told(holding, own(), expired)
  assert guilds.results(guilds.frames(effects)) == [guild_result.InviteDeclined]
}

/// The view of a member of these guilds that had picked `pick` before its first standing, and
/// what that standing made of it.
fn picking(
  all: List(GuildStanding),
  pick: Option(Int),
) -> #(Feature, List(Effect)) {
  let entered =
    guild.State(..guilds.entered(own(), realm), pick: option.map(pick, GuildId))
  given(entered, own(), guilds.standing_of(all))
}

pub fn nameplate_shows_the_pick_then_the_guild_then_the_first_circle_test() -> Nil {
  use <- owned_test.run(10_000)
  let beside = [ring(1, 100), oak(1), ring(1, 101)]
  let rings = [ring(1, 100), ring(1, 101)]
  // #(case, guilds in the order joined, the pick, the one shown, the index of 0x497)
  list.each(
    [
      #(
        "the guild, with no pick",
        beside,
        None,
        Some(Nameplate("Guild7", 1, [100, 7, 101])),
        1,
      ),
      #(
        "a circle picked beside the guild",
        beside,
        Some(101),
        Some(Nameplate("Circle101", 2, [100, 7, 101])),
        2,
      ),
      #(
        "a circle picked that stands first",
        [ring(1, 100), oak(1)],
        Some(100),
        Some(Nameplate("Circle100", 2, [100, 7])),
        0,
      ),
      #(
        "circles alone: the first",
        rings,
        None,
        Some(Nameplate("Circle100", 2, [100, 101])),
        0,
      ),
      #(
        "circles alone, one picked",
        rings,
        Some(101),
        Some(Nameplate("Circle101", 2, [100, 101])),
        1,
      ),
      #(
        "a pick left: the guild",
        [ring(1, 100), oak(1)],
        Some(999),
        Some(Nameplate("Guild7", 1, [100, 7])),
        1,
      ),
      #(
        "a pick left, no guild: the first circle",
        rings,
        Some(999),
        Some(Nameplate("Circle100", 2, [100, 101])),
        0,
      ),
      #("in none: the count", [], None, None, 0),
      #("in none, with a pick: the count", [], Some(100), None, 0),
    ],
    fn(row) {
      let #(name, all, pick, shown, index) = row
      let #(state, effects) = picking(all, pick)
      assert guild.nameplate(state) == shown as name
      let assert [sent] = lists(effects) as name
      assert sent.nameplate_guild_index == index as name
    },
  )
}

/// Each 0x493, 0x495 and 0x4ac of the effects, in order, as its message, its guild and the
/// nameplate flag of a 0x493.
fn moves(effects: List(Effect)) -> List(#(Int, Int, Int)) {
  list.filter_map(guilds.frames(effects), fn(frame) {
    let shown =
      bot_frames.decoded(
        [frame],
        guild_nameplate_change.message_id,
        guild_nameplate_change.decode,
      )
    case shown, changes([Send(frame)]) {
      [one], _ -> Ok(#(guild_nameplate_change.message_id, one.guild_id, 0))
      _, [Ok(#(id, flag))] -> Ok(#(guild_joined.message_id, id, flag))
      _, [Error(id)] -> Ok(#(guild_removed.message_id, id, 0))
      _, _ -> Error(Nil)
    }
  })
}

pub fn a_change_of_the_shown_guild_sends_one_0x4ac_test() -> Nil {
  use <- owned_test.run(10_000)
  let both = [oak(1), ring(1, 100)]
  let view = fn(all) { picking(all, None).0 }
  let joined = guild_joined.message_id
  let removed = guild_removed.message_id
  let moved = guild_nameplate_change.message_id

  // A pick.
  let #(picked, effects) = guild.picked(view(both), GuildId(100))
  assert moves(effects) == [#(moved, 100, 0)]
  assert list.contains(effects, Shows)
  let #(_, effects) = guild.picked(view(both), GuildId(7))
  assert moves(effects) == [] && !list.contains(effects, Shows)
    as "the one shown already"

  // A leave of the shown one: told alone, or seen in a standing.
  let gone = GuildGone(GuildId(100))
  assert moves(given(picked, own(), gone).1)
    == [#(removed, 100, 0), #(moved, 7, 0)]
  assert moves(given(picked, own(), guilds.standing_of([oak(1)])).1)
    == [#(removed, 100, 0), #(moved, 7, 0)]
  assert moves(given(view(both), own(), gone).1) == [#(removed, 100, 0)]
    as "one that was not shown leaves"

  // A guild joined with circles only takes the nameplate.
  let added = fn(guild) { GuildAdded(Counted(guild:, online_count: 1)) }
  assert moves(given(view([ring(1, 100)]), own(), added(oak(1))).1)
    == [#(joined, 7, 1), #(moved, 7, 0)]

  // A 0x493 sent again for the one shown keeps its flag.
  let changed = store.GuildStanding(..oak(1), message_of_the_day: "Hi")
  assert moves(given(view([oak(1)]), own(), guilds.standing_of([changed])).1)
    == [#(joined, 7, 1)]
  // After an unsettled view the guild is sent again, with no flag while a circle is shown.
  let unsettled = given(picked, own(), Unsettled).0
  assert moves(given(unsettled, own(), guilds.standing_of(both)).1)
    == [#(removed, 7, 0), #(joined, 7, 0), #(joined, 100, 1)]

  // A circle joined beside a guild: a clear flag, and the unit is told the new id.
  let #(beside, effects) = given(view([oak(1)]), own(), added(ring(1, 100)))
  assert moves(effects) == [#(joined, 100, 0)]
  assert list.contains(effects, Shows)
  assert guild.nameplate(beside) == Some(Nameplate("Guild7", 1, [7, 100]))
}

/// The holomarks the outs copy to the unit.
fn copied_holomarks(outs: List(Out)) -> List(Option(copy.Holomark)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.ToUnit(unit_message.Copy(
        change: GuildChanged(holomark:, ..),
        ..,
      )) -> Ok(holomark)
      _ -> Error(Nil)
    }
  })
}

pub fn holomark_is_drawn_only_with_the_guild_on_the_nameplate_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, _) = driver.a_chatter()
  let banner =
    GuildStandard(
      ..store.no_banner,
      background_icon: GuildStandardPart(
        part_id: 4,
        color_1: 0,
        color_2: 0,
        color_3: 0,
      ),
    )
  let oak = store.GuildStanding(..oak(1), banner:)
  let drawn = Some(copy.Holomark(banner:, choice: store.no_holomark_choice))
  list.each(
    [
      #("the guild", [oak, ring(1, 100)], None, drawn),
      #("a circle picked", [oak, ring(1, 100)], Some(100), None),
      #("the guild picked", [ring(1, 100), oak], Some(7), drawn),
      #("circles alone", [ring(1, 100)], None, None),
    ],
    fn(row) {
      let #(name, all, pick, holomark) = row
      let view = picking(all, pick).0
      let #(_, outs) =
        character_rule.attached(state: State(..state, guild: view))
      assert copied_holomarks(outs) == [holomark] as name
    },
  )
}
