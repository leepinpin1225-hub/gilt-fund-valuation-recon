"""Turn the iShares IGLT holdings CSV you download into the compact file the scripts and the SQL lab use.
Download: ishares.com > iShares Core UK Gilts UCITS ETF (IGLT) > Holdings > Detailed Holdings and Analytics
(or the holdings CSV), save it as data/raw/IGLT_holdings.csv. The raw file is for personal use, so it is not in this repo."""
import csv, sys
from pathlib import Path
MON = dict(Jan='01', Feb='02', Mar='03', Apr='04', May='05', Jun='06', Jul='07', Aug='08', Sep='09', Sept='09', Oct='10', Nov='11', Dec='12')
def d8(s):
    p = s.split('/'); return p[2] + MON[p[1]] + p[0] if len(p) == 3 else '-'
src = Path(sys.argv[1] if len(sys.argv) > 1 else 'data/raw/IGLT_holdings.csv')
lines = src.read_text(encoding='utf-8-sig').splitlines()
start = next(i for i, l in enumerate(lines) if l.startswith('Ticker,'))
out = []
for r in csv.DictReader(lines[start:]):
    if not r.get('Market Value'):
        continue
    kind = 'T' if r['Sector'] == 'Treasury' else 'C'
    num = lambda k: r[k].replace(',', '')
    out.append(';'.join([kind, num('Market Value'), num('Par Value'), r['Price'], r['Duration'], d8(r['Maturity']), r['Coupon (%)'], d8(r['Effective Date'])]))
dst = Path('data/iglt_holdings.txt'); dst.parent.mkdir(exist_ok=True, parents=True); dst.write_text('\n'.join(out))
print(f'{len(out)} lines written to {dst}')
