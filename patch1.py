import io
p = r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
s = io.open(p, encoding='utf-8').read()

def rep(old, new, cnt=1):
    global s
    n = s.count(old)
    assert n == cnt, ('anchor count %d != %d for %r' % (n, cnt, old[:70]))
    s = s.replace(old, new)

rep("""  onSpeedTick: (index: number, c: Candidate, done: boolean) => void =
    (index: number, c: Candidate, done: boolean) => {
    };
}""", """  onSpeedTick: (index: number, c: Candidate, done: boolean) => void =
    (index: number, c: Candidate, done: boolean) => {
    };
  /** 质量预检开始：target=目标达标数，candidates=参与预检的候选数 */
  onPrecheckStart: (target: number, candidates: number) => void = (target: number, candidates: number) => {
  };
  /** 质量预检进度：checked=已检测，qualified=已达标，inflight=在测数，target=目标达标数 */
  onPrecheckTick: (checked: number, qualified: number, inflight: number, target: number) => void =
    (checked: number, qualified: number, inflight: number, target: number) => {
    };
  /** 质量预检结束：done=true 时结果已定，exhausted=候选不足/提前中止 */
  onPrecheckDone: (qualified: number, checked: number, exhausted: boolean, target: number) => void =
    (qualified: number, checked: number, exhausted: boolean, target: number) => {
    };
}""")

rep("""  reset(): void {
    this.cancelled = false;
  }
}""", """  reset(): void {
    this.cancelled = false;
  }
}

/** 质量预检结果：list=达标节点；quota/target 为目标数；checked 为实际检测数 */
export class PrecheckResult {
  list: Candidate[] = [];
  quota: number = 0;
  checked: number = 0;
  qualified: number = 0;
  exhausted: boolean = false;
  cancelled: boolean = false;
}""")

rep("""      verdict: Verdict.UNKNOWN,
      remark: ''
    };
    return c;
  }

  static clone""", """      verdict: Verdict.UNKNOWN,
      remark: '',
      failReason: ''
    };
    return c;
  }

  static clone""")
rep("""      verdict: c.verdict,
      remark: c.remark
    };""", """      verdict: c.verdict,
      remark: c.remark,
      failReason: c.failReason
    };""")

rep("""export class Scanner {
  static makeCandidate""", """export class Scanner {
  /** 上一次 customCandidates 解析跳过的行数（用于日志提示） */
  static lastParseSkipped: number = 0;

  static makeCandidate""")

rep("""    const out: Candidate[] = [];
    const lines: string[] = text.split('\\n');""", """    const out: Candidate[] = [];
    let skipped: number = 0;
    const lines: string[] = text.split('\\n');""")
rep("""        const r: CidrV4 = IpUtil.parseCidrV4(raw);
        if (r.count <= 0) {
          continue;
        }""", """        const r: CidrV4 = IpUtil.parseCidrV4(raw);
        if (r.count <= 0) {
          skipped++;
          continue;
        }""")
rep("""      } else {
        const colon: number = host.lastIndexOf(':');
        if (colon > 0 && host.indexOf(':') === colon) {
          const pv: number = parseInt(host.substring(colon + 1), 10);
          if (pv > 0 && pv < 65536) {
            port = pv;
            host = host.substring(0, colon);
          }
        }
      }
      if (!IpUtil.isV4(host) && !IpUtil.isV6(host)) {
        continue;
      }""", """      } else {
        // 纯地址：v4 形如 1.2.3.4:443；v6 可能裸写 2606:4700::1 或 2606:4700::1:2053
        const colon: number = host.lastIndexOf(':');
        if (colon > 0) {
          const portText: string = host.substring(colon + 1);
          let digits: boolean = portText.length > 0;
          for (let d = 0; d < portText.length; d++) {
            const code: number = portText.charCodeAt(d);
            if (code < 48 || code > 57) {
              digits = false;
              break;
            }
          }
          if (digits) {
            const pv: number = parseInt(portText, 10);
            const head: string = host.substring(0, colon);
            if (pv > 0 && pv < 65536 && host.indexOf(':') === colon) {
              port = pv;
              host = head;
            } else if (pv > 0 && pv < 65536 && IpUtil.isV6(head)) {
              // 纯 IPv6 带端口：只有前段仍是合法 IPv6 才拆分端口
              port = pv;
              host = head;
            }
          }
        }
      }
      if (!IpUtil.isV4(host) && !IpUtil.isV6(host)) {
        skipped++;
        continue;
      }""")
rep("""    }
    return out;
  }

  static dedupe(list: Candidate[]): Candidate[] {""", """    }
    Scanner.lastParseSkipped = skipped;
    return out;
  }

  static dedupe(list: Candidate[]): Candidate[] {""")

io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('scanner part1 ok')
