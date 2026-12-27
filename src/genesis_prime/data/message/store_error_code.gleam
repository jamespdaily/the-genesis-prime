//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of StoreErrorCode that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type StoreErrorCode {
  /// The value 0, the fact file's `StorefrontLib.CodeEnumStoreError`.
  CatalogUnavailable
  /// The value 1, the fact file's `StorefrontLib.CodeEnumStoreError`.
  StoreDisabled
  /// The value 2, the fact file's `StorefrontLib.CodeEnumStoreError`.
  InvalidOffer
  /// The value 3, the fact file's `StorefrontLib.CodeEnumStoreError`.
  InvalidPrice
  /// The value 4, the fact file's `StorefrontLib.CodeEnumStoreError`.
  GenericFail
  /// The value 5, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PurchasePending
  /// The value 6, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentGeneral
  /// The value 7, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentCardExpired
  /// The value 8, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentCardDeclined
  /// The value 9, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentBillingAddress
  /// The value 10, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentInsufficientFunds
  /// The value 11, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentMethodNotFound
  /// The value 12, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentNoSavedMethod
  /// The value 13, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentMinAmount
  /// The value 14, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentProvider
  /// The value 15, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PaymentFraud
  /// The value 16, the fact file's `StorefrontLib.CodeEnumStoreError`.
  PurchaseVelocityLimit
  /// The value 17, the fact file's `StorefrontLib.CodeEnumStoreError`.
  MissingItemEntitlement
  /// The value 18, the fact file's `StorefrontLib.CodeEnumStoreError`.
  IneligibleGiftRecipient
  /// The value 19, the fact file's `StorefrontLib.CodeEnumStoreError`.
  CannotUseOffer
  /// The value 20, the fact file's `StorefrontLib.CodeEnumStoreError`.
  MissingEntitlement
  /// The value 21, the fact file's `StorefrontLib.CodeEnumStoreError`.
  CannotGiftOffer
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: StoreErrorCode) -> Int {
  case value {
    CatalogUnavailable -> 0
    StoreDisabled -> 1
    InvalidOffer -> 2
    InvalidPrice -> 3
    GenericFail -> 4
    PurchasePending -> 5
    PaymentGeneral -> 6
    PaymentCardExpired -> 7
    PaymentCardDeclined -> 8
    PaymentBillingAddress -> 9
    PaymentInsufficientFunds -> 10
    PaymentMethodNotFound -> 11
    PaymentNoSavedMethod -> 12
    PaymentMinAmount -> 13
    PaymentProvider -> 14
    PaymentFraud -> 15
    PurchaseVelocityLimit -> 16
    MissingItemEntitlement -> 17
    IneligibleGiftRecipient -> 18
    CannotUseOffer -> 19
    MissingEntitlement -> 20
    CannotGiftOffer -> 21
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> StoreErrorCode {
  case number {
    0 -> CatalogUnavailable
    1 -> StoreDisabled
    2 -> InvalidOffer
    3 -> InvalidPrice
    4 -> GenericFail
    5 -> PurchasePending
    6 -> PaymentGeneral
    7 -> PaymentCardExpired
    8 -> PaymentCardDeclined
    9 -> PaymentBillingAddress
    10 -> PaymentInsufficientFunds
    11 -> PaymentMethodNotFound
    12 -> PaymentNoSavedMethod
    13 -> PaymentMinAmount
    14 -> PaymentProvider
    15 -> PaymentFraud
    16 -> PurchaseVelocityLimit
    17 -> MissingItemEntitlement
    18 -> IneligibleGiftRecipient
    19 -> CannotUseOffer
    20 -> MissingEntitlement
    21 -> CannotGiftOffer
    other -> Other(other)
  }
}
