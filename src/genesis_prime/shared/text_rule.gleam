//// What the client's text rules (`InitTextRules 0x1403e0b60`, `CheckTextRule 0x1403e1170`) call a
//// letter, for the rules that check a name or a channel's name against it.

/// The Latin-1 and Latin Extended letters of the client's list, beyond A to Z and a to z
/// (`IsTextRuleLetter 0x1403e09d0`).
pub const listed_letters =
  "ÀÁÂÄÆÇÈÉÊËÌÍÎÏÑÒÓÔÖÙÚÛÜÝßàáâäæçèéêëìíîïñòóôöùúûüýÿŒœŸ"
