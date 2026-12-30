//// A character's side of its guild (`genesis_prime/character/guild/guild`), and the founding
//// and the cases that need the character's own rule (`character_rule`). Frames are read back
//// with the client's layouts. The level and the cost are the client's GameFormula 1044 and
//// 764, the name rules its text rules 2 and 4, and the registrar its Creature2 31736. Guild
//// ids, names and counts are the tests' own.

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered, StoppedWaiting}
import genesis_prime/character/character_out.{
  type Out, Ask, AsksGuildBank, AsksGuildItem, Ends, Guilded, Log, ToLink,
  ToUnit,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/experience.{Credited, LevelRose, Progress}
import genesis_prime/character/guild/guild.{
  type Effect, type Player, type ShellEffect, type State as Feature,
  CancelsRetry, JoinChannel, LeaveChannel, Player, Send, Shell, Shows,
  StartsRetry, TellGuilds, Unwatch, Watch,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/chat_channel_result
import genesis_prime/data/message/client_request
import genesis_prime/data/message/experience_gained
import genesis_prime/data/message/guild_bank_asked
import genesis_prime/data/message/guild_bank_bag_move.{
  type GuildBankBagMove, GuildBankBagMove,
}
import genesis_prime/data/message/guild_bank_item_added
import genesis_prime/data/message/guild_bank_item_count
import genesis_prime/data/message/guild_bank_item_move.{GuildBankItemMove}
import genesis_prime/data/message/guild_bank_item_removed
import genesis_prime/data/message/guild_bank_money_request.{
  GuildBankMoneyRequest,
}
import genesis_prime/data/message/guild_bank_tab
import genesis_prime/data/message/guild_bank_tab_count
import genesis_prime/data/message/guild_bank_tab_open.{GuildBankTabOpen}
import genesis_prime/data/message/guild_bank_tab_request.{GuildBankTabRequest}
import genesis_prime/data/message/guild_funds
import genesis_prime/data/message/guild_info_message
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_member_change
import genesis_prime/data/message/guild_message_of_the_day
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest, GuildOperationRequest,
}
import genesis_prime/data/message/guild_own_bank_state
import genesis_prime/data/message/guild_perk_unlocked
import genesis_prime/data/message/guild_ranks
import genesis_prime/data/message/guild_register.{
  type GuildRegister, GuildRegister,
}
import genesis_prime/data/message/guild_removed
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_result_notice
import genesis_prime/data/message/guild_standard.{
  type GuildStandard, GuildStandard,
}
import genesis_prime/data/message/guild_standard_asked
import genesis_prime/data/message/guild_standard_change.{GuildStandardChange}
import genesis_prime/data/message/guild_standard_changed
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/trade_asked
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/link/message as link_message
import genesis_prime/platform/groups/groups_rule.{Identity}
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule.{
  type Command, type Delivery, Absent, Addressed, BannerChanged, Counted, Done,
  Earned, Enter, FromCharacter, FundsChanged, InfluenceChanged, InfoChanged,
  Member, MemberChanged, MessageChanged, Notice, RanksChanged, Roster, Standing,
  TabBought, Unsettled,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type HeldItem, GuildId, HeldItem}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/unit/copy.{type Nameplate, GuildChanged, Nameplate}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import map/map_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/game_connection_support
import support/group_feature_support as feature_support
import support/guilds_rule_support as guilds
import support/kill_credit_support
import support/own_status_support
import support/path_change_support
import support/path_unlock_support
import support/place_support
import support/trainer_support as trainers
import support/worn_item_support
import tools/owned_test

/// How long a connection waits to watch the guilds service again, a guess the server makes.
const retry_ms = 5000

const realm = 3

/// Thayd's guild registrar (Creature2 activationFlags 0x100).
const registrar = 31_736

/// The kind the client sends for a guild registrar (`0x1403a71f0`).
const registrar_kind = 70

/// GameFormula 1044 and 764.
const founding_level = 12

const founding_cost = 100_000

const exile = 167

/// Now of `world_entry_support`, on the wall clock of the tests of the guilds service.
const now_unix_ms = 1_700_000_000_000

fn player_at(level level: Int) -> Player {
  Player(..guilds.player(1), name: "Member One", level:, path: 1)
}

fn player() -> Player {
  player_at(level: 12)
}

fn left(state: Feature) -> #(Feature, List(Effect)) {
  guild.left(
    state:,
    connection: ConnectionId(1),
    character_id: guilds.character(1),
  )
}

fn ids(effects: List(Effect)) -> List(Int) {
  list.map(guilds.frames(effects), fn(frame) { frame.message_id })
}

fn shell(effects: List(Effect)) -> List(ShellEffect) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(effect:) -> Ok(effect)
      guild.Log(..) | Send(..) | Shows | guild.Mailed | guild.Calls(..) ->
        Error(Nil)
    }
  })
}

/// The number of guilds of each 0x497 in `frames`.
fn listed(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(frames, guild_list.message_id, guild_list.decode)
  |> list.map(fn(message) { list.length(message.guilds) })
}

/// The feature of a character that entered the world.
fn entered() -> Feature {
  guilds.entered(player: player(), realm_id: realm)
}

/// `guilds.given` for this file's player.
fn given(state: Feature, delivery: Delivery) -> #(Feature, List(Effect)) {
  guilds.given(state:, player: player(), delivery:, now_unix_ms:)
}

/// `guilds.delivered` for this file's player.
fn delivered(state: Feature, delivery: Delivery) -> #(Feature, List(Effect)) {
  guilds.delivered(state:, player: player(), delivery:, now_unix_ms:)
}

/// The standing of character 1 as the leader of the guild 7 of two members.
fn of_guild_7() -> Delivery {
  Standing(
    guilds: [
      Counted(
        guild: guilds.standing(1, guild: 7, rank: 0, members: 2),
        online_count: 1,
      ),
    ],
    enter_number: 1,
  )
}

/// The feature of a member of the guild 7 that was sent its list.
fn a_member() -> Feature {
  given(entered(), of_guild_7()).0
}

/// The client's 0x4B1 about the guild 7.
fn an_operation(
  operation: guild_operation.GuildOperation,
) -> GuildOperationRequest {
  GuildOperationRequest(
    realm_id: realm,
    guild_id: 7,
    rank: 0,
    name: "",
    data: 0,
    operation:,
  )
}

fn operated(
  state: Feature,
  operation: guild_operation.GuildOperation,
) -> #(Feature, List(Effect)) {
  guild.operated(
    state:,
    player: player(),
    request: an_operation(operation),
    realm_id: realm,
    now_ms: 0,
  )
}

fn roster_asked(state: Feature) -> #(Feature, List(Effect)) {
  operated(state, guild_operation.RequestRoster)
}

fn ended(state: Feature, end: step.EndKind) -> #(Feature, List(Effect)) {
  let assert Ok(taken) =
    guild.watch_ended(
      state:,
      player: player(),
      watch: guild.service_watch,
      end:,
    )
    as "the watch is the feature's"
  taken
}

fn map_changed(state: Feature) -> #(Feature, List(Effect)) {
  guild.entered(state:, player: player(), realm_id: realm)
}

pub fn guild_character_world_entry_sends_the_list_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, effects) =
    guild.entered(state: guild.new(), player: player(), realm_id: realm)
  let assert [
    Watch(watch:, target: step.Guilds),
    TellGuilds(watch: through, ..),
  ] = shell(effects)
    as "the watch, then the tell through it"
  assert watch == guild.service_watch && through == watch
  assert guilds.told(effects)
    == [Enter(level: 12, path: 1, arrived: True, enter_number: 1)]
  assert guilds.frames(effects) == [] as "nothing is sent before the standing"

  // In a guild.
  let #(member, effects) = given(state, of_guild_7())
  assert listed(guilds.frames(effects)) == [1]
    && ids(effects) == [guild_list.message_id]
  assert shell(effects) == [JoinChannel(GuildId(7))]
  assert list.contains(effects, Shows)
  assert guild.nameplate(member) == Some(Nameplate(7, "Guild7"))
  assert guilds.frames(given(member, of_guild_7()).1) == []
    as "the list goes once"

  // In none.
  let #(_, effects) = given(state, guilds.of_none)
  assert listed(guilds.frames(effects)) == [0] && shell(effects) == []

  // The service cannot say first: an empty list, then the guild as one joined.
  let #(unsettled, effects) = given(state, Unsettled)
  assert listed(guilds.frames(effects)) == [0]
  assert ids(given(unsettled, of_guild_7()).1) == [guild_joined.message_id]

  // No service: the second watch ends before any delivery.
  let #(again, effects) = ended(state, step.Crashed)
  assert guilds.frames(effects) == []
  let #(down, effects) = ended(again, step.Crashed)
  assert listed(guilds.frames(effects)) == [0]
  assert shell(effects) == [StartsRetry(after_ms: retry_ms)]
  let #(_, effects) = guild.retry_due(state: down, player: player())
  assert guilds.told(effects)
    == [Enter(level: 12, path: 1, arrived: False, enter_number: 3)]

  // A map change.
  let #(moved, effects) = map_changed(member)
  assert effects == [] && moved == member
}

pub fn guild_character_standing_replaces_the_view_test() -> Nil {
  use <- owned_test.run(10_000)
  // A guild for a character listed with none.
  let none = given(entered(), guilds.of_none).0
  let #(_, effects) = given(none, of_guild_7())
  assert ids(effects) == [guild_joined.message_id]
  assert shell(effects) == [JoinChannel(GuildId(7))]

  // None for a member.
  let #(state, effects) = given(a_member(), guilds.of_none)
  let assert [removed] =
    bot_frames.decoded(
      guilds.frames(effects),
      guild_removed.message_id,
      guild_removed.decode,
    )
  assert removed.guild_id == 7 && ids(effects) == [guild_removed.message_id]
  assert shell(effects) == [LeaveChannel(GuildId(7))]
  assert list.contains(effects, Shows)
  assert guild.nameplate(state) == None

  // The same again.
  let #(_, effects) = given(a_member(), of_guild_7())
  assert effects == []

  // The same after `Unsettled`: the client may have missed a change, and drops what it holds
  // of the guild, its bank's tabs among it.
  let unsettled = given(a_member(), Unsettled).0
  let #(_, effects) = given(unsettled, of_guild_7())
  assert ids(effects) == [guild_removed.message_id, guild_joined.message_id]
    && shell(effects) == []
}

