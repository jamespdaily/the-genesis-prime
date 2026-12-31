//// Whether a change of a guild may be written, and what it writes: its members, its ranks and
//// its texts. The store runs this on the facts it reads under the guild's row lock, in the
//// change's own transaction, so of two changes that race each sees what the other committed.
////
//// A change is refused for the asker's guild first, then for a rank slot or a permission word
//// no client sends, then for the right the asker's rank lacks, then for what it names. A lower
//// rank number is a higher rank.

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/text_rule
import genesis_prime/platform/guilds/guild_bank_change
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildChange, type GuildId,
}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The GuildPerk rows whose `luaName` is BankTab1 to BankTab5, in that order: the perk of the
/// bank tab counted from 0.
pub const tab_perks = [36, 3, 7, 8, 9]

/// The perk of the bank tab `tab`, counted from 0; none past the last tab.
pub fn tab_perk(tab tab: Int) -> List(Int) {
  tab_perks |> list.drop(tab) |> list.take(1)
}

/// The rank a new member takes, the lowest: a guess the server makes.
pub const joining_rank = 9

/// The rank of the guild's one leader.
pub const leader_rank = 0

/// The rank the leader who passes the lead takes.
pub const second_rank = 1

/// The last of a guild's ten rank slots. The first, the second and the last are never deleted.
const last_rank_slot = 9

/// GuildPermission rows 2, 3, 4, 5, 7, 8, 9, 11, 12, 13 and 27, each the bit of its number
/// (`permission.bits`): bRankCreate, bChangeRankPermissions, bSpendInfluence, bRankRename,
/// bChangeMemberRank, bInvite, bKick, bMemberChat, bCouncilChat, bBankTabRename and
/// bMessageOfTheDay.
const create_rank_bit = 0x4

const change_rank_bit = 0x8

const spend_influence_bit = 0x10

/// `permission.bits` 10, the client's bEmblemAndStandard.
const emblem_bit = 0x400

const rename_rank_bit = 0x20

const change_member_rank_bit = 0x80

const invite_bit = 0x100

const kick_bit = 0x200

const member_chat_bit = 0x800

const council_chat_bit = 0x1000

const rename_tab_bit = 0x2000

const message_of_the_day_bit = 0x8000000

/// `permission.bits` 29, the client's bBankTabLog.
const bank_log_bit = 0x20000000

/// The most a signed 64-bit column holds, which the client reads as no limit
/// (`0x14057fa20`).
pub const no_limit = 0x7FFFFFFFFFFFFFFF

/// The least a signed 64-bit number holds.
const least_amount = -0x8000000000000000

/// The most a rank's tab rights word holds, ten tabs of six bits (`0x140699e60`).
const all_tab_rights = 0xFFFFFFFFFFFFFFF

/// No rights on the bank and nothing to take from it: a new rank, and the lowest of a new
/// guild.
pub const no_bank =
  store.RankBank(tab_rights: 0, money_limit: 0, repair_limit: 0)

/// Every bank right and no limit, which the leader's rank has and a new guild's second rank
/// starts with, the second a guess the server makes: five tabs of six bits, each the item
/// limit's index 7 (no limit), visible and open to deposits, with no authenticator
/// (`0x140699e60`, `0x1405814b0`). Migration 0153 writes the same values.
pub const full_bank =
  store.RankBank(
    tab_rights: 0x1F7DF7DF,
    money_limit: no_limit,
    repair_limit: no_limit,
  )

/// The bit of a guild's flags word that is the client's bTax (`0x14069c540`), the only one
/// built: a change with the recruiting, mercenary or rename bit is refused.
pub const tax_flag = 0x1

/// The guild's part of each hundred looted credits while the tax is on (texts 634078 and
/// 620531). No source says how a part of a credit is rounded: it is rounded down, a guess.
const tax_percent = 5

/// The bit of a request's permission word that is the client's bValid: set for a rank the
/// client holds as valid, clear for a new one (`0x140696f30`). The store never keeps it.
const valid_bit = 0x1

