//// An SVG attribute whose value is a whole number, for the pictures and charts
//// the Overview draws.

import gleam/int
import lustre/attribute.{type Attribute}

/// The attribute `name` set to the whole number `value`.
pub fn whole(name: String, value: Int) -> Attribute(message) {
  attribute.attribute(name, int.to_string(value))
}
