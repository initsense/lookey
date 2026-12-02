lookey design document

# Entities

An entity is a game element that can interact with other entities.

There are different kinds of entities:

- Player
- Object

Every entity is either a manifest-entity or a hidden-entity.

## Manifest-entity

A manifest-entity is visible to the player in the real-world and can normally interact with other manifest entities.

The `player` is initially a manifest-entity, but during the gameplay it can become a hidden-entity.

> **Note.** Since the game is in first person, the player cannot directly see himself in the real-world. The player can only see a reflection of himself in a mirror.

## Hidden-entity

A hidden-entity is invisible in the real-world and does not normally interact with other entities.

# Pigments

Pigments are color properties possessed by entities and mirrors.

There are two types of pigments:

- Hue pigment
- White pigment

## Hue pigment

There are different hue pigments:

- Red
- Orange
- Yellow
- Green
- Blue
- Violet

## White pigment

White pigment is agnostic.

A white entity is compatible with every mirror pigment.

# Interactions

There are different types of interactions.

## Collision

A collision is a physical interaction between entities.

An entity with an enabled collider can block the movement of other entities and be blocked by them.

# World

There are two visible worlds:

- Real-world
- Reflected-world

## Real-world

The normal game world as it is.

## Reflected-world

The reflection of the real-world inside any mirror.

# Mirrors

A mirror is a special surface that can influence entities in the real-world, including objects and the player.

A mirror shows the player a reflection they can shoot. The shot follows the same path a reflection does.

## Linking

A shot can reach an entity when some portion of its reflected geometry reaches the player through the reflecting front face of one or more visible mirrors.

A mirror links entities only across its reflecting front face, never through its opaque back.

This condition is evaluated independently of whether any mirror renders that entity.

An entity can be linked through nested reflections. The number of mirrors between the entity and the player does not affect the validity of the link.

> **Example.** Mirror A reflects Mirror B. Mirror B reflects an object. If the player sees Mirror A, and the object’s reflected geometry reaches the player through Mirror B and Mirror A, then the object is linked to the player.

Along each reflected segment of the path, a shot is blocked by world geometry, another mirror or solid prop, or an entity that is visible in the reflected-world of the mirror sub-chain governing that segment. Along the final segment from the outer mirror to the player, any visible real-world obstacle—including walls, closed manifest doors or barriers, other mirrors, or solid props—blocks the sightline so a mirror behind an obstacle neither activates its reflection nor can be shot through. Hidden entities remain invisible in the real-world, so they never occlude that final real-world segment.

An entity that is not rendered in a mirror cannot occlude other entities in that mirror’s reflected-world.

> **Example.** A red object stands in front of a blue object, and the player looks through a blue mirror. The red object is not drawn in that mirror, so it does not hide the blue one. A shot aimed at the blue reflection passes through the red object and hits the blue one.

There can be one or multiple entities linked to the player through the same mirror.

## Activation, viewport culling, and distance opacity

By default (`always_active = false`), a mirror activates its `SubViewport` rendering, reflection-chain building, and entity linking only while all of the following hold:

- Some portion of its reflecting front face lies inside the player camera's view frustum (nested mirrors reflected inside another mirror likewise render only while their reflected quad lies inside the player camera's frustum).
- The player observes it from its reflecting front side, with an unoccluded real-world sightline to the glass.
- When `use_activation_distance` is enabled (default), the distance from the observer viewpoint to the bounded mirror glass is less than `opaque_distance` (default `25 m`).

Between `fade_start_distance` (default `20 m`) and `opaque_distance` (default `25 m`), the mirror smoothly crossfades its live reflection into a configurable solid `inactive_color` inside its pigment frame. At or beyond `opaque_distance`—whether viewed directly or along an unfolded nested reflection path—the glass becomes completely opaque, pauses its `SubViewport`, and cannot be shot through. Setting `fade_start_distance` equal to or above `opaque_distance` produces an instant cutoff at `opaque_distance`, and turning `use_activation_distance` off keeps the mirror active at any distance. Enabling `always_active` keeps a mirror's `SubViewport` updating when off-screen while still respecting real-world obstacle occlusion and `opaque_distance`.