/// A character's place in a guild: the guild, its rank there and the rank's permission bits.
pub type Membership {
  Membership(
    guild: GuildId,
    character: CharacterId,
    rank_index: Int,
    permissions: Int,
  )
}

/// What the store read for a change.
pub type Facts {
  Facts(
    /// The named guild's kind, `None` for a guild that is gone.
    kind: Option(guild_kind.Kind),
    /// The asker's membership in the named guild.
    actor: Option(Membership),
    /// The guilds of the named guild's kind the asker is in.
    memberships: Int,
    /// The members of the guild the change names, 0 for a guild that is gone.
    member_count: Int,
    /// The other character the change turns on, when it is a member of the named guild: a
    /// join's inviter, or the member the change names.
    other: Option(Membership),
    /// The named guild's ranks.
    ranks: List(store.GuildRank),
    /// The rank slots some member of the named guild holds.
    held_ranks: List(Int),
    bank: BankFacts,
  )
}

/// What the store read of the named guild's bank for a change.
pub type BankFacts {
  BankFacts(
    /// The credits in the bank.
    money: Int,
    /// The day of the asker's count and what it took on it, if it has one.
    used: Option(#(Int, store.BankUse)),
    /// The day (UTC) of the change's transaction.
    today: Int,
    /// The guild's influence.
    influence: Int,
    /// The bank tabs the guild has bought, 0 to 4.
    tabs: List(Int),
    /// What the slots an item move names hold; for a disband, all the tabs hold.
    items: List(store.HeldItem),
    /// The guild's perks, but for its bank tabs'.
    perks: List(store.GuildPerkHeld),
  )
}

/// What the asker has taken from the bank on the day of the change: nothing when it has no
/// count or its count is of another day.
pub fn used_today(bank: BankFacts) -> store.BankUse {
  case bank.used {
    Some(#(day, used)) if day == bank.today -> used
    Some(_) | None -> store.no_bank_use
  }
}

/// What an allowed change writes.
pub type Write {
  Insert(guild: GuildId, rank_index: Int)
  /// The member goes: kicked, or else leaving of its own accord.
  Remove(guild: GuildId, member: CharacterId, kicked: Bool)
  /// The guild goes, and `money`, what its bank holds, and `items`, what its tabs hold, go to
  /// the asker by mail.
  Delete(guild: GuildId, money: Int, items: List(store.HeldItem))
  MoveItem(guild: GuildId, write: guild_bank_change.Write)
  /// The asker's purse goes from `held` to `after` and the bank's money moves by `delta`.
  MoveMoney(guild: GuildId, held: Int, after: Int, delta: Int)
  /// The rank of `rank`'s slot takes its bank values.
  SetRankBank(guild: GuildId, rank: store.GuildRank)
  InsertRank(guild: GuildId, rank: store.GuildRank)
  /// The rank of `rank`'s slot takes its name and its rights.
  SetRank(guild: GuildId, rank: store.GuildRank)
  DeleteRank(guild: GuildId, rank_index: Int)
  MoveMember(guild: GuildId, member: CharacterId, rank_index: Int)
  /// `member` becomes the leader and `former`, the leader until now, takes the second rank.
  PassLead(guild: GuildId, member: CharacterId, former: CharacterId)
  SetMessage(guild: GuildId, text: String)
  SetInfoText(guild: GuildId, text: String)
  SetMemberNote(guild: GuildId, member: CharacterId, note: String)
  /// The guild's influence goes down by `cost` and it has the tab, with no name.
  InsertTab(guild: GuildId, tab: Int, cost: Int)
  WriteBanner(guild: GuildId, banner: GuildStandard, cost: Int)
  SetTabName(guild: GuildId, tab: Int, name: String)
  /// The items of `worn` end whole, the bank pays `cost`, and the day's repair use and the
  /// repair log grow by it.
  PayRepair(guild: GuildId, worn: List(store.DurabilityChange), cost: Int)
  SetGuildFlags(guild: GuildId, flags: Int)
  /// The guild's influence goes down by `cost` and it has the perk.
  UnlockPerk(guild: GuildId, perk: Int, cost: Int)
  /// The guild's influence goes down by `cost` and the perk is active for `lasts_ms`.
  ActivatePerk(guild: GuildId, perk: Int, cost: Int, lasts_ms: Int)
}

/// Whether a rank with these permission bits may invite.
pub fn may_invite(permissions permissions: Int) -> Bool {
  holds(permissions, invite_bit)
}

/// Whether a rank with these permission bits may speak in guild chat.
pub fn may_chat(permissions permissions: Int) -> Bool {
  holds(permissions, member_chat_bit)
}

/// Whether a rank with these permission bits may read the bank's logs.
pub fn may_read_bank_log(permissions permissions: Int) -> Bool {
  holds(permissions, bank_log_bit)
}

/// Whether a rank with these permission bits is of the officers: it may speak in officer chat
/// and is shown it.
pub fn may_chat_as_officer(permissions permissions: Int) -> Bool {
  holds(permissions, council_chat_bit)
}

fn holds(permissions: Int, bit: Int) -> Bool {
  int.bitwise_and(permissions, bit) != 0
}

/// Whether the flags word of a guild has its tax on.
pub fn taxes(flags flags: Int) -> Bool {
  holds(flags, tax_flag)
}

/// Looted credits of a guild with the tax on: what the purse gets and what the bank does.
pub fn taxed(sum sum: Int) -> #(Int, Int) {
  let part = sum * tax_percent / 100
  #(sum - part, part)
}

/// What the change writes, or the result its asker is told. A join is checked again here
/// against what its inviter is now.
pub fn decide(
  facts facts: Facts,
  change change: GuildChange,
) -> Result(Write, GuildResult) {
  // Ahead of the rights: a circle's leader may change its ranks' rights, which would let the
  // tax and a rank's bank limits through, and money is put into a bank with no right.
  use <- bool.guard(
    !kind_has(facts.kind, change),
    Error(guild_result.UnableToProcess),
  )
  case change {
    store.Join(guild:, ..) -> joined(facts, guild)
    store.Leave(guild:) -> {
      use actor <- result.try(own(facts, guild))
      use <- bool.guard(
        actor.rank_index == leader_rank,
        Error(guild_result.GuildmasterCannotLeaveGuild),
      )
      Ok(Remove(guild:, member: actor.character, kicked: False))
    }
    store.Kick(guild:, ..) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, kick_bit)
      use target <- result.try(named(facts, guild))
      use <- bool.guard(
        target.rank_index <= actor.rank_index,
        Error(guild_result.CannotKickHigherOrEqualRankedMember),
      )
      Ok(Remove(guild:, member: target.character, kicked: True))
    }
    store.Disband(guild:) -> {
      use actor <- result.try(own(facts, guild))
      use <- leads(actor)
      Ok(Delete(guild:, money: facts.bank.money, items: facts.bank.items))
    }
    store.AddRank(guild:, rank_index:, name:) -> {
      use actor <- result.try(own(facts, guild))
      use <- slot(rank_index)
      use <- needs(actor, create_rank_bit)
      use <- bool.guard(
        rank_index == leader_rank
          || rank_index == last_rank_slot
          || result.is_ok(rank_at(facts, rank_index)),
        Error(guild_result.UnableToProcess),
      )
      use <- rank_name(facts, rank_index, name)
      Ok(InsertRank(
        guild:,
        rank: store.GuildRank(rank_index:, name:, permissions: 0, bank: no_bank),
      ))
    }
    store.RemoveRank(guild:, rank_index:) -> {
      use actor <- result.try(own(facts, guild))
      use <- slot(rank_index)
      use <- needs(actor, create_rank_bit)
      use <- bool.guard(
        list.contains([leader_rank, second_rank, last_rank_slot], rank_index),
        Error(guild_result.CannotDeleteDefaultRanks),
      )
      use _ <- result.try(rank_at(facts, rank_index))
      use <- below(actor, rank_index)
      use <- bool.guard(
        list.contains(facts.held_ranks, rank_index),
        Error(guild_result.CanOnlyDeleteEmptyRanks),
      )
      Ok(DeleteRank(guild:, rank_index:))
    }
    store.ModifyRank(guild:, rank_index:, word:) -> {
      use actor <- result.try(own(facts, guild))
      use <- slot(rank_index)
      let permissions = int.bitwise_and(word, int.bitwise_not(valid_bit))
      let rights =
        option.map(facts.kind, fn(kind) { kind.rights }) |> option.unwrap(0)
      use <- bool.guard(
        int.bitwise_and(permissions, rights) != permissions,
        Error(guild_result.UnableToProcess),
      )
      use <- needs(actor, change_rank_bit)
      use <- below(actor, rank_index)
      use rank <- result.try(rank_at(facts, rank_index))
      Ok(SetRank(guild:, rank: store.GuildRank(..rank, permissions:)))
    }
    store.RenameRank(guild:, rank_index:, name:) -> {
      use actor <- result.try(own(facts, guild))
      use <- slot(rank_index)
      use <- needs(actor, rename_rank_bit)
      use <- below(actor, rank_index)
      use rank <- result.try(rank_at(facts, rank_index))
      use <- rank_name(facts, rank_index, name)
      Ok(SetRank(guild:, rank: store.GuildRank(..rank, name:)))
    }
    store.Promote(guild:, ..) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, change_member_rank_bit)
      use target <- result.try(named(facts, guild))
      let too_high = Error(guild_result.CannotPromoteMemberAboveYourRank)
      use <- bool.guard(target.rank_index <= actor.rank_index, too_high)
      // The next rank up that the guild has, never the leader's. It is never above the
      // asker's, whose rank is one of those above the target's.
      let above =
        list.filter(slots(facts), fn(index) { index < target.rank_index })
      case list.reduce(above, int.max) {
        Ok(rank_index) if rank_index != leader_rank ->
          Ok(MoveMember(guild:, member: target.character, rank_index:))
        Ok(_) | Error(Nil) -> too_high
      }
    }
    store.Demote(guild:, ..) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, change_member_rank_bit)
      use target <- result.try(named(facts, guild))
      use <- bool.guard(
        target.rank_index <= actor.rank_index,
        Error(guild_result.CanOnlyDemoteLowerRankedMembers),
      )
      let lower =
        list.filter(slots(facts), fn(index) { index > target.rank_index })
      case list.reduce(lower, int.min) {
        Ok(rank_index) ->
          Ok(MoveMember(guild:, member: target.character, rank_index:))
        Error(Nil) -> Error(guild_result.MemberIsAlreadyLowestRank)
      }
    }
    store.MakeLeader(guild:, data:, ..) -> {
      use actor <- result.try(own(facts, guild))
      use <- leads(actor)
      // The client only ever sends 1.
      use <- bool.guard(data != 1, Error(guild_result.UnableToProcess))
      use target <- result.try(named(facts, guild))
      use <- bool.guard(
        target.character == actor.character,
        Error(guild_result.CharacterNotInYourGuild),
      )
      Ok(PassLead(guild:, member: target.character, former: actor.character))
    }
    store.SetMessageOfTheDay(guild:, text:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, message_of_the_day_bit)
      use <- text_of(text, 200, True, guild_result.InvalidMessageOfTheDay)
      Ok(SetMessage(guild:, text:))
    }
    store.SetInfo(guild:, text:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, message_of_the_day_bit)
      use <- text_of(text, 400, True, guild_result.InvalidGuildInfo)
      Ok(SetInfoText(guild:, text:))
    }
    store.SetNote(guild:, note:) -> {
      use actor <- result.try(own(facts, guild))
      use <- text_of(note, 32, False, guild_result.InvalidMemberNote)
      Ok(SetMemberNote(guild:, member: actor.character, note:))
    }
    store.MoveMoney(guild:, amount:, held:, cap:) -> {
      use actor <- result.try(own(facts, guild))
      use <- bool.guard(
        amount == 0 || amount < least_amount,
        Error(guild_result.UnableToProcess),
      )
      // The client writes money put in as a negative amount (`0x14057fb20`).
      case amount < 0 {
        True -> put_in(facts, guild, sum: 0 - amount, held:)
        False -> taken_out(facts, actor, guild, sum: amount, held:, cap:)
      }
    }
    store.SetRankBank(guild:, rank_index:, value:) -> {
      use actor <- result.try(own(facts, guild))
      use <- slot(rank_index)
      use <- needs(actor, change_rank_bit)
      use <- below(actor, rank_index)
      use rank <- result.try(rank_at(facts, rank_index))
      use bank <- result.try(with_value(rank.bank, value))
      Ok(SetRankBank(guild:, rank: store.GuildRank(..rank, bank:)))
    }
    store.BuyPerk(guild:, perk:, cost:, requires:, needs_achievement:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, spend_influence_bit)
      perk_bought(
        facts.bank,
        guild,
        perk:,
        cost:,
        requires:,
        needs_achievement:,
      )
    }
    store.ActivatePerk(guild:, perk:, cost:, lasts_ms:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, spend_influence_bit)
      perk_activated(facts.bank, guild, perk:, cost:, lasts_ms:)
    }
    store.BuyTab(guild:, tab:, cost:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, spend_influence_bit)
      tab_bought(facts.bank, guild, tab:, cost:)
    }
    store.NameTab(guild:, tab:, name:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, rename_tab_bit)
      use <- bool.guard(
        !list.contains(facts.bank.tabs, tab),
        Error(guild_result.NotABankTab),
      )
      use <- bool.guard(
        !text_rule.bank_tab_name_fits(name),
        Error(guild_result.InvalidBankTabName),
      )
      Ok(SetTabName(guild:, tab:, name:))
    }
    store.MoveItem(guild:, move:, limits:) -> {
      use actor <- result.try(own(facts, guild))
      use rank <- result.try(rank_at(facts, actor.rank_index))
      use write <- result.map(guild_bank_change.decide(
        rights: rank.bank.tab_rights,
        tabs: facts.bank.tabs,
        taken: used_today(facts.bank).items_taken,
        items: facts.bank.items,
        move:,
        limits:,
      ))
      MoveItem(guild:, write:)
    }
    store.PayRepair(guild:, worn:, cost:) -> {
      use actor <- result.try(own(facts, guild))
      use rank <- result.try(rank_at(facts, actor.rank_index))
      use <- within_the_bank(
        facts.bank,
        sum: cost,
        spent: used_today(facts.bank).repair_spent,
        limit: rank.bank.repair_limit,
      )
      Ok(PayRepair(guild:, worn:, cost:))
    }
    // The tax buttons show for the rank that may change rank rights (GuildInfo.lua,
    // PopulateInfoPane).
    store.SetFlags(guild:, flags:) -> {
      use actor <- result.try(own(facts, guild))
      use <- bool.guard(
        flags != 0 && flags != tax_flag,
        Error(guild_result.UnableToProcess),
      )
      use <- needs(actor, change_rank_bit)
      Ok(SetGuildFlags(guild:, flags:))
    }
    // The standard itself was checked against the tables before it was asked.
    store.SetBanner(guild:, banner:, cost:) -> {
      use actor <- result.try(own(facts, guild))
      use <- needs(actor, emblem_bit)
      use <- bool.guard(
        facts.bank.influence < cost,
        Error(guild_result.InsufficientInfluence),
      )
      Ok(WriteBanner(guild:, banner:, cost:))
    }
  }
}

