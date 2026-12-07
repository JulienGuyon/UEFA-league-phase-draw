using LeaguePhaseDraw
using JuMP
using Random
using Test

const LPD = LeaguePhaseDraw
const OPTIMIZER = LPD.worker_optimizer(HiGHSSolver())

"Team `i` gets association number `i mod nassociations`: a few teams per association, in different pots."
function with_associations(format::Format, nassociations::Integer; kwargs...)
    associations = ["association $(mod(i, nassociations))" for i in 1:nteams(format)]
    return synthetic_competition(format; associations, kwargs...)
end

# The formats of the competitions studied in the paper, with fictitious teams.
const UWCL = with_associations(Format(3, 6, 2), 9)    # UEFA Women's Champions League
const UECL = with_associations(Format(6, 6, 1), 12)   # UEFA Conference League
const AFC_2024 = with_associations(Format(2, 6, 4), 6)   # AFC Champions League Elite 2024, 2025
const AFC_2026 = with_associations(Format(4, 4, 2), 8)   # AFC Champions League Elite 2026
const ODD_K = with_associations(Format(2, 4, 3), 4)   # k odd and larger than 1
const SYNTHETIC = (UWCL, UECL, AFC_2024, AFC_2026, ODD_K)

@testset "LeaguePhaseDraw" begin

@testset "formats" begin
    ucl = Format(4, 9, 2)
    @test nteams(ucl) == 36
    @test nmatchdays(ucl) == 8
    @test nmatches(ucl) == 144
    @test pot_of(ucl, 9) == 1 && pot_of(ucl, 10) == 2 && pot_of(ucl, 36) == 4
    @test pot_members(ucl, 3) == 19:27
    @test_throws ArgumentError Format(4, 9, 9)   # cannot face 9 opponents in a pot of 9
    @test_throws ArgumentError Format(4, 9, 1)   # q * k odd
    @test pot_groups(BalancedPerPot(), ucl) == [[1], [2], [3], [4]]
    @test pot_groups(BalancedPerPotPair(), Format(6, 6, 1)) == [[1, 2], [3, 4], [5, 6]]
    # Pairing pots needs an even number of pots; balancing per pot needs k even.
    @test_throws ArgumentError synthetic_competition(Format(3, 6, 2); home_away_rule = BalancedPerPotPair())
    @test_throws ArgumentError synthetic_competition(Format(6, 6, 1); home_away_rule = BalancedPerPot())
end

@testset "bundled competitions" begin
    @test Set(available_competitions()) ⊇ Set(["ucl_2024_25", "uel_2024_25"])
    ucl = competition("ucl_2024_25")
    @test ucl.format == Format(4, 9, 2)
    @test ucl.home_away_rule isa BalancedPerPot
    @test ucl.teams[1] == Team("Real", "Spain")
    @test ucl.teams[36] == Team("Brest", "France")
    @test length(ucl.associations) == 16
    @test ucl.ratings["elo"][2] == 2057 && ucl.ratings["uefa"][2] == 148
    @test !LPD.compatible(ucl, 1, 9)   # Real and Barcelona
    @test LPD.compatible(ucl, 1, 2)
    uel = competition("uel_2024_25")
    @test nteams(uel) == 36 && length(uel.ratings["elo"]) == 36
    @test_throws ArgumentError competition("unknown")
end

@testset "scheduling constraint" begin
    graph = ucl_counterexample_graph()
    check_template(graph)
    @test !is_schedulable(graph.matches, graph.format, OPTIMIZER)
    @test allunique(zip(graph.matches, graph.matchdays))   # but nine days are enough
    @test maximum(graph.matchdays) == 9

    template = paper_ucl_template()
    check_template(template)
    days = find_schedule(template.matches, template.format, OPTIMIZER)
    @test days !== nothing && maximum(days) <= 8

    # The matchup program alone accepts the counter-example; with the
    # scheduling constraint it rejects it.
    blank = synthetic_competition(graph.format)
    for (scheduling, expected) in ((false, true), (true, false))
        mm = LPD.MatchupModel(blank, OPTIMIZER; scheduling)
        @constraint(mm.model, [(a, b) in graph.matches], mm.hosts[a, b] + mm.hosts[b, a] == 1)
        @test LPD.is_feasible(mm) == expected
    end
end

@testset "draw grid templates" begin
    for format in (Format(4, 9, 2), Format(6, 6, 1), Format(3, 6, 2), Format(2, 6, 4), Format(4, 4, 2), Format(2, 4, 3))
        template = draw_grid_template(format)
        @test length(template.matches) == nmatches(format)
        @test template.oriented
        scheduled = find_schedule(template, OPTIMIZER)   # fits in m = pk match days
        @test scheduled !== nothing
        check_template(scheduled)
        @test maximum(scheduled.matchdays) <= nmatchdays(format)
    end
    # UCL: B4 hosts column 3 and visits column 5.
    ucl = draw_grid_template(Format(4, 9, 2))
    b4 = 13
    @test Set(away for (home, away) in ucl.matches if home == b4) == Set([3, 12, 21, 30])
    @test Set(home for (home, away) in ucl.matches if away == b4) == Set([5, 14, 23, 32])
    @test_throws ArgumentError draw_grid_template(Format(6, 6, 1); home_away_rule = BalancedPerPot())
end

