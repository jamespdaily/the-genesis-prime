//// The reward properties a premium tier gives (`genesis_prime/shared/item/reward_property`).
//// Expected values come from these places.
//// - `opcode.0x92c.bag_slots`: the value of a reward property is the sum of the
////   RewardPropertyPremiumModifier rows of the property whose premiumSystemEnum is
////   the system and whose tier is at or below the player's, counting a row below
////   the tier only when its flags hold bit 1 (it carries up), and counting a row
////   that names an entitlement (entitlementIdModifierCount above 0) for the
////   "most" values only, so it adds nothing to a current value. A property is
////   given when one of its rows counts.
//// - `RewardProperty.rewardModifierValueTypeEnum`: type 1 is the integer form,
////   the only form 0x92c is written in here; 0 and 2 are float forms.
//// - `AccountItemLib.CodeEnumRewardProperty.names`: the property names below.
//// - The rows are the client's own (`table_rows -- RewardPropertyPremiumModifier`,
////   the fixture `RewardPropertyPremiumModifier.tsv`), each named by its ID in
////   the test that uses it. The readers of 14, 12 and 21 are `0x1403a6930`,
////   `0x1403a69b0` and `0x14075c2a0`; BagSlots and BankSlots are read by
////   `0x1403b4dd0` and `0x1403b4d60`.

import genesis_prime/shared/item/reward_property.{Value}
import gleam/list
import gleam/string
import support/fixture_tables
import tools/coverage/gaps
import tools/owned_test
import unitest

fn values(system system: Int, tier tier: Int) -> List(reward_property.Value) {
  reward_property.premium_values(
    tables: fixture_tables.shared(),
    system:,
    tier:,
  )
}

/// The value of the property in the list, `Error` when the list has none.
fn value_of(
  values values: List(reward_property.Value),
  property_id property_id: Int,
) -> Result(Int, Nil) {
  list.find(values, fn(value) { value.property_id == property_id })
  |> result_value
}

fn result_value(found: Result(reward_property.Value, Nil)) -> Result(Int, Nil) {
  case found {
    Ok(Value(value:, ..)) -> Ok(value)
    Error(Nil) -> Error(Nil)
  }
}

fn hybrid_tier_1(property_id property_id: Int) -> Result(Int, Nil) {
  value_of(values: values(system: 1, tier: 1), property_id:)
}

pub fn hybrid_tier_1_gives_each_integer_property_its_rows_value_test() -> Nil {
  use <- owned_test.run(10_000)
  let expected = [
    #(
      11,
      4,
      "CostumeSlots: row 21 at tier 0 carries up; row 22 names an entitlement",
    ),
    #(12, 1, "TradeskillMatTrading: row 24 carries up"),
    #(
      13,
      2,
      "BankSlots: row 31 at the tier; row 30 does not carry; row 67 names an entitlement",
    ),
    #(14, 1, "Trading: row 60 carries up"),
    #(
      15,
      30,
      "CommodityOrders: row 44 at the tier; row 41 does not carry; rows 42 and 43 name entitlements",
    ),
    #(16, 30, "AuctionBids: row 49 at the tier; row 46 does not carry"),
    #(17, 30, "AuctionListings: row 53 at the tier; row 50 does not carry"),
    #(18, 1, "AuctionAccess: row 54 carries up"),
    #(19, 1, "CommodityAccess: row 58 carries up"),
    #(
      21,
      1,
      "GuildCreateOrInviteAccess: row 69 at the tier; row 68 names an entitlement",
    ),
    #(
      23,
      1,
      "CircleMembershipUnlimited: row 80 at the tier; row 76 names an entitlement",
    ),
    #(25, 250, "TradeskillMatStackLimit: row 85 carries up"),
    #(26, 4, "BagSlots: row 109 carries up"),
    #(28, 1, "GuildHolomarkUnlimited: row 115 carries up"),
    #(29, 2, "CharacterSlots: row 117 carries up; row 118 names an entitlement"),
    #(35, 5, "WorldPvpPrestigeCap: row 221 carries up"),
    #(37, 4, "ActiveContractSlots: row 226 at the tier; row 225 does not carry"),
  ]
  assert values(system: 1, tier: 1)
    == list.map(expected, fn(row) { Value(property_id: row.0, value: row.1) })
    as "the integer properties with a counted row, ascending by id, one value each"
}

pub fn trading_is_one_from_hybrid_row_60_and_vip_row_63_test() -> Nil {
  use <- owned_test.run(10_000)
  assert value_of(values: values(system: 1, tier: 0), property_id: 14) == Ok(1)
    as "row 60 (Hybrid tier 0) carries up to tier 0"
  assert hybrid_tier_1(14) == Ok(1) as "row 60 carries up to tier 1"
  assert value_of(values: values(system: 2, tier: 1), property_id: 14) == Ok(1)
    as "row 63 (VIP tier 1)"
}

pub fn active_contract_slots_is_three_at_tier_0_and_four_at_tier_1_test() -> Nil {
  use <- owned_test.run(10_000)
  assert value_of(values: values(system: 1, tier: 0), property_id: 37) == Ok(3)
    as "row 225 (tier 0)"
  assert hybrid_tier_1(37) == Ok(4)
    as "row 226 (tier 1); row 225 has no carry flag, so tier 1 is not 3 + 4"
}

pub fn bag_slots_is_four_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(26) == Ok(4) as "BagSlots: row 109"
}

pub fn bank_slots_is_two_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(13) == Ok(2) as "BankSlots: row 31"
}

pub fn costume_slots_is_four_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(11) == Ok(4) as "CostumeSlots: row 21"
}

