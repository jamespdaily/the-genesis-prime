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

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{
  type Out, Ask, Guilded, ToLink, ToUnit,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/guild/guild.{
  type Effect, type Player, type State as Feature, Inviting, JoinChannel, Player,
  Send, Shell, TellGuilds,
}
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_invite as invite_message
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_register.{
  type GuildRegister, GuildRegister,
}
import genesis_prime/data/message/guild_removed
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/link/message as link_message
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule.{
  type Delivery, Counted, Done, Earned, Enter, FromCharacter, GuildAdded,
  GuildGone, News, Roster, RosterRequest, Standing, Unsettled,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type GuildStanding, GuildId}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import genesis_prime/shared/unit/copy.{Nameplate}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/guilds_rule_support as guilds
import support/trainer_support as trainers
import tools/owned_test

const realm = 3

const now_unix_ms = 1_700_000_000_000

fn player(number number: Int, name name: String) -> Player {
  Player(..guilds.player(number), name:, level: 12, path: 1)
}

fn own() -> Player {
  player(1, "Zed Qu")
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

fn entered(player: Player) -> Feature {
  guild.entered(state: guild.new(), player:, realm_id: realm).0
}

fn given(
  state: Feature,
  player: Player,
  delivery: Delivery,
) -> #(Feature, List(Effect)) {
  guilds.given(state:, player:, delivery:, now_unix_ms:)
}

fn standing_of(guilds: List(GuildStanding)) -> Delivery {
  Standing(
    guilds: list.map(guilds, fn(one) { Counted(guild: one, online_count: 1) }),
    enter_number: 1,
  )
}

/// The character in these guilds, as it was told after its world entry.
fn member_of(player: Player, guilds: List(GuildStanding)) -> Feature {
  given(entered(player), player, standing_of(guilds)).0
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
  let #(state, effects) = given(entered(own()), own(), standing_of(all))
  let assert [sent] = lists(effects) as "one 0x497"
  assert list.map(sent.guilds, fn(one) { #(one.guild_id, one.guild_type) })
    == [#(100, 2), #(7, 1), #(101, 2)]
  assert sent.nameplate_guild_index == 1 as "the guild's place"
  assert list.length(sent.members) == 3 && list.length(sent.bank_states) == 3
  assert channels(effects) == [GuildId(7)]

  let #(_, effects) =
    given(entered(own()), own(), standing_of([ring(1, 100), ring(1, 101)]))
  let assert [sent] = lists(effects)
  assert sent.nameplate_guild_index == 2 as "circles alone: the count"
  assert channels(effects) == []

  let unsettled = given(state, own(), Unsettled).0
  let #(_, effects) = given(unsettled, own(), standing_of(all))
  let told = changes(effects)
  assert list.filter(told, fn(one) {
      case one {
        Error(_) -> True
        Ok(_) -> False
      }
    })
    == [Error(7)]
    as "the client drops the guild alone"
  assert list.filter(told, fn(one) {
      case one {
        Ok(_) -> True
        Error(_) -> False
      }
    })
    == [Ok(#(100, 0)), Ok(#(7, 1)), Ok(#(101, 0))]
  assert list.filter(told, fn(one) { one == Error(7) || one == Ok(#(7, 1)) })
    == [Error(7), Ok(#(7, 1))]
    as "0x495 goes before 0x493"

  let #(added, effects) =
    given(state, own(), GuildAdded(guild: ring(1, 102), online_count: 1))
  assert changes(effects) == [Ok(#(102, 0))]
  assert ids(added) == [100, 7, 101, 102] as "the one added stands last"
}

/// The character's own rule state at level 1 with no credits, and the 0x481 of a circle.
fn a_founder() -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: character_tables.shared(),
      faction: 167,
      level: 1,
      quests: [],
    )
  #(player.character, rules)
}

fn a_request() -> GuildRegister {
  let none = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  GuildRegister(
    unit_id: 0,
    guild_type: 2,
    name: "The Dawn Ring",
    master_rank_name: "Captain",
    council_rank_name: "Council",
    member_rank_name: "Recruit",
    standard: GuildStandard(
      background_icon: none,
      foreground_icon: none,
      scan_lines: none,
    ),
    alternate_cost: 0,
  )
}

fn registered(
  state: State,
  rules: Rules,
  register: GuildRegister,
) -> #(State, List(Out)) {
  let picture = trainers.picture(creature_id: 31_736, gap: 1.0, alive: True)
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.GuildRegister(register:),
      facts: facts_support.at(picture:, now_ms: 0),
    ),
  )
}

fn written(outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

fn asked(outs: List(Out)) -> List(store.Request) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request:, ..) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// The character of `state` with the view `view` founds the circle 102, and what it is then
/// told.
fn founds(view: Feature) -> #(State, List(Out), List(Frame)) {
  let #(state, rules) = a_founder()
  let #(state, outs) =
    registered(State(..state, guild: view), rules, a_request())
  let assert [store.Guilds(store.FoundGuild(..))] = asked(outs)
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
  #(state, outs, list.append(written(outs), written(applied)))
}

pub fn circle_is_founded_without_a_registrar_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_founder()
  let none = guilds.of_none
  let state = State(..state, guild: given(entered(own()), own(), none).0)
  let #(_, outs) = registered(state, rules, a_request())
  let assert [
    store.Guilds(store.FoundGuild(kind:, ranks:, cost: 0, banner:, ..)),
  ] = asked(outs)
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
        GuildRegister(..a_request(), unit_id: trainers.unit),
        state,
        guild_result.UnableToProcess,
      ),
      #(
        GuildRegister(
          ..a_request(),
          standard: GuildStandard(..a_request().standard, scan_lines: part),
        ),
        state,
        guild_result.UnableToProcess,
      ),
      #(
        a_request(),
        State(..state, guild: member_of(own(), five)),
        guild_result.AtMaxCircleCount,
      ),
    ],
    fn(row) {
      let #(register, state, result) = row
      let #(_, outs) = registered(state, rules, register)
      assert asked(outs) == []
      assert guilds.results(written(outs)) == [result]
    },
  )

  let #(founded, outs, frames) = founds(member_of(own(), [oak(1)]))
  assert changes(list.map(frames, Send)) == [Ok(#(102, 0))]
  assert guilds.results(frames) == [guild_result.YouCreated]
  assert !list.any(frames, fn(frame) { frame.message_id == 0x0919 })
    as "no purse message"
  assert currency.credits(currencies: founded.currencies) == 0
  assert ids(founded.guild) == [7, 102]
  let assert [TellGuilds(message: FromCharacter(command: Enter(..), ..), ..)] =
    list.filter_map(outs, fn(out) {
      case out {
        Guilded(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    })
    as "no channel, and an Enter"

  // On a view that does not hold the circle is added, and the view still does not hold.
  let unsettled = given(member_of(own(), [oak(1)]), own(), Unsettled).0
  let #(founded, _, frames) = founds(unsettled)
  assert changes(list.map(frames, Send)) == [Ok(#(102, 0))]
  assert ids(founded.guild) == [7, 102] && !founded.guild.settled
  list.each(
    [GuildAdded(guild: ring(1, 103), online_count: 1), GuildGone(GuildId(7))],
    fn(delivery) {
      let #(after, effects) = given(unsettled, own(), delivery)
      assert after.guilds == unsettled.guilds && guilds.frames(effects) == []
    },
  )

  // Before 0x497 went, it brings the circle: no 0x493 goes before it.
  let #(founded, _, frames) = founds(entered(own()))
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
    != guild.bonus(state: entered(own()), tables:, now_unix_ms:)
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
  let news = fn(guild_id) {
    operated(both, own(), guild_operation.RequestEventLog, guild_id, "").1
  }
  assert guilds.told(news(7)) == [News(guild: GuildId(7), sent_ms: 0)]
  assert guilds.results(guilds.frames(news(100)))
    == [guild_result.UnableToProcess]
  assert guild.nameplate(both) == Some(Nameplate(7, "Guild7"))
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
  assert guild.nameplate(circles) == None
  assert bank(circles, 100) == Error(guild_result.UnableToProcess)
  assert bank(circles, 7) == Error(guild_result.NotInAGuild)
}

/// The tells the effects send another connection.
fn tells(effects: List(Effect)) -> List(Tell) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(Inviting(guild_invite.TellWatched(tell:, ..)))
      | Shell(Inviting(guild_invite.Tell(tell:, ..))) -> Ok(tell)
      _ -> Error(Nil)
    }
  })
}

/// The invite of the character `inviter`, the leader of the circle `circle`, to the character
/// `name`, as it reaches that one.
fn invite_to(inviter: Player, circle: Int, name: String) -> Tell {
  let number = store.character_id_number(inviter.character_id)
  let state = member_of(inviter, [ring(number, circle)])
  let #(_, effects) =
    operated(state, inviter, guild_operation.Invite, circle, name)
  let assert [tell] = tells(effects) as "the invite is told"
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
  let invitee = player(2, "Abe Cd")
  let invite = invite_to(own(), 100, "Abe Cd")

  // In a guild: held and shown as a circle's.
  let #(_, effects) = told(member_of(invitee, [oak(2)]), invitee, invite)
  assert shown(effects) == [2]
  let assert [guild_tell.Held(..)] = tells(effects)

  // In five circles: the inviter is told 7.
  let five = list.map([101, 102, 103, 104, 105], ring(2, _))
  let #(_, effects) = told(member_of(invitee, five), invitee, invite)
  assert shown(effects) == []
  let assert [
    guild_tell.Refused(result: guild_result.CharacterCannotJoinMoreGuilds, ..),
  ] = tells(effects)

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
  let other = player(3, "Cy Dee")
  let holding = told(free, own(), invite_to(other, 102, "Zed Qu")).0
  let #(_, effects) = told(holding, own(), expired)
  assert guilds.results(guilds.frames(effects)) == [guild_result.InviteDeclined]
}
