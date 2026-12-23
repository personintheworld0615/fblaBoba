# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

The primary user is someone building a drink on a counter: they pick toppings, watch them land in a cup, and judge the result visually. This first surface is a prototype of that moment. FBLA project context is assumed from the workspace name; audience details beyond that are still open.

## Product Purpose

Make a live 3D boba cup that feels like a small polished game: choose a topping, see it in the scoop, pour it in, and get a different pile each time. Success is that the cup, glass, shadows, spin, scoop, and pour all read clearly without Blender models.

## Positioning

The drink is assembled in real time. Topping choice, scoop contents, pour order, and the settled pile are live, not a baked animation.

## Operating Context

First preview target is macOS on this machine. The user will later replace primitive shapes with `.glb` models. Flutter 3.50.4 and `flutter_scene` are the current 3D stack.

## Capabilities and Constraints

Confirmed:
- 3D cup with glass-like material and shadows
- Cup spins
- Toppings sit at the top of the screen
- Selected topping appears in the scoop
- Pour drops toppings into the cup
- Outcome varies by a seeded pour
- No Blender models in this version

Open:
- Final product name and brand
- Which `.glb` assets will replace the primitives
- Whether later versions target phones first

## Brand Commitments

The user asked for a bright boba-shop counter look: cream, wood, daylight. They asked for a game-like scene that is more polished, with 3D glass and shadows.

## Evidence on Hand

No cup, scoop, or topping models yet. No logo. Do not invent a shop name as if it were real branding.

## Product Principles

- The cup is the interface.
- Topping choice must be visible in the scoop before the pour.
- Motion should explain the drink being made.
- Primitive geometry is temporary; the scene should be ready to swap in `.glb` models later.

## Accessibility & Inclusion

No product-specific accessibility requirement was confirmed. Controls should remain labeled and tappable.
