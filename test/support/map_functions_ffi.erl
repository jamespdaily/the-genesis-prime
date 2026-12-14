-module(map_functions_ffi).
-export([functions/1]).

%% The functions of a compiled module, as the name and arity of each, whether or not they are exported.
functions(Module) ->
    M = binary_to_atom(Module),
    {module, M} = code:ensure_loaded(M),
    [{atom_to_binary(F), A} || {F, A} <- M:module_info(functions)].
