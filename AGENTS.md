# Lookey

First-person puzzle game about mirrors. Godot 4.8, Forward Plus, GDScript only.

Everything in the repository is written in English: docs, rules, scripts, comments, commit messages, and node names.

The game itself is described in `docs/design.md`. When gameplay changes, update that file in the same change.

## Gameplay Rules

Mechanic invariants live in `.cursor/rules/` and always apply. They encode the glossary and hard rules from `docs/design.md` so agents stay aligned during implementation:

- `entities-and-worlds.mdc` — Player/Object, manifest/hidden, real-world/reflected-world
- `pigments.mdc` — hue and white pigments, compatibility
- `mirror-linking.mdc` — linked entities, nested reflections, occlusion
- `mirror-shots.mdc` — mirror shots, in-the-mirror and in-the-world states, color-changing mirrors
- `interactions-and-transitions.mdc` — collision and dissolve transition edge cases
- `editor-organization-and-descriptions.mdc` — scene tree visibility, read-only overridden Inspector options, node tooltips, and beginner-friendly descriptions
- `use-golem.mdc` — instance `res://entities/player/player.tscn`. That scene is Lookey's player: body collision layer 2, collision mask 2049 (layer 1 `objects` and layer 12 `entity_collider`), a Grab node, and a crosshair. The Grab node's mask is physics layer 20, `grab`. The player mask stays 2049. `addons/golem` is the dropped-in character. Enable the Golem plugin. `addons/golem/scenes/player.tscn` is only a reference. Leave floors on their current layers. A stock preset replaces Lookey's collision layers.

Use design glossary terms in code, comments, tests, and docs. If gameplay behavior changes, update `docs/design.md` and the matching rule in the same change.

## Layout

- `docs/` — the design document. Godot ignores this folder.
- `entities/` — gameplay scenes with their own scripts and assets (`mirror`, `player`; `entities/mirror/presets/` holds reusable `MirrorPreset` resources).
- `materials/` — materials shared by more than one scene (`pigments/` holds one material per pigment).
- `prefabs/` — generic scenes without their own scripts.
- `scripts/` — scripts used by more than one scene.
- `tests/` — gdUnit4 suites.
- `world/` — levels and environments.
- `addons/` — third-party and editor plugins, including `gdUnit4`, `golem`, and `mirror_presets`.

A script used by one scene stays with that scene. A script used by more than one scene goes in `scripts/`.

## GDScript

Follow the [Godot GDScript style guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html). Files and folders are `snake_case`. Nodes and `class_name` are PascalCase. Functions, variables, and signals are `snake_case`. Signals are past tense (`door_opened`). Constants and enum members are `CONSTANT_CASE`. Use static types. Engine patterns beyond that live in the `godot-master` skill at `.agents/skills/godot-master`.

## Branches

`main` receives `staging`. Work happens on `feature/<issue>-short-name` and merges into `staging` through a pull request. PRs into `staging` and `main` must pass the `build-and-test` and `conventional-commits` checks from [`.github/workflows/ci.yml`](.github/workflows/ci.yml) before merging.

## Tests

Suites live in `tests/` and extend `GdUnitTestSuite`. They need a Godot 4.8 executable; gdUnit4 7.x targets Godot 4.7+.

On a fresh clone, import the project once so gdUnit4's classes are registered:

```
godot --headless --path . --import
```

Run the suites before a commit:

```
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests -c
```

CI runs the same import and gdUnit4 command, then verifies Linux, Windows Desktop, and macOS (`.app`) release exports. See [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

## Commits

[Conventional Commits](https://www.conventionalcommits.org/):

```
type(scope): subject
```

Types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`. The subject is imperative, lowercase, and has no trailing period. The scope is optional. One concern per commit. CI and the branch ruleset enforce this format on PR titles and commit subjects targeting `staging` and `main`.

## Godot MCP

Agents can drive the editor through `@coding-solo/godot-mcp` (`npx -y @coding-solo/godot-mcp`). It launches the editor, runs the project, and edits scenes. No Godot plugin is required. Cursor loads it from `.cursor/mcp.json`. Other agents register the same command themselves. `GODOT_PATH` overrides detection and stays off the committed config, because the path differs per machine.
