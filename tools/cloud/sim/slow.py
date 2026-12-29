"""出るまでの内訳から、「読み始めるまで」か「返事が来るまで」に4秒を超えて待った回を探し、その始めと終わりの時刻を出す(run.sh が、そのあいだのWebKitの記録を残すのに使う)。
  python3 slow.py trail-demo.txt
模擬機では、同じページが1秒で開くことも、10秒待たされることもある。混んだMacのせいか、何かを待っているのかを見分けるため"""
import datetime as dt, re, sys
now = dt.datetime.now()
for l in open(sys.argv[1], encoding='utf8'):
    m = re.match(r'(午前|午後)?(\d+):(\d+):(\d+) .*が出るまで([\d.]+)秒 \(読み始め([\d.]+)(?: 返事([\d.]+))?', l)
    if not m or 'インスタが' in l: continue   # 起動したときのインスタには、アプリの用意の時間も入っている
    a, b = float(m[6]), float(m[7] or m[6])
    if a < 4 and b - a < 4: continue
    h = int(m[2]) % 12 + 12 * (m[1] == '午後') if m[1] else int(m[2])
    t = now.replace(hour=h, minute=int(m[3]), second=int(m[4]), microsecond=0); s = t - dt.timedelta(seconds=float(m[5]) + 1)
    print(s.strftime('%Y-%m-%d %H:%M:%S') + '\t' + (t + dt.timedelta(seconds=1)).strftime('%Y-%m-%d %H:%M:%S'))
