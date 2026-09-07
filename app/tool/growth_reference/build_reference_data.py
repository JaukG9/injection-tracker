"""Builds the app's WHO/CDC LMS reference assets from the official source tables.

WHO publishes the 0-5y standards day by day (1857 rows per sex per indicator),
which is far more resolution than a phone app needs. Rather than thin those on a
fixed grid, we greedily add sample points until linear interpolation of L/M/S
reproduces the official percentiles everywhere to within TOLERANCE, so the
shipped tables are small but never visibly wrong. CDC tables are already ~monthly
and are shipped verbatim.
"""
import csv, json, math, os
from xlsx import read

DAYS_PER_MONTH = 30.4375
TOLERANCE = 0.05          # max percentile-point error allowed anywhere
Z_CHECK = (-3, -2, -1, 0, 1, 2, 3)


def lms_value(L, M, S, z):
    if abs(L) < 1e-7:
        return M * math.exp(S * z)
    return M * (1 + L * S * z) ** (1 / L)


def zscore(x, L, M, S):
    if abs(L) < 1e-7:
        return math.log(x / M) / S
    return ((x / M) ** L - 1) / (L * S)


def norm_cdf(z):
    return 0.5 * (1 + math.erf(z / math.sqrt(2)))


def read_table(path, age_col, to_months):
    rows = read(path)
    hdr = [h.strip() for h in rows[0]]
    i = {h: n for n, h in enumerate(hdr)}
    out = []
    for r in rows[1:]:
        if not r or not r[i[age_col]]:
            continue
        out.append((to_months(float(r[i[age_col]])),
                    float(r[i['L']]), float(r[i['M']]), float(r[i['S']])))
    out.sort()
    return out


def interp(series, t):
    if t <= series[0][0]:
        return series[0][1:]
    if t >= series[-1][0]:
        return series[-1][1:]
    lo, hi = 0, len(series) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if series[mid][0] <= t:
            lo = mid
        else:
            hi = mid
    a, b = series[lo], series[hi]
    f = (t - a[0]) / (b[0] - a[0])
    return tuple(a[k + 1] + (b[k + 1] - a[k + 1]) * f for k in range(3))


def errors(full, idx):
    """Per-row max percentile error of the subset `idx` against the full table."""
    sub = [full[i] for i in sorted(idx)]
    out = []
    for n, (t, L, M, S) in enumerate(full):
        L2, M2, S2 = interp(sub, t)
        worst = 0.0
        for z in Z_CHECK:
            x = lms_value(L, M, S, z)
            try:
                worst = max(worst, abs(norm_cdf(z) - norm_cdf(zscore(x, L2, M2, S2))) * 100)
            except (ValueError, ZeroDivisionError):
                worst = float('inf')
        out.append(worst)
    return out


def thin(full, forced=()):
    """Smallest subset (greedy) whose interpolation stays within TOLERANCE."""
    idx = {0, len(full) - 1} | {f for f in forced if 0 <= f < len(full)}
    while True:
        errs = errors(full, idx)
        worst = max(range(len(full)), key=lambda n: errs[n])
        if errs[worst] <= TOLERANCE:
            return [full[i] for i in sorted(idx)], errs[worst]
        idx.add(worst)


def pack(series):
    return {
        't': [round(p[0], 4) for p in series],
        'l': [round(p[1], 6) for p in series],
        'm': [round(p[2], 4) for p in series],
        's': [round(p[3], 6) for p in series],
    }


SEX = {'male': ('boys', '1'), 'female': ('girls', '2')}
# WHO switches from recumbent length to standing height at day 731; that step is
# real and must survive thinning.
FORCED = (730, 731)

print('WHO')
who = {'source': 'WHO', 'charts': {}}
for chart, (young, older) in {
    'heightForAge': ('who/who_lhfa_%s.xlsx', 'who/who519_hfa_%s.xlsx'),
    'weightForAge': ('who/who_wfa_%s.xlsx', 'who/who519_wfa_%s.xlsx'),
    'bmiForAge':    ('who/who_bfa_%s.xlsx', 'who/who519_bfa_%s.xlsx'),
}.items():
    who['charts'][chart] = {}
    for sex, (tag, _) in SEX.items():
        full = read_table(young % tag, 'Day', lambda d: d / DAYS_PER_MONTH)
        kept, err = thin(full, FORCED)
        old = read_table(older % tag, 'Month', lambda m: m)
        series = [p for p in kept if p[0] < old[0][0]] + old
        who['charts'][chart][sex] = pack(series)
        print(f'  {chart:13s} {sex:6s} 0-5y {len(full)}->{len(kept)} (err {err:.4f}), '
              f'+{len(old)} older = {len(series)} pts, {series[0][0]:.1f}-{series[-1][0]:.1f} mo')

print('CDC (shipped verbatim)')
cdc = {'source': 'CDC', 'charts': {}}
for chart, path in {
    'heightForAge': 'cdc_statage.csv',
    'weightForAge': 'cdc_wtage.csv',
    'bmiForAge': 'cdc_bmiagerev.csv',
}.items():
    cdc['charts'][chart] = {}
    for sex, (_, code) in SEX.items():
        rows = [r for r in csv.DictReader(open(path, encoding='utf-8-sig'))
                if r['Sex'] == code]
        s = sorted((float(r['Agemos']), float(r['L']), float(r['M']), float(r['S']))
                   for r in rows)
        cdc['charts'][chart][sex] = pack(s)
        print(f'  {chart:13s} {sex:6s} {len(s)} pts, {s[0][0]:.1f}-{s[-1][0]:.1f} mo')

OUT = os.path.abspath(os.path.join(
    'C:/Users/ayaan/Desktop/VS Code Parent/injection-tracker/app/app/assets/growth'))
os.makedirs(OUT, exist_ok=True)
for name, data in (('who.json', who), ('cdc.json', cdc)):
    p = os.path.join(OUT, name)
    with open(p, 'w', encoding='utf-8') as f:
        json.dump(data, f, separators=(',', ':'))
    print(name, os.path.getsize(p), 'bytes')
