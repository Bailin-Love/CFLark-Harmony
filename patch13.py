import io
p=r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
s=io.open(p,encoding='utf-8').read()

s=s.replace("  static customCandidates(text: string, defaultPort: number): Candidate[] {",
            "  static customCandidates(text: string, defaultPort: number, perCidr: number = 20): Candidate[] {")

old_v4="""      if (raw.indexOf('/') > 0) {
        const r: CidrV4 = IpUtil.parseCidrV4(raw);
        if (r.count <= 0) {
          skipped++;
          continue;
        }
        const ips: string[] = IpUtil.sampleV4(raw, 20);
        for (let k = 0; k < ips.length; k++) {
          out.push(Scanner.makeCandidate(ips[k], defaultPort, 4));
        }
        continue;
      }"""
new_v6="""      if (raw.indexOf('/') > 0) {
        if (raw.indexOf(':') > 0) {
          // IPv6 CIDR：/48 等分层列表（社区优选库就是这种格式）
          const prefix: number = IpUtil.cidrV6Prefix(raw);
          if (prefix < 0 || prefix > 128) {
            skipped++;
            continue;
          }
          const ips6: string[] = IpUtil.sampleV6(raw, perCidr);
          for (let k6 = 0; k6 < ips6.length; k6++) {
            out.push(Scanner.makeCandidate(ips6[k6], defaultPort, 6));
          }
          continue;
        }
        const r: CidrV4 = IpUtil.parseCidrV4(raw);
        if (r.count <= 0) {
          skipped++;
          continue;
        }
        const ips: string[] = IpUtil.sampleV4(raw, perCidr);
        for (let k = 0; k < ips.length; k++) {
          out.push(Scanner.makeCandidate(ips[k], defaultPort, 4));
        }
        continue;
      }"""
assert s.count(old_v4)==1
s=s.replace(old_v4,new_v6)

old_call="""      list = Scanner.customCandidates(cfg.customText, cfg.port);
      hooks.onLog('候选来源：自定义，解析出 ' + list.length.toString() + ' 个');"""
new_call="""      let entries: number = 0;
      const rawLines: string[] = cfg.customText.split('\\n');
      for (let li = 0; li < rawLines.length; li++) {
        const t: string = rawLines[li].trim();
        if (t.length > 0 && !t.startsWith('#')) {
          entries++;
        }
      }
      const perCidr: number = Math.max(1, Math.ceil(cfg.sampleCount / Math.max(1, entries)));
      list = Scanner.customCandidates(cfg.customText, cfg.port, perCidr);
      hooks.onLog('候选来源：自定义（' + entries.toString() + ' 行，每条个采 ' + perCidr.toString() +
        '），解析出 ' + list.length.toString() + ' 个');"""
assert s.count(old_call)==1
s=s.replace(old_call,new_call)

s=s.replace("const extra: Candidate[] = Scanner.customCandidates(seeds.join('\\n'), cfg.port);",
            "const extra: Candidate[] = Scanner.customCandidates(seeds.join('\\n'), cfg.port, 1);")
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('v6 cidr sampling patched')
