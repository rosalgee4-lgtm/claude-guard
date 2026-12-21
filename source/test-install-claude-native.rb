require 'tmpdir'
require 'fileutils'
require_relative 'install-claude-native'
class FakeNativeInstaller < ClaudeNativeInstaller
  attr_accessor :fail_start, :fail_write, :meta_path
  attr_reader :starts, :stops
  def initialize; @starts=0; @stops=0; @meta_path=nil; end
  def validate_environment; end
  def extension_meta_path; @meta_path; end
  def loaded?; true; end
  def stop; @stops+=1; end
  def start
    @starts+=1
    if @fail_start; @fail_start=false; raise 'injected start failure'; end
  end
  def atomic(path,*rest)
    if @fail_write && path.end_with?('claude-native-intercept.rb')
      @fail_write=false; raise 'injected write failure'
    end
    super
  end
end
[:normal,:write,:start].each do |mode|
  Dir.mktmpdir do |dir|
    ClaudeNativeInstaller.send(:remove_const,:STATE); ClaudeNativeInstaller.const_set(:STATE,dir)
    service=File.binread(File.join(__dir__,'claude-unified-service.rb'))
    check=File.binread(File.join(__dir__,'claude-selfcheck.rb')).sub("\nif $PROGRAM_NAME == __FILE__\n".b, "\nrequire_relative 'claude-local-intercept'\nclass ClaudeSelfcheck\n  def direct_test; ClaudeLocalIntercept.new(self).run; end\nend\nif $PROGRAM_NAME == __FILE__\n".b)
    File.binwrite(File.join(dir,'service.rb'),service); File.binwrite(File.join(dir,'selfcheck.rb'),check)
    script_path=File.join(dir,'Script.js')
    claude_block="\n/* BEGIN Claude Guard managed listener */\n;(function () { const original = typeof main === \"function\" ? main : null; main = function (config, profileName) { if (original) config = original(config, profileName) || config; return config; }; })();\n/* END Claude Guard managed listener */\n"
    orig_script="function main(config, profileName) {\n  return config;\n}\n"+claude_block
    File.binwrite(script_path,orig_script.b)
    meta_path=File.join(dir,'extension.json')
    File.write(meta_path,JSON.generate('path'=>script_path,'block'=>claude_block,'existed'=>true))
    installer=FakeNativeInstaller.new; installer.meta_path=meta_path; installer.fail_start=(mode==:start); installer.fail_write=(mode==:write)
    begin
      installer.install
      raise 'failure not injected' unless mode==:normal
      patched=File.binread(File.join(dir,'service.rb'))
      raise 'monitor gate absent' unless patched.include?('verify_firewall!')
      raise 'native launcher absent' unless patched.include?("require_relative 'claude-desktop-lulu'")
      raise 'uu pseudo-global require absent' unless patched.include?("require_relative 'claude-uu-pseudo-global'")
      updated_script=File.binread(script_path)
      raise 'claude block lost' unless updated_script.include?(claude_block.b)
      raise 'uu block absent' unless updated_script.include?(ClaudeUuPseudoGlobal::SCRIPT_BEGIN.b)
      installer.install
      raise 'idempotent update restarted service' unless installer.starts==1 && installer.stops==1
    rescue RuntimeError => e
      raise unless mode!=:normal && e.message.start_with?('injected ')
      raise 'service rollback failed' unless File.binread(File.join(dir,'service.rb'))==service
      raise 'selfcheck rollback failed' unless File.binread(File.join(dir,'selfcheck.rb'))==check
      raise 'script rollback failed' unless File.binread(script_path)==orig_script.b
      raise 'module leaked after rollback' if File.exist?(File.join(dir,'claude-lulu-gate.rb'))
      raise 'uu module leaked after rollback' if File.exist?(File.join(dir,'claude-uu-pseudo-global.rb'))
      raise 'old service not restarted' unless installer.starts >= 1
    end
  end
end
puts 'PASS native install, monitor gating, idempotency, partial write and startup failure rollback'
