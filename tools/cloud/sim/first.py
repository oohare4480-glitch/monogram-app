# 起動して最初に触る試験(Finger.swift の testFirst)のまとめ: first.py 結果のフォルダ
# 送っても一覧が動かなかったとき、アプリのせいか、混んだMacのせいかを見分ける。
# 0.2秒かけて動く指の「動いた」が、混んだMacでは1つにまとまって届き、一覧が動かないことがある(試験 #202・#208。速いMacの #209 では、6回とも動いた)。
# 動いたかどうかは、アプリが書いた一覧の位置で見る(写真を比べると、時計の「分」が変わっただけで違う絵になる)
import os, re, sys
out = sys.argv[1]; T = open(out + '/testFirst.txt', encoding='utf8').read().split('\n'); k, rec = None, {}
for l in T:
    m = re.search(r'触った記録 (\d)', l)
    if m: k = m[1]; rec[k] = []; continue
    if re.search(r'起動 \d|写真|送る \d| END', l): k = None; continue
    if k and l.strip(): rec[k].append(l)
for k, L in rec.items():
    n = f'起動して最初の1回 {k}'; down = next((float(x.split()[0]) for x in L if ' 下 ' in x), None); y = [int(m[1]) for m in (re.search(r'一覧(-?\d+)/', x) for x in L) if m]
    if down is None: print(f'-- {n}: 指がアプリに届いていない'); continue
    if y and max(y) - min(y) > 20: print(f'OK {n} {max(y)}まで動いた'); continue
    st = ''.join(m[1] for m in (re.search(r'UIScrollViewPanGestureRecognizer=(\d)', x) for x in L) if m)   # ページを送る係の様子。1=始まった 2=動いた 3=終わった
    long = []; f = f'{out}/stall-first{k}.txt'
    if os.path.exists(f): long = [int(m[2]) for m in re.finditer(r'^([\d.]+) (\d+)ミリ秒', open(f, encoding='utf8').read(), re.M) if down - .4 < float(m[1]) < down + .6 and int(m[2]) >= 80]
    why = f'送る係の様子 {st or "なし"}、触れた前後の止まり {long or "なし"}'
    print(f'-- {n}: 動かない。指の動きがまとまって届いた(混んだMac)。{why}' if '2' not in st and not long else f'NG {n}: 送っても動かない。{why}')