/// A banner of background part 4 (GuildStandardPart type 3) and nothing else.
fn a_banner() -> GuildStandard {
  GuildStandard(
    ..store.no_banner,
    background_icon: GuildStandardPart(
      part_id: 4,
      color_1: 0,
      color_2: 0,
      color_3: 0,
    ),
  )
}

/// The standing of `of_guild_7` with `a_banner`.
fn of_guild_7_with_a_banner() -> Delivery {
  Standing(
    guilds: [
      Counted(
        guild: store.GuildStanding(
          ..guilds.standing(1, guild: 7, rank: 0, members: 2),
          banner: a_banner(),
        ),
        online_count: 1,
      ),
    ],
    enter_number: 1,
  )
}

pub fn guild_character_changed_banner_is_told_and_drawn_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // A standing that brings a changed banner, as a settle after a lost answer does.
  let #(state, effects) = given(a_member(), of_guild_7_with_a_banner())
  assert ids(effects) == [guild_standard_changed.message_id]
  assert list.contains(effects, Shows)
    && guild.banner(state) == Some(a_banner())

  // The same while the view does not hold: 0x493 carries the banner.
  let unsettled = given(a_member(), Unsettled).0
  let #(_, effects) = given(unsettled, of_guild_7_with_a_banner())
  let assert [joined] =
    bot_frames.decoded(
      guilds.frames(effects),
      guild_joined.message_id,
      guild_joined.decode,
    )
  assert joined.guild.standard == a_banner()
  assert ids(effects) == [guild_removed.message_id, guild_joined.message_id]
    && list.contains(effects, Shows)

  // A change told while the view does not hold: the unit draws it at once, and the window is
  // told by the standing that follows, which draws nothing again.
  let changed = BannerChanged(guild: GuildId(7), banner: a_banner())
  let #(drawn, effects) = given(unsettled, changed)
  assert effects == [Shows]
  let #(_, effects) = given(drawn, of_guild_7_with_a_banner())
  assert ids(effects) == [guild_removed.message_id, guild_joined.message_id]
    && !list.contains(effects, Shows)

  // The same banner bought again is told, and the unit draws nothing.
  let #(_, effects) = given(state, changed)
  assert ids(effects) == [guild_standard_changed.message_id]
    && !list.contains(effects, Shows)
}

/// The step on the client's 0x04A6 of `a_banner` with the creature `gap` from the player.
fn banner_asked(
  state state: State,
  rules rules: Rules,
  gap gap: Float,
) -> List(Out) {
  let picture = trainers.picture(creature_id: registrar, gap:, alive: True)
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.AfterUnit(
        client_request.GuildStandard(
          asked: guild_standard_asked.GuildStandardChange(
            message: GuildStandardChange(
              realm_id: rules.realm_id,
              guild_id: 7,
              standard: a_banner(),
            ),
          ),
        ),
      ),
      facts: facts_support.at(picture:, now_ms: 0),
    ),
  ).1
}

/// The changes of a guild the outs ask the guilds service for.
fn changes_asked(outs: List(Out)) -> List(store.GuildChange) {
  list.filter_map(told_by(outs), fn(command) {
    case command {
      guilds_rule.Change(change:, ..) -> Ok(change)
      _ -> Error(Nil)
    }
  })
}

/// The client opens the designer window from the registrar's alone and closes it with that one,
/// and waits for VendorOutOfRange among its results (`lua.GuildDesigner.OnCommitBtn`).
pub fn guild_character_banner_is_changed_only_at_the_registrar_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(away, rules) = a_bank_member()
  let there = at_the_registrar(state: away, rules:)
  let outs = banner_asked(state: there, rules:, gap: 1.0)
  assert changes_asked(outs)
    == [store.SetBanner(guild: GuildId(7), banner: a_banner(), cost: 100)]
    as "at the registrar the service is asked"

  let out_of_range = fn(state, gap, row) {
    let outs = banner_asked(state:, rules:, gap:)
    assert changes_asked(outs) == [] as row
    assert guilds.results(written(outs)) == [guild_result.VendorOutOfRange]
      as row
  }
  out_of_range(away, 1.0, "no window")
  out_of_range(there, 50.0, "walked away")
}

/// The choices of the holomark's marks the outs copy to the unit with its guild.
fn copied_choices(outs: List(Out)) -> List(Option(store.HolomarkChoice)) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: GuildChanged(holomark:, ..), ..)) ->
        Ok(option.map(holomark, fn(holomark) { holomark.choice }))
      _ -> Error(Nil)
    }
  })
}

pub fn guild_character_saved_mark_choice_is_copied_to_the_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(member, rules) = a_bank_member()
  let back_hidden = own_status_support.holomark(flags: #(0, 0, 1, 0))
  let #(asking, outs) =
    own_status_support.asked(state: member, rules:, asked: back_hidden)
  assert copied_choices(outs) == [] as "the save is not answered yet"
  let #(_, outs) =
    own_status_support.answered(
      state: asking,
      rules:,
      answer: store.OwnStatusSaved,
    )
  assert copied_choices(outs)
    == [
      Some(store.HolomarkChoice(..store.no_holomark_choice, back_hidden: True)),
    ]
  let #(_, outs) =
    own_status_support.answered(
      state: asking,
      rules:,
      answer: store.OwnStatusNotHeld,
    )
  assert copied_choices(outs) == [] as "not saved, so nothing is drawn anew"
}

pub fn guild_character_service_end_unsettles_and_watches_again_test() -> Nil {
  use <- owned_test.run(10_000)
  // Crashed: the view does not hold, and the service is watched and told again.
  let asked = roster_asked(a_member()).0
  let #(again, effects) = ended(asked, step.Crashed)
  let assert [Watch(..), TellGuilds(..)] = shell(effects)
  assert guilds.told(effects)
    == [Enter(level: 12, path: 1, arrived: False, enter_number: 2)]
    as "a watch opened again is no arrival"
  assert guilds.results(guilds.frames(roster_asked(again).1))
    == [guild_result.UnableToProcess]
  // The roster request that was out is free again.
  let settled = given(again, of_guild_7()).0
  assert guilds.told(roster_asked(settled).1)
    == [Roster(GuildId(7), sent_ms: 0)]

  // Stopped: the server is stopping.
  assert ended(a_member(), step.Stopped).1 == []

  // Not running: retried by the timer.
  let #(down, effects) = ended(again, step.Crashed)
  assert shell(effects) == [StartsRetry(after_ms: retry_ms)]
  assert guilds.frames(effects) == [] as "the list went already"
  let #(_, effects) = guild.retry_due(state: down, player: player())
  let assert [Watch(..), TellGuilds(..)] = shell(effects)

  // A camp while it is down cancels the timer and tells nothing.
  let #(_, effects) = left(down)
  assert shell(effects) == [CancelsRetry, LeaveChannel(GuildId(7))]
  // A camp while it is up tells the service the character is gone from the world.
  let #(_, effects) = left(a_member())
  assert guilds.told(effects) == [Absent]
  let assert [TellGuilds(..), Unwatch(..), LeaveChannel(..)] = shell(effects)

  assert guild.watch_ended(
      state: a_member(),
      player: player(),
      watch: step.WatchId(1),
      end: step.Crashed,
    )
    == Error(Nil)
    as "another watch is not the feature's"
}

/// A change of the member 2 of the guild `guild`.
fn a_change_of(guild: Int) -> Delivery {
  MemberChanged(
    guild: GuildId(guild),
    member: Member(row: guilds.member(2, rank: 9), last_online_days: 0.0),
    member_count: 2,
    online_count: 2,
  )
}

pub fn guild_character_drops_a_delivery_that_is_stale_or_for_another_test() -> Nil {
  use <- owned_test.run(10_000)
  // No watch.
  assert given(guild.new(), of_guild_7()) == #(guild.new(), [])
  // Another character: the one that was played before.
  let state = entered()
  assert guild.delivered(
      state:,
      player: player(),
      addressed: Addressed(to: guilds.character(2), delivery: of_guild_7()),
      now_unix_ms:,
    )
    == #(state, [])
  // A member's change while the view is unsettled, or about another guild.
  let unsettled = given(a_member(), Unsettled).0
  assert given(unsettled, a_change_of(7)).1 == []
  assert given(a_member(), a_change_of(8)).1 == []
  assert ids(given(a_member(), a_change_of(7)).1)
    == [guild_member_change.message_id]
}

pub fn guild_character_level_up_enters_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let changed = fn(state, level, path) {
    guild.changed(state:, player: Player(..player_at(level:), path:))
  }
  let #(state, effects) = changed(a_member(), 13, 1)
  assert guilds.told(effects)
    == [Enter(level: 13, path: 1, arrived: False, enter_number: 2)]
  assert changed(state, 13, 1).1 == []
  let #(state, effects) = changed(state, 13, 2)
  assert guilds.told(effects)
    == [Enter(level: 13, path: 2, arrived: False, enter_number: 3)]
    as "the roster shows the path too"
  assert changed(state, 13, 2).1 == []
  assert changed(guild.new(), 13, 2).1 == []
    as "outside the world nothing is told"
}

pub fn guild_character_drops_a_standing_asked_before_the_founding_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client holds its empty list, and Enter 1 is out when the founding is answered, which
  // sends Enter 2.
  let #(listed, _) = delivered(entered(), Standing(guilds: [], enter_number: 1))
  let #(state, effects) =
    guild.founded(
      state: listed,
      player: player(),
      guild: guilds.standing(1, guild: 7, rank: 0, members: 1),
      now_unix_ms:,
    )
  assert guilds.told(effects)
    == [Enter(level: 12, path: 1, arrived: False, enter_number: 2)]
  let none = fn(enter_number) { Standing(guilds: [], enter_number:) }
  let #(after, effects) = delivered(state, none(1))
  assert effects == [] && after.guilds == state.guilds
    as "a standing read before the founding does not take the guild away"
  assert ids(delivered(after, none(2)).1) == [guild_removed.message_id]
    as "the standing of the last Enter is taken"
}

