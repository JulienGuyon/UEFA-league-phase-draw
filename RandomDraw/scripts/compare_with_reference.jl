# Compare a new simulation with a reference file of draws (e.g. the files of the
# `results/` folder, produced by the earlier version of the code): the matchup
# frequencies of the two samples must agree up to sampling noise.
#
#   julia --project=RandomDraw --threads=8 RandomDraw/scripts/compare_with_reference.jl \
#       ucl_2024_25 dmf results/dmf_ucl_matches.txt 4000
#
# Arguments: competition key, method (dmf, dmf_rd, bsf, bsf_rd), reference file,
# number of new draws. "Build schedule first" uses the template of the paper.

using LeaguePhaseDraw
using Printf
using Statistics

function main(key, method_name, reference_path, ndraws)
    competition_ = competition(key)
    method = if method_name in ("dmf", "dmf_rd")
        DrawMatchupsFirst(randomized = endswith(method_name, "_rd"))
    else
        BuildScheduleFirst(paper_ucl_template(); randomized = endswith(method_name, "_rd"))
    end

    statistics = DrawStatistics()
    elapsed = @elapsed outcomes = simulate(method, competition_; ndraws, seed = 2024, statistics)
    problems = sum(length(violations(competition_, outcome)) for outcome in outcomes)
    reference = read_matches(reference_path; oriented = method isa DrawMatchupsFirst)

    new = matchup_frequencies(outcomes, competition_)
    ref = matchup_frequencies(reference, competition_)
    n = nteams(competition_)
    pairs = [(i, j) for i in 1:n for j in (i + 1):n if new[i, j] + ref[i, j] > 0]
    # Standardised differences: approximately N(0, 1) if both samples follow the same law.
    z = map(pairs) do (i, j)
        pooled = (new[i, j] * ndraws + ref[i, j] * length(reference)) / (ndraws + length(reference))
        (new[i, j] - ref[i, j]) / sqrt(pooled * (1 - pooled) * (1 / ndraws + 1 / length(reference)))
    end
    worst = pairs[argmax(abs.(z))]
    name(i) = competition_.teams[i].name

    @printf("%s, %s: %d new draws in %.0f s (%.2f s per draw and per thread), %d reference draws\n",
        key, method_name, ndraws, elapsed, elapsed * Threads.nthreads() / ndraws, length(reference))
    @printf("  rule violations in the new draws: %d\n", problems)
    @printf("  programs solved per draw: %.1f, shortcuts: %.1f, joint programs in total: %d\n",
        statistics.solves / ndraws, statistics.shortcuts / ndraws, statistics.joint_solves)
    @printf("  possible matchups: %d (reference: %d)\n", length(pairs), count(>(0), ref) ÷ 2)
    @printf("  largest frequency gap: %.4f\n", maximum(abs.(new .- ref)))
    @printf("  standardised gaps: mean %.3f, std %.3f, share beyond 2: %.3f (expected 0, 1, 0.046)\n",
        mean(z), std(z), mean(abs.(z) .> 2))
    @printf("  largest standardised gap: %.2f for %s - %s (%.4f new, %.4f reference)\n",
        maximum(abs.(z)), name(worst[1]), name(worst[2]), new[worst...], ref[worst...])
end

main(ARGS[1], ARGS[2], ARGS[3], parse(Int, ARGS[4]))
