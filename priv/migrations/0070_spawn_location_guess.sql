-- Marks the rows of `spawn` that a quest giver import stood at the first of several positions.
--
-- A retail page lists one location when the creature stands in one place and several when it
-- stands in several, and the page's first location does not say which of them a given creature
-- of the world stands at. The import stands the creature at the first location anyway, so that
-- row is a server guess: `location_guess_of` holds how many locations the page lists, and the
-- row reads "location 1 of N". A row of a page of one location holds none.
--
-- Only a row an import wrote may hold it: the world database and a hand-written row state
-- their place themselves.

alter table spawn
  add column location_guess_of integer,
  add constraint spawn_a_location_guess_is_two_or_more
    check (location_guess_of is null or location_guess_of >= 2),
  add constraint spawn_only_a_run_row_has_a_location_guess
    check (location_guess_of is null or import_id is not null);
comment on column spawn.location_guess_of is 'How many locations the retail page lists when the row stands at the first of them, a server guess ("location 1 of N"); none when the page lists one.';
