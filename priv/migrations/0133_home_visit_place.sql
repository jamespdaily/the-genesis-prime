-- A saved place in the Skyplot can lie in another player's home, so the instance beside it names
-- the residence visited. Only the comment changes.
comment on column "character".character.copy_instance is
  'The map instance the saved place lies in. In a dungeon: the character''s own id alone, the group''s id below zero in a group. In the Skyplot: the id of the visited residence, with no foreign key, since the home can be deleted while the visitor is away. NULL on the character''s own plot and in any other world.';
