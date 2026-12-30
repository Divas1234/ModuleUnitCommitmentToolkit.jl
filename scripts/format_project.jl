#!/usr/bin/env julia

# Compatibility wrapper: delegate to formatter/format.jl.
include(joinpath(@__DIR__, "..", "formatter", "format.jl"))
main(ARGS)