pub fn guild_character_notice_during_a_map_change_is_kept_test() -> Nil {
  use <- owned_test.run(10_000)
  // The connection takes no delivery while it waits for the map, so the change comes after
  // the new world entry: the view it is read against is the one kept.
  let #(state, effects) = map_changed(a_member())
  assert effects == []
  assert ids(given(state, a_change_of(7)).1) == [guild_member_change.message_id]
  let refusal =
    Done(
      ends: guilds_rule.RosterRequest,
      guild: GuildId(7),
      name: "",
      result: Some(guild_result.UnableToProcess),
      rank_index: 0,
    )
  assert ids(given(state, refusal).1) == [guild_result_notice.message_id]
}

pub fn guild_character_refused_change_names_its_rank_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client words a refused delete of a required rank with the rank of the notice's slot
  // (`GuildAlerts.lua` 281).
  let refusal =
    Done(
      ends: guilds_rule.ChangeRequest,
      guild: GuildId(7),
      name: "Guild7",
      result: Some(guild_result.CannotDeleteDefaultRanks),
      rank_index: 1,
    )
  let assert [notice] =
    bot_frames.decoded(
      guilds.frames(given(a_member(), refusal).1),
      guild_result_notice.message_id,
      guild_result_notice.decode,
    )
    as "one 0x4c9"
  assert #(notice.result, notice.rank_index)
    == #(guild_result.CannotDeleteDefaultRanks, 1)
}

/// An Exile of `level` holding `credits`, with the unit of its character and the registrar a
/// yard from it.
fn a_founder(level level: Int, credits credits: Int) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: character_tables.shared(),
      faction: exile,
      level:,
      quests: [],
    )
  let state =
    State(
      ..player.character,
      currencies: currency.with_amount(
        currencies: player.character.currencies,
        currency_type_id: currency.credits_type,
        total: credits,
      ),
    )
  #(state, rules)
}

/// The character with the registrar's window held: it clicked the registrar beside it, and
/// the server answers the click with nothing (`0x1403a71f0`).
fn at_the_registrar(state state: State, rules rules: Rules) -> State {
  let picture = trainers.picture(creature_id: registrar, gap: 1.0, alive: True)
  let #(state, outs) =
    trainers.clicked(
      state:,
      rules:,
      unit_id: trainers.unit,
      kind: registrar_kind,
      picture:,
    )
  assert written(outs) == []
  state
}

fn a_request() -> GuildRegister {
  let none = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  GuildRegister(
    unit_id: trainers.unit,
    guild_type: 1,
    name: "The Dawn Guard",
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

/// The character takes the client's 0x0481 with the registrar `gap` from it.
fn registered(
  state state: State,
  rules rules: Rules,
  register register: GuildRegister,
  gap gap: Float,
) -> #(State, List(Out)) {
  let picture = trainers.picture(creature_id: registrar, gap:, alive: True)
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

/// Every frame the outs write, whichever way.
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

fn asks(outs: List(Out)) -> List(character_ask.Kind) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(kind:, ..) -> Ok(kind)
      _ -> Error(Nil)
    }
  })
}

/// Asserts that the request is answered with `result` and nothing is asked of the store.
fn refused_with(
  founder: #(State, Rules),
  register: GuildRegister,
  gap: Float,
  result: guild_result.GuildResult,
  row: String,
) -> Nil {
  let #(state, rules) = founder
  let #(_, outs) = registered(state:, rules:, register:, gap:)
  assert asks(outs) == [] as row
  assert guilds.results(written(outs)) == [result] as row
}

pub fn guild_character_create_refusals_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_founder(level: founding_level, credits: founding_cost)
  let there = #(at_the_registrar(state:, rules:), rules)
  let refused = fn(register, result, row) {
    refused_with(there, register, 1.0, result, row)
  }
  refused_with(
    #(state, rules),
    a_request(),
    1.0,
    guild_result.VendorOutOfRange,
    "no registrar's window",
  )
  refused_with(
    there,
    a_request(),
    50.0,
    guild_result.VendorOutOfRange,
    "out of reach",
  )
  let low = a_founder(level: founding_level - 1, credits: founding_cost)
  refused_with(
    #(at_the_registrar(state: low.0, rules: low.1), low.1),
    a_request(),
    1.0,
    guild_result.NotHighEnoughLevel,
    "a level below",
  )
  let poor = a_founder(level: founding_level, credits: founding_cost - 1)
  refused_with(
    #(at_the_registrar(state: poor.0, rules: poor.1), poor.1),
    a_request(),
    1.0,
    guild_result.NotEnoughCredits,
    "a credit short",
  )
  let member = State(..there.0, guild: a_member())
  refused_with(
    #(member, rules),
    a_request(),
    1.0,
    guild_result.AtMaxGuildCount,
    "in a guild already",
  )
  refused(
    GuildRegister(..a_request(), guild_type: 2),
    guild_result.UnableToProcess,
    "not a guild",
  )
  list.each(
    ["", "Ab", "Two  Spaces", " Lead", "Tail ", "Under_score"],
    fn(name) {
      refused(
        GuildRegister(..a_request(), name:),
        guild_result.InvalidGuildName,
        "the name '" <> name <> "'",
      )
    },
  )
  refused(
    GuildRegister(..a_request(), name: string.repeat("a", 26)),
    guild_result.InvalidGuildName,
    "26 letters",
  )
  refused(
    GuildRegister(..a_request(), master_rank_name: ""),
    guild_result.InvalidRankName,
    "no leader rank name",
  )
  refused(
    GuildRegister(..a_request(), council_rank_name: string.repeat("a", 17)),
    guild_result.InvalidRankName,
    "17 letters",
  )
  refused(
    GuildRegister(..a_request(), member_rank_name: "Recruit "),
    guild_result.InvalidRankName,
    "a space last",
  )
  refused(
    GuildRegister(..a_request(), member_rank_name: "captain"),
    guild_result.DuplicateRankName,
    "two ranks alike",
  )
}

pub fn guild_character_create_refuses_a_bad_standard_or_flag_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_founder(level: founding_level, credits: founding_cost)
  let there = #(at_the_registrar(state:, rules:), rules)
  let part = fn(part_id) {
    GuildStandardPart(part_id:, color_1: 0, color_2: 0, color_3: 0)
  }
  let standard = a_request().standard
  list.each(
    [
      GuildStandard(..standard, background_icon: part(16_000)),
      GuildStandard(..standard, foreground_icon: part(16_000)),
      GuildStandard(..standard, scan_lines: part(16_000)),
    ],
    fn(standard) {
      refused_with(
        there,
        GuildRegister(..a_request(), standard:),
        1.0,
        guild_result.InvalidStandard,
        "a part the table does not hold",
      )
    },
  )
  // A part of another place (GuildStandardPart types 3, 4 and 5 are the background, the
  // foreground and the scan lines), and a colour that is no DyeColorRamp row.
  list.each(
    [
      GuildStandard(..standard, background_icon: part(5)),
      GuildStandard(..standard, foreground_icon: part(6)),
      GuildStandard(..standard, scan_lines: part(4)),
      GuildStandard(
        ..standard,
        background_icon: GuildStandardPart(..part(4), color_1: 16_000),
      ),
    ],
    fn(standard) {
      refused_with(
        there,
        GuildRegister(..a_request(), standard:),
        1.0,
        guild_result.InvalidStandard,
        "a part of another place or an unknown colour",
      )
    },
  )
  refused_with(
    there,
    GuildRegister(..a_request(), alternate_cost: 1),
    1.0,
    guild_result.UnableToProcess,
    "a service token payment",
  )
  // Part 4 is a background icon: the choice passes and the founding keeps it.
  let chosen = GuildStandard(..standard, background_icon: part(4))
  let #(_, outs) =
    registered(
      state: there.0,
      rules:,
      register: GuildRegister(..a_request(), standard: chosen),
      gap: 1.0,
    )
  let assert [character_ask.FoundingGuild(founding:, ..)] = asks(outs)
  assert founding.banner == chosen
}

/// The character that asked the store for the guild of `a_request`, with the ask's outs.
fn founding() -> #(State, Rules, List(Out)) {
  let #(state, rules) =
    a_founder(level: founding_level, credits: founding_cost + 5)
  let #(state, outs) =
    registered(
      state: at_the_registrar(state:, rules:),
      rules:,
      register: a_request(),
      gap: 1.0,
    )
  #(state, rules, outs)
}

fn answered(
  state: State,
  rules: Rules,
  outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(outcome),
  )
}

