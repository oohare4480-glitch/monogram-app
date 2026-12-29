"""指で引いたときの一覧の動き(アプリの pull.txt)を、数字で確かめる。
  python3 judge.py pull.txt [frames.txt] [trail.txt] [finger.txt touch.txt]  … ○×を出す。frames.txt(録画の絵から測った位置)があれば、アプリの申告した位置と合っているかも見る。trail.txt(アプリの足あと)があれば、払ったとおりに画面が替わったかも見る
  python3 judge.py pull.txt --frames  … コマ送りで見たい所(離したところ・戻るところ)を、frames.swift に渡す形で出す
1行 = 時刻 サイト 一覧の下がり 見えている一覧の下がり 印(指=触っている 流=流れて戻る 待=読み直し中 写=写しを出している) 指が動いた分 一覧の上の端
数字は、アプリが「こう描いてと頼んだ値」。iPhoneが頼んだとおりに描いたかは、録画から測った位置とくらべる(#63では、数字は合格なのに、一覧が元の位置へ戻されていた)"""
import re, sys
sys.stdout.reconfigure(encoding='utf-8'); runs, bad, undone, cut_ = [], 0, [], True
for l in open(sys.argv[1], encoding='utf8'):
    p = l.split()
    if p and p[0] == '--': cut_ = True   # アプリが1回分を書き終えた印。途中で0.4秒より長く間があいても、忙しくて止まっていただけなので、分けない
    if p and p[0] == '戻された': undone.append(l.strip()[5:])
    if len(p) >= 4 and re.match(r'\d+\.\d+$', p[0]):
        t, y, v, f = float(p[0]), float(p[2]), float(p[3]), p[4] if len(p) > 4 else ''
        if cut_ or runs[-1]['host'] != p[1]: runs.append({'host': p[1], 'a': []}); cut_ = False
        runs[-1]['a'].append((t, v, f, float(p[5]) if len(p) > 5 else 0)); runs[-1]['top'] = float(p[6]) if len(p) > 6 else 115
# 離したところ(指→待)と、読み直しが済んで戻るところ
cut = []
def find(a): return next((k for k in range(1, len(a)) if '待' in a[k][2] and '待' not in a[k - 1][2]), None), next((k for k in range(len(a) - 1, 0, -1) if a[k][1] > 50), None)
for i, r in enumerate(runs): (r['go'], r['done']), r['n'] = find(r['a']), '%d-%s' % (i + 1, r['host'].split('.')[-2])
if '--frames' in sys.argv:
    # 最後の2つは、比べる絵(一覧が元の位置にあるとき)の時刻と、一覧の上の端
    for i, r in enumerate(runs):
        a = r['a']; still = a[0][0] - .06
        if '流' in a[0][2]: still = runs[i - 1]['a'][-1][0] + .5 if i and runs[i - 1]['host'] == r['host'] else 0   # 下から流れて戻るときは、その前に一番上にいたとき
        if r['go'] is None: print('%s-引いただけ|%.3f|1.2|0.033|%.3f|%.0f' % (r['n'], a[0][0], still, r['top'])); continue
        t = a[r['go']][0]; print('%s-離す|%.3f|1.5|0.024|%.3f|%.0f' % (r['n'], t - .5, still, r['top'])); print('%s-戻る|%.3f|0.9|0.016|%.3f|%.0f|%.3f' % (r['n'], a[r['done']][0] - .3, a[-1][0] + .5, r['top'], still))   # 中身が新しくなっているので、戻りきったあとの絵とくらべる。下のメニューは、引く前の絵(最後の数字)と同じでもよい
    sys.exit()
seen, blind = {}, []   # 録画の絵から測った位置と、録画が足りなくてくらべられなかった所
if len(sys.argv) > 2:
    for l in open(sys.argv[2], encoding='utf8'):
        p = l.split()
        if len(p) in (6, 7) and p[0] == '見た目': seen.setdefault(p[1], []).append(tuple(map(float, p[2:])))
def blink(r):
    """戻り始める1コマだけ、申告が0になることがある(動きを頼んだ直後、描く係に届く前の値を読んだだけ)。録画にも、そのとき上へ跳んだコマが写っていなければ、数えない"""
    a, pics = r['a'], [x for n, v in seen.items() if n.startswith(r['n'] + '-') for x in v if x[2] < 14]; skip = 0
    for k in range(len(a) - 2, 0, -1):
        if a[k][1] < 1 and a[k - 1][1] > 20 and a[k + 1][1] > 20:
            near = [x for x in pics if a[k - 1][0] - .02 < x[0] < a[k + 1][0] + .04]
            same = [x for x in pics if abs(x[0] - a[k][0]) < .004]   # その同じコマが写っていれば、1枚でも見分けられる(録画が前後のコマを落とすことがある。試験 #232)
            if (len(near) > 1 and min(x[1] for x in near) > a[min(k + 3, len(a) - 1)][1] - 8) or (same and min(x[1] for x in same) > a[k + 1][1] - 8): del a[k]; skip += 1
    if skip: print('--', r['n'], '録画に写っていない「1コマだけ0」を%d回とばした' % skip); r['go'], r['done'] = find(a)