pub fn tradeskill_material_trading_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(12) == Ok(1) as "TradeskillMatTrading: row 24"
}

pub fn commodity_orders_is_thirty_not_three_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(15) == Ok(30)
    as "CommodityOrders: row 44 at tier 1; row 41 (3, tier 0) does not carry up"
}

pub fn auction_bids_is_thirty_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(16) == Ok(30) as "AuctionBids: row 49"
}

pub fn auction_listings_is_thirty_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(17) == Ok(30) as "AuctionListings: row 53"
}

pub fn auction_access_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(18) == Ok(1) as "AuctionAccess: row 54"
}

pub fn commodity_access_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(19) == Ok(1) as "CommodityAccess: row 58"
}

pub fn guild_create_or_invite_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(21) == Ok(1)
    as "GuildCreateOrInviteAccess: row 69 (row 68 names an entitlement)"
}

pub fn circle_membership_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(23) == Ok(1)
    as "CircleMembershipUnlimited: row 80 (row 76 names an entitlement)"
}

pub fn tradeskill_material_stack_limit_is_250_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(25) == Ok(250) as "TradeskillMatStackLimit: row 85"
}

pub fn guild_holomark_unlimited_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(28) == Ok(1) as "GuildHolomarkUnlimited: row 115"
}

pub fn character_slots_is_two_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(29) == Ok(2)
    as "CharacterSlots: row 117 (row 118 names an entitlement)"
}

pub fn world_pvp_prestige_cap_is_five_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(35) == Ok(5) as "WorldPvpPrestigeCap: row 221"
}

pub fn a_property_whose_only_row_names_an_entitlement_is_not_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  let sent = values(system: 1, tier: 1)
  assert value_of(values: sent, property_id: 31) == Error(Nil)
    as "ExtraDecorSlots: row 136 only, and it names an entitlement, so it adds nothing to a current value"
  assert value_of(values: sent, property_id: 20) == Error(Nil)
    as "MoneyTradeLimit: rows 66 and 123 belong to VIP, so Hybrid has no row"
  assert value_of(values: sent, property_id: 30) == Error(Nil)
    as "property 30 has no Hybrid row"
}

pub fn a_float_form_property_is_not_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  let sent = values(system: 1, tier: 1)
  let float_form = [2, 4, 5, 7, 9, 10, 27, 33, 34, 38, 39]
  assert list.filter(float_form, fn(property_id) {
      value_of(values: sent, property_id:) != Error(Nil)
    })
    == []
    as "properties 5, 9, 10, 27, 33 and 34 have a counted Hybrid row (218, 2, 8, 120, 217, 219) but their RewardProperty type is 0 or 2, a float form the message does not write; property 38 (RotationEssences) has no RewardPropertyPremiumModifier row at all, so the multiplier on a rotation essence reward stays 1.0"
}

pub fn a_row_below_the_tier_adds_only_when_it_carries_up_test() -> Nil {
  use <- owned_test.run(10_000)
  assert hybrid_tier_1(15) == Ok(30)
    as "property 15: row 41 at tier 0 has no carry flag, so tier 1 is 30, not 33"
  assert hybrid_tier_1(26) == Ok(4)
    as "property 26: row 109 at tier 0 carries up, so tier 1 is 4, not 8"
  assert value_of(values: values(system: 1, tier: 0), property_id: 15) == Ok(3)
    as "at tier 0 row 41 counts"
}

pub fn bag_slots_is_the_bag_slots_value_of_the_message_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  list.each([#(1, 0), #(1, 1), #(2, 0), #(2, 1)], fn(case_) {
    let #(system, tier) = case_
    assert Ok(
        reward_property.item_allowances(
          tables:,
          system:,
          tier:,
          extra_realm_bank_slots: 0,
        ).bag_slots,
      )
      == value_of(values: values(system:, tier:), property_id: 26)
      as "the worn-bag check and 0x92C read the same value of property 26"
  })
}

pub fn coverage_lists_the_reward_property_gaps_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let printed =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Reward properties" })
    |> list.map(fn(entry) { entry.missing })
  // `AccountItemLib.CodeEnumRewardProperty.names`: the ten float-form properties
  // of RewardProperty types 0 and 2, which the codec does not write.
  let float_form = [
    "CurrencyType", "RewardTrackType", "OmniBits", "Reputation", "RestXpAccrual",
    "RestXpCap", "WakeHereCooldown", "OmnibitCap", "WorldPvpPrestigeBonus",
    "AccountCurrency",
  ]
  list.each(float_form, fn(name) {
    assert list.count(printed, string.contains(_, name)) == 1
      as { name <> " (float form) is one gap with its reason" }
  })
  // TradeskillMatStackLimit is read by the supply satchel's window (`0x14065d2f0`), so it is
  // no gap.
  assert list.count(printed, string.contains(_, "TradeskillMatStackLimit")) == 0
    as "TradeskillMatStackLimit has a client reader and is no gap"
  // The three sent properties no client code reads from the player map.
  list.each(
    ["CircleMembershipUnlimited", "CharacterSlots", "WorldPvpPrestigeCap"],
    fn(name) {
      assert list.count(printed, string.contains(_, name)) == 1
        as {
          name
          <> " has one gap saying no reader was found and that it is still sent"
        }
    },
  )
  list.each(
    [
      "a premium tier other than Hybrid",
      "modifiers",
      "MoneyTradeLimit",
      "per-account tier",
      "player block",
    ],
    fn(words) {
      assert list.any(printed, string.contains(_, words))
        as { words <> " is a stated gap" }
    },
  )
}