pub fn guild_character_create_sends_data_result_currency_and_enters_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, outs) = founding()
  let assert [
    Ask(
      request: store.Guilds(store.FoundGuild(name:, held:, cost:, ranks:, ..)),
      ..,
    ),
  ] =
    list.filter(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    as "one ask of the store"
  assert name == "The Dawn Guard"
  assert held == founding_cost + 5 && cost == founding_cost
  assert list.map(ranks, fn(rank) { #(rank.rank_index, rank.name) })
    == [#(0, "Captain"), #(1, "Council"), #(9, "Recruit")]
  assert written(outs) == [] as "nothing is told before the store answers"

  // The character entered the world before it founded.
  let state = State(..state, guild: given(entered(), guilds.of_none).0)
  let #(state, outs) =
    answered(
      state,
      rules,
      Answered(store.ForGuilds(store.GuildFounded(guild_id: GuildId(7)))),
    )
  let #(state, applied) = driver.applied_each(state:, rules:, outs:)
  let frames = list.append(written(outs), written(applied))
  let assert [joined] =
    bot_frames.decoded(frames, guild_joined.message_id, guild_joined.decode)
    as "0x493"
  assert joined.guild.name == "The Dawn Guard"
  assert joined.guild.member_count == 1 && joined.member.rank_index == 0
  assert guilds.results(frames) == [guild_result.YouCreated]
  assert currency.credits(currencies: state.currencies) == 5
  let order = [
    guild_joined.message_id,
    guild_result_notice.message_id,
    0x0919,
  ]
  assert list.map(frames, fn(frame) { frame.message_id })
    |> list.filter(list.contains(order, _))
    == order
    as "the guild, then the result, then the new credits"
  let shell =
    list.filter_map(outs, fn(out) {
      case out {
        Guilded(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    })
  let assert [
    JoinChannel(GuildId(7)),
    TellGuilds(
      message: FromCharacter(command: Enter(arrived: False, ..), ..),
      ..,
    ),
  ] = shell
  assert guild.nameplate(state.guild) == Some(Nameplate(7, "The Dawn Guard"))
}

pub fn guild_character_create_with_no_certain_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _) = founding()
  list.each(
    [
      character_ask.EndedBeforeAnswer,
      Answered(store.Unavailable),
    ],
    fn(outcome) {
      let #(_, outs) = answered(state, rules, outcome)
      let assert [Ends(..)] = outs as "the credits may be spent"
    },
  )
  let #(_, outs) = answered(state, rules, StoppedWaiting)
  assert written(outs) == []

  // A bank ask with no certain answer ends the connection the same way.
  let #(state, rules) = a_member_at_the_banker()
  let #(state, _) = moved_money(state:, rules:, amount: -100, gap: 1.0)
  list.each(
    [
      character_ask.EndedBeforeAnswer,
      character_ask.NoAnswerInTime,
      banked(guilds_rule.Unknown),
    ],
    fn(outcome) {
      let #(_, outs) = answered(state, rules, outcome)
      let assert [Ends(..)] = outs as "the money may have moved"
    },
  )
  let #(_, outs) = answered(state, rules, StoppedWaiting)
  assert written(outs) == []

  // An item ask too.
  let #(state, rules) = at_the_bank([carried(10, tradable, 2)])
  let #(state, outs) =
    bag_moved(state:, rules:, move: deposit(10, slot: 2, tab: 0, to: 0))
  let assert [_] = item_asks(outs) as "the item is asked of the service"
  list.each(
    [
      character_ask.EndedBeforeAnswer,
      character_ask.NoAnswerInTime,
      banked(guilds_rule.Unknown),
    ],
    fn(outcome) {
      let #(_, outs) = answered(state, rules, outcome)
      let assert [Ends(..)] = outs as "the item may have moved"
    },
  )
}

// ---- the bank ----

/// Thayd's Guild Banker (Creature2 activationFlags 0x8000).
const banker = 52_533

/// The kind the client sends for a guild banker (`0x140479560`).
const banker_kind = 72

const purse = 100_005

/// A member of the guild 7, holding `purse`.
fn a_bank_member() -> #(State, Rules) {
  let #(state, rules) = a_founder(level: founding_level, credits: purse)
  #(State(..state, guild: a_member()), rules)
}

/// The member after it clicks the creature `creature_id` `gap` from it, which the server
/// answers with nothing: the client opens its window itself.
fn at_a_banker(
  creature_id creature_id: Int,
  gap gap: Float,
  alive alive: Bool,
) -> #(State, Rules) {
  let #(state, rules) = a_bank_member()
  let picture = trainers.picture(creature_id:, gap:, alive:)
  let state =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.unit,
      kind: banker_kind,
      picture:,
    )
  #(state, rules)
}

fn a_member_at_the_banker() -> #(State, Rules) {
  at_a_banker(creature_id: banker, gap: 1.0, alive: True)
}

/// The character takes the client's 0x04A8 of `amount` with the banker `gap` from it: a
/// negative amount goes in two's complement.
fn moved_money(
  state state: State,
  rules rules: Rules,
  amount amount: Int,
  gap gap: Float,
) -> #(State, List(Out)) {
  let picture = trainers.picture(creature_id: banker, gap:, alive: True)
  let written = case amount < 0 {
    True -> 0x1_0000_0000_0000_0000 + amount
    False -> amount
  }
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.AfterUnit(
        client_request.GuildBank(
          asked: guild_bank_asked.GuildBankMoneyRequest(
            message: GuildBankMoneyRequest(
              realm_id: realm,
              guild_id: 7,
              amount: written,
            ),
          ),
        ),
      ),
      facts: facts_support.at(picture:, now_ms: 0),
    ),
  )
}

fn bank_asks(outs: List(Out)) -> List(#(store.GuildId, Int, Int, Int)) {
  list.filter_map(outs, fn(out) {
    case out {
      AsksGuildBank(guild:, amount:, held:, cap:, ..) ->
        Ok(#(guild, amount, held, cap))
      _ -> Error(Nil)
    }
  })
}

fn banked(answer: guilds_rule.BankAnswer) -> character_ask.Outcome {
  character_ask.Banked(guilds_rule.BankAnswered(answer:))
}

pub fn guild_character_bank_window_opens_only_at_a_banker_in_reach_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_member_at_the_banker()
  let #(_, outs) = moved_money(state:, rules:, amount: -100, gap: 1.0)
  assert bank_asks(outs) == [#(GuildId(7), -100, purse, 0x7FFFFFFFFFFFFFFF)]
    as "the banker's window takes the move"
  assert written(outs) == [] as "nothing is told before the service answers"

  let out_of_range = fn(member: #(State, Rules), gap, row) {
    let #(state, rules) = member
    let #(_, outs) = moved_money(state:, rules:, amount: -100, gap:)
    assert bank_asks(outs) == [] as row
    assert guilds.results(written(outs)) == [guild_result.BankerOutOfRange]
      as row
  }
  out_of_range(a_bank_member(), 1.0, "no window")
  out_of_range(
    at_a_banker(creature_id: registrar, gap: 1.0, alive: True),
    1.0,
    "a creature without the flag",
  )
  out_of_range(
    at_a_banker(creature_id: banker, gap: 50.0, alive: True),
    1.0,
    "clicked out of reach",
  )
  out_of_range(
    at_a_banker(creature_id: banker, gap: 1.0, alive: False),
    1.0,
    "a dead banker",
  )
  out_of_range(a_member_at_the_banker(), 50.0, "walked away")
}

/// The character's rule given what the service sent it.
fn sent_by_guilds(
  state: State,
  rules: Rules,
  delivery: Delivery,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.GuildDelivered(addressed: Addressed(
      to: state.character_id,
      delivery:,
    )),
  )
}

pub fn guild_character_money_answer_sends_purse_use_and_no_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_member_at_the_banker()
  let answer_to = fn(amount, answer) {
    let #(asked, _) = moved_money(state:, rules:, amount:, gap: 1.0)
    let #(after, outs) = answered(asked, rules, banked(answer))
    #(after, currency.credits(currencies: after.currencies), written(outs))
  }
  let used = fn(frames) {
    bot_frames.decoded(
      frames,
      guild_own_bank_state.message_id,
      guild_own_bank_state.decode,
    )
    |> list.map(fn(message) {
      #(
        message.realm_id,
        message.guild_id,
        message.bank_state.money_withdrawn_today,
        message.bank_state.money_repair_today,
      )
    })
  }
  let sent = fn(frames: List(Frame), id) {
    list.any(frames, fn(frame) { frame.message_id == id })
  }
  list.each(
    [
      #("put in", -100, purse - 100, 0),
      #("taken out", 60, purse + 60, 60),
    ],
    fn(row) {
      let #(name, amount, after, taken) = row
      let #(moved, credits, frames) =
        answer_to(amount, guilds_rule.Moved(after))
      assert credits == after as name
      assert sent(frames, 0x0919) as name
      let #(_, outs) =
        sent_by_guilds(
          moved,
          rules,
          guilds_rule.BankUseChanged(
            guild: GuildId(7),
            bank_use: store.BankUse(..store.no_bank_use, money_taken: taken),
          ),
        )
      assert used(written(outs)) == [#(realm, 7, taken, 0)] as name
      assert guilds.results(list.append(frames, written(outs))) == [] as name
    },
  )
  let #(_, credits, frames) =
    answer_to(60, guilds_rule.Refused(guild_result.InsufficientMoneyInGuild))
  assert credits == purse
  assert guilds.results(frames) == [guild_result.InsufficientMoneyInGuild]
  assert !sent(frames, 0x0919) && used(frames) == []
}

/// The service answers a settle before it takes the move, and the connection, which waits for
/// the move's answer alone, reads that settle's standing after it.
pub fn guild_character_day_use_outlives_an_older_standing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_member_at_the_banker()
  let #(state, _) = moved_money(state:, rules:, amount: 60, gap: 1.0)
  let used = store.BankUse(..store.no_bank_use, money_taken: 60)
  let #(state, _) =
    answered(state, rules, banked(guilds_rule.Moved(purse + 60)))
  let older =
    Standing(
      guilds: [
        Counted(
          guild: guilds.standing(1, guild: 7, rank: 0, members: 3),
          online_count: 1,
        ),
      ],
      enter_number: state.guild.enter_number,
    )
  let state =
    list.fold(
      [
        older,
        guilds_rule.FundsChanged(guild: GuildId(7), money: 940),
        guilds_rule.BankUseChanged(guild: GuildId(7), bank_use: used),
      ],
      state,
      fn(state, delivery) { sent_by_guilds(state, rules, delivery).0 },
    )
  let assert [shown] = state.guild.guilds as "a member still"
  assert #(shown.member_count, shown.bank_money, shown.bank_use)
    == #(3, 940, used)
}

pub fn guild_character_mailed_bank_lists_the_mail_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_bank_member()
  let state = State(..state, mail: mail.Listed(own_realm: realm, mails: []))
  let #(_, outs) = sent_by_guilds(state, rules, guilds_rule.BankMailed)
  assert asks(outs) == [character_ask.ListingMail(listing: mail.MailCame)]
}

