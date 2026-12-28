-- Ricochet (Spell4Base 25626) gives its 20 Volatility through a spell no ability row of
-- the client starts, so the server casts it: the hidden 35741 (row 72569, +20 of vital 6
-- behind prerequisite 903, in combat) at the ability's one go, as its tooltip promises
-- (text 361760, "generate $(eff=72569.data02rawint) Volatility"). That the go is the moment is the
-- server's choice, to correct against a retail recording: bezgelor
-- (github.com/jrimmer/bezgelor, designed_links.ex) starts 35741 when the ability
-- executes, from player reports. One gain for each cast, not for each bounce.

insert into server_proxy (spell4_base_id, phase, spell4_id, source) values
  (25626, 0, 35741, 'server_choice');
