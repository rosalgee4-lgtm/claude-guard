# encoding: UTF-8
require 'socket'
require 'tmpdir'
require File.join(Dir.home, '.claude-clash-guard', 'guard.rb')
require_relative 'claude-uu-pseudo-global'

# 1. Test Script.js merge, idempotency, recovery, and Claude Guard block preservation.
[true, false].each do |existed|
  claude_block = existed ?
    "\n/* BEGIN Claude Guard managed listener */\n;(function () { const original = typeof main === \"function\" ? main : null; main = function (config, profileName) { if (original) config = original(config, profileName) || config; return config; }; })();\n/* END Claude Guard managed listener */\n" :
    "\n/* BEGIN Claude Guard managed listener */\nfunction main(config, profileName) { return config; }\n/* END Claude Guard managed listener */\n"
  meta = {'block' => claude_block, 'existed' => existed}
  initial = existed ? "function main(config, profileName) { return config; }\n" + claude_block : claude_block

  merged1 = ClaudeUuPseudoGlobal.merge_extension_script(initial.b, meta)
  raise 'claude block lost' unless merged1.include?(claude_block.b)
  raise 'uu block missing' unless merged1.include?(ClaudeUuPseudoGlobal::SCRIPT_BEGIN.b)

  merged2 = ClaudeUuPseudoGlobal.merge_extension_script(merged1, meta)
  raise 'merge not idempotent' unless merged2 == merged1

  recovered = ClaudeUuPseudoGlobal.merge_extension_script("function main(c) { return c; }\n".b, meta)
  raise 'claude block not recovered' unless recovered.include?(claude_block.b)
  raise 'uu block missing after recovery' unless recovered.include?(ClaudeUuPseudoGlobal::SCRIPT_BEGIN.b)
end
puts 'PASS Script.js merge, idempotency, preservation and recovery'

# 2. Test running_route and strict /rules verification in both global and rule modes.
class PseudoGlobalFixture < ClaudeGuard
  attr_accessor :fake_config, :fake_rules, :fake_proxies, :fake_socket

  def system(*_args)
    true
  end

  def socket_paths
    [fake_socket]
  end

  def controller(_path, resource)
    case resource
    when '/configs' then fake_config
    when '/rules' then {'rules' => fake_rules}
    when '/proxies' then {'proxies' => fake_proxies}
    when '/providers/proxies' then {'providers' => {}}
    end
  end
end

mihomo_types = {
  'ipcidr' => 'IPCIDR',
  'processnameregex' => 'ProcessNameRegex',
  'processpathregex' => 'ProcessPathRegex',
  'domainsuffix' => 'DomainSuffix',
  'domainkeyword' => 'DomainKeyword'
}
valid_rules = ClaudeUuPseudoGlobal::ALLOWED_DIRECT_RULES.map do |type, payload|
  {'type' => mihomo_types.fetch(type), 'payload' => payload, 'proxy' => 'DIRECT'}
end + [{'type' => 'Match', 'payload' => '', 'proxy' => ClaudeUuPseudoGlobal::PSEUDO_GLOBAL_GROUP}]

base_proxies = {
  'GLOBAL' => {'type' => 'Selector', 'all' => ['台湾01'], 'now' => '台湾01'},
  ClaudeUuPseudoGlobal::PSEUDO_GLOBAL_GROUP => {'type' => 'Selector', 'all' => ['主分组', '台湾01'], 'now' => '主分组'},
  '主分组' => {'type' => 'Selector', 'all' => ['台湾01'], 'now' => '台湾01'},
  '台湾01' => {'type' => 'Trojan'},
  ClaudeGuard::GROUP => {'type' => 'Selector', 'emptyFallback' => 'REJECT', 'all' => ['REJECT', '台湾01'], 'now' => '台湾01'}
}

Dir.mktmpdir do |dir|
  sock_path = File.join(dir, 'mihomo.sock')
  server = UNIXServer.new(sock_path)
  begin
    f = PseudoGlobalFixture.new
    f.fake_socket = sock_path
    f.fake_proxies = base_proxies
    f.fake_rules = valid_rules

    # Global mode still works unchanged.
    f.fake_config = {'mode' => 'global', 'tun' => {'enable' => true}}
    route = f.running_route
    raise 'global mode failed' unless route == [sock_path, ['GLOBAL', '台湾01'], '台湾01']

    # Strict pseudo-global rule mode passes and resolves leaf node under 伪全局代理.
    f.fake_config = {'mode' => 'rule', 'tun' => {'enable' => true}}
    route = f.running_route
    raise 'rule pseudo-global failed' unless route == [sock_path, [ClaudeUuPseudoGlobal::PSEUDO_GLOBAL_GROUP, '主分组', '台湾01'], '台湾01']

    # Fail closed if TUN is disabled.
    f.fake_config = {'mode' => 'rule', 'tun' => {'enable' => false}}
    failed = false
    begin; f.running_route; rescue RuntimeError; failed = true; end
    raise 'accepted disabled TUN' unless failed

    # Fail closed if any non-allowlisted DIRECT rule appears (e.g. GeoIP CN).
    f.fake_config = {'mode' => 'rule', 'tun' => {'enable' => true}}
    f.fake_rules = valid_rules[0..-2] + [{'type' => 'GeoIP', 'payload' => 'CN', 'proxy' => 'DIRECT'}, valid_rules.last]
    failed = false
    begin; f.running_route; rescue RuntimeError => e; failed = e.message.include?('非白名单规则'); end
    raise 'accepted non-allowlisted DIRECT rule' unless failed

    # Fail closed if Match rule points elsewhere or is disabled.
    f.fake_rules = valid_rules[0..-2] + [{'type' => 'Match', 'payload' => '', 'proxy' => 'DIRECT'}]
    failed = false
    begin; f.running_route; rescue RuntimeError => e; failed = e.message.include?('MATCH -> 伪全局代理'); end
    raise 'accepted Match -> DIRECT' unless failed

    f.fake_rules = valid_rules[0..-2] + [{'type' => 'Match', 'payload' => '', 'proxy' => ClaudeUuPseudoGlobal::PSEUDO_GLOBAL_GROUP, 'extra' => {'disabled' => true}}]
    failed = false
    begin; f.running_route; rescue RuntimeError; failed = true; end
    raise 'accepted disabled Match rule' unless failed

    # Fail closed if 伪全局代理 points to DIRECT.
    f.fake_rules = valid_rules
    f.fake_proxies = base_proxies.merge(
      ClaudeUuPseudoGlobal::PSEUDO_GLOBAL_GROUP => {'type' => 'Selector', 'all' => ['DIRECT', '台湾01'], 'now' => 'DIRECT'},
      'DIRECT' => {'type' => 'Direct'}
    )
    failed = false
    begin; f.running_route; rescue RuntimeError; failed = true; end
    raise 'accepted DIRECT in pseudo-global group' unless failed
  ensure
    server.close
  end
end
puts 'PASS strict pseudo-global rule validation and fail-closed boundaries'
