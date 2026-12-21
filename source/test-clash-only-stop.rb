require File.join(Dir.home, '.claude-unified', 'selfcheck')
require_relative 'claude-health-confirmation'
class ClashPolicyFixture < EmbeddedClaudeGuard
  attr_accessor :gui,:core,:mode,:node,:pseudo_node
  def clash_process_status(name,_); name=='clash-verge' ? gui : core; end
  def controller(_,resource)
    return {'mode'=>mode} if resource=='/configs'
    proxies={'GLOBAL'=>{'all'=>['group'],'now'=>'group'},'group'=>{'all'=>['exit'],'now'=>'exit'},'exit'=>{'type'=>node}}
    if pseudo_node
      proxies['伪全局代理']={'all'=>['pexit'],'now'=>'pexit'}
      proxies['pexit']={'type'=>pseudo_node}
    end
    {'proxies'=>proxies}
  end
end
g=ClashPolicyFixture.new
[[0,0,'global','Trojan',nil,nil],[0,0,'rule','Direct',nil,nil],[0,0,'rule','Trojan','Trojan',nil],[0,0,'rule','Trojan','Direct','clash_global_direct'],[2,0,nil,nil,nil,nil],[0,0,nil,nil,nil,nil],[1,0,nil,nil,nil,'clash_gui_absent'],[0,1,nil,nil,nil,'clash_core_absent'],[0,0,'direct',nil,nil,'clash_direct_mode'],[0,0,'global','Direct',nil,'clash_global_direct']].each do |gui,core,mode,node,pseudo_node,expected|
  g.gui,g.core,g.mode,g.node,g.pseudo_node=gui,core,mode,node,pseudo_node
  raise 'classification' unless g.clash_stop_reason==expected
  pid=spawn('/bin/sleep','20')
  begin
    g.terminate({pid=>g.identity(pid)},tree:false)
    gone=Process.waitpid(pid,Process::WNOHANG)
    raise 'process policy' unless !!gone==!!expected
  ensure
    unless gone
      Process.kill('TERM',pid); Process.waitpid(pid)
    end
  end
end
puts 'PASS 10 Clash states (including pseudo-global rule direct) and isolated child signal decisions'