pub fn guild_character_leaving_unit_sends_no_guild_request_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_medic_at(level: 12)
  // The character stands at the level and path its guild feature last told the service, so the
  // one thing a step can send it is what the message asks.
  let told = player_at(level: 12)
  let state =
    State(
      ..player.character,
      loaded: store.Character(..player.character.loaded, path: told.path),
      guild: a_member(),
    )
  let request = an_operation(guild_operation.RequestRoster)
  let asked = fn(state) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.GuildAsked(request:, own_realm: realm),
    )
  }
  let sends = fn(outs: List(Out)) {
    list.any(outs, fn(out) {
      case out {
        Guilded(..) -> True
        _ -> False
      }
    })
  }
  assert sends(asked(state).1) as "a player that stays is heard"
  let leaving =
    State(
      ..state,
      leaving: Some(character.Leaving(
        unit: state.unit,
        then: character_ask.ToCharacterSelect,
        left: False,
        ended: False,
      )),
    )
  let #(after, outs) = asked(leaving)
  assert !sends(outs) && written(outs) == [] && after == leaving

  // The answer to a held invite needs no unit, and the client has closed its window.
  let none = Standing(guilds: [], enter_number: 1)
  let invitation =
    guild_tell.Invitation(
      from: ConnectionId(9),
      watch: 4,
      inviter: guilds.character(5),
      inviter_name: "Zed Qu",
      guild: GuildId(7),
      kind: guild_kind.guild,
      guild_name: "Guild7",
    )
  let #(invited, _) =
    guild.told(
      state: given(entered(), none).0,
      player: told,
      tell: guild_tell.Invite(invitation:, invitee: told.name),
      ignores: [],
    )
  let #(after, outs) =
    character_rule.step(
      state: State(..leaving, guild: invited),
      rules:,
      now: world_entry_support.now(),
      message: character_message.GuildInviteAnswered(accepted: False),
    )
  assert sends(outs) && after.guild.invites.held == None
    as "a player on its way to another map declines"
}

pub fn guild_character_unbuilt_operation_answers_unable_to_process_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      guild_operation.NominateOrVote,
      guild_operation.SetNameplate,
      guild_operation.SetRecruitment,
    ],
    fn(operation) {
      let #(_, effects) = operated(a_member(), operation)
      assert guilds.results(guilds.frames(effects))
        == [guild_result.UnableToProcess]
      assert shell(effects) == []
    },
  )
}

pub fn guild_character_create_answers_what_the_store_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _) = founding()
  list.each(
    [
      #(
        "a founder in a guild",
        store.FounderInGuild,
        guild_result.AtMaxGuildCount,
      ),
      #("a held name", store.GuildNameHeld, guild_result.GuildNameUnavailable),
      #(
        "rank names alike",
        store.RankNamesAlike,
        guild_result.DuplicateRankName,
      ),
      #(
        "a founder the store does not hold",
        store.FounderNotHeld,
        guild_result.UnableToProcess,
      ),
      #(
        "another constraint",
        store.GuildRefused(constraint: "guild_name_follows_rule_2"),
        guild_result.UnableToProcess,
      ),
    ],
    fn(row) {
      let #(why, answer, result) = row
      let #(after, outs) =
        answered(state, rules, Answered(store.ForGuilds(answer)))
      assert guilds.results(written(outs)) == [result] as why
      assert after.currencies == state.currencies && after.guild.guilds == []
        as why
    },
  )
}

/// The guild nameplates the outs copy to the unit.
fn copied_nameplates(outs: List(Out)) -> List(Option(Nameplate)) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: GuildChanged(nameplate:, ..), ..)) ->
        Ok(nameplate)
      _ -> Error(Nil)
    }
  })
}

pub fn guild_character_new_unit_is_told_the_nameplate_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = a_founder(level: founding_level, credits: 0)
  let #(_, outs) =
    character_rule.attached(state: State(..state, guild: a_member()))
  assert copied_nameplates(outs) == [Some(Nameplate(7, "Guild7"))]
    as "a map change makes a new unit, which shows no guild until it is told"
}

/// The commands the character's outs tell the guilds service, in order.
fn told_by(outs: List(Out)) -> List(Command) {
  guilds.told(
    list.filter_map(outs, fn(out) {
      case out {
        Guilded(effect:) -> Ok(Shell(effect:))
        _ -> Error(Nil)
      }
    }),
  )
}

pub fn guild_character_rule_tells_a_level_up_and_a_path_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(medic, rules) = driver.a_medic_at(level: 3)
  let held = medic.character
  // A player of path 3 that holds paths 0, 2 and 3 and has made no change, so it is free.
  let held =
    State(
      ..held,
      loaded: store.Character(..held.loaded, path: 3),
      unlocked_paths: 0b1101,
      path_changed_at: None,
    )
  let state = State(..held, guild: entered())
  let gain =
    Credited(
      progress: Progress(experience: 3000, level: 4, rest_experience: 0),
      effects: [LevelRose(level: 4)],
    )
  let #(state, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Credited(credited: gain),
    )
  assert told_by(outs)
    == [Enter(level: 4, path: 3, arrived: False, enter_number: 2)]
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
  assert told_by(asking) == [] as "the path is not stored yet"
  let #(_, saved) =
    path_unlock_support.answered_and_applied(
      state:,
      rules:,
      answer: store.ItemsSaved,
    )
  assert told_by(saved)
    == [Enter(level: 4, path: 0, arrived: False, enter_number: 3)]
}

pub fn guild_viewer_writes_the_guild_of_a_unit_it_shows_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(_, taken) =
    game_connection_support.feed(
      game_connection_support.viewer_showing_unit_9(),
      game_connection_support.news_sent_by_a_peer(
        unit_id: 9,
        news: unit_news.GuildChanged(
          guild_name: "The Dawn Guard",
          guild_type: 1,
          guild_ids: [7],
        ),
      ),
    )
  assert game_connection_support.heard(taken, game_connection_support.keyed())
    |> list.map(fn(frame) { frame.message_id })
    == [0x04AE, 0x04D4]
    as "a player already in view shows the guild founded beside it"
}

/// The guild 7 with a leader's, a council's and a member's ranks, and character 1 of it at
/// `rank`.
fn ranked_guild(rank rank: Int) -> store.GuildStanding {
  store.GuildStanding(..guilds.standing(1, guild: 7, rank:, members: 2), ranks: [
    store.GuildRank(
      rank_index: 0,
      name: "Leader",
      permissions: 0x28003ffc,
      bank: guild_change.no_bank,
    ),
    store.GuildRank(
      rank_index: 1,
      name: "Council",
      permissions: 0x1bc0,
      bank: guild_change.no_bank,
    ),
    store.GuildRank(
      rank_index: 9,
      name: "Member",
      permissions: 0x800,
      bank: guild_change.no_bank,
    ),
  ])
}

/// What the client may say on the guild's two channels.
fn may_say(
  state: Feature,
) -> #(
  Result(Nil, chat_channel_result.ChatChannelResult),
  Result(Nil, chat_channel_result.ChatChannelResult),
) {
  #(
    guild.may_say(state, channel_type: chat_channel.Guild, channel_id: 7),
    guild.may_say(state, channel_type: chat_channel.GuildOfficer, channel_id: 7),
  )
}

pub fn guild_character_own_rank_moves_its_rights_test() -> Nil {
  use <- owned_test.run(5000)
  let council =
    given(
      entered(),
      Standing(
        guilds: [Counted(guild: ranked_guild(rank: 1), online_count: 1)],
        enter_number: 1,
      ),
    ).0
  assert may_say(council) == #(Ok(Nil), Ok(Nil))
  let refused = Error(chat_channel_result.NoPermissions)
  let no_officer = Error(chat_channel_result.NotGuildOfficer)

  // The character's own record moves its rank; no rank's rights changed.
  let #(demoted, effects) =
    given(
      council,
      MemberChanged(
        guild: GuildId(7),
        member: Member(row: guilds.member(1, rank: 9), last_online_days: 0.0),
        member_count: 2,
        online_count: 1,
      ),
    )
  assert ids(effects) == [guild_member_change.message_id]
  assert may_say(demoted) == #(Ok(Nil), no_officer)
  assert !guild.hears(
    demoted,
    channel_type: chat_channel.GuildOfficer,
    channel_id: 7,
  )
  // The invite right follows the rank too.
  assert guilds.results(guilds.frames(
      operated(demoted, guild_operation.Invite).1,
    ))
    == [guild_result.RankLacksSufficientPermissions]

  // Another member's record leaves the rank as it is.
  let #(same, _) =
    given(
      demoted,
      MemberChanged(
        guild: GuildId(7),
        member: Member(row: guilds.member(2, rank: 0), last_online_days: 0.0),
        member_count: 2,
        online_count: 2,
      ),
    )
  assert may_say(same) == #(Ok(Nil), no_officer)

  // 0x4C5 changes a rank's rights: officer chat, and no more guild chat.
  let ranks = [
    store.GuildRank(
      rank_index: 0,
      name: "Leader",
      permissions: 0x28003ffc,
      bank: guild_change.no_bank,
    ),
    store.GuildRank(
      rank_index: 9,
      name: "Member",
      permissions: 0x1000,
      bank: guild_change.no_bank,
    ),
  ]
  let #(modified, effects) =
    given(same, RanksChanged(guild: GuildId(7), ranks:))
  assert may_say(modified) == #(refused, Ok(Nil))
  assert guild.hears(
    modified,
    channel_type: chat_channel.GuildOfficer,
    channel_id: 7,
  )
  let assert [sent] =
    bot_frames.decoded(
      guilds.frames(effects),
      guild_ranks.message_id,
      guild_ranks.decode,
    )
    as "one 0x4C5"
  assert #(sent.realm_id, sent.guild_id) == #(realm, 7)
  assert [sent.rank_1.permissions, sent.rank_2.permissions] == [0x28003ffc, 1]
    && [sent.rank_10.name, sent.rank_1.name] == ["Member", "Leader"]

  // The texts go as their own messages, and a settle that reads the same shows nothing again.
  let #(written, motd) =
    given(modified, MessageChanged(guild: GuildId(7), text: "Raid at 8"))
  let #(written, info) =
    given(written, InfoChanged(guild: GuildId(7), text: "Be kind."))
  assert ids(list.append(motd, info))
    == [guild_message_of_the_day.message_id, guild_info_message.message_id]
  let #(_, effects) =
    given(
      written,
      Standing(
        guilds: [
          Counted(
            guild: store.GuildStanding(
              ..ranked_guild(rank: 9),
              ranks:,
              message_of_the_day: "Raid at 8",
              info_message: "Be kind.",
            ),
            online_count: 1,
          ),
        ],
        enter_number: 1,
      ),
    )
  assert ids(effects) == []
}