Mirrors can share culling, activation distance, resolution, and visual settings through reusable **MirrorPreset** resources (`entities/mirror/presets/default.tres`), applied from the **Mirror preset** row at the top of the Inspector without changing a mirror's per-instance `size`, `pigment`, `can_change_color`, or `color_cycle`.

## What a mirror shows

A mirror draws world geometry, the player, and only the entities whose pigment is compatible with that mirror. A nested mirror uses the **RYB additive mix** of every mirror along the chain `[InnerMirror, ..., OuterMirror]`:

- `Red + Yellow = Orange`
- `Yellow + Blue = Green`
- `Red + Blue = Violet`
- Mixing identical pigments preserves that pigment (`Yellow + Yellow = Yellow`).
- Mixing pigments that span all three primaries (`Red`, `Yellow`, and `Blue` — such as `Red + Green`, `Yellow + Violet`, `Blue + Orange`, two different secondary hues, or any pigment mixed with `White`) produces `White`.

> **Example.** When a yellow mirror is seen reflected inside a blue mirror, the nested mirror inside the blue mirror becomes a **green mirror** (with a green frame). Its glass shows green and white objects, not yellow or blue ones.

Nested mirrors are drawn up to a configurable **render depth** (Project Settings, `lookey/mirrors/max_render_depth`, from 1 to 5, default 3). Depth 1 draws no mirror inside another mirror, depth 2 draws a mirror inside a mirror, and every extra level draws a mirror inside the glass of a mirror that is itself reflected inside the mirror the player looks at. Each extra level adds more views to render, so a higher depth costs more GPU time. The render depth only changes what is drawn: a shot always follows reflection chains at least three mirrors deep, so a graphics setting never changes which reflections can be shot.

Glass drawn deeper mixes the pigments of every mirror in its chain with the same rule, so a chain covering `Red`, `Yellow` and `Blue` (or two different secondary hues) shows a **white** frame and behaves as a white mirror. Each mirror shows its own correct view in every mirror it appears in, even when several mirrors show it at the same time.

> **Example.** A red mirror is seen inside a blue mirror, which is seen inside a yellow mirror. Inside the yellow mirror, the blue mirror's glass is green, and inside that green glass the red mirror's glass is **white**: it shows every hue.

An entity that is in the mirror (a hidden-entity) is drawn solid in a compatible mirror and is invisible in the real-world. An entity that is in the world (a manifest-entity) is invisible to the mirror camera itself. The mirror draws a semi-transparent copy of its mesh instead, so the player sees it faded in the glass. Sprites, labels, particles, and multimeshes do not get that copy, so they do not appear in mirrors while the entity is in the world. An entity whose pigment does not match is left out of that mirror entirely, even when it is standing in the room. A yellow door, for example, is missing from a red mirror, so that mirror shows an open doorway.

## Pigment compatibility

A hue mirror shows and shoots only entities with the same hue pigment or with white pigment.

A white mirror shows and shoots every hue entity and every white entity.

> **Example.** A blue object seen through a yellow mirror cannot be shot, because their pigments do not match.

## Mirror shot

The right mouse button (`shoot_mirror`) shoots the reflection under the crosshair.

The shot bounces through mirrors along the reflection path. It uses the mixed pigment of the mirrors it has bounced through. It hits an entity only after at least one bounce, and only when that entity's pigment is compatible. Shooting the entity directly in the real-world does nothing. Shooting it again, by aiming at its reflection, swaps it back.

While the crosshair rests on a reflection that can be shot, a ring in that entity's pigment appears around the circle. The circle in the middle stays white: hollow, or filled when you can pick something up. Looking away clears the ring.

- **In the mirror** (hidden-entity): invisible and non-solid in the real-world, drawn solid in a compatible mirror.
- **In the world** (manifest-entity): visible and solid in the real-world, drawn semi-transparent in a compatible mirror.

The new state stays when the player looks away.

> **Example.** A yellow object starts in the mirror. The player aims at it inside a yellow mirror and presses the right mouse button. The object becomes solid in the room, and its reflection turns semi-transparent. Pressing the right mouse button on that reflection sends it back into the mirror.