/// A perk that is no bank tab, bought: not one the guild has, every perk before it had, and
/// the price held. The server has no guild achievement, so a perk that needs one is refused
/// as a perk before it missing is.
fn perk_bought(
  bank: BankFacts,
  guild: GuildId,
  perk perk: Int,
  cost cost: Int,
  requires requires: List(Int),
  needs_achievement needs_achievement: Bool,
) -> Result(Write, GuildResult) {
  let has = fn(wanted) {
    list.any(bank.perks, fn(held) { held.perk_id == wanted })
  }
  use <- bool.guard(has(perk), Error(guild_result.PerkIsAlreadyUnlocked))
  use <- bool.guard(
    needs_achievement || !list.all(requires, has),
    Error(guild_result.RequiresPrereq),
  )
  use <- bool.guard(
    bank.influence < cost,
    Error(guild_result.InsufficientInfluence),
  )
  Ok(UnlockPerk(guild:, perk:, cost:))
}

/// A perk activated: one the guild has, with a spell, not active now, and the price held.
/// That an active perk is refused is the server's choice, by the client's own result for it.
fn perk_activated(
  bank: BankFacts,
  guild: GuildId,
  perk perk: Int,
  cost cost: Int,
  lasts_ms lasts_ms: Option(Int),
) -> Result(Write, GuildResult) {
  use held <- result.try(
    list.find(bank.perks, fn(held) { held.perk_id == perk })
    |> result.replace_error(guild_result.RequiresPerkPurchase),
  )
  case lasts_ms, held.active_until_ms {
    None, _ -> Error(guild_result.PerkNotActivateable)
    Some(_), Some(_) -> Error(guild_result.PerkIsAlreadyActive)
    Some(lasts_ms), None -> {
      use <- bool.guard(
        bank.influence < cost,
        Error(guild_result.InsufficientInfluence),
      )
      Ok(ActivatePerk(guild:, perk:, cost:, lasts_ms:))
    }
  }
}

