//// The reward properties the player holds: the integer allowances the client
//// reads (trading, bag and bank slots, contract slots and more), which the
//// server sends in 0x92C at world entry (`opcode.0x92c`) and checks a worn
//// bag's slot against (`inventory`). The values are the client's own rule over
//// the loaded RewardPropertyPremiumModifier and RewardProperty rows, so the
//// message and the check cannot differ.
////
//// ```
//// tables, premium system, tier ─▶ premium_values  ─▶ each integer property the tier gives, ascending id
//// tables, premium system, tier ─▶ item_allowances ─▶ the bag, bank bag and trading values, 0 when no row gives one
//// ```
////
//// - **The rule** (`opcode.0x92c.bag_slots`, `RewardPropertyPremiumModifier.
////   rewardPropertyId`): the rows of the property for the premium system at or
////   below the tier that carry up (flags bit 1) or sit at the tier add up, and
////   a row that names an entitlement adds to the most values only, so it adds
////   nothing to a current value.
//// - **The properties** are those with a counted row whose RewardProperty row
////   is an integer (type 1); each is sent with data 0 and no modifiers.
//// - **Gaps** for the coverage measure: the float-form properties (types 0 and
////   2) are not sent; rows with data other than 0 and modifiers are not read;
////   the premium systems and tiers other than Hybrid tier 1 are not played.

