"""アプリと、その中のWebページが使った計算の時間(CPU)とメモリを、1秒ごとに書き残す。最後に表にする。
  python3 ps.py 書き出す先 秒数            … 書き残す
  python3 ps.py --sum 書き出した物 [ページの一覧(アプリの pages.txt)]   … 表にする"""
import collections, re, subprocess, sys, time
if sys.argv[1] != '--sum':
    out, secs = open(sys.argv[1], 'w'), float(sys.argv[2]); t0 = time.time()
    while time.time() - t0 < secs:
        t = time.time()
        for l in subprocess.run(['ps', '-Axo', 'pid=,rss=,time=,comm='], capture_output=True, text=True).stdout.splitlines():
            p = l.split(None, 3)
            if len(p) == 4 and re.search(r'com\.apple\.WebKit|/Checker\.app/Checker', p[3]): out.write('%.1f %s %s %s %s\n' % (t, p[0], p[1], p[2], p[3].rsplit('/', 1)[-1].replace('com.apple.WebKit.', '')))
        out.flush(); time.sleep(max(0, 1 - (time.time() - t)))
    sys.exit()
def sec(s):
    v = 0.0
    for x in s.replace('-', ':').split(':'): v = v * 60 + float(x)
    return v
rows, names = collections.defaultdict(list), collections.defaultdict(list)
for l in open(sys.argv[2], encoding='utf8'):
    t, pid, rss, cpu, name = l.split(None, 4); rows[pid].append((float(t), int(rss) / 1024, sec(cpu), name.strip()))
if len(sys.argv) > 3:
    for l in open(sys.argv[3], encoding='utf8'):   # 時刻 番号 名前
        p = l.strip().split(None, 2)
        if len(p) == 3 and p[2] not in names[p[1]]: names[p[1]].append(p[2])
t0 = min(r[0][0] for r in rows.values()); end = max(r[-1][0] for r in rows.values()); W = 10; n = int((end - t0) // W) + 1
print('計算の時間(秒)。横は%d秒ごと。1つの計算の係が休みなく働くと %d.0 になる' % (W, W)); total = [0.0] * n; mem = [0.0] * n
for pid, r in sorted(rows.items(), key=lambda x: x[1][0][0]):
    use = [0.0] * n; big = [0.0] * n
    for a, b in zip(r, r[1:]): use[int((b[0] - t0) // W)] += b[2] - a[2]
    use[int((r[0][0] - t0) // W)] += r[0][2] if r[0][0] - t0 > 1.5 else 0   # 途中で生まれたものは、はじめの分も数える
    for a in r: k = int((a[0] - t0) // W); big[k] = max(big[k], a[1])
    for k in range(n): total[k] += use[k]; mem[k] += big[k]
    print('%7s %-12s 計%6.1f秒 最大%5.0fMB | %s | %s' % (pid, r[0][3][:12], r[-1][2], max(a[1] for a in r), ' '.join('%4.1f' % u if u >= .05 else '   .' for u in use), ' / '.join(names.get(pid, []))[:160]))
print('%s | %s' % ('合計'.ljust(44), ' '.join('%4.1f' % u for u in total))); print('%s | %s' % ('メモリの合計(100MB)'.ljust(38), ' '.join('%4.1f' % (u / 100) for u in mem)))
