import 'package:flutter/material.dart';

class BobaDrink {
  const BobaDrink({
    required this.id,
    required this.name,
    required this.liquid,
    required this.deep,
    required this.straw,
    required this.viscosity,
    required this.transmission,
  });

  final String id;
  final String name;
  final Color liquid;
  final Color deep;
  final Color straw;
  final double viscosity;
  final double transmission;
}

const drinks = <BobaDrink>[
  BobaDrink(
    id: 'brown-sugar',
    name: 'Brown sugar',
    liquid: Color(0xFF8A4A1C),
    deep: Color(0xFF4A220E),
    straw: Color(0xFF6B4428),
    viscosity: 0.18,
    transmission: 0.08,
  ),
  BobaDrink(
    id: 'taro',
    name: 'Taro',
    liquid: Color(0xFF9A68C0),
    deep: Color(0xFF5C3480),
    straw: Color(0xFFD7C4EA),
    viscosity: 0.28,
    transmission: 0.04,
  ),
  BobaDrink(
    id: 'thai',
    name: 'Thai tea',
    liquid: Color(0xFFD06A18),
    deep: Color(0xFFA0440C),
    straw: Color(0xFFE08A32),
    viscosity: 0.16,
    transmission: 0.06,
  ),
  BobaDrink(
    id: 'strawberry',
    name: 'Strawberry',
    liquid: Color(0xFFC84A5C),
    deep: Color(0xFF8E2438),
    straw: Color(0xFFE89AAA),
    viscosity: 0.12,
    transmission: 0.10,
  ),
  BobaDrink(
    id: 'matcha',
    name: 'Matcha',
    liquid: Color(0xFF6A9A32),
    deep: Color(0xFF3A641C),
    straw: Color(0xFFB7D56A),
    viscosity: 0.22,
    transmission: 0.05,
  ),
  BobaDrink(
    id: 'milk-tea',
    name: 'Milk tea',
    liquid: Color(0xFFB07A3C),
    deep: Color(0xFF6E4524),
    straw: Color(0xFFC9A06A),
    viscosity: 0.17,
    transmission: 0.07,
  ),
];
