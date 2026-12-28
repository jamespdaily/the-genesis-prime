//// Buying and activating a guild perk, decided by the connection's guild feature (the perk's
//// row) and by the store's change rule. Expected values come from these places.
//// - GuildPerk: row 10 costs 200000 influence to buy and 150000 to activate; row 16 names
////   guild achievement 2948; row 17 needs row 31; row 31 has no spell.
//// - Spell4Effects of spell 45838 (row 10's): the activation lasts 604800000 ms.
//// - `lua.GuildLib.GuildResult`: 82 InsufficientInfluence, 83 RequiresPrereq, 94
////   PerkDoesNotExist, 95 PerkIsAlreadyUnlocked, 96 RequiresPerkPurchase, 97
////   PerkNotActivateable. That an active perk answers 97 is the server's choice.
//// - GuildPerks.lua: buying and activating need bSpendInfluence (permission bit 4).

import bots/bot_frames
import genesis_prime/character/guild/guild
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice
import genesis_prime/platform/guilds/guild_change.{
  type Facts, type Write, ActivatePerk, BankFacts, Facts, Membership, UnlockPerk,
}
import genesis_prime/platform/guilds/guilds_rule.{Change, FromCharacter}
import genesis_prime/platform/store/store.{
  type GuildChange, type GuildPerkHeld, GuildId, GuildPerkHeld,
}
import gleam/list
import gleam/option.{None, Some}
import support/guilds_rule_support as guilds
import tools/owned_test

const ours = GuildId(7)

const seven_days_ms = 604_800_000

/// The leader, with every right, in a guild of this much influence and these perks.
fn facts(influence: Int, perks: List(GuildPerkHeld)) -> Facts {
  facts_of(rights: guild_change.guild_bits, influence:, perks:)
}

fn facts_of(
  rights rights: Int,
  influence influence: Int,
  perks perks: List(GuildPerkHeld),
) -> Facts {
  Facts(
    actor: Some(Membership(
      guild: ours,
      character: store.character_id(1),
      rank_index: 0,
      permissions: rights,
    )),
    member_count: 1,
    other: None,
    ranks: [],
    held_ranks: [],
    bank: BankFacts(
      money: 0,
      used: None,
      today: 0,
      influence:,
      tabs: [],
      items: [],
      perks:,
    ),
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

/// What the leader's connection does with the operation on the perk: the changes it tells the
/// service and the results it shows.
fn asked(
  operation: GuildOperation,
  perk: Int,
) -> #(List(GuildChange), List(GuildResult)) {
  let state =
    guilds.view(standing: guilds.standing(1, guild: 7, rank: 0, members: 1))
  let #(_, effects) =
    guild.operated(
      state:,
      player: guilds.player(1),
      request: GuildOperationRequest(
        realm_id: 1,
        guild_id: 7,
        rank: 0,
        data: perk,
        name: "",
        operation:,
      ),
      realm_id: 1,
      now_ms: 0,
    )
  let changes =
    list.filter_map(effects, fn(effect) {
      case effect {
        guild.Shell(guild.TellGuilds(
          message: FromCharacter(command: Change(change:, ..), ..),
          ..,
        )) -> Ok(change)
        _ -> Error(Nil)
      }
    })
  let frames =
    list.filter_map(effects, fn(effect) {
      case effect {
        guild.Send(frame:) -> Ok(frame)
        _ -> Error(Nil)
      }
    })
  let results =
    bot_frames.decoded(
      frames,
      guild_result_notice.message_id,
      guild_result_notice.decode,
    )
    |> list.map(fn(notice) { notice.result })
  #(changes, results)
}

pub fn guild_perk_needs_its_tier_its_price_and_its_achievement_test() -> Nil {
  use <- owned_test.run(10_000)
  // The connection reads the perk's row, and refuses one the table does not have.
  assert asked(guild_operation.UnlockPerk, 999)
    == #([], [guild_result.PerkDoesNotExist])
  let buys = fn(perk, cost, requires, needs_achievement) {
    store.BuyPerk(guild: ours, perk:, cost:, requires:, needs_achievement:)
  }
  list.each(
    [
      buys(10, 200_000, [], False),
      buys(16, 300_000, [], True),
      buys(17, 450_000, [31], False),
    ],
    fn(change) {
      let assert store.BuyPerk(perk:, ..) = change
      assert asked(guild_operation.UnlockPerk, perk) == #([change], [])
    },
  )

  let plain = buys(10, 200_000, [], False)
  let tiered = buys(17, 450_000, [31], False)
  let unlocked = fn(perk) {
    GuildPerkHeld(perk_id: perk, active_until_ms: None)
  }
  check([
    #(
      "too little influence",
      facts(199_999, []),
      plain,
      Error(guild_result.InsufficientInfluence),
    ),
    #(
      "the perk before it is missing",
      facts(1_000_000, []),
      tiered,
      Error(guild_result.RequiresPrereq),
    ),
    #(
      "a guild achievement, which the server has none of",
      facts(1_000_000, []),
      buys(16, 300_000, [], True),
      Error(guild_result.RequiresPrereq),
    ),
    #(
      "unlocked already",
      facts(1_000_000, [unlocked(10)]),
      plain,
      Error(guild_result.PerkIsAlreadyUnlocked),
    ),
    #(
      "no right to spend influence",
      facts_of(rights: 0x800, influence: 1_000_000, perks: []),
      plain,
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #(
      "the price exactly",
      facts(200_000, []),
      plain,
      Ok(UnlockPerk(guild: ours, perk: 10, cost: 200_000)),
    ),
    #(
      "the perk before it held",
      facts(450_000, [unlocked(31)]),
      tiered,
      Ok(UnlockPerk(guild: ours, perk: 17, cost: 450_000)),
    ),
  ])
}

