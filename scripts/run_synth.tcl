#============================================================================
# run_synth.tcl
# 합성(Synthesis) 실행 스크립트
#
# 사용법:
#   vivado -mode batch -source scripts/run_synth.tcl
#   또는 Vivado Tcl 콘솔에서: source scripts/run_synth.tcl
#
# 사전 조건: create_project.tcl 실행 완료
#============================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
set proj_file "$proj_dir/vivado_proj/ax7103_ping.xpr"

puts "============================================"
puts " 합성 시작"
puts "============================================"

#------------------------------------------------------------------------
# 프로젝트 열기
#------------------------------------------------------------------------
if {![file exists $proj_file]} {
    puts "오류: 프로젝트 파일이 없습니다: $proj_file"
    puts "먼저 create_project.tcl을 실행하세요."
    exit 1
}
open_project $proj_file

#------------------------------------------------------------------------
# 리포트 디렉토리 확인
#------------------------------------------------------------------------
set rpt_dir "$proj_dir/vivado_proj/reports"
file mkdir $rpt_dir

#------------------------------------------------------------------------
# 합성 실행 (4코어 병렬)
#------------------------------------------------------------------------
puts "합성 실행 중... (jobs=4)"
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

#------------------------------------------------------------------------
# 합성 결과 확인
#------------------------------------------------------------------------
set synth_status [get_property STATUS [get_runs synth_1]]
puts "합성 상태: $synth_status"

if {$synth_status ne "synth_design Complete!"} {
    puts "오류: 합성 실패"
    exit 1
}

#------------------------------------------------------------------------
# 리포트 생성
#------------------------------------------------------------------------
open_run synth_1

# 리소스 사용량 리포트
report_utilization -file $rpt_dir/utilization_synth.rpt
puts "리소스 사용량 리포트: $rpt_dir/utilization_synth.rpt"

# 타이밍 요약 리포트
report_timing_summary -file $rpt_dir/timing_synth.rpt
puts "타이밍 요약 리포트: $rpt_dir/timing_synth.rpt"

# 클럭 네트워크 리포트
report_clock_networks -file $rpt_dir/clock_networks_synth.rpt
puts "클럭 네트워크 리포트: $rpt_dir/clock_networks_synth.rpt"

#------------------------------------------------------------------------
# 타이밍 위반 확인
#------------------------------------------------------------------------
set wns [get_property STATS.WNS [get_runs synth_1]]
set tns [get_property STATS.TNS [get_runs synth_1]]
puts "WNS (Worst Negative Slack): $wns ns"
puts "TNS (Total Negative Slack): $tns ns"

if {$wns < 0} {
    puts "경고: 타이밍 위반 발생 (WNS < 0)"
}

puts "============================================"
puts " 합성 완료"
puts "============================================"
