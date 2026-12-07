# Competitions: a format, the teams in their pots, and the draw rules.

"A team, identified by its `name`, with the `association` (country) it belongs to."
struct Team
    name::String
    association::String
end

"""
    AssociationRules(; forbid_same_association = true, max_opponents_per_association = 2)

Draw rules about associations: whether two teams of the same association may be
drawn against each other, and the maximum number of opponents a team may have
from any single association (`nothing` for no limit).
"""
Base.@kwdef struct AssociationRules
    forbid_same_association::Bool = true
    max_opponents_per_association::Union{Nothing,Int} = 2
end

"""
    Competition(pots, opponents_per_pot; key, name, kwargs...)

A competition to draw: `pots[x]` lists the teams of pot `x`.

# Keyword arguments
- `key`: short identifier used in file names, e.g. `"ucl_2024_25"`.
- `name`: full name; defaults to `key`.
- `home_away_rule`: a [`HomeAwayRule`](@ref); by default [`BalancedPerPot`](@ref)
  when `opponents_per_pot` is even and [`BalancedPerPotPair`](@ref) otherwise.
- `association_rules`: an [`AssociationRules`](@ref).
- `forbidden_matchups`: pairs of team names that may not meet.
- `ratings`: strength ratings, e.g. `Dict("elo" => [...])`, indexed like the teams.

Teams are numbered pot by pot, as described in [`Format`](@ref).
"""
struct Competition{R<:HomeAwayRule}
    key::String
    name::String
    format::Format
    teams::Vector{Team}
    home_away_rule::R
    association_rules::AssociationRules
    forbidden::BitMatrix
    ratings::Dict{String,Vector{Float64}}
    # Derived data, precomputed once.
    pot_groups::Vector{Vector{Int}}
    group_of_pot::Vector{Int}
    associations::Vector{String}
    association_of::Vector{Int}
    association_members::Vector{Vector{Int}}
end

function Competition(
    pots::AbstractVector{<:AbstractVector{Team}},
    opponents_per_pot::Integer;
    key::AbstractString,
    name::AbstractString = key,
    home_away_rule::Union{Nothing,HomeAwayRule} = nothing,
    association_rules::AssociationRules = AssociationRules(),
    forbidden_matchups = Tuple{String,String}[],
    ratings::AbstractDict = Dict{String,Vector{Float64}}(),
)
    isempty(pots) && throw(ArgumentError("a competition needs at least one pot"))
    allequal(length.(pots)) || throw(ArgumentError(
        "all pots must have the same size, got sizes $(length.(pots))",
    ))
    format = Format(length(pots), length(first(pots)), opponents_per_pot)
    rule = something(home_away_rule, default_home_away_rule(format))
    check_rule(rule, format)

    teams = reduce(vcat, pots)
    names = [team.name for team in teams]
    allunique(names) || throw(ArgumentError("team names must be unique"))
    n = nteams(format)

    index = Dict(name => i for (i, name) in enumerate(names))
    forbidden = falses(n, n)
    for (a, b) in forbidden_matchups
        haskey(index, a) && haskey(index, b) || throw(ArgumentError(
            "unknown team in forbidden matchup ($a, $b)",
        ))
        forbidden[index[a], index[b]] = forbidden[index[b], index[a]] = true
    end

    for (rating, values) in ratings
        length(values) == n || throw(ArgumentError(
            "rating \"$rating\" has $(length(values)) values for $n teams",
        ))
    end

    groups = pot_groups(rule, format)
    group_of_pot = zeros(Int, format.npots)
    for (g, group) in enumerate(groups), pot in group
        group_of_pot[pot] = g
    end

    associations = unique(team.association for team in teams)
    association_index = Dict(a => i for (i, a) in enumerate(associations))
    association_of = [association_index[team.association] for team in teams]
    association_members = [findall(==(a), association_of) for a in eachindex(associations)]

    return Competition(
        String(key), String(name), format, teams, rule, association_rules, forbidden,
        Dict{String,Vector{Float64}}(String(r) => Float64.(v) for (r, v) in ratings),
        groups, group_of_pot, associations, association_of, association_members,
    )
end

nteams(competition::Competition) = nteams(competition.format)
nmatchdays(competition::Competition) = nmatchdays(competition.format)
nmatches(competition::Competition) = nmatches(competition.format)

"Number of home matches a team plays against the pots of group `group`."
function home_quota(competition::Competition, group::Integer)
    k = competition.format.opponents_per_pot
    return k * length(competition.pot_groups[group]) ÷ 2
end