Coming back into the world turns the solid collider on. If that collider overlaps the player, and the player is not carrying the object, the player is pushed away. If it overlaps another entity, it stays non-solid until that overlap clears. Going into the mirror turns the solid collider off. A carry ends unless **overrides_mirrors** is on.

## Color-changing mirror

A mirror can have **Can Change Color** turned on. While the player looks straight at that mirror and presses `C` (`cycle_mirror_color`), its pigment steps through its color list. The default list is red, orange, yellow, green, blue, violet, white. A mirror seen only inside another mirror cannot be recolored. Objects that are already in the world or in the mirror stay where they are. The new color only changes which of them this mirror can show and shoot.

# Grab

Any 3D object—including a pigment entity, a mirror, or a plain mesh—can be picked up when it has a **Grabbable** child (or **GrabbableEntity**, which extends **Grabbable** with mirror override control). **Grabbable** discovers the parent's collider (or builds one from its meshes) and matches the project's `grab` physics layer automatically. While its solid collider is on, the player looks at it, presses interact or the left mouse button, and carries it. While carried, collisions between the held object and the player are disabled so bringing it close or rotating it never pushes the player around, while it still collides normally with the room and other solid entities. Pressing interact again lets it go. If it does not overlap the player on release, collision with the player returns right away; if it overlaps the player when let go, player collision stays off until the object and the player separate. Gravity drops it, and it can come to rest on the room. While it is held, the mouse wheel sets the distance, T and the mouse turn it, and the left mouse button throws it. Each **Grabbable** (and **GrabbableEntity**) can customize these actions in the Inspector: pickup availability and reach, horizontal/vertical movement, distance adjustment and hold distance, player-yaw following, horizontal/vertical/diagonal rotation locks, upright lock, angle snapping, throwing, and release physics (fall, float, or freeze in place, rotation lock, and body mass).

The **GrabbableEntity** node's **overrides_mirrors** also allows that pickup on a pigment entity while it is in the mirror and therefore non-solid. The object stays non-solid. The player finds it because the crosshair fills, and walks through it. Letting go drops it onto the room without making it solid.

The solid collider on a pigment entity follows whether it is in the world or in the mirror. A grab never turns it on. If a shot sends the object into the mirror while it is held and **overrides_mirrors** is off, the carry ends and the object falls. With **overrides_mirrors** on, the carry keeps going.

# Interaction transitions

When an entity comes back into the world, its collider is re-enabled.

If the re-enabled collider overlaps the player, the player is pushed away, unless the player is actively carrying that entity—in which case player collision stays suppressed until the carry ends and they separate.

# Glossary

- **Entity**: A game element that can interact with other entities.
- **Player**: The entity controlled by the player.
- **Object**: An entity that can interact with other entities. An object can be either a manifest-entity or a hidden-entity.
- **Manifest-entity**: An entity that is in the world: visible and solid in the real-world, and semi-transparent inside a compatible mirror.
- **Hidden-entity**: An entity that is in the mirror: invisible and non-solid in the real-world, and solid inside a compatible mirror.
- **Pigment**: A color property of an entity or mirror. Pigments can be hue pigments or white.
- **Hue pigment**: A specific color pigment, such as red, orange, yellow, green, blue, or violet.
- **White pigment**: An agnostic pigment that is compatible with every mirror pigment.
- **Real-world**: The normal game world as it is.
- **Reflected-world**: The reflection of the real-world inside any mirror.
- **Link**: The reflection path a shot travels from an entity to the player through one or more mirrors.
- **Mirror shot**: Aiming at an entity's reflection and pressing the right mouse button, which swaps that entity between the mirror and the world.
- **Can Change Color**: A mirror setting. While it is on, `C` cycles that mirror's pigment when the player looks straight at it.
- **Collider**: A physical boundary that allows an entity to block or be blocked by other entities.
- **Grabbable**: A child node that lets the player pick up any 3D object (including mirrors, plain meshes, or pigment entities) while it is solid, carry it, and put it down by discovering its collider or meshes automatically.
- **overrides_mirrors**: A setting on the `GrabbableEntity` node. The player can also pick this pigment entity up while it is in the mirror and non-solid. The object stays non-solid: the player finds it with the crosshair and walks through it.
