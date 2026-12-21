# encoding: UTF-8
require 'json'

# Allow Clash Verge Rev Rule mode only when strictly verified as UU Remote
# pseudo-global (LAN + UU Remote direct, all other traffic MATCH -> 伪全局代理).
module ClaudeUuPseudoGlobal
  PSEUDO_GLOBAL_GROUP = '伪全局代理'.freeze
  SCRIPT_BEGIN = '/* BEGIN UU Remote Pseudo-Global */'.freeze
  SCRIPT_END = '/* END UU Remote Pseudo-Global */'.freeze

  ALLOWED_DIRECT_RULES = [
    ['ipcidr', '127.0.0.0/8'],
    ['ipcidr', '10.0.0.0/8'],
    ['ipcidr', '172.16.0.0/12'],
    ['ipcidr', '192.168.0.0/16'],
    ['processnameregex', '(?i)^(UURemote|GameViewer|UU远程|uuyc).*'],
    ['processpathregex', '(?i)(UURemote|GameViewer|UU远程)\\.app'],
    ['domainsuffix', 'uuyc.163.com'],
    ['domainsuffix', 'uu.163.com'],
    ['domainsuffix', 'nrd.nie.163.com'],
    ['domainsuffix', 'gameviewer.cn'],
    ['domainkeyword', 'gameviewer'],
    ['domainkeyword', 'uuyc']
  ].freeze

  def self.script_block
    <<~'JS'