"Whether the draw rules allow teams `i` and `j` to be drawn against each other."
function compatible(competition::Competition, i::Integer, j::Integer)
    i == j && return false
    competition.forbidden[i, j] && return false
    if competition.association_rules.forbid_same_association
        competition.association_of[i] == competition.association_of[j] && return false
    end
    return true
end

function Base.show(io::IO, competition::Competition)
    print(io, "Competition(\"", competition.key, "\", ", competition.format, ", ",
        nameof(typeof(competition.home_away_rule)), ")")
end

# ---------------------------------------------------------------------------
# Loading competitions from TOML files
# ---------------------------------------------------------------------------

const COMPETITIONS_DIR = joinpath(dirname(@__DIR__), "data", "competitions")

const HOME_AWAY_RULES = Dict{String,HomeAwayRule}(
    "per_pot" => BalancedPerPot(),
    "per_pot_pair" => BalancedPerPotPair(),
)

"""
    load_competition(path) -> Competition

Read a competition from a TOML file. See `data/competitions/README.md` for the
file format. Every numeric field of a team other than its name and association
is read as a rating.
"""
function load_competition(path::AbstractString)
    data = TOML.parsefile(path)
    key = get(data, "key", splitext(basename(path))[1])

    pots = Vector{Team}[]
    ratings = Dict{String,Vector{Float64}}()
    nread = 0
    for pot in data["pots"]
        teams = Team[]
        for entry in pot["teams"]
            push!(teams, Team(entry["name"], entry["association"]))
            nread += 1
            for (field, value) in entry
                value isa Real || continue
                values = get!(() -> Float64[], ratings, field)
                length(values) == nread - 1 || throw(ArgumentError(
                    "rating \"$field\" is missing for a team listed before " *
                    "$(entry["name"]) in $path",
                ))
                push!(values, value)
            end
        end
        push!(pots, teams)
    end

    rules = data["rules"]
    rule_name = get(rules, "home_away", nothing)
    rule_name === nothing || haskey(HOME_AWAY_RULES, rule_name) || throw(ArgumentError(
        "unknown home_away rule \"$rule_name\" in $path; " *
        "expected one of $(sort!(collect(keys(HOME_AWAY_RULES))))",
    ))
    max_opponents = get(rules, "max_opponents_per_association", nothing)

    return Competition(
        pots, rules["opponents_per_pot"];
        key = key,
        name = get(data, "name", key),
        home_away_rule = rule_name === nothing ? nothing : HOME_AWAY_RULES[rule_name],
        association_rules = AssociationRules(;
            forbid_same_association = rules["forbid_same_association"],
            max_opponents_per_association = max_opponents,
        ),
        forbidden_matchups = [Tuple(String.(pair)) for pair in get(rules, "forbidden_matchups", [])],
        ratings = ratings,
    )
end

"Keys of the competitions bundled in `data/competitions`."
function available_competitions()
    files = filter(endswith(".toml"), readdir(COMPETITIONS_DIR))
    return [splitext(file)[1] for file in files]
end

"""
    competition(key) -> Competition

Load a bundled competition, e.g. `competition("ucl_2024_25")`.
See [`available_competitions`](@ref).
"""
function competition(key::AbstractString)
    path = joinpath(COMPETITIONS_DIR, key * ".toml")
    isfile(path) || throw(ArgumentError(
        "no bundled competition \"$key\"; available: $(available_competitions())",
    ))
    return load_competition(path)
end

"""
    synthetic_competition(format; associations = nothing, kwargs...)

A competition with fictitious teams, to exercise a format before real data is
available. Teams are named after their pot and rank (`"A1"`, `"B3"`, ...).
`associations` gives the association of each team; by default every team has its
own, so that association rules never bind. Other keyword arguments are passed
to [`Competition`](@ref).
"""
function synthetic_competition(
    format::Format;
    associations::Union{Nothing,AbstractVector{<:AbstractString}} = nothing,
    key::AbstractString = "synthetic_$(format.npots)x$(format.teams_per_pot)_k$(format.opponents_per_pot)",
    kwargs...,
)
    n = nteams(format)
    associations = something(associations, ["association $i" for i in 1:n])
    length(associations) == n || throw(ArgumentError(
        "expected $n associations, got $(length(associations))",
    ))
    pots = [
        [Team(placeholder_name(format, i), associations[i]) for i in pot_members(format, pot)]
        for pot in 1:format.npots
    ]
    return Competition(pots, format.opponents_per_pot; key = key, kwargs...)
end

"Name of placeholder `i`: pot letter followed by the rank in the pot, e.g. `\"B4\"`."
function placeholder_name(format::Format, i::Integer)
    pot = pot_of(format, i)
    rank = i - first(pot_members(format, pot)) + 1
    return string('A' + pot - 1, rank)
end