pub fn character_kill_at_the_highest_level_still_tells_its_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(medic, rules) = driver.a_medic_at(level: 50)
  let own = store.character_id_number(medic.character.loaded.character_id)
  let state =
    State(
      ..medic.character,
      guild: a_member(),
      group: feature_support.in_group(
        state: medic.character.group,
        number: 1,
        leader: Identity(realm_id: realm, character_id: own),
        others: [Identity(realm_id: realm, character_id: own + 1)],
      ),
    )
  // The weight of creature 1939's difficulty row is 0.2: 75,000 of level 50, a quarter of it
  // for a kill, a fifth of that.
  let credit =
    Credit(
      unit_id: driver.killed_unit_id,
      creature_id: Creature2Id(1939),
      faction_id: Faction2Id(219),
      level: 50,
      place: place_support.live_character_place(),
      corpse_for_ms: driver.corpse_for_ms,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Event(
        from: medic.unit.address,
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      ),
    )
  assert guilds.results(written(outs)) == []
  assert list.all(written(outs), fn(frame) {
    frame.message_id != experience_gained.message_id
  })
    as "the highest level gains nothing"
  // The character is told to the service again too, its level not being the one of the view.
  let kills =
    list.filter(told_by(outs), fn(command) {
      case command {
        Earned(..) -> True
        _ -> False
      }
    })
  assert kills
    == [
      Earned(
        experience: 3750,
        group: [store.character_id(own), store.character_id(own + 1)],
        guild: GuildId(7),
      ),
    ]
}

pub fn guild_character_sends_the_influence_first_and_the_perk_last_at_a_purchase_test() -> Nil {
  use <- owned_test.run(10_000)
  let guild = GuildId(7)
  let #(state, first) =
    given(
      a_member(),
      InfluenceChanged(guild:, influence: 200_000, bonus_used: 0),
    )
  let #(state, second) = given(state, TabBought(guild:, tab: 0))
  let #(_, third) =
    given(
      state,
      Notice(
        guild:,
        result: guild_result.BankTabBought,
        name: "Abe",
        rank_index: 0,
      ),
    )
  let sent = guilds.frames(list.flatten([first, second, third]))
  assert list.map(sent, fn(frame) { frame.message_id })
    == [
      guild_funds.message_id,
      guild_bank_tab_count.message_id,
      guild_perk_unlocked.message_id,
      guild_result_notice.message_id,
    ]
  let assert [funds] =
    bot_frames.decoded(sent, guild_funds.message_id, guild_funds.decode)
  assert #(funds.influence, funds.bonus_influence_remaining)
    == #(200_000, 200_000)
  let assert [count] =
    bot_frames.decoded(
      sent,
      guild_bank_tab_count.message_id,
      guild_bank_tab_count.decode,
    )
  assert #(count.guild_id, count.count) == #(7, 1)
  let assert [perk] =
    bot_frames.decoded(
      sent,
      guild_perk_unlocked.message_id,
      guild_perk_unlocked.decode,
    )
  assert #(perk.guild_id, perk.perk_id) == #(7, 36)
  let assert [notice] =
    bot_frames.decoded(
      sent,
      guild_result_notice.message_id,
      guild_result_notice.decode,
    )
  assert #(notice.result, notice.name) == #(guild_result.BankTabBought, "Abe")
}

/// The feature of a member of the guild 7 that holds `influence`, `bonus_used` of the day's
/// pool, `money` in the bank and these bought tabs, and what it was sent for it.
fn holding(
  influence influence: Int,
  bonus_used bonus_used: Int,
  money money: Int,
  tabs tabs: List(String),
) -> #(Feature, List(Effect)) {
  let standing =
    store.GuildStanding(
      ..guilds.standing(1, guild: 7, rank: 0, members: 2),
      influence:,
      bonus_used:,
      bank_money: money,
      bank_tabs: tabs,
    )
  given(
    entered(),
    Standing(
      guilds: [Counted(guild: standing, online_count: 1)],
      enter_number: 1,
    ),
  )
}

pub fn guild_character_login_shows_influence_tabs_names_and_perks_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, effects) =
    holding(influence: 600_000, bonus_used: 50_000, money: 0, tabs: [
      "Herbs",
      "Ore",
    ])
  let assert [message] =
    bot_frames.decoded(
      guilds.frames(effects),
      guild_list.message_id,
      guild_list.decode,
    )
    as "one 0x497"
  let assert [shown] = message.guilds as "the guild"
  assert #(shown.influence, shown.bonus_influence_remaining)
    == #(600_000, 150_000)
  assert #(
      shown.bank_tab_count,
      shown.bank_tab_name_1,
      shown.bank_tab_name_2,
      shown.bank_tab_name_3,
    )
    == #(2, "Herbs", "Ore", "")
  // Perk n is bit n of the first word: BankTab1 is perk 36 and BankTab2 perk 3.
  let bits = int.bitwise_shift_left(1, 36) + int.bitwise_shift_left(1, 3)
  assert shown.unlocked_perks == <<bits:size(64)-little, 0:size(64)>>
}

/// The influence, bonus left and money of the one 0x48d among the effects.
fn funds_shown(effects: List(Effect)) -> #(Int, Int, Int) {
  let assert [funds] =
    bot_frames.decoded(
      guilds.frames(effects),
      guild_funds.message_id,
      guild_funds.decode,
    )
    as "one 0x48d"
  #(funds.influence, funds.bonus_influence_remaining, funds.money)
}

pub fn guild_character_a_money_move_keeps_the_influence_shown_test() -> Nil {
  use <- owned_test.run(10_000)
  let guild = GuildId(7)
  let #(state, _) =
    holding(influence: 600_000, bonus_used: 50_000, money: 900, tabs: [])
  let #(state, moved) = given(state, FundsChanged(guild:, money: 5000))
  assert funds_shown(moved) == #(600_000, 150_000, 5000)
  let #(_, earned) =
    given(
      state,
      InfluenceChanged(guild:, influence: 700_000, bonus_used: 100_000),
    )
  assert funds_shown(earned) == #(700_000, 100_000, 5000)
}

pub fn guild_character_a_standing_with_other_funds_alone_sends_the_funds_test() -> Nil {
  use <- owned_test.run(10_000)
  let standing = fn(influence, bonus_used, money) {
    Standing(
      guilds: [
        Counted(
          guild: store.GuildStanding(
            ..guilds.standing(1, guild: 7, rank: 0, members: 2),
            influence:,
            bonus_used:,
            bank_money: money,
          ),
          online_count: 1,
        ),
      ],
      enter_number: 1,
    )
  }
  let #(state, _) = given(entered(), standing(600_000, 50_000, 900))
  let rows = [
    // A level gained after midnight (UTC), when nothing of the pool is used.
    #("the bonus", standing(600_000, 0, 900), #(600_000, 200_000, 900)),
    #("the influence", standing(700_000, 50_000, 900), #(700_000, 150_000, 900)),
    #("the money", standing(600_000, 50_000, 500), #(600_000, 150_000, 500)),
  ]
  list.each(rows, fn(row) {
    let #(what, standing, funds) = row
    let #(_, effects) = given(state, standing)
    assert ids(effects) == [guild_funds.message_id] as what
    assert funds_shown(effects) == funds as what
  })
}

/// What the member has taken from the bank today is a count the service zeroes after midnight
/// (UTC), so the next standing differs in it alone. The client has 0x4a1 for it, and takes a
/// 0x493 as a guild joined.
pub fn guild_character_a_standing_with_another_day_use_sends_the_use_test() -> Nil {
  use <- owned_test.run(10_000)
  let used = store.BankUse(..store.no_bank_use, money_taken: 60)
  let standing = fn(influence, bank_use) {
    Standing(
      guilds: [
        Counted(
          guild: store.GuildStanding(
            ..guilds.standing(1, guild: 7, rank: 0, members: 2),
            influence:,
            bank_use:,
          ),
          online_count: 1,
        ),
      ],
      enter_number: 1,
    )
  }
  let #(state, _) = given(entered(), standing(600_000, used))
  let rows = [
    #("the day's use", standing(600_000, store.no_bank_use), [
      guild_own_bank_state.message_id,
    ]),
    #("the influence and the use", standing(700_000, store.no_bank_use), [
      guild_funds.message_id,
      guild_own_bank_state.message_id,
    ]),
  ]
  list.each(rows, fn(row) {
    let #(what, standing, sends) = row
    let #(_, effects) = given(state, standing)
    assert ids(effects) == sends as what
    let assert [own] =
      bot_frames.decoded(
        guilds.frames(effects),
        guild_own_bank_state.message_id,
        guild_own_bank_state.decode,
      )
      as what
    assert #(own.guild_id, own.bank_state.money_withdrawn_today) == #(7, 0)
      as what
  })
}

pub fn guild_character_refuses_an_unknown_perk_and_an_operation_in_the_wrong_message_test() -> Nil {
  use <- owned_test.run(10_000)
  let buys = fn(perk) {
    guild.operated(
      state: a_member(),
      player: player(),
      request: GuildOperationRequest(
        ..an_operation(guild_operation.UnlockPerk),
        data: perk,
      ),
      realm_id: realm,
      now_ms: 0,
    ).1
  }
  let asks_a_tab = fn(operation, data) {
    guild.tab_asked(
      state: a_member(),
      player: player(),
      request: GuildBankTabRequest(
        realm_id: realm,
        guild_id: 7,
        rank: 0,
        data:,
        name: "Herbs",
        operation:,
      ),
      realm_id: realm,
      now_ms: 0,
    ).1
  }
  list.each(
    [
      #("no such perk", buys(9999), guild_result.PerkDoesNotExist),
      #(
        "a purchase in 0x4b3",
        asks_a_tab(guild_operation.UnlockPerk, 36),
        guild_result.UnableToProcess,
      ),
      #(
        "a tab's name in 0x4b1",
        operated(a_member(), guild_operation.RenameBankTab).1,
        guild_result.UnableToProcess,
      ),
    ],
    fn(one) {
      let #(name, effects, result) = one
      assert guilds.results(guilds.frames(effects)) == [result] as name
      assert guilds.told(effects) == [] as name
    },
  )
}

