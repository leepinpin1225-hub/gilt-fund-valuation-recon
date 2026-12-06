"""P1: IGLT line-level valuation check + fund-level NAV rebuild.
Market value from iShares = par x (clean price + accrued interest) / 100.
We recompute accrued interest with the gilt Actual/Actual convention and the
ex-dividend rule (7 business days before each coupon), then compare."""
import datetime as dt, json, math
from pathlib import Path

D = Path(__file__).resolve().parent.parent / 'data'
RES = Path(__file__).resolve().parent.parent / 'results'
UK_HOL = {dt.date(2026,12,25), dt.date(2026,12,28), dt.date(2027,1,1)}  # only needed near the valuation date

def bday_back(d, n):
    while n:
        d -= dt.timedelta(days=1)
        if d.weekday() < 5 and d not in UK_HOL:
            n -= 1
    return d

def add_months(d, m):
    y, mo = divmod(d.month - 1 + m, 12)
    y += d.year; mo += 1
    last = [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mo - 1]
    return dt.date(y, mo, min(d.day, last))

def coupon_dates(maturity, settle):
    """previous and next regular coupon dates around settle (semi-annual)."""
    nxt = maturity
    while add_months(nxt, -6) > settle:
        nxt = add_months(nxt, -6)
    prv = add_months(nxt, -6)
    return prv, nxt

def accrued(coupon, maturity, issue, settle):
    prv, nxt = coupon_dates(maturity, settle)
    period = (nxt - prv).days
    c_half = coupon / 2
    xd = bday_back(nxt, 7)
    long_first = issue > prv
    if settle > xd:   # ex-dividend: buyer does not get next coupon -> negative accrued
        return -c_half * (nxt - settle).days / period, 'ex-div', prv, nxt, xd, long_first
    return c_half * (settle - max(prv, issue) if long_first else settle - prv).days / period, 'cum', prv, nxt, xd, long_first

def snap(c):  # vendor file rounds coupons to 2dp; gilt coupons are multiples of 1/8
    return round(c * 8) / 8

def d8(s):
    return dt.date(int(s[:4]), int(s[4:6]), int(s[6:]))

rows = []
for line in (D / 'iglt_holdings.txt').read_text().split('\n'):
    if not line.strip():
        continue
    k, mv, par, px, dur, mat, cpn, eff = line.split(';')
    rows.append(dict(kind=k, mv=float(mv), par=float(par), px=float(px), dur=float(dur), mat=mat, cpn=float(cpn), eff=eff))

gilts = [r for r in rows if r['kind'] == 'T']
cash = [r for r in rows if r['kind'] == 'C']

best = None
for settle in (dt.date(2026, 12, 3), dt.date(2026, 12, 4)):
    errs = []
    for r in gilts:
        ai, *_ = accrued(snap(r['cpn']), d8(r['mat']), d8(r['eff']), settle)
        model_mv = r['par'] * (r['px'] + ai) / 100
        errs.append(abs(model_mv - r['mv']) / r['par'] * 100)
    score = sum(errs) / len(errs)
    print('settle', settle, 'mean abs diff per 100 nominal', round(score, 5))
    if best is None or score < best[1]:
        best = (settle, score)
settle = best[0]

TOL = 0.005 + 1e-6  # half a penny per 100 nominal = price rounding in the vendor file
out = []
for r in gilts:
    c = snap(r['cpn'])
    ai, status, prv, nxt, xd, lf = accrued(c, d8(r['mat']), d8(r['eff']), settle)
    implied_ai = r['mv'] / r['par'] * 100 - r['px']
    diff = implied_ai - ai
    model_mv = r['par'] * (r['px'] + ai) / 100
    out.append(dict(maturity=r['mat'], coupon_file=r['cpn'], coupon=c, par=r['par'], price=r['px'], mv=r['mv'],
                    duration=r['dur'], issue=r['eff'], status=status, long_first=lf,
                    prev_cpn=prv.isoformat(), next_cpn=nxt.isoformat(), xd=xd.isoformat(),
                    ai_model=round(ai, 6), ai_implied=round(implied_ai, 6), diff_per100=round(diff, 6),
                    mv_model=round(model_mv, 2), mv_diff=round(r['mv'] - model_mv, 2),
                    within_tol=abs(diff) <= TOL))

n_ok = sum(o['within_tol'] for o in out)
n_xd = sum(o['status'] == 'ex-div' for o in out)
coupon_rounded = sum(abs(o['coupon_file'] - o['coupon']) > 1e-9 for o in out)
tot_mv = sum(r['mv'] for r in rows)
gilt_mv = sum(r['mv'] for r in gilts)
model_gilt_mv = sum(o['mv_model'] for o in out)
accrued_total = sum(o['par'] * o['ai_model'] / 100 for o in out)
clean_total = sum(o['par'] * o['price'] / 100 for o in out)
w_dur = sum(o['mv'] * o['duration'] for o in out) / gilt_mv

fund_na_0412 = 4247241937.0  # iShares key facts: net assets of fund, 4 Dec 2026

summary = dict(
    settle=settle.isoformat(), lines=len(gilts), within_tol=n_ok, outside_tol=len(gilts) - n_ok,
    ex_div_lines=n_xd, coupons_rounded_in_file=coupon_rounded,
    total_mv=round(tot_mv, 2), gilt_mv=round(gilt_mv, 2), cash_mv=round(sum(r['mv'] for r in cash), 2),
    model_gilt_mv=round(model_gilt_mv, 2), model_vs_file_gilt_mv=round(gilt_mv - model_gilt_mv, 2),
    model_vs_file_bps=round((gilt_mv - model_gilt_mv) / gilt_mv * 1e4, 3),
    clean_total=round(clean_total, 2), accrued_total=round(accrued_total, 2),
    weighted_duration=round(w_dur, 2), total_par=round(sum(r['par'] for r in gilts), 2),
    fund_net_assets_0412=fund_na_0412,
)
def long_first_ai(o):
    # DMO long first dividend: accrue from issue to the quasi-coupon date, then from it to settlement
    c = o['coupon'] / 2
    prv = dt.date.fromisoformat(o['prev_cpn']); nxt = dt.date.fromisoformat(o['next_cpn'])
    q_prev = add_months(prv, -6); iss = d8(o['issue'])
    return c * ((prv - iss).days / (prv - q_prev).days + (settle - prv).days / (nxt - prv).days)
for o in out:
    o['explanation'] = ''
    if not o['within_tol'] and d8(o['issue']) > add_months(dt.date.fromisoformat(o['prev_cpn']), -6) and d8(o['issue']) < dt.date.fromisoformat(o['prev_cpn']) and o['issue'] >= '20260101':
        alt = long_first_ai(o)
        o['ai_long_first'] = round(alt, 6); o['diff_long_first'] = round(o['ai_implied'] - alt, 6)
        if abs(o['diff_long_first']) <= TOL:
            o['explanation'] = 'Long first coupon (new issue): resolved when accrual starts at the issue date'
breaks = [o for o in out if not o['within_tol']]
summary['explained_breaks'] = sum(1 for o in breaks if o['explanation'])
json.dump(dict(summary=summary, lines=out, breaks=breaks), open(RES / 'summary_latest.json', 'w'), indent=1)
print(json.dumps(summary, indent=1))
for b in breaks:
    print('BREAK', b['maturity'], b['coupon'], b['status'], b['long_first'], b['issue'], b['ai_model'], b['ai_implied'], b['diff_per100'])