pub fn guild_perk_activation_checks_test() -> Nil {
  use <- owned_test.run(10_000)
  let activates = fn(perk, cost, lasts_ms) {
    store.ActivatePerk(guild: ours, perk:, cost:, lasts_ms:)
  }
  let influence_bonus = activates(10, 150_000, Some(seven_days_ms))
  assert asked(guild_operation.ActivatePerk, 10) == #([influence_bonus], [])
  assert asked(guild_operation.ActivatePerk, 31)
    == #([activates(31, 0, None)], [])
    as "a tier perk has no spell"
  assert asked(guild_operation.ActivatePerk, 999)
    == #([], [guild_result.PerkDoesNotExist])

  let unlocked = GuildPerkHeld(perk_id: 10, active_until_ms: None)
  check([
    #(
      "not bought",
      facts(150_000, []),
      influence_bonus,
      Error(guild_result.RequiresPerkPurchase),
    ),
    #(
      "no spell",
      facts(1_000_000, [GuildPerkHeld(perk_id: 31, active_until_ms: None)]),
      activates(31, 0, None),
      Error(guild_result.PerkNotActivateable),
    ),
    #(
      "active already",
      facts(150_000, [
        GuildPerkHeld(perk_id: 10, active_until_ms: Some(seven_days_ms)),
      ]),
      influence_bonus,
      Error(guild_result.PerkNotActivateable),
    ),
    #(
      "too little influence",
      facts(149_999, [unlocked]),
      influence_bonus,
      Error(guild_result.InsufficientInfluence),
    ),
    #(
      "no right to spend influence",
      facts_of(rights: 0x800, influence: 1_000_000, perks: [unlocked]),
      influence_bonus,
      Error(guild_result.RankLacksSufficientPermissions),
    ),
    #(
      "the price exactly",
      facts(150_000, [unlocked]),
      influence_bonus,
      Ok(ActivatePerk(
        guild: ours,
        perk: 10,
        cost: 150_000,
        lasts_ms: seven_days_ms,
      )),
    ),
  ])
}
