# Phase 1: add multiply

## Goal

`src/math.js` exports `multiply(a, b)`, which returns the product of two numbers.

## Files, in edit order

1. `src/math.js`: add `export function multiply(a, b)` below `add` (`src/math.js:1-3`), same style.
2. `test/math.test.js`: add one `test("multiply ...")` case beside the `add` case (`test/math.test.js:5-7`): `multiply(2, 3)` is `6` and `multiply(4, 0)` is `0`.

## Rules that bind these files

- ES modules (`package.json:4`); the test runner is `node:test`, no new dependency.

## Verify

`node --test` from the repo root.

## Acceptance

`node --test` passes with 2 tests; `add` is unchanged.
