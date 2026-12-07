# Helpers shared by the command-line scripts: settings are read from environment
# variables, which is convenient for cluster jobs.

using LeaguePhaseDraw

"Value of the environment variable `name`, parsed as `T`, or `default`."
setting(name::AbstractString, default::AbstractString) = get(ENV, name, default)
setting(name::AbstractString, default::T) where {T<:Integer} = parse(T, get(ENV, name, string(default)))
setting(name::AbstractString, default::Bool) = lowercase(get(ENV, name, string(default))) in ("1", "true", "yes")

"Competition named by `COMPETITION`: a bundled key or the path of a TOML file."
function competition_from_env()
    name = setting("COMPETITION", "ucl_2024_25")
    return isfile(name) ? load_competition(name) : competition(name)
end

"Solver named by `SOLVER`: `HiGHS` (default) or `Gurobi`."
function solver_from_env()
    name = lowercase(setting("SOLVER", "HiGHS"))
    name == "highs" && return HiGHSSolver()
    name == "gurobi" && return GurobiSolver()
    error("unknown SOLVER \"$name\": expected HiGHS or Gurobi")
end
