---
name: Boba counter
description: Daylight boba-shop counter with a live glass cup as the hero.
colors:
  plaster: "#F3E6D4"
  plaster-deep: "#E7D3B8"
  wood: "#8A5A32"
  wood-dark: "#5C3A20"
  ink: "#2C2118"
  ink-soft: "#5C4A3A"
  tea: "#C9843A"
  cream: "#FFF8EE"
  pearl: "#3B2416"
  leaf: "#3F6B45"
typography:
  display:
    fontFamily: "Avenir Next, Avenir, sans-serif"
    fontSize: "28px"
    fontWeight: 600
  body:
    fontFamily: "Avenir Next, Avenir, sans-serif"
    fontSize: "15px"
    fontWeight: 500
rounded:
  sm: "10px"
  md: "18px"
  pill: "999px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "24px"
---

# Design System

## Overview

The first surface is a daylight shop counter. The 3D cup sits in the middle like a drink being made in front of you. UI chrome stays quiet so glass, tea, and toppings carry the scene.

THESIS: the cup is the product, not a menu grid.
OWN-WORLD: cream plaster, honey wood, tea amber, dark ink type.
STORY: pick a topping, see it in the scoop, pour, watch a unique pile settle.
FIRST VIEWPORT: topping chips along the top, spinning cup in the center, pour control at the bottom.
FORM: bright boba-shop counter, pinned by the user.

## Colors

Plaster and cream make the daylight counter. Wood is the counter edge and scoop handle. Tea amber is the drink and the primary action. Ink is type. Leaf is a small fresh accent, not a second brand color.

## Typography

Avenir Next on macOS. Display for the drink title, body for topping names and status. No decorative all-caps labels.

## Layout

Full-window scene. Toppings overlay the top. Pour and reset overlay the bottom. The cup stays centered and large.

## Elevation & Depth

Depth comes from the 3D scene: contact shadows, glass transmission, and the wood counter. UI chips use a soft offset shadow, not a glow.

## Shapes

Chips and the pour button are pills. The counter is a wide wood plane. The cup is a tapered cylinder with a rim.

## Components

Topping chips show the topping color and name. The selected chip is filled with tea amber. Pour is the only large action. Reset is quieter.

## Do's and Don'ts

- Do keep the cup unobstructed.
- Do show the selected topping in the scoop before pouring.
- Don't cover the glass with heavy panels.
- Don't use a dark studio look; this surface is daylight.