import genesis_prime/data/gap
import genesis_prime/data/message/reward_properties.{
  type RewardProperties, RewardProperties,
}
import genesis_prime/data/message/reward_property_entry.{RewardPropertyEntry}
import genesis_prime/data/message/reward_property_integer.{RewardPropertyInteger}
import genesis_prime/data/table/id.{RewardPropertyId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/reward_property as reward_property_table
import genesis_prime/data/table/reward_property_premium_modifier
import genesis_prime/shared/item/bank_place
import gleam/int
import gleam/list

/// The RewardProperty id of BagSlots (`AccountItemLib.CodeEnumRewardProperty.
/// BagSlots`): how many of the four bag slots of the character window are
/// unlocked.
const bag_slots_property = 26

/// The RewardProperty id of TradeskillMatStackLimit
/// (`AccountItemLib.CodeEnumRewardProperty.TradeskillMatStackLimit`): the most of one crafting
/// material the supply satchel holds.
const tradeskill_material_stack_limit_property = 25

/// The premium system whose rows the server reads: 1, Hybrid, the one the
/// client's start-up tier belongs to (`opcode.0x92c.bag_slots`).
pub const hybrid_system = 1

/// The premium tier sent to the client: 1, which the client shows as Signature
/// under the Hybrid system, as it shows its start-up tier 255
/// (lua.AccountItemLib.GetPremiumTier.users). The values below are those of this
/// tier.
pub const signature_tier = 1

/// The form of a property's value, decoded from RewardProperty's
/// rewardModifierValueTypeEnum: type 1 is the integer form the message writes;
/// 0 and 2 are float forms (`opcode.0x92c`, `RewardProperty.
/// rewardModifierValueTypeEnum`).
type ValueForm {
  IntegerForm
  FloatForm
  OtherForm(type_number: Int)
}

fn value_form(type_number: Int) -> ValueForm {
  case type_number {
    1 -> IntegerForm
    0 | 2 -> FloatForm
    other -> OtherForm(type_number: other)
  }
}

/// The flag of a premium modifier row that carries it up to every higher tier.
const carries_up_flag = 1

/// One reward property's current integer value; its data is 0.
pub type Value {
  Value(property_id: Int, value: Int)
}

/// The integer properties the premium system gives at the tier, in ascending
/// property id, each with its summed value: a property is given when at least
/// one of its rows counts, and it is an integer when its RewardProperty row has
/// the integer value type. A property with no counted row (an entitlement-only
/// row, or no row of the system) is left out.
pub fn premium_values(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> List(Value) {
  let counted =
    reward_property_premium_modifier.all(tables)
    |> list.filter(fn(row) { counts(row:, system:, tier:) })
  counted
  |> list.map(fn(row) { row.reward_property_id })
  |> list.unique
  |> list.sort(int.compare)
  |> list.filter(fn(property_id) { is_integer(tables:, property_id:) })
  |> list.map(fn(property_id) {
    Value(
      property_id:,
      value: list.fold(counted, 0, fn(sum, row) {
        case row.reward_property_id == property_id {
          True -> sum + row.modifier_value_int
          False -> sum
        }
      }),
    )
  })
}

/// Whether the row adds to a current value of its system at the tier: data 0, no
/// entitlement, and at the tier or carried up from below.
fn counts(
  row row: reward_property_premium_modifier.RewardPropertyPremiumModifier,
  system system: Int,
  tier tier: Int,
) -> Bool {
  row.premium_system_enum == system
  && row.reward_property_data == 0
  && row.entitlement_id_modifier_count == 0
  && row.tier <= tier
  && { row.tier == tier || int.bitwise_and(row.flags, carries_up_flag) != 0 }
}

/// Whether the RewardProperty row of the property has the integer value type,
/// the only form the message writes (`opcode.0x92c.bag_slots`).
fn is_integer(
  tables tables: table_store.Tables,
  property_id property_id: Int,
) -> Bool {
  case reward_property_table.get(tables:, id: RewardPropertyId(property_id)) {
    Ok(row) ->
      case value_form(row.reward_modifier_value_type_enum) {
        IntegerForm -> True
        FloatForm | OtherForm(..) -> False
      }
    Error(Nil) -> False
  }
}

/// The TradeskillMatStackLimit value at the tier: the most of one crafting material the supply
/// satchel holds (`0x14065d2f0`), 0 when no row gives one.
pub fn tradeskill_material_stack_limit(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(
    tables:,
    system:,
    tier:,
    property_id: tradeskill_material_stack_limit_property,
  )
}

/// What the tier's reward properties allow the player to do with held items.
pub type ItemAllowances {
  ItemAllowances(
    /// How many of the worn bag slots (equipped 17 to 20) may hold a bag (`0x1403b4dd0`).
    bag_slots: Int,
    /// How many of the bank bag slots (equipped 21 to 30) may hold a bag.
    bank_bag_slots: Int,
    /// Whether an item may go to another holder, as into the realm bank.
    trading: Bool,
    /// Whether a crafting material may go to another holder.
    material_trading: Bool,
    /// The usable slots of the account's realm bank, which its entitlements widen
    /// (genesis_prime/shared/item/bank_place `realm_bank_slots`).
    realm_bank_slots: Int,
  )
}

/// The item allowances of the premium system at the tier, for an account that holds
/// `extra_realm_bank_slots` of the entitlement SharedRealmBankSlots.
pub fn item_allowances(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
  extra_realm_bank_slots extra_realm_bank_slots: Int,
) -> ItemAllowances {
  let values = premium_values(tables:, system:, tier:)
  let value = fn(property_id) { sum_of(values:, property_id:) }
  ItemAllowances(
    bag_slots: value(bag_slots_property),
    bank_bag_slots: value(bank_bag_slots_property),
    trading: value(trading_property) > 0,
    material_trading: value(material_trading_property) > 0,
    realm_bank_slots: bank_place.realm_bank_slots(extra: extra_realm_bank_slots),
  )
}

/// The reward property BankSlots (`0x1403b11b0`).
const bank_bag_slots_property = 13

/// The reward property Trading (`0x14056a2b0`).
const trading_property = 14

/// The reward property TradeskillMatTrading (`0x14056a2b0`).
const material_trading_property = 12

/// The most contracts of one type a character holds at the tier: reward property 37, the
/// value the 0x92C carries, which the client's `ContractCanAccept` (`0x14048a2b0`) reads as
/// the limit. The server is fairly sure of it, but no live run has confirmed it.
pub fn contract_slots(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(tables:, system:, tier:, property_id: contract_slots_property)
}

/// The reward property whose value is the contract slots.
const contract_slots_property = 37

/// The points of reward property 31, which add to the decor a residence owns
/// (`0x1406aa5a0`), 0 when no row gives one.
pub fn owned_decor_reward(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(tables:, system:, tier:, property_id: owned_decor_property)
}

/// The RewardProperty id of CostumeSlots.
const costume_slots_property = 11

/// The costume slots open to a player: the premium system's at the tier sent to the client. The
/// client reads the number from 0x92C (`0x1403abfe0`).
pub fn costume_slots(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(tables:, system:, tier:, property_id: costume_slots_property)
}

/// The reward property a tier holds other than 0 to show the holomark's left and right marks
/// (`0x1406f9e90`).
const guild_holomark_property = 28

/// Whether the tier shows the holomark's left and right marks.
pub fn holomark_sides(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Bool {
  value_of(tables:, system:, tier:, property_id: guild_holomark_property) != 0
}

/// The reward property of the decor a residence owns.
const owned_decor_property = 31

/// The sum of the tier's values of one property, 0 when no row gives one.
fn value_of(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
  property_id property_id: Int,
) -> Int {
  sum_of(values: premium_values(tables:, system:, tier:), property_id:)
}

/// The most auctions the premium system lets a character list at once at the tier.
pub fn auction_listing_limit(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(tables:, system:, tier:, property_id: auction_listings_property)
}

/// The most auctions the premium system lets a character lead at once at the tier.
pub fn auction_bid_limit(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(tables:, system:, tier:, property_id: auction_bids_property)
}

/// The reward properties AuctionBids and AuctionListings.
const auction_bids_property = 16

const auction_listings_property = 17

/// The most commodity orders of one side the premium system lets a character hold at the tier.
pub fn commodity_order_limit(
  tables tables: table_store.Tables,
  system system: Int,
  tier tier: Int,
) -> Int {
  value_of(tables:, system:, tier:, property_id: commodity_orders_property)
}

/// The reward property CommodityOrders (the client's window counts the orders of each side
/// against it).
const commodity_orders_property = 15

/// The sum of the property's values among these, 0 when it has none.
fn sum_of(values values: List(Value), property_id property_id: Int) -> Int {
  values
  |> list.filter(fn(value) { value.property_id == property_id })
  |> list.fold(0, fn(sum, value) { sum + value.value })
}

/// The 0x92C body for the values: one entry for each, data 0, no modifiers.
pub fn message(values values: List(Value)) -> RewardProperties {
  RewardProperties(
    properties: list.map(values, fn(value) {
      RewardPropertyEntry(
        property_id: value.property_id,
        data: 0,
        value: RewardPropertyInteger(value: value.value),
        modifiers: [],
      )
    }),
  )
}

/// What the reward properties do not do that the client's tables ask for.
pub fn gaps() -> List(gap.Entry) {
  let area = "Reward properties"
  let float_form = fn(name) {
    gap.Entry(
      area:,
      missing: name
        <> " has a float value in the client's table, which the message does not write; no client code reads it from the player's map at the Hybrid tiers",
    )
  }
  let unread = fn(name) {
    gap.Entry(
      area:,
      missing: name
        <> " is sent with its table value, but no client code that reads the player's map for it was found",
    )
  }
  list.flatten([
    list.map(
      [
        "CurrencyType", "RewardTrackType", "OmniBits", "Reputation",
        "RestXpAccrual", "RestXpCap", "WakeHereCooldown", "OmnibitCap",
        "WorldPvpPrestigeBonus",
      ],
      float_form,
    ),
    [
      gap.Entry(
        area:,
        missing: "AccountCurrency has a float value in the client's table, which the message does not write; the client reads it from the player's map as the essence bonus on a currency gain (`0x1403ac0e0`), so the Hybrid tier 1 rows 227 to 230 give a 50% bonus on currencies 15 to 18 that the server neither pays nor tells",
      ),
    ],
    list.map(
      ["CircleMembershipUnlimited", "CharacterSlots", "WorldPvpPrestigeCap"],
      unread,
    ),
    [
      gap.Entry(
        area:,
        missing: "a premium tier other than Hybrid tier 1 is never sent: there is no per-account tier, and the VIP systems and tiers 2 and 3 are not played",
      ),
      gap.Entry(
        area:,
        missing: "modifiers on a property, which the client reads with a kind and data whose use was not traced, are not sent, and rows with data other than 0 are not read",
      ),
      gap.Entry(
        area:,
        missing: "MoneyTradeLimit, which the client reads for the money a trade may hold, has no Hybrid row and so is not sent",
      ),
    ],
  ])
}
