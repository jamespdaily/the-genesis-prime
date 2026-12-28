%% The calls of `tools/coverage/gaps` that Gleam cannot write.
-module(coverage_gaps_ffi).
-export([gaps_of/1, once/1]).

%% Calls `gaps()` of a module by its Gleam name, such as `bots/quest_walk`. The names come from
%% the repository's source files, so the atoms made are bounded by its modules.
gaps_of(Module) ->
    Name = binary:replace(Module, <<"/">>, <<"@">>, [global]),
    (binary_to_atom(Name)):gaps().

%% Find's value, found at the first call in the VM and kept for the later ones. A second caller
%% waits for the first, and a test's deadline does not count the time, as for the one-time builds
%% of the tests (open_wait_ffi).
once(Find) ->
    case persistent_term:get(?MODULE, none) of
        none ->
            open_wait_ffi:reported(build, <<"the modules with gaps">>, fun() ->
                local_lock_ffi:with_lock(?MODULE, fun() -> found(Find) end)
            end);
        Found ->
            Found
    end.

%% The kept value, found now when no caller has found it while this one waited.
found(Find) ->
    case persistent_term:get(?MODULE, none) of
        none ->
            Found = Find(),
            persistent_term:put(?MODULE, Found),
            Found;
        Found ->
            Found
    end.
