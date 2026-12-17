# Experiment exp1-quant-context

- mode: fast; method version 1; seed 20261217
- task: go-leaf-attempts (version 1); baseline: baseline
- weights: sha256 111111111111
- lab_sha256: def456
- ygg_build: abc123

## Arms

| arm | differs from the baseline in | weights | context | cells |
| --- | --- | --- | --- | --- |
| baseline | - | UD-IQ4_XS (57f20df0) | 102400 | 1 |
| iq3-100k | weights | IQ3_XXS (867c72a4) | 102400 | 1 |
| iq3-256k | engine, weights | IQ3_XXS (867c72a4) | 262144 | 1 |
| iq3-512k | engine, weights | IQ3_XXS (867c72a4) | 524288 | 1 |

## Results

| arm | valid cells | invalid | pass rate | unreliable | verdict | score | wins |
| --- | --- | --- | --- | --- | --- | --- | --- |
| baseline (baseline) | 1 | 0 | 100% | - | - | - | - |
| iq3-100k | 1 | 0 | 100% | no | screening: promising | 0.4593 (indicative) | active_time_min, turns |
| iq3-256k | 1 | 0 | 100% | no | screening: promising | 6.159 (indicative) | active_time_min, compactions, turns |
| iq3-512k | 0 | 1 | - | no | not scored: no valid cell | - | - |

## KPIs

Median, then each passing cell's value, then the label against the baseline.

| KPI | baseline (baseline) | iq3-100k | iq3-256k | iq3-512k |
| --- | --- | --- | --- | --- |
| active_time_min | 11.5 (11.5) | 10 (10) better | 7.25 (7.25) better | - |
| turns | 50 (50) | 48 (48) better | 30 (30) better | - |
| attempts | 2 (2) | 2 (2) same | 1 (1) better | - |
| first_pass | 0 (0) | 0 (0) same | 1 (1) better | - |
| harness_repairs | 1 (1) | 1 (1) same | 0 (0) better | - |
| compactions | 2 (2) | 2 (2) same | 0 (0) better | - |

## Cells

| arm | repeat | class | reason |
| --- | --- | --- | --- |
| baseline | 0 | pass | - |
| iq3-100k | 0 | pass | - |
| iq3-256k | 0 | pass | - |
| iq3-512k | 0 | invalid | out of memory |

## Notes

- one note