/// What the guild's news list is told of a write of the character `actor`, in the order told:
/// nothing for a kind with no news. `facts` are those the write was decided on.
pub fn news(
  facts facts: Facts,
  write write: Write,
  actor actor: CharacterId,
) -> List(store.GuildNewsEvent) {
  use <- bool.guard(!holds_things(facts.kind), [])
  let ranked = fn(member, new_rank) {
    case facts.other {
      Some(other) -> [
        store.RankWasChanged(member, old_rank: other.rank_index, new_rank:),
      ]
      None -> []
    }
  }
  case write {
    Insert(..) -> [store.MemberWasAdded(actor)]
    Remove(member:, ..) -> [store.MemberWasRemoved(member)]
    MoveMember(member:, rank_index:, ..) -> ranked(member, rank_index)
    PassLead(member:, former:, ..) ->
      list.append(ranked(member, leader_rank), [
        store.RankWasChanged(
          former,
          old_rank: leader_rank,
          new_rank: second_rank,
        ),
      ])
    SetMessage(..) -> [store.MessageOfTheDayWasSet]
    InsertTab(tab:, ..) -> list.map(tab_perk(tab:), store.PerkWasUnlocked)
    UnlockPerk(perk:, ..) -> [store.PerkWasUnlocked(perk)]
    ActivatePerk(perk:, ..) -> [store.PerkWasActivated(perk)]
    Delete(..)
    | MoveItem(..)
    | MoveMoney(..)
    | SetRankBank(..)
    | InsertRank(..)
    | SetRank(..)
    | DeleteRank(..)
    | SetInfoText(..)
    | SetMemberNote(..)
    | SetTabName(..)
    | PayRepair(..)
    | SetGuildFlags(..)
    | WriteBanner(..) -> []
  }
}

