# Growth reference data

`assets/growth/who.json` and `assets/growth/cdc.json` hold the LMS parameters
(L, M, S) the app uses to turn a height, weight or BMI into a percentile.
They are generated from the official published tables, never hand-edited.

## Sources

WHO Child Growth Standards (0 to 5 years), expanded z-score tables:

- `https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators/length-height-for-age/expandable-tables/lhfa-{boys,girls}-zscore-expanded-tables.xlsx`
- `https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators/weight-for-age/expanded-tables/wfa-{boys,girls}-zscore-expanded-tables.xlsx`
- `https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators/body-mass-index-for-age/expanded-tables/bfa-{boys,girls}-zscore-expanded-tables.xlsx`

WHO Growth Reference (5 to 19 years), expanded z-score tables:

- height-for-age `.../growth-reference-5-19-years/height-for-age-(5-19-years)/hfa-{boys,girls}-z-who-2007-exp.xlsx`
- weight-for-age (5 to 10 years only) `.../growth-reference-5-19-years/weight-for-age-(5-10-years)/`
- BMI-for-age `.../growth-reference-5-19-years/bmi-for-age-(5-19-years)/bmi-{boys,girls}-z-who-2007-exp.xlsx`

CDC 2000 Growth Charts, LMS parameters:

- `https://www.cdc.gov/growthcharts/data/zscore/statage.csv` (stature-for-age, 2 to 20 years)
- `https://www.cdc.gov/growthcharts/data/zscore/wtage.csv` (weight-for-age, 2 to 20 years)
- `https://www.cdc.gov/growthcharts/data/zscore/bmiagerev.csv` (BMI-for-age, 2 to 20 years)

The CDC infant tables (0 to 36 months) are deliberately not shipped: both CDC
and WHO recommend the WHO standards below age 2, and the app says so when a CDC
chart is asked for outside its range.

## Regenerating

Download the files above into a working directory as
`who/who_{lhfa,wfa,bfa}_{boys,girls}.xlsx`,
`who/who519_{hfa,wfa,bfa}_{boys,girls}.xlsx` and `cdc_{statage,wtage,bmiagerev}.csv`,
then run:

```
python build_reference_data.py
```

WHO's 0 to 5 tables are published day by day (1857 rows per sex per indicator).
The script thins them greedily, adding sample points until linear interpolation
of L, M and S reproduces the official percentiles everywhere to within 0.05
percentile points, and it forces days 730 and 731 to be kept so the real step
where WHO switches from recumbent length to standing height survives. CDC tables
are already about monthly and ship verbatim.