/* BEGIN UU Remote Pseudo-Global */
;(function () {
  const previousMain = typeof main === "function" ? main : null;
  main = function (config, profileName) {
    if (previousMain) {
      config = previousMain(config, profileName) || config;
    }
    if (!config) return config;

    config["find-process-mode"] = "strict";

    if (config.dns) {
      const filterMode = config.dns["fake-ip-filter-mode"];
      config.dns["fake-ip-filter"] = Array.isArray(config.dns["fake-ip-filter"])
        ? config.dns["fake-ip-filter"]
        : [];
      if (filterMode === "rule") {
        const ruleFilters = [
          "DOMAIN-SUFFIX,uuyc.163.com,real-ip",
          "DOMAIN-SUFFIX,uu.163.com,real-ip",
          "DOMAIN-SUFFIX,nrd.nie.163.com,real-ip",
          "DOMAIN-SUFFIX,gameviewer.cn,real-ip",
        ].filter(function (r) {
          return config.dns["fake-ip-filter"].indexOf(r) === -1;
        });
        config.dns["fake-ip-filter"] = ruleFilters.concat(config.dns["fake-ip-filter"]);
      } else if (filterMode !== "whitelist") {
        const uuDomains = ["+.uuyc.163.com", "+.uu.163.com", "+.nrd.nie.163.com", "+.gameviewer.cn"];
        for (let i = 0; i < uuDomains.length; i++) {
          if (config.dns["fake-ip-filter"].indexOf(uuDomains[i]) === -1) {
            config.dns["fake-ip-filter"].push(uuDomains[i]);
          }
        }
      }
    }

    const groupName = "伪全局代理";
    const origGroups = Array.isArray(config["proxy-groups"]) ? config["proxy-groups"] : [];
    const allowedGroupTypes = /^(select|url-test|fallback)$/i;
    const existingGroups = origGroups
      .filter(function (g) {
        if (!g || !g.name || g.name === groupName || g.name === "ClaudeGuard-Local") return false;
        if (!allowedGroupTypes.test(g.type || "")) return false;
        const first = Array.isArray(g.proxies) && g.proxies.length > 0 ? String(g.proxies[0]) : "";
        if (/^(DIRECT|REJECT|REJECT-DROP|PASS|COMPATIBLE)$/i.test(first)) return false;
        return true;
      })
      .map(function (g) {
        return g.name;
      });

    const proxyTypes = /^(ss|ssr|socks5|http|snell|vmess|vless|trojan|wireguard|hysteria2?|tuic|ssh|mieru|anytls|masque|trusttunnel)$/i;
    const proxyNames = Array.isArray(config.proxies)
      ? config.proxies
          .filter(function (p) {
            return p && p.name && proxyTypes.test(p.type || "");
          })
          .map(function (p) {
            return p.name;
          })
      : [];

    const seen = {};
    const candidates = existingGroups.concat(proxyNames).filter(function (name) {
      if (seen[name]) return false;
      seen[name] = true;
      return true;
    });

    const providerNames =
      config["proxy-providers"] && typeof config["proxy-providers"] === "object"
        ? Object.keys(config["proxy-providers"])
        : [];

    const pseudoGroup = {
      name: groupName,
      type: "select",
      proxies: candidates.length > 0 ? candidates : ["REJECT"],
    };
    if (providerNames.length > 0) {
      pseudoGroup.use = providerNames;
    }

    config["proxy-groups"] = [pseudoGroup].concat(
      origGroups.filter(function (g) {
        return g && g.name !== groupName;
      })
    );

    config.rules = [
      "IP-CIDR,127.0.0.0/8,DIRECT,no-resolve",
      "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve",
      "IP-CIDR,172.16.0.0/12,DIRECT,no-resolve",
      "IP-CIDR,192.168.0.0/16,DIRECT,no-resolve",
      "PROCESS-NAME-REGEX,(?i)^(UURemote|GameViewer|UU远程|uuyc).*,DIRECT",
      "PROCESS-PATH-REGEX,(?i)(UURemote|GameViewer|UU远程)\\.app,DIRECT",
      "DOMAIN-SUFFIX,uuyc.163.com,DIRECT",
      "DOMAIN-SUFFIX,uu.163.com,DIRECT",
      "DOMAIN-SUFFIX,nrd.nie.163.com,DIRECT",
      "DOMAIN-SUFFIX,gameviewer.cn,DIRECT",
      "DOMAIN-KEYWORD,gameviewer,DIRECT",
      "DOMAIN-KEYWORD,uuyc,DIRECT",
      "MATCH," + groupName,
    ];

    return config;
  };
})();
/* END UU Remote Pseudo-Global */
    JS
  end

  def self.merge_extension_script(current_bytes, meta)
    block = meta.fetch('block').b
    body = (current_bytes || ''.b).dup.force_encoding('BINARY')
    pattern = Regexp.new(
      "\\r?\\n?#{Regexp.escape(SCRIPT_BEGIN.b)}.*?#{Regexp.escape(SCRIPT_END.b)}\\r?\\n?".b,
      Regexp::MULTILINE
    )
    body = body.sub(pattern, ''.b)
    unless body.include?(block)
      prefix = meta['existed'] ? "function main(config, profileName) {\n  return config;\n}\n".b : ''.b
      body = prefix + block
    end
    body + script_block.b
  end

  def selected(proxies, providers = {}, root = 'GLOBAL')
    seen = []
    name = root
    until seen.include?(name) || seen.length >= 16
      entry = proxies[name] || providers[name]
      return unless entry.is_a?(Hash)
      seen << name
      type = entry['type'].to_s.delete('-_')
      if %w[selector urltest fallback].include?(type.downcase)
        picked = entry['now']
        return unless picked.is_a?(String) && Array(entry['all']).include?(picked)
        name = picked
      else
        return [seen, type.downcase, entry['provider-name'].to_s] if seen.length > 1 && ClaudeGuard::TYPES.match?(type) && !entry.key?('all')
        return
      end
    end
    nil
  end

  def verify_pseudo_global_rules!(path)
    listing = controller(path, '/rules')
    rules = listing && listing['rules']
    raise '无法读取 Mihomo 规则列表' unless rules.is_a?(Array) && !rules.empty?
    last = rules.last
    unless last.is_a?(Hash) && last['type'].to_s.downcase == 'match' &&
           last['proxy'] == PSEUDO_GLOBAL_GROUP && !last.dig('extra', 'disabled')
      raise '规则模式仅允许严格伪全局（末尾必须是 MATCH -> 伪全局代理）'
    end
    rules[0..-2].each do |rule|
      next if rule.is_a?(Hash) && rule.dig('extra', 'disabled')
      type = rule.is_a?(Hash) ? rule['type'].to_s.downcase.delete('-_') : ''
      payload = rule.is_a?(Hash) ? rule['payload'].to_s : ''
      proxy = rule.is_a?(Hash) ? rule['proxy'].to_s : ''
      unless proxy == 'DIRECT' && ALLOWED_DIRECT_RULES.include?([type, payload])
        raise "规则模式存在非白名单规则（#{type}:#{payload} -> #{proxy}），已拒绝放行"
      end
    end
    true
  end

  def running_route
    running = system('/usr/bin/pgrep', '-u', Process.uid.to_s, '-x', 'clash-verge', out: File::NULL, err: File::NULL)
    raise 'Clash Verge Rev 未运行' unless running
    @sockets ||= socket_paths
    @sockets.each do |path|
      next unless File.socket?(path) && [0, Process.uid].include?(File.stat(path).uid)
      config = controller(path, '/configs')
      next unless config
      mode = config['mode'].to_s.downcase
      raise '请打开 Clash 全局/伪全局模式和 TUN' unless %w[global rule].include?(mode) && config.dig('tun', 'enable') == true
      root_group = mode == 'global' ? 'GLOBAL' : PSEUDO_GLOBAL_GROUP
      verify_pseudo_global_rules!(path) if mode == 'rule'
      proxies = controller(path, '/proxies')&.fetch('proxies', nil)
      raise '无法读取 Mihomo 的代理组' unless proxies.is_a?(Hash)
      choice = selected(proxies, {}, root_group)
      unless choice
        response = controller(path, '/providers/proxies')
        candidates = (response&.fetch('providers', {}) || {}).values.flat_map { |provider| Array(provider['proxies']) }
        candidates = candidates.select { |entry| entry.is_a?(Hash) && !entry['provider-name'].to_s.empty? }
        unique = candidates.group_by { |entry| entry['name'] }
        choice = selected(proxies, unique.select { |_, entries| entries.length == 1 }.transform_values(&:first), root_group)
      end
      raise '当前代理组选中了直连、拒绝或无法确定单一节点的策略' unless choice
      group = proxies[ClaudeGuard::GROUP]
      raise '等待 Clash 下次正常加载专用入口' unless group.is_a?(Hash)
      names = Array(group['all'])
      unless group['type'].to_s.casecmp('Selector').zero? && group['emptyFallback'] == 'REJECT' &&
             names.first == 'REJECT' && names.include?(choice[0].last) &&
             (names.map { |name| name.to_s.upcase } & %w[DIRECT COMPATIBLE PASS PASS-RULE REJECT-DROP]).empty?
        raise 'Claude 专用代理组的配置未通过检查'
      end
      return [path, choice[0], group['now']]
    end
    raise '无法读取 Clash 的本机 Mihomo 接口'
  end
end

ClaudeGuard.prepend(ClaudeUuPseudoGlobal) if defined?(ClaudeGuard)