/// The purchase of the tab `tab`, counted from 0: tabs are bought in order, each once.
fn tab_bought(
  bank: BankFacts,
  guild: GuildId,
  tab tab: Int,
  cost cost: Int,
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    list.contains(bank.tabs, tab),
    Error(guild_result.PerkIsAlreadyUnlocked),
  )
  use <- bool.guard(
    tab > 0 && !list.contains(bank.tabs, tab - 1),
    Error(guild_result.RequiresPrereq),
  )
  use <- bool.guard(
    bank.influence < cost,
    Error(guild_result.InsufficientInfluence),
  )
  Ok(InsertTab(guild:, tab:, cost:))
}

fn put_in(
  facts: Facts,
  guild: GuildId,
  sum sum: Int,
  held held: Int,
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    held < sum,
    Error(guild_result.InsufficientMoneyOnCharacter),
  )
  use <- bool.guard(
    facts.bank.money + sum > no_limit,
    Error(guild_result.UnableToProcess),
  )
  Ok(MoveMoney(guild:, held:, after: held - sum, delta: sum))
}

/// A withdrawal, within what the rank takes in a day and what the bank holds, to a purse that
/// may hold `cap`.
fn taken_out(
  facts: Facts,
  actor: Membership,
  guild: GuildId,
  sum sum: Int,
  held held: Int,
  cap cap: Int,
) -> Result(Write, GuildResult) {
  use rank <- result.try(rank_at(facts, actor.rank_index))
  use <- within_the_bank(
    facts.bank,
    sum:,
    spent: used_today(facts.bank).money_taken,
    limit: rank.bank.money_limit,
  )
  use <- bool.guard(held + sum > cap, Error(guild_result.UnableToProcess))
  Ok(MoveMoney(guild:, held:, after: held + sum, delta: 0 - sum))
}

