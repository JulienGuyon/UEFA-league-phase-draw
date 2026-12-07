# LeaguePhaseDraw

Julia package that simulates the draw of incomplete round-robin tournaments with
seeding pots, such as the league phase of the UEFA club competitions.

A tournament format is described by three integers `(p, q, k)`: `p` seeding pots
of `q` teams, every team facing `k` opponents from each pot. There are `n = pq`
teams and `m = pk` match days.

| Competition                              | p | q | k | n  | m |
|------------------------------------------|---|---|---|----|---|
| UEFA Champions League, Europa League     | 4 | 9 | 2 | 36 | 8 |
| UEFA Conference League                   | 6 | 6 | 1 | 36 | 6 |
| UEFA Women's Champions League            | 3 | 6 | 2 | 18 | 6 |
| AFC Champions League Elite (2024, 2025)  | 2 | 6 | 4 | 12 | 8 |
| AFC Champions League Elite (2026)        | 4 | 4 | 2 | 16 | 8 |

## Installation

```bash
cd RandomDraw
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. -e 'using Pkg; Pkg.test()'      # about one minute
```

The integer programs are written with [JuMP](https://jump.dev), so the solver is
the user's choice. The open-source solver HiGHS is the default and needs no
licence; pass `solver = GurobiSolver()` (or `SOLVER=Gurobi` to the scripts) to use
Gurobi, and `CustomSolver` for any other solver.

## Quick start

```julia
using LeaguePhaseDraw

ucl = competition("ucl_2024_25")

# Official procedure, and its randomized variant
outcomes = simulate(DrawMatchupsFirst(), ucl; ndraws = 1000)
outcomes = simulate(DrawMatchupsFirst(randomized = true), ucl; ndraws = 1000)

# Build schedule first, on the canonical draw-grid template or on the template of the paper
outcomes = simulate(BuildScheduleFirst(draw_grid_template(ucl.format)), ucl; ndraws = 1000)
outcomes = simulate(BuildScheduleFirst(paper_ucl_template()), ucl; ndraws = 1000)

matchup_frequencies(outcomes, ucl)           # estimated matchup probabilities
opponent_rating_sums(outcomes, ucl, "elo")   # strength of the opponents of each team
```

Start Julia with `--threads=N` to run draws in parallel. Draw number `s` is seeded
with `seed + s`, so results do not depend on the number of threads.

Any format can be tried before real data is available:

```julia
uecl = synthetic_competition(Format(6, 6, 1))   # Conference League format, fictitious teams
draw(DrawMatchupsFirst(), uecl)
```

## The two procedures

**Draw matchups first** (`DrawMatchupsFirst`) is the official UEFA procedure.
Teams are drawn one at a time and their opponents pot by pot. Before an option is
accepted, the variables of the matches already drawn and of the candidate are
fixed to 1 in an integer program that describes all complete draws; the option
is admissible if and only if the program is still feasible. The draw therefore
never reaches a dead end.

How venues are drawn depends on the home/away rule of the competition:

- `BalancedPerPot` (`k` even): the opponents of a pot are drawn with their venues,
  a (home, away) pair for `k = 2`, a (home, home, away, away) quadruplet for `k = 4`;
- `BalancedPerPotPair` (Conference League): pots are paired and a team plays as
  many home as away matches against each pair. The opponent is drawn first; its
  venue is then drawn at random unless the integer program shows it is forced.

The scheduling constraint (all matches must fit in `m` match days) is enforced by
default, see `SchedulingMode`: `LazyScheduling` (default) and `JointScheduling`
give the same draws, `IgnoreScheduling` drops the constraint.

**Build schedule first** (`BuildScheduleFirst`) fixes a draw graph on placeholders
beforehand (`DrawTemplate`) and draws the team of each placeholder, again with an
integer program to avoid dead ends. `draw_grid_template(format)` builds a
canonical template for any format.

## Scripts

Settings are environment variables; each script documents its own.

| Script | Purpose |
|--------|---------|
| `scripts/simulate.jl` | Simulate draws and write the result files |
| `scripts/chromatic_index_experiment.jl` | Share of unconstrained draws that need an extra match day |
| `scripts/compare_with_reference.jl` | Check a new simulation against a reference file of draws |
| `scripts/fill_counterexample.jl` | Fill the counter-example graph of the paper with real teams |
| `scripts/legacy/` | Earlier one-off scripts, kept for the record (not maintained) |

```bash
COMPETITION=ucl_2024_25 METHOD=dmf NB_DRAWS=40000 SOLVER=Gurobi OUTPUT_DIR=out \
    julia --project=RandomDraw --threads=32 RandomDraw/scripts/simulate.jl
```

## Adding a competition

Add a TOML file to `data/competitions/` (format described in its README). No code
is needed: `competition("my_file_name")` loads it.

## Layout

```
RandomDraw/
├── src/
│   ├── formats.jl               Format (p, q, k) and home/away rules
│   ├── competitions.jl          teams, association rules, TOML loading
│   ├── solvers.jl               solver choice
│   ├── scheduling.jl            scheduling constraint (edge colouring)
│   ├── draw_state.jl            matches drawn so far
│   ├── matchup_model.jl         integer program of the matchups
│   ├── simulation.jl            common interface, simulate, rule checker
│   ├── draw_matchups_first.jl   official procedure
│   ├── templates.jl             draw graph templates
│   ├── build_schedule_first.jl  alternative procedure
│   └── results.jl               statistics and result files
├── data/                        competitions and templates
├── scripts/                     command-line entry points
└── test/                        test suite
```
