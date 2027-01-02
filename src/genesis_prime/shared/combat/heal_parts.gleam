//// What a heal of a player's vital comes to, as the cast tells it to the client and as the
//// life raises the vital (genesis_prime/unit/life/heal_split works the parts out).

import gleam/option.{type Option, None, Some}

/// A heal worked out: `amount` is what the client is told, `shield` and `health` are what
/// each vital rises by and `overheal` is the rest.
pub type Split {
  Split(amount: Int, shield: Int, health: Int, overheal: Int)
}

/// The split of a multi-heal's extra heal, none for one the heal multipliers left at 0.
pub fn extra(split split: Split) -> Option(Split) {
  case split.amount {
    0 -> None
    _ -> Some(split)
  }
}

/// What a heal and the extra heal of its multi-heal come to together, for a life that
/// raises its vitals once by both.
pub fn total(split split: Split, extra extra: Option(Split)) -> Split {
  case extra {
    Some(extra) ->
      Split(
        amount: split.amount + extra.amount,
        shield: split.shield + extra.shield,
        health: split.health + extra.health,
        overheal: split.overheal + extra.overheal,
      )
    None -> split
  }
}
