# ⚽ UEFA Champions League Draw Simulation

<p align="center">
  <img src="https://socialify.git.ci/JulienGuyon/UEFA-league-phase-draw/image?name=1&owner=1&stargazers=1&theme=Light" alt="project-image">
</p>

## 📖 Project Overview

This repository contains advanced tools to simulate the UEFA Champions League League Phase Draw using two distinct methods:

- **Schedule-First Approach**: Create an optimized 8-matchday schedule with placeholders, then assign teams ensuring all constraints are satisfied.
- **Matches-First Approach**: Sequentially draw matchups for each team, ensuring compliance with constraints before scheduling match days.

Implemented in **Julia** with **JuMP** and an **Integer Linear Programming solver** of your choice.

<p align="center">
  <img src="https://img.shields.io/badge/Website-React_TypeScript_Vite-blue.svg" alt="Website Badge">
  <img src="https://img.shields.io/badge/Simulation-Julia_MILP_JuMP-green.svg" alt="Simulation Badge">
</p>

## 🌟 Key Features

- **Simulate Champions League Draws** with realistic constraints.
- **Calculate Average Opponent Strength** and build a Luck Index
- **Determine Matchup Probabilities** between any two teams.
- **Compare Scheduling Methods** to evaluate different strength distribution
- **Build a Counter-example** i.e a draw that satisfies all constraints but cannot be scheduled oin the eigth allocated days.

## ⚙️ Scheduling Methods

### 📅 Schedule-First Method

- Pre-build an 8-day schedule template with team placeholders.
- Assign teams to placeholders respecting pot, home-away alternation, and country constraints.
- Optimized via MILP, ensuring minimal home/away breaks, even distribution of important match, equal repartition of team's strenght over the match days.

### 🔄 Matches-First Method

- Sequentially draw matchups ensuring feasibility before assigning match days.
- Suitable for scenarios needing high flexibility, such as stadium availability or weather considerations.

## 🔍 Constraint Management

- Each team plays exactly 8 matches (one home and one away against teams from each pot).
- Maximum of two matches against teams from the same association.
- Two teams from the same association cannot meet.
- Matches should be scheduled across eight match days.

## 📂 Project Structure

```bash
├── RandomDraw/            // Julia package LeaguePhaseDraw (see RandomDraw/README.md)
│   ├── src/               // formats, competitions, integer programs, the two draw procedures
│   ├── data/              // competitions (pots, associations, ratings) and draw graph templates
│   ├── scripts/           // command-line entry points: simulate.jl, chromatic_index_experiment.jl, ...
│   ├── test/              // test suite
│   ├── Project.toml
│   └── Manifest.toml
│
├── RandomDrawSite/        // source code of the presentation website
├── docs/                  // built website in production
├── results/               // simulated draws used in the paper
├── LICENSE
└── README.md
```

The package handles any format with `p` pots of `q` teams and `k` opponents per pot
(Champions League, Europa League, Conference League, Women's Champions League,
AFC Champions League Elite). Competitions are plain TOML files in
`RandomDraw/data/competitions/`.

## 🚀 Installation Steps

1. First install Julia (1.10 or later) [here](https://julialang.org/downloads/)

2. Clone this repository:

```bash
git clone https://github.com/JulienGuyon/UEFA-league-phase-draw.git
cd UEFA-league-phase-draw
```

3. Install the dependencies and run the tests:

```bash
cd RandomDraw
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. -e 'using Pkg; Pkg.test()'
```

4. Simulate draws:

```bash
COMPETITION=ucl_2024_25 METHOD=dmf NB_DRAWS=1000 julia --project=. --threads=8 scripts/simulate.jl
```

5. Choice of the solver: the integer programs are written with [JuMP](https://jump.dev), so any MILP solver can be used.

- The open-source solver [HiGHS](https://highs.dev) is the default and needs no licence.
- Set `SOLVER=Gurobi` to use [Gurobi](https://www.gurobi.com/academia/academic-program-and-licenses/), which needs a licence.

## 🌐 Web Application

The web application built with **React**, **TypeScript**, and **Vite** allows interactive exploration of simulation results and visual analytics.

1. We use `npm` as a package manager. Please install it [here](https://docs.npmjs.com/cli/v8/commands/npm-install)

2. Run locally:

```bash
cd RandomDrawSite
npm install
npm run dev
```

3. The application runs [here](http://localhost:5173) in localhost port 5173.

## 📖 Article

Find the results of our simulations and way more results about uefa league phase graph properties by looking at our paper !

## 🤝 Contribution Guidelines

We welcome contributions! Please follow these steps:

1. Fork the repository.
2. Create your feature branch (`git checkout -b feature/new-feature`).
3. Commit your changes (`git commit -am 'Add some feature'`).
4. Push to the branch (`git push origin feature/new-feature`).
5. Open a Pull Request.

## 👥 Authors

- **Adle Ben Salem**
- **Thomas Buchholtzer**
- **Julien Guyon**
- **Mathieu Tanré**

## 📜 License

This project is licensed under the **Apache License 2.0**.