/// `sum` more on a day that has spent `spent` of the rank's daily `limit`, out of what the bank
/// holds: a withdrawal and a repair each count against a limit of their own.
fn within_the_bank(
  bank: BankFacts,
  sum sum: Int,
  spent spent: Int,
  limit limit: Int,
  then then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    limit != no_limit && spent + sum > limit,
    Error(guild_result.ExceededMoneyWithdrawLimitToday),
  )
  use <- bool.guard(
    sum > bank.money,
    Error(guild_result.InsufficientMoneyInGuild),
  )
  then()
}

/// The rank's bank values with `value` among them, refused when the store's signed column or the
/// client's ten tabs of six bits cannot hold it.
fn with_value(
  bank: store.RankBank,
  value: store.BankValue,
) -> Result(store.RankBank, GuildResult) {
  let #(number, most, set) = case value {
    store.TabRights(rights) -> #(
      rights,
      all_tab_rights,
      store.RankBank(..bank, tab_rights: rights),
    )
    store.MoneyLimit(limit) -> #(
      limit,
      no_limit,
      store.RankBank(..bank, money_limit: limit),
    )
    store.RepairLimit(limit) -> #(
      limit,
      no_limit,
      store.RankBank(..bank, repair_limit: limit),
    )
  }
  case number >= 0 && number <= most {
    True -> Ok(set)
    False -> Error(guild_result.UnableToProcess)
  }
}