@testset "draw matchups first: $(competition.key)" for competition in SYNTHETIC
    for randomized in (false, true)
        outcomes = simulate(DrawMatchupsFirst(; randomized), competition; ndraws = 3, seed = 10)
        for outcome in outcomes
            @test isempty(violations(competition, outcome))
            @test is_schedulable(outcome.matches, competition.format, OPTIMIZER)
        end
        @test length(unique(outcomes)) > 1 || competition === ODD_K   # ODD_K has a single valid draw graph
    end
end

@testset "scheduling modes agree" begin
    # Feasibility answers are exact, so with the same seed the joint program and
    # its lazy resolution must produce the very same draw.
    for competition in (AFC_2026, ODD_K, AFC_2024), seed in 1:2
        lazy = draw(DrawMatchupsFirst(scheduling = LazyScheduling), competition; seed)
        joint = draw(DrawMatchupsFirst(scheduling = JointScheduling), competition; seed)
        @test lazy.matches == joint.matches
    end
end

@testset "Conference League venues" begin
    # With one opponent per pot and pots paired (1, 2), (3, 4), (5, 6), the venue
    # of a match is drawn at random only between these pairs of pots; everywhere
    # else it is forced by a match already drawn.
    expected = Set([(1, 1), (1, 3), (1, 5), (3, 3), (3, 5), (5, 5)])
    ws = LPD.workspace(DrawMatchupsFirst(), UECL, OPTIMIZER)
    observed = Set{Tuple{Int,Int}}()
    for seed in 1:4
        outcome = LPD.draw!(Xoshiro(seed), ws)
        @test isempty(violations(UECL, outcome))
        for (team, opponent) in ws.statistics.venue_draws
            push!(observed, (pot_of(UECL.format, team), pot_of(UECL.format, opponent)))
        end
    end
    @test observed == expected
end

@testset "Champions League 2024-25" begin
    ucl = competition("ucl_2024_25")
    for method in (DrawMatchupsFirst(), DrawMatchupsFirst(randomized = true),
                   BuildScheduleFirst(paper_ucl_template()),
                   BuildScheduleFirst(draw_grid_template(ucl.format); randomized = true))
        outcome = draw(method, ucl; seed = 3)
        @test isempty(violations(ucl, outcome))
        if method isa BuildScheduleFirst
            @test sort(outcome.assignment) == 1:36
            @test all(pot_of(ucl.format, s) == pot_of(ucl.format, team) for (s, team) in enumerate(outcome.assignment))
        end
    end
end

@testset "build schedule first: $(competition.key)" for competition in SYNTHETIC
    template = draw_grid_template(competition.format)
    for randomized in (false, true)
        outcomes = simulate(BuildScheduleFirst(template; randomized), competition; ndraws = 3, seed = 20)
        @test all(outcome -> isempty(violations(competition, outcome)), outcomes)
        @test all(outcome -> outcome.oriented, outcomes)
    end
    @test_throws ArgumentError draw(BuildScheduleFirst(paper_ucl_template()), UWCL)
end

@testset "reproducibility" begin
    method = DrawMatchupsFirst()
    one = simulate(method, AFC_2026; ndraws = 6, seed = 5, ntasks = 1)
    three = simulate(method, AFC_2026; ndraws = 6, seed = 5, ntasks = 3)
    @test [o.matches for o in one] == [o.matches for o in three]
    # Draws 4:6 of a simulation are draws 1:3 of the simulation with seed + 3.
    shifted = simulate(method, AFC_2026; ndraws = 3, seed = 8, ntasks = 2)
    @test [o.matches for o in shifted] == [o.matches for o in one[4:6]]
end

@testset "statistics and files" begin
    ucl = competition("ucl_2024_25")
    outcomes = simulate(DrawMatchupsFirst(), ucl; ndraws = 4, seed = 1)
    frequencies = matchup_frequencies(outcomes, ucl)
    @test frequencies == frequencies'
    @test all(sum(frequencies; dims = 2) .≈ 8)     # eight opponents per team
    @test frequencies[1, 9] == 0                   # same association
    sums = opponent_rating_sums(outcomes, ucl, "elo")
    @test size(sums) == (36, 4)
    @test sums[1, 1] == sum(ucl.ratings["elo"][j] for (i, j) in vcat(outcomes[1].matches, reverse.(outcomes[1].matches)) if i == 1)
    @test_throws ArgumentError opponent_rating_sums(outcomes, ucl, "unknown")

    mktempdir() do dir
        path = write_matches(joinpath(dir, "matches.txt"), outcomes, ucl)
        @test countlines(path) == 4
        @test count("(", readline(path)) == 288   # each match listed for both teams
        reread = read_matches(path)
        @test [Set(o.matches) for o in reread] == [Set(o.matches) for o in outcomes]
        write_matches(path, outcomes, ucl; append = true)
        @test countlines(path) == 8
        ratings = write_rating_sums(joinpath(dir, "elo.txt"), outcomes, ucl, "elo")
        @test parse.(Float64, split(readline(ratings))) == sums[:, 1]
    end
    @test output_prefix(DrawMatchupsFirst(randomized = true), ucl) == "dmf_rd_ucl_2024_25"
    @test output_prefix(BuildScheduleFirst(paper_ucl_template()), ucl) == "bsf_ucl_2024_25"
end

end
