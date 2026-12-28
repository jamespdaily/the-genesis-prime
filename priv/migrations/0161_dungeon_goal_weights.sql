-- What one death of each creature a named goal counts is worth, in the order of
-- `creature_ids`. The creatures are the client's (a goal's TargetGroup) and a weight may be
-- another server's, so the weights have a source of their own. A goal with no weights counts
-- each death as 1.

alter table content.dungeon_goal
  add column creature_weights integer[],
  add column weight_source text,
  add constraint dungeon_goal_weight_source_is_a_content_source
    foreign key (weight_source) references content.content_source (name),
  add constraint dungeon_goal_weights_have_their_source check (
    (creature_weights is null) = (weight_source is null)),
  add constraint dungeon_goal_each_creature_has_its_weight check (
    creature_weights is null
    or (kind = 'named' and cardinality(creature_weights) = cardinality(creature_ids))),
  -- A null is named, because `0 < all` of an array with a null is null, which a check takes.
  add constraint dungeon_goal_weights_are_positive check (
    0 < all (creature_weights) and array_position(creature_weights, null) is null);