/// Whether the named guild's kind has a bank, news and the rest a guild has. A guild that is
/// gone has no kind, and is refused as one the asker is not in.
fn holds_things(kind: Option(guild_kind.Kind)) -> Bool {
  option.map(kind, fn(kind) { kind.holds_things }) |> option.unwrap(True)
}

/// Whether the named guild's kind has what `change` is of. That 39 answers what a circle does
/// not have is the server's choice.
fn kind_has(kind: Option(guild_kind.Kind), change: GuildChange) -> Bool {
  case change {
    store.MoveMoney(..)
    | store.SetRankBank(..)
    | store.BuyTab(..)
    | store.NameTab(..)
    | store.MoveItem(..)
    | store.PayRepair(..)
    | store.SetFlags(..)
    | store.BuyPerk(..)
    | store.ActivatePerk(..)
    | store.SetBanner(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..) -> holds_things(kind)
    store.Join(..)
    | store.Leave(..)
    | store.Kick(..)
    | store.Disband(..)
    | store.AddRank(..)
    | store.RemoveRank(..)
    | store.ModifyRank(..)
    | store.RenameRank(..)
    | store.Promote(..)
    | store.Demote(..)
    | store.MakeLeader(..)
    | store.SetNote(..) -> True
  }
}

/// The actor's membership in the guild a change names.
fn own(facts: Facts, guild: GuildId) -> Result(Membership, GuildResult) {
  case facts.actor {
    Some(actor) if actor.guild == guild -> Ok(actor)
    Some(_) | None -> Error(guild_result.NotInThatGuild)
  }
}