def look(r, part):
    """録画に写っている位置が、アプリの申告どおりか。描かれるまでに1〜2コマかかるので、いちばん合う遅れを探してからくらべる"""
    n = r['n'] + '-' + part; s = [x for x in seen.get(n, []) if x[2] < 14]; a = r['a']
    b_ = [b for b in a if '流' not in b[2] or b[1] > .5]   # 一番上へ流れている途中は、写っているのが別の投稿なので、位置をくらべられない(#167)
    if '流' in a[0][2] and b_: s = [x for x in s if x[0] > b_[0][0] - .03]
    if not seen: return
    every = seen.get(n, [])
    if len(s) < 5 and len(every) < 5:   # 録画のほうが止まっていた(混んだMac)。アプリの申告した数字は、ほかの項目で見ている。何か所もあるときは、下でまとめて不合格にする
        blind.append(n); print('--', n, '録画に%dコマしか写っていないので、見た目はくらべられない' % len(every)); return
    swap = len(s) < 5   # 比べる絵(引く前)のあとで、サムネイルなどの中身が替わったところ(試験 #264 のYouTube)。絵の違いは大きいが、位置は測れているので、申告と合っているかだけを見る
    if swap: s = [x for x in every if '流' not in a[0][2] or x[0] > (b_[0][0] if b_ else 0) - .03]
    if len(s) < 5: ok(n + ' 見た目: 録画から位置を測れる', False, '測れたコマ%d/%d' % (len(s), len(every))); return
    def off(late):
        d = []
        for x in s:   # 前後1コマの申告の間に入っていれば、合っている。申告が抜けている間(離した瞬間に写しを作っていて、30ミリ秒より長くあく)と、記録のない時刻のコマは、くらべない
            t = x[0] - late; p, q = [b for b in b_ if b[0] <= t], [b for b in b_ if b[0] > t]; w = [b[1] for b in b_ if abs(b[0] - t) < .026]
            if w and not (p and q and q[0][0] - p[-1][0] > .03): d.append(max(0, min(w) - x[1], x[1] - max(w)))
        return sorted(d) if len(d) >= max(5, len(s) * .3) else [99] * 5
    late = min((k * .01 for k in range(-6, 7)), key=lambda k: (round(sum(min(20, v) for v in off(k)) / len(off(k)), 2), abs(k))); d = off(late)
    ok(n + ' 見た目: 申告した位置に描かれている', d[int(len(d) * .9)] < 4, ('(途中で中身の絵が替わった)' if swap else '') + '測れたコマ%d/%d 録画の遅れ%.2f秒 ずれ 真ん中%.1f 9割%.1f 最大%.1f' % (len(s), len(seen[n]), late, d[len(d) // 2], d[int(len(d) * .9)], d[-1]))
    def told(x): return min(b_, key=lambda b: abs(b[0] - (x[0] - late)))   # そのコマのとき、アプリが申告していた位置
    rest = [x[1] for x in s if '待' in told(x)[2] and abs(told(x)[1] - 56) < .6 and abs(told(x)[0] - (x[0] - late)) < .02]
    if part == '離す' and rest: ok(n + ' 見た目: 下がったまま待つ', all(abs(v - 56) < 4 for v in rest), '%.1f〜%.1f %dコマ' % (min(rest), max(rest), len(rest)))
    ok(n + ' 見た目: 下のメニューが動かない', max(x[3] for x in s) < 6, '明るさの変わり方 最大%.1f' % max(x[3] for x in s))
    if len(s[0]) > 4 and not (part == '離す' and '流' in a[0][2]): ok(n + ' 見た目: 上の段が動かない', max(x[4] for x in s) < 6, '明るさの変わり方 最大%.1f' % max(x[4] for x in s))   # Xの「おすすめ・フォロー中」と、アプリの帯
def ok(n, c, more=''):
    global bad; bad += not c; print(('OK ' if c else 'NG ') + n, more)
for r in runs:
    blink(r); a, n, go = r['a'], r['n'], r['go']; top = max(x[1] for x in a); hand = [x for x in a if '指' in x[2] and '待' not in x[2]]
    if hand and max(x[3] for x in hand) > 40:
        # iPhoneの一覧は、端より先へ引くと、指の動きをこの式で縮めて付いてくる
        # 速く引くと、一覧は1コマあとから付いてくる(試験 #182)。だから、1つ前のコマの指の位置から、今の指の位置までの間にあればよい
        def pulled(v): return (1 - 1 / (v * .55 / 800 + 1)) * 800
        far = max(hand, key=lambda x: x[3]); was = [x[3] for x in hand if 0 < far[0] - x[0] < .045]; want, least = pulled(far[3]), pulled(was[-1] if was else far[3]); got = min((x[1] for x in a if 0 <= x[0] - far[0] < .045), key=lambda v: abs(v - want))
        ok(n + ' 引いているあいだ、指に付いてくる', least * .8 < got < want * 1.25, '指%.0f 一覧%.0f ふつうは%.0f' % (far[3], got, want))
        slip = max((p[1] - q[1] for p, q in zip(hand, hand[1:]) if q[3] >= p[3]), default=0); ok(n + ' 引いているあいだ、勝手に戻らない', slip < 1.5, '戻った最大%.1f' % slip)
    for part in ['引いただけ'] if go is None else ['離す', '戻る']: look(r, part)
    if go is None:
        up = max((b[1] - c[1] for c, b in zip(a, a[1:]) if '指' not in b[2]), default=0); ok(n + ' 少しだけ引いたら、そのまま戻る', a[-1][1] < 3 and up < 6, '一番下げた所%.0f 離したあと、勢いで下がった分%.1f' % (top, up)); continue
    kind = '流れて戻る' if any('流' in x[2] for x in a) else '引いて離す'; after = a[go:]; t0 = after[0][0]
    hit = next((k for k, x in enumerate(after) if abs(x[1] - 56) < 1.5), None); ok(f'{n} {kind}: 待つ位置に止まる', hit is not None, '離した所%.0f 止まるまで%dms' % (a[go - 1][1], (after[hit][0] - t0) * 1000 if hit is not None else -1))
    if hit is None: continue
    way = [x[1] for x in after[:hit + 1]]; d = [q - p for p, q in zip(way, way[1:])]; turns = sum(1 for p, q in zip([x for x in d if abs(x) > .4], [x for x in d if abs(x) > .4][1:]) if p * q < 0); fast = max((abs(q[1] - p[1]) for p, q in zip(hand, hand[1:])), default=0)   # 指が付いているあいだの、1コマの最大。離した直後は、その速さのまま進むのが自然(試験 #264 は、指で48、離して33)
    ok(f'{n} {kind}: 待つ位置まで1つの動きで行く', turns <= 1 and max(map(abs, d), default=0) < max(30, fast), '向きが変わった%d回(勢いで行き過ぎて戻る1回まで) 1コマの最大%.0f' % (turns, max(map(abs, d), default=0)))
    leave = next((k for k in range(len(after) - 1, hit, -1) if after[k][1] > 54.5), hit); stay = [x[1] for x in after[hit:leave + 1]]; ok(f'{n} {kind}: 待つあいだ動かない', all(abs(v - 56) < 3 for v in stay), '%.1f〜%.1f %.1f秒' % (min(stay), max(stay), after[leave][0] - after[hit][0]))
    end = [x[1] for x in after[leave:]]; up = max((q - p for p, q in zip(end, end[1:])), default=0); ok(f'{n} {kind}: 済んだら1つの動きで戻る', end[-1] < 2 and up < 2, '戻りきるまで%dms 逆もどり%.1f 1コマの最大%.0f' % ((after[-1][0] - after[leave][0]) * 1000, up, max((p - q for p, q in zip(end, end[1:])), default=0)))
    gaps = [q[0] - p[0] for p, q in zip(a, a[1:])]; ok(f'{n} {kind}: コマが落ちない', sum(g > .05 for g in gaps) <= 2, '50ms超え%d回 最大%dms' % (sum(g > .05 for g in gaps), max(gaps) * 1000))
ok('引いている途中で、一覧が元の位置へ戻されない', not undone, '%d回 %s' % (len(undone), undone[0] if undone else ''))
if len(sys.argv) > 3: way = re.findall(r'画面(\d)を開く', open(sys.argv[3], encoding='utf8').read()); ok('払うたびに、隣の画面へ行く', way == ['2', '1', '0'], '開いた順 %s(2=X 1=インスタ 0=YouTube)' % way)
if len(sys.argv) > 5:   # 滑っているあいだに、下のメニューの高さから払っても、一覧を送れるか(finger.txt = 触ったこと、touch.txt = 一覧の位置)
    for l in open(sys.argv[4], encoding='utf8'):
        if '下の端から払う' in l:
            t0 = float(l.split()[0]); way = [(int(m[2]), '指' in m[3]) for m in re.finditer(r'^(\d+\.\d+)   一覧(-?\d+)/\d+ (\S*)', open(sys.argv[5], encoding='utf8').read(), re.M) if t0 - .05 < float(m[1]) < t0 + 1.4]; held = [y for y, on in way if on]
            # 指が一覧をつかんで(指の印が付いて)、そこから大きく進めばよい。混んだMacでは、指が付いているあいだの記録が2〜3回しか残らず、一覧が動いて見えるのは離したあとになる(試験 #264)。指が届いていなければ、印は1つも付かない
            ok(l.split()[1] + ' 滑っているあいだに、下の端から払っても送れる', bool(held) and way[-1][0] - held[0] > 400, '指がつかんだ所 %d → 払ったあと %d' % (held[0], way[-1][0]) if held else '指が一覧に届いていない')
if seen: ok('録画から、動きをくらべられる', len(blind) <= 4, 'くらべられなかった所%d/%d %s' % (len(blind), len(blind) + len(seen), ' '.join(blind)))
ok('3つのSNSで、3回ずつ読み直した', len([r for r in runs if r['go'] is not None]) >= 9, str([r['n'] for r in runs if r['go'] is not None])); print('RESULT', 'NG %d' % bad if bad else 'OK'); sys.exit(bool(bad))
