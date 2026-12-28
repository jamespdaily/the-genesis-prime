%% The calls of `tools/coverage/gaps` that Gleam cannot write.
-module(coverage_gaps_ffi).
-export([gaps_of/1, at_once/2, once/1]).

%% Calls `gaps()` of a module by its Gleam name, such as `bots/quest_walk`. The names come from
%% the repository's source files, so the atoms made are bounded by its modules.
gaps_of(Module) ->
    Name = binary:replace(Module, <<"/">>, <<"@">>, [global]),
    (binary_to_atom(Name)):gaps().

%% Fun of each item, each in a process of its own, in the items' order. A Fun that crashes
%% crashes the caller with its reason.
at_once(Items, Fun) ->
    Started = [spawn_monitor(fun() -> exit({made, Fun(Item)}) end) || Item <- Items],
    [
        receive
            {'DOWN', Monitor, process, _, {made, Made}} -> Made;
            {'DOWN', Monitor, process, _, Reason} -> error(Reason)
        end
     || {_, Monitor} <- Started
    ].

%% Make's value, made at the first call in the VM and kept for the later ones.
once(Make) ->
    case persistent_term:get(?MODULE, none) of
        none ->
            Made = Make(),
            persistent_term:put(?MODULE, Made),
            Made;
        Made ->
            Made
    end.
