//// Buying and activating a guild perk, decided by the connection's guild feature (the perk's
//// row) and by the store's change rule. Expected values come from these places.
//// - GuildPerk: row 10 costs 200000 influence to buy and 150000 to activate; row 16 names
////   guild achievement 2948; row 17 needs row 31; row 31 has no spell.
//// - Spell4Effects of spell 45838 (row 10's): the activation lasts 604800000 ms.
//// - `lua.GuildLib.GuildResult`: 82 InsufficientInfluence, 83 RequiresPrereq, 94
////   PerkDoesNotExist, 95 PerkIsAlreadyUnlocked, 96 RequiresPerkPurchase, 97
////   PerkNotActivateable, 120 PerkIsAlreadyActive. That an active perk is refused is the
////   server's choice.
//// - GuildPerks.lua: buying and activating need bSpendInfluence (permission bit 4).

import genesis_prime/character/guild/guild
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_perk_activate.{GuildPerkActivate}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/guilds/guild_change.{
  type Facts, ActivatePerk, BankFacts, Facts, Membership, UnlockPerk,
}
import genesis_prime/platform/guilds/guilds_rule.{Change}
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
  facts_of(rights: guild_kind.guild.rights, influence:, perks:)
}

fn facts_of(
  rights rights: Int,
  influence influence: Int,
  perks perks: List(GuildPerkHeld),
) -> Facts {
  Facts(
    kind: Some(guild_kind.guild),
    memberships: 1,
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

/// What the leader's connection does with the message `takes` gives its guild feature: the
/// changes it tells the service and the results it shows.
fn made_of(
  takes: fn(guild.State) -> #(guild.State, List(guild.Effect)),
) -> #(List(GuildChange), List(GuildResult)) {
  let state =
    guilds.view(standing: guilds.standing(1, guild: 7, rank: 0, members: 1))
  let #(_, effects) = takes(state)
  let changes =
    list.filter_map(guilds.told(effects), fn(command) {
      case command {
        Change(change:, ..) -> Ok(change)
        _ -> Error(Nil)
      }
    })
  let results = guilds.results(guilds.frames(effects))
  #(changes, results)
}

/// What an 0x4B1 of the operation on the perk makes.
fn asked(
  operation: GuildOperation,
  perk: Int,
) -> #(List(GuildChange), List(GuildResult)) {
  made_of(guild.operated(
    state: _,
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
  ))
}

/// What an 0x4B2 of the operation on the perk makes.
fn activated(
  operation: GuildOperation,
  perk: Int,
) -> #(List(GuildChange), List(GuildResult)) {
  made_of(guild.activation_asked(
    state: _,
    player: guilds.player(1),
    request: GuildPerkActivate(
      realm_id: 1,
      guild_id: 7,
      rank: 0,
      data: perk,
      name: "",
      operation:,
    ),
    realm_id: 1,
    now_ms: 0,
  ))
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
  guilds.check_decisions([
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

pub fn guild_perk_activation_is_taken_from_its_own_message_alone_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client sends operation 26 in 0x4B2 alone (`opcode.0x4b2`).
  assert asked(guild_operation.ActivatePerk, 10)
    == #([], [guild_result.UnableToProcess])
    as "operation 26 inside 0x4B1"
  assert activated(guild_operation.Leave, 10)
    == #([], [guild_result.UnableToProcess])
    as "another operation inside 0x4B2"
}

pub fn guild_perk_activation_checks_test() -> Nil {
  use <- owned_test.run(10_000)
  let activates = fn(perk, cost, lasts_ms) {
    store.ActivatePerk(guild: ours, perk:, cost:, lasts_ms:)
  }
  let influence_bonus = activates(10, 150_000, Some(seven_days_ms))
  assert activated(guild_operation.ActivatePerk, 10) == #([influence_bonus], [])
  assert activated(guild_operation.ActivatePerk, 31)
    == #([activates(31, 0, None)], [])
    as "a tier perk has no spell"
  assert activated(guild_operation.ActivatePerk, 999)
    == #([], [guild_result.PerkDoesNotExist])

  let unlocked = GuildPerkHeld(perk_id: 10, active_until_ms: None)
  guilds.check_decisions([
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
      Error(guild_result.PerkIsAlreadyActive),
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