// ---- the bank's items ----

/// Item2 1139, which may be traded, and 49969, which is bound to the account.
const tradable = 1139

const account_bound = 49_969

/// Every right and no limit on each tab, and the same with tab 0 unseen (`0x140699e60`).
const all_tabs = 0x1F7DF7DF

const first_tab_unseen = 0x1F7DF7D7

const second_tab_unseen = 0x1F7DF5DF

/// The standing of the guild 7 with two tabs, its leader's rank holding the word `rights`.
fn with_tabs(rights: Int) -> store.GuildStanding {
  let standing = guilds.standing(1, guild: 7, rank: 0, members: 2)
  store.GuildStanding(..standing, bank_tabs: ["", ""], ranks: [
    tab_rank(0, rights),
  ])
}

/// The rank in the slot `index` with the tabs' word `rights`.
fn tab_rank(index: Int, rights: Int) -> store.GuildRank {
  store.GuildRank(
    rank_index: index,
    name: "Rank",
    permissions: 0,
    bank: store.RankBank(tab_rights: rights, money_limit: 0, repair_limit: 0),
  )
}

fn standing_of_tabs(state: State, rights: Int) -> Delivery {
  standing_now(state, with_tabs(rights))
}

/// The standing `guild` as the service answers the character's last Enter.
fn standing_now(state: State, guild: store.GuildStanding) -> Delivery {
  Standing(
    guilds: [Counted(guild: guild, online_count: 1)],
    enter_number: state.guild.enter_number,
  )
}

/// A member of the guild with two tabs at the banker's window, holding `items`.
fn at_the_bank(items: List(HeldItem)) -> #(State, Rules) {
  let #(state, rules) = a_member_at_the_banker()
  let #(state, _) =
    sent_by_guilds(state, rules, standing_of_tabs(state, all_tabs))
  #(State(..state, items:), rules)
}

fn carried(guid: Int, item2: Int, slot: Int) -> HeldItem {
  worn_item_support.held(
    item2_id: item2,
    item_guid: guid,
    location: 1,
    bag_index: slot,
  )
}

fn kept_in(guid: Int, tab: Int, slot: Int) -> HeldItem {
  HeldItem(..carried(guid, tradable, slot), location: store.bank_location(tab))
}

fn bag_moved(
  state state: State,
  rules rules: Rules,
  move move: GuildBankBagMove,
) -> #(State, List(Out)) {
  item_intent(state, rules, guild_bank_asked.GuildBankBagMove(message: move))
}

fn item_intent(
  state: State,
  rules: Rules,
  asked: guild_bank_asked.GuildBankAsked,
) -> #(State, List(Out)) {
  let picture = trainers.picture(creature_id: banker, gap: 1.0, alive: True)
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.AfterUnit(client_request.GuildBank(asked:)),
      facts: facts_support.at(picture:, now_ms: 0),
    ),
  )
}

/// The client's move of the whole stack `guid` from the bag slot into a tab's slot.
fn deposit(
  guid: Int,
  slot slot: Int,
  tab tab: Int,
  to to: Int,
) -> GuildBankBagMove {
  GuildBankBagMove(
    realm_id: realm,
    guild_id: 7,
    bank_item_guid: 0,
    bag_item_guid: guid,
    item_id: 0,
    destination: ItemPlace(location: store.bank_location(tab), bag_index: to),
    source: ItemPlace(location: 1, bag_index: slot),
    any_free_slot: 0,
    count: 0,
  )
}

/// The client's move of the bank item in tab 0's slot 0 to a bag slot, or to any free one.
fn withdrawal(
  guid: Int,
  slot slot: Int,
  any_free any_free: Int,
) -> GuildBankBagMove {
  GuildBankBagMove(
    realm_id: realm,
    guild_id: 7,
    bank_item_guid: guid,
    bag_item_guid: 0,
    item_id: tradable,
    destination: ItemPlace(location: 1, bag_index: slot),
    source: ItemPlace(location: 100, bag_index: 0),
    any_free_slot: any_free,
    count: 0,
  )
}

fn item_asks(
  outs: List(Out),
) -> List(#(store.BankItemMove, store.BankItemLimits)) {
  list.filter_map(outs, fn(out) {
    case out {
      AsksGuildItem(move:, limits:, ..) -> Ok(#(move, limits))
      _ -> Error(Nil)
    }
  })
}

/// The ids of the messages about tabs and their items, and about the guild itself, among what
/// was written, in order.
fn bank_messages(outs: List(Out)) -> List(Int) {
  list.filter_map(written(outs), fn(frame) {
    let ids = [
      guild_bank_tab.message_id,
      guild_bank_item_added.message_id,
      guild_bank_item_removed.message_id,
      guild_bank_item_count.message_id,
      guild_removed.message_id,
      guild_joined.message_id,
    ]
    case list.contains(ids, frame.message_id) {
      True -> Ok(frame.message_id)
      False -> Error(Nil)
    }
  })
}

fn news(news: List(store.BankNews)) -> Delivery {
  guilds_rule.BankItemsChanged(guild: GuildId(7), news:)
}

/// The content of tab `tab` as the service reads it.
fn content(tab: Int, items: List(HeldItem)) -> Delivery {
  guilds_rule.TabRead(guild: GuildId(7), tab:, read: Ok(items))
}

pub fn guild_character_writes_changes_only_for_loaded_tabs_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = at_the_bank([])
  let item = kept_in(500, 0, 0)
  let told = fn(state, delivery) {
    let #(state, outs) = sent_by_guilds(state, rules, delivery)
    #(state, bank_messages(outs), written(outs))
  }
  let #(state, ids, _) = told(state, news([store.BankAdded(item)]))
  assert ids == [] as "no tab is loaded"
  let #(state, ids, frames) = told(state, content(0, [item]))
  assert ids == [guild_bank_tab.message_id]
  let assert [read] =
    bot_frames.decoded(frames, guild_bank_tab.message_id, guild_bank_tab.decode)
  assert #(read.realm_id, read.guild_id, read.location) == #(realm, 7, 100)
  assert list.map(read.items, fn(item) {
      #(item.item_guid, item.item_id, item.location, item.bag_index)
    })
    == [#(500, tradable, 100, 0)]

  let moved = HeldItem(..item, bag_index: 3)
  let #(state, ids, frames) =
    told(state, news([store.BankRemoved(0, 500), store.BankAdded(moved)]))
  assert ids
    == [guild_bank_item_removed.message_id, guild_bank_item_added.message_id]
    as "a changed slot is removed and then added"
  let assert [added] =
    bot_frames.decoded(
      frames,
      guild_bank_item_added.message_id,
      guild_bank_item_added.decode,
    )
  assert #(added.item.item_guid, added.item.location, added.item.bag_index)
    == #(500, 100, 3)
  let #(state, ids, _) = told(state, news([store.BankCounted(0, 500, 1)]))
  assert ids == [guild_bank_item_count.message_id]
  let #(state, ids, _) =
    told(state, news([store.BankAdded(kept_in(501, 1, 0))]))
  assert ids == [] as "tab 1 is not loaded"

  // The client never asks again for a tab it holds, so one the rank may no longer see is
  // dropped by the client too: the standing that answers the next Enter sends 0x495, 0x493.
  let #(state, _, _) = told(state, standing_of_tabs(state, first_tab_unseen))
  let #(state, ids, _) = told(state, news([store.BankRemoved(0, 500)]))
  assert ids == []
  let #(_, ids, _) = told(state, standing_of_tabs(state, all_tabs))
  assert ids == [guild_removed.message_id, guild_joined.message_id]
}

pub fn guild_character_a_tab_that_leaves_sight_is_loaded_anew_test() -> Nil {
  use <- owned_test.run(60_000)
  let item = kept_in(500, 0, 0)
  // The leader's rank is the character's own; rank 9 does not see tab 0.
  let ranks = fn(own) { [tab_rank(0, own), tab_rank(9, first_tab_unseen)] }
  let guild = fn(own, rank) {
    let standing = with_tabs(own)
    store.GuildStanding(
      ..standing,
      member: guilds.member(1, rank:),
      ranks: ranks(own),
    )
  }
  let #(played, _) = at_the_bank([])
  let own_record = fn(rank) {
    let row =
      store.GuildMemberRow(
        ..guilds.member(1, rank:),
        character_id: played.character_id,
      )
    MemberChanged(
      guild: GuildId(7),
      member: Member(row:, last_online_days: 0.0),
      member_count: 2,
      online_count: 1,
    )
  }
  let changed = fn(rights) {
    guilds_rule.RanksChanged(guild: GuildId(7), ranks: ranks(rights))
  }
  list.each(
    [
      #(
        "the rank's rights change",
        changed(first_tab_unseen),
        guild(first_tab_unseen, 0),
        changed(all_tabs),
      ),
      #(
        "the character is demoted",
        own_record(9),
        guild(all_tabs, 9),
        own_record(0),
      ),
    ],
    fn(row) {
      let #(name, hides, hidden, shows) = row
      let #(state, rules) = at_the_bank([])
      let #(state, _) =
        sent_by_guilds(state, rules, standing_now(state, guild(all_tabs, 0)))
      let #(state, _) = sent_by_guilds(state, rules, content(0, [item]))

      // A change that hides no loaded tab changes nothing.
      let #(state, outs) =
        sent_by_guilds(state, rules, changed(second_tab_unseen))
      assert told_by(outs) == [] as name
      let #(state, _) = sent_by_guilds(state, rules, changed(all_tabs))

      let #(state, outs) = sent_by_guilds(state, rules, hides)
      let assert [Enter(arrived: False, ..)] = told_by(outs) as name
      assert bank_messages(outs) == [] as name
      let #(state, outs) =
        sent_by_guilds(state, rules, standing_now(state, hidden))
      assert bank_messages(outs)
        == [guild_removed.message_id, guild_joined.message_id]
        as name

      // Seen again, the client asks for the tab, which is loaded and written as before.
      let #(state, outs) = sent_by_guilds(state, rules, shows)
      assert told_by(outs) == [] as name
      let #(state, outs) =
        item_intent(
          state,
          rules,
          guild_bank_asked.GuildBankTabOpen(message: GuildBankTabOpen(
            realm_id: realm,
            guild_id: 7,
            location: 100,
          )),
        )
      let assert [guilds_rule.BankTab(tab: 0, ..)] = told_by(outs) as name
      let #(state, outs) = sent_by_guilds(state, rules, content(0, [item]))
      assert bank_messages(outs) == [guild_bank_tab.message_id] as name
      let #(_, outs) =
        sent_by_guilds(state, rules, news([store.BankRemoved(0, 500)]))
      assert bank_messages(outs) == [guild_bank_item_removed.message_id] as name
    },
  )
}

