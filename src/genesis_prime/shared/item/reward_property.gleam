//// The reward properties the player holds: the integer values the client
//// reads for the bag slots it unlocks, which the server sends in 0x92C at
//// world entry (`opcode.0x92c`) and checks a worn bag's slot against
//// (`inventory`). The values are the client's own rule over the loaded
//// RewardPropertyPremiumModifier rows, so the message and the check cannot
//// differ.
////
//// ```
//// tables, premium system, tier ─▶ premium_values ─▶ BagSlots, then BankSlots
//// tables, premium system, tier ─▶ bag_slots      ─▶ the BagSlots value, 0 when no row gives one
//// ```
////
//// - **The rule** (`opcode.0x92c.bag_slots`, `RewardPropertyPremiumModifier.
////   rewardPropertyId`): the rows of the property for the premium system at or
////   below the tier that carry up (flags bit 1) or sit at the tier add up, and
////   a row that names an entitlement adds to the most values only, so it adds
////   nothing to a current value.
//// - **Two properties** are sent: BagSlots (26) and BankSlots (13), both
////   integers with data 0. The other properties of the tier turn on client
////   features the server does not serve; each joins the message in the step
////   that serves its feature.

import genesis_prime/data/gap
import genesis_prime/data/message/reward_properties.{
  type RewardProperties, RewardProperties,
}
import genesis_prime/data/message/reward_property_entry.{RewardPropertyEntry}
import genesis_prime/data/message/reward_property_integer.{RewardPropertyInteger}
import genesis_prime/data/table/loader/store as table_store
import gleam/int
import gleam/list

/// The premium system whose rows the server reads: 1, Hybrid, the one the
/// client's start-up tier belongs to (`opcode.0x92c.bag_slots`).
pub const hybrid_system = 1

/// The premium tier sent to the client: 1, which the client shows as Signature
/// under the Hybrid system, as it shows its start-up tier 255
/// (lua.AccountItemLib.GetPremiumTier.users). The values below are those of this
/// tier.
pub const signature_tier = 1

/// One reward property's current integer value; its data is 0.
pub type Value {
  Value(property_id: Int, value: Int)
}

/// A stub: every property id from 1 to 39 with the value -1.
pub fn premium_values(
  tables _tables: table_store.Tables,
  system _system: Int,
  tier _tier: Int,
) -> List(Value) {
  int.range(from: 1, to: 40, with: [], run: fn(all, id) { [id, ..all] })
  |> list.reverse
  |> list.map(fn(property_id) { Value(property_id:, value: -1) })
}

/// A stub: 0.
pub fn bag_slots(
  tables _tables: table_store.Tables,
  system _system: Int,
  tier _tier: Int,
) -> Int {
  0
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
  []
}
