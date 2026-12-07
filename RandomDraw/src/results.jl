# Statistics on simulated draws, and result files.

"""
    matchup_frequencies(outcomes, competition) -> Matrix{Float64}

Symmetric matrix whose entry `(i, j)` is the fraction of the draws `outcomes` in
which teams `i` and `j` are drawn against each other: an estimate of the
matchup probabilities.
"""
function matchup_frequencies(outcomes::AbstractVector{DrawOutcome}, competition::Competition)
    n = nteams(competition)
    counts = zeros(Int, n, n)
    for outcome in outcomes, (i, j) in outcome.matches
        counts[i, j] += 1
        counts[j, i] += 1
    end
    return counts ./ length(outcomes)
end

"""
    opponent_rating_sums(outcomes, competition, rating) -> Matrix{Float64}

Matrix whose entry `(i, s)` is the sum of the ratings (e.g. `"elo"` or `"uefa"`)
of the opponents of team `i` in draw `s`.
"""
function opponent_rating_sums(
    outcomes::AbstractVector{DrawOutcome},
    competition::Competition,
    rating::AbstractString,
)
    haskey(competition.ratings, rating) || throw(ArgumentError(
        "no rating \"$rating\" in $(competition.key); available: $(collect(keys(competition.ratings)))",
    ))
    values = competition.ratings[rating]
    sums = zeros(nteams(competition), length(outcomes))
    for (s, outcome) in enumerate(outcomes), (i, j) in outcome.matches
        sums[i, s] += values[j]
        sums[j, s] += values[i]
    end
    return sums
end

"""
    output_prefix(method, competition) -> String

Prefix of the result files of a simulation, e.g. `"dmf_ucl_2024_25"` or
`"bsf_rd_ucl_2024_25"`: `dmf`/`bsf` for the procedure, `rd` for its randomized
variant, then the key of the competition.
"""
output_prefix(method::DrawMatchupsFirst, competition::Competition) =
    string("dmf", method.randomized ? "_rd" : "", "_", competition.key)
output_prefix(method::BuildScheduleFirst, competition::Competition) =
    string("bsf", method.randomized ? "_rd" : "", "_", competition.key)

"""
    write_matches(path, outcomes, competition; append = false)

Write one line per draw, in the format of the `results/` folder: for each team in
turn, its matches as `(home, away)` pairs of team numbers, home matches first.
Every match therefore appears twice, once for each team. When the outcome has no
venues (unoriented template), pairs read `(team, opponent)`.
"""
function write_matches(
    path::AbstractString,
    outcomes::AbstractVector{DrawOutcome},
    competition::Competition;
    append::Bool = false,
)
    n = nteams(competition)
    open(path, append ? "a" : "w") do io
        hosted = [Int[] for _ in 1:n]
        visited = [Int[] for _ in 1:n]
        for outcome in outcomes
            foreach(empty!, hosted)
            foreach(empty!, visited)
            for (home, away) in outcome.matches
                push!(hosted[home], away)
                push!(visited[away], home)
            end
            pairs = String[]
            for team in 1:n
                if outcome.oriented
                    append!(pairs, ["($team, $j)" for j in sort!(hosted[team])])
                    append!(pairs, ["($j, $team)" for j in sort!(visited[team])])
                else
                    append!(pairs, ["($team, $j)" for j in sort!(vcat(hosted[team], visited[team]))])
                end
            end
            println(io, join(pairs, " "))
        end
    end
    return path
end

"""
    read_matches(path; oriented = true, limit = nothing) -> Vector{DrawOutcome}

Read draws written by [`write_matches`](@ref), or by the earlier versions of this
code (files of the `results/` folder). Pass `oriented = false` for files without
venues ("Build schedule first" results of the paper).
"""
function read_matches(path::AbstractString; oriented::Bool = true, limit::Union{Nothing,Integer} = nothing)
    outcomes = DrawOutcome[]
    for line in eachline(path)
        limit !== nothing && length(outcomes) >= limit && break
        isempty(strip(line)) && continue
        seen = Set{Tuple{Int,Int}}()
        matches = Tuple{Int,Int}[]
        for found in eachmatch(r"\((\d+), (\d+)\)", line)
            a, b = parse(Int, found[1]), parse(Int, found[2])
            pair = minmax(a, b)
            pair in seen && continue   # each match is listed once per team
            push!(seen, pair)
            push!(matches, (a, b))
        end
        push!(outcomes, DrawOutcome(matches, Int[], oriented))
    end
    return outcomes
end

"""
    write_rating_sums(path, outcomes, competition, rating; append = false)

Write one line per draw with, for each team, the sum of the ratings of its
opponents (see [`opponent_rating_sums`](@ref)).
"""
function write_rating_sums(
    path::AbstractString,
    outcomes::AbstractVector{DrawOutcome},
    competition::Competition,
    rating::AbstractString;
    append::Bool = false,
)
    sums = opponent_rating_sums(outcomes, competition, rating)
    open(path, append ? "a" : "w") do io
        for s in axes(sums, 2)
            println(io, join(view(sums, :, s), " "))
        end
    end
    return path
end
