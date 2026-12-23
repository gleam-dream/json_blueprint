-module(json_blueprint_ffi).
-export([coerce/1, utf8_byte_size_exceeds/2]).

coerce(X) -> X.

utf8_byte_size_exceeds(Source, Max) when is_binary(Source) ->
    byte_size(Source) > Max.
