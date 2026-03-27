#============================================================================
# run_impl.tcl
# 구현(Implementation: Place & Route) 실행 스크립트
#
# 사용법:
#   vivado -mode batch -source scripts/run_impl.tcl
#   또는 Vivado Tcl 콘솔에서: source scripts/run_impl.tcl
#
# 사전 조건: run_synth.tcl 실행 완료
#============================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
set proj_file "$proj_dir/vivado_proj/ax7103_ping.xpr"

puts "============================================"
puts " 구현(Place & Route) 시작"
puts "============================================"

#------------------------------------------------------------------------
# 프로젝트 열기
#------------------------------------------------------------------------
if {![file exists $proj_file]} {
    puts "오류: 프로젝트 파일이 없습니다: $proj_file"
    exit 1
}
open_project $proj_file

#------------------------------------------------------------------------
# 합성 완료 확인
#------------------------------------------------------------------------
set synth_status [get_property STATUS [get_runs synth_1]]
if {$synth_status ne "synth_design Complete!"} {
    puts "오류: 합성이 완료되지 않았습니다. run_synth.tcl을 먼저 실행하세요."
    puts "현재 상태: $synth_status"
    exit 1
}

#------------------------------------------------------------------------
# 리포트 디렉토리 확인
#------------------------------------------------------------------------
set rpt_dir "$proj_dir/vivado_proj/reports"
file mkdir $rpt_dir

#------------------------------------------------------------------------
# 구현 실행 (4코어 병렬)
#------------------------------------------------------------------------
puts "구현 실행 중... (jobs=4)"
reset_run impl_1
launch_runs impl_1 -jobs 4
wait_on_run impl_1

#------------------------------------------------------------------------
# 구현 결과 확인
#------------------------------------------------------------------------
set impl_status [get_property STATUS [get_runs impl_1]]
puts "구현 상태: $impl_status"

if {$impl_status ne "route_design Complete!"} {
    puts "오류: 구현 실패"
    exit 1
}

#------------------------------------------------------------------------
# 리포트 생성
#------------------------------------------------------------------------
open_run impl_1

# 리소스 사용량 리포트
report_utilization -file $rpt_dir/utilization_impl.rpt
puts "리소스 사용량 리포트: $rpt_dir/utilization_impl.rpt"

# 타이밍 요약 리포트
report_timing_summary -file $rpt_dir/timing_impl.rpt
puts "타이밍 요약 리포트: $rpt_dir/timing_impl.rpt"

# 전력 리포트
report_power -file $rpt_dir/power_impl.rpt
puts "전력 리포트: $rpt_dir/power_impl.rpt"

# DRC (Design Rule Check) 리포트
report_drc -file $rpt_dir/drc_impl.rpt
puts "DRC 리포트: $rpt_dir/drc_impl.rpt"

# IO 리포트
report_io -file $rpt_dir/io_impl.rpt
puts "IO 리포트: $rpt_dir/io_impl.rpt"

#------------------------------------------------------------------------
# 타이밍 위반 확인
#------------------------------------------------------------------------
set wns [get_property STATS.WNS [get_runs impl_1]]
set tns [get_property STATS.TNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
set ths [get_property STATS.THS [get_runs impl_1]]

puts "Setup: WNS=$wns ns, TNS=$tns ns"
puts "Hold:  WHS=$whs ns, THS=$ths ns"

if {$wns < 0} {
    puts "경고: Setup 타이밍 위반 (WNS < 0)"
}
if {$whs < 0} {
    puts "경고: Hold 타이밍 위반 (WHS < 0)"
}

puts "============================================"
puts " 구현 완료"
puts "============================================"