/// The member of the guild that the change names.
fn named(facts: Facts, guild: GuildId) -> Result(Membership, GuildResult) {
  case facts.other {
    Some(target) if target.guild == guild -> Ok(target)
    Some(_) | None -> Error(guild_result.CharacterNotInYourGuild)
  }
}

fn needs(
  actor: Membership,
  bit: Int,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    !holds(actor.permissions, bit),
    Error(guild_result.RankLacksSufficientPermissions),
  )
  then()
}

fn leads(
  actor: Membership,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    actor.rank_index != leader_rank,
    Error(guild_result.RankLacksSufficientPermissions),
  )
  then()
}

/// Refuses a rank past the ten slots, which no client sends.
fn slot(
  rank_index: Int,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    rank_index < leader_rank || rank_index > last_rank_slot,
    Error(guild_result.UnableToProcess),
  )
  then()
}

/// Refuses a rank that is not below the asker's: the leader's always.
fn below(
  actor: Membership,
  rank_index: Int,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    rank_index <= actor.rank_index,
    Error(guild_result.CanOnlyModifyRanksBelowYours),
  )
  then()
}

fn slots(facts: Facts) -> List(Int) {
  list.map(facts.ranks, fn(rank) { rank.rank_index })
}

fn rank_at(
  facts: Facts,
  rank_index: Int,
) -> Result(store.GuildRank, GuildResult) {
  list.find(facts.ranks, fn(rank) { rank.rank_index == rank_index })
  |> result.replace_error(guild_result.UnableToProcess)
}

/// Refuses a name text rule 4 refuses, or one another rank of the guild has in any case.
fn rank_name(
  facts: Facts,
  rank_index: Int,
  name: String,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    !text_rule.rank_name_fits(name),
    Error(guild_result.InvalidRankName),
  )
  use <- bool.guard(
    list.any(facts.ranks, fn(rank) {
      rank.rank_index != rank_index
      && string.lowercase(rank.name) == string.lowercase(name)
    }),
    Error(guild_result.DuplicateRankName),
  )
  then()
}

/// Refuses a text its client text rule refuses: rule 14 for the message of the day, 17 for the
/// guild's information and 15 for a member's note, each with its own `most` units
/// (`0x1403e0b60`).
fn text_of(
  text: String,
  most: Int,
  line_breaks_allowed: Bool,
  refusal: GuildResult,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    !text_rule.fits(text:, least: 0, most:, line_breaks_allowed:),
    Error(refusal),
  )
  then()
}

fn joined(facts: Facts, guild: GuildId) -> Result(Write, GuildResult) {
  use <- bool.guard(
    option.is_some(facts.actor),
    Error(guild_result.AlreadyAMember),
  )
  // A guild that is gone has no kind, and its invite has run out.
  use kind <- result.try(option.to_result(
    facts.kind,
    guild_result.PendingInviteExpired,
  ))
  use <- bool.guard(
    facts.memberships >= kind.memberships,
    Error(kind.full_at_joining),
  )
  case facts.other {
    Some(inviter) if inviter.guild == guild -> {
      // The joiner reads the result, and the right it lacks is its inviter's.
      use <- bool.guard(
        !may_invite(permissions: inviter.permissions),
        Error(guild_result.PendingInviteExpired),
      )
      use <- bool.guard(
        facts.member_count >= kind.member_cap,
        Error(guild_result.CannotInviteGuildFull),
      )
      Ok(Insert(guild:, rank_index: joining_rank))
    }
    Some(_) | None -> Error(guild_result.PendingInviteExpired)
  }
}
