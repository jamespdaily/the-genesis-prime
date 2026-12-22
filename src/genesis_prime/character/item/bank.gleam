//// The two banks: the character's own (location 2) and the realm bank the characters of an
//// account share (location 10). The client opens a bank window itself after its 0x7ea of
//// kind 66 or 67 (genesis_prime/character/interaction), and an item moves into or out of a
//// bank only while its window is open (genesis_prime/character/item/inventory).

/// The bank whose window the player has open and whose banker is in reach.
pub type Kind {
  /// The character's own bank.
  CharacterBank
  /// The account's shared realm bank.
  RealmBank
}

/// The location of the character's own bank.
pub const bank_location = 2

/// The location of the realm bank (`player.realm_bank_capacity`).
pub const realm_bank_location = 10

/// The account entitlement without which the realm bank has no slot,
/// SharedRealmBankUnlock (`player.realm_bank_capacity`).
pub const realm_bank_unlock_entitlement_id = 74

/// The slots of the realm bank of an account that holds the unlock and no
/// SharedRealmBankSlots entitlement (`player.realm_bank_capacity`).
pub const realm_bank_usable_slots = 20