/// The client keeps a bank's items apart from its bags, so the tabs are told by the service's
/// news alone, in the service's order.
pub fn guild_character_the_answer_of_a_move_writes_the_bags_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = at_the_bank([carried(10, tradable, 2)])
  let #(state, _) =
    sent_by_guilds(state, rules, content(0, [kept_in(500, 0, 5)]))
  // Another member takes the item from slot 5 as the character puts its own there.
  let #(state, _) =
    bag_moved(state:, rules:, move: deposit(10, slot: 2, tab: 0, to: 5))
  let mine = kept_in(10, 0, 5)
  let #(state, outs) =
    answered(
      state,
      rules,
      banked(guilds_rule.ItemMoved(bag: [store.BagGone(10)])),
    )
  assert list.any(written(outs), fn(frame) {
    frame.message_id == item_removed.message_id
  })
    as "the bag loses the item"
  assert bank_messages(outs) == [] as "no tab frame"
  let #(state, outs) =
    sent_by_guilds(state, rules, news([store.BankRemoved(0, 500)]))
  assert bank_messages(outs) == [guild_bank_item_removed.message_id]
  let #(_, outs) = sent_by_guilds(state, rules, news([store.BankAdded(mine)]))
  assert bank_messages(outs) == [guild_bank_item_added.message_id]
}

/// The Item2 field of a deposit is that of the item at the destination, 0 for an empty slot
/// (`0x14057f0b0`).
pub fn guild_character_logs_a_deposit_that_names_another_item2_test() -> Nil {
  use <- owned_test.run(60_000)
  let there = HeldItem(..kept_in(500, 0, 1), item2_id: Item2Id(account_bound))
  let logged = fn(to, item_id) {
    let #(state, rules) = at_the_bank([carried(10, tradable, 2)])
    let #(state, _) = sent_by_guilds(state, rules, content(0, [there]))
    let move = GuildBankBagMove(..deposit(10, slot: 2, tab: 0, to:), item_id:)
    let #(_, outs) = bag_moved(state:, rules:, move:)
    assert list.length(item_asks(outs)) == 1
    list.count(outs, fn(out) {
      case out {
        Log(..) -> True
        _ -> False
      }
    })
  }
  assert logged(0, 0) == 0 as "an empty slot"
  assert logged(1, account_bound) == 0 as "the stack at the destination"
  assert logged(0, tradable) == 1 as "an empty slot named as an item"
  assert logged(1, tradable) == 1 as "another item than the destination's"
}

pub fn guild_character_passes_on_the_item_seen_at_the_destination_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = at_the_bank([])
  let #(state, _) =
    sent_by_guilds(state, rules, content(0, [kept_in(500, 0, 0)]))
  let seen = fn(destination_item_guid) {
    let message =
      GuildBankItemMove(
        realm_id: realm,
        guild_id: 7,
        item_guid: 500,
        destination_item_guid:,
        source: ItemPlace(location: 100, bag_index: 0),
        destination: ItemPlace(location: 100, bag_index: 1),
        count: 0,
      )
    let #(_, outs) =
      item_intent(state, rules, guild_bank_asked.GuildBankItemMove(message:))
    let assert [#(store.WithinBank(onto_guid:, ..), _)] = item_asks(outs)
    onto_guid
  }
  assert seen(501) == Some(501)
  assert seen(0) == None as "an empty slot"
}

pub fn guild_character_clears_its_tabs_after_an_unknown_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = at_the_bank([])
  let #(loaded, _) = sent_by_guilds(state, rules, content(0, []))
  let dropped = fn(state) {
    let #(_, outs) =
      sent_by_guilds(state, rules, news([store.BankAdded(kept_in(500, 0, 0))]))
    bank_messages(outs)
  }
  assert dropped(loaded) == [guild_bank_item_added.message_id]
  let anew = [guild_removed.message_id, guild_joined.message_id]

  let #(state, _) = sent_by_guilds(loaded, rules, Unsettled)
  let #(state, outs) =
    sent_by_guilds(state, rules, standing_of_tabs(state, all_tabs))
  assert bank_messages(outs) == anew as "the client drops its tabs"
  assert dropped(state) == []

  // The service ended, and the watch opened again is answered.
  let assert Ok(#(state, _)) =
    character_rule.watch_ended(
      state: loaded,
      rules:,
      watch: guild.service_watch,
      end: step.Crashed,
    )
  let #(state, outs) =
    sent_by_guilds(state, rules, standing_of_tabs(state, all_tabs))
  assert bank_messages(outs) == anew
  assert dropped(state) == []
}

/// The state after the character offers the stack `guid` in a trade with the player of the
/// unit 102.
fn offering(state: State, rules: Rules, guid: Int) -> State {
  let picture = trainers.picture(creature_id: banker, gap: 1.0, alive: True)
  let near = facts_support.at(picture:, now_ms: 0)
  let partner =
    unit_facts.AnotherPlayer(
      address: Some(map_support.address(number: 2)),
      place: Some(near.place),
      hit_radius: place_support.player_hit_radius,
      faction_id: exile,
    )
  let facts =
    unit_facts.Facts(..near, units: dict.insert(near.units, 102, partner))
  let step = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let asks = fn(state, asked) {
    step(
      state,
      character_message.Forwarded(
        seq: 1,
        intent: intent_character.AfterUnit(client_request.Trade(asked)),
        facts:,
      ),
    )
  }
  let #(state, outs) = asks(state, trade_asked.TradeInvite(TradeInvite(102)))
  let assert [trades_rule.Inviting(invite:)] = driver.traded(outs)
    as "the service is told of the invite"
  let delivered = fn(state, delivery) {
    step(state, character_message.TradeDelivered(delivery)).0
  }
  let state = delivered(state, trades_rule.Registered(invite:))
  let state =
    delivered(
      state,
      trades_rule.Resulted(invite, trades_rule.PlayerAcceptedInvite),
    )
  let #(state, outs) = asks(state, trade_asked.TradeItemAdd(TradeItemAdd(guid)))
  let assert [trades_rule.OfferItem(..)] = driver.traded(outs)
    as "the offer is told"
  state
}

pub fn guild_character_refuses_soulbound_and_expiring_goods_test() -> Nil {
  use <- owned_test.run(60_000)
  let item = carried(10, tradable, 2)
  let worded = fn(change: fn(store.ItemWords) -> store.ItemWords) {
    HeldItem(..item, words: change(item.words))
  }
  let move = deposit(10, slot: 2, tab: 0, to: 0)
  let tried = fn(items, prepare: fn(State, Rules) -> State) {
    let #(state, rules) = at_the_bank(items)
    let #(_, outs) = bag_moved(state: prepare(state, rules), rules:, move:)
    #(item_asks(outs), guilds.results(written(outs)))
  }
  let as_is = fn(state, _) { state }
  let assert #([#(store.FromBag(held:, to:, ..), _)], []) = tried([item], as_is)
    as "a tradable item is asked of the service"
  assert #(held, to) == #(item, store.BankPlace(tab: 0, slot: 0))
  let refused = #([], [guild_result.CannotDepositBankItem])
  list.each(
    [
      #("soulbound", worded(fn(w) { store.ItemWords(..w, item_flags: 1) })),
      #("never given", worded(fn(w) { store.ItemWords(..w, item_flags: 128) })),
      #(
        "runs out",
        worded(fn(w) {
          store.ItemWords(..w, expires_at_unix_ms: Some(2 * now_unix_ms))
        }),
      ),
      #("bound to the account", carried(10, account_bound, 2)),
    ],
    fn(row) {
      let #(name, item) = row
      assert tried([item], as_is) == refused as name
    },
  )
  assert tried([item], fn(state, rules) { offering(state, rules, 10) })
    == refused
    as "offered in an open trade"
}

pub fn guild_character_full_bag_is_refused_without_an_ask_test() -> Nil {
  use <- owned_test.run(60_000)
  // The 16 usable slots of a character with no bag (`player.inventory_capacity`).
  let full =
    int.range(from: 0, to: 16, with: [], run: fn(items, slot) {
      [carried(10 + slot, tradable, slot), ..items]
    })
  let tried = fn(items, move) {
    let #(state, rules) = at_the_bank(items)
    let #(state, _) =
      sent_by_guilds(state, rules, content(0, [kept_in(500, 0, 0)]))
    let #(_, outs) = bag_moved(state:, rules:, move:)
    #(
      list.map(item_asks(outs), fn(ask) { ask.0 }),
      guilds.results(written(outs)),
    )
  }
  let refused = #([], [guild_result.CannotWithdrawBankItem])
  assert tried(full, withdrawal(500, slot: 0, any_free: 1)) == refused
  assert tried(full, withdrawal(500, slot: 0, any_free: 0)) == refused
    as "the named slot holds a stack that takes no other"
  let but_one = list.filter(full, fn(item) { item.bag_index != 7 })
  let assert #([store.ToBag(bag_index:, onto:, ..)], []) =
    tried(but_one, withdrawal(500, slot: 0, any_free: 1))
    as "one free slot is found"
  assert #(bag_index, onto) == #(7, None)
}
