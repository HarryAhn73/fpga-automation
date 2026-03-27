#============================================================================
# fast_build.tcl
# 단일 Vivado 세션 빠른 빌드 (증분 빌드 + 리포트 최소화)
#
# 사용법:
#   vivado -mode batch -nojournal -nolog -source scripts/fast_build.tcl
#
# 기존 auto_build_test.sh 대비:
#   - Vivado 1회 실행 (JVM 시작 ~2분 절약)
#   - 증분 빌드 (변경분만 재합성/재배치)
#   - 리포트 최소화 (타이밍만)
#   - 프로그래밍 포함
#============================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
set proj_file "$proj_dir/vivado_proj/ax7103_ping.xpr"
set bit_file "$proj_dir/vivado_proj/ax7103_ping.runs/impl_1/top_ping.bit"
set rpt_dir "$proj_dir/vivado_proj/reports"

puts "============================================"
puts " FPGA 빠른 빌드"
puts " [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
puts "============================================"

#------------------------------------------------------------------------
# 프로젝트 열기 (1회)
#------------------------------------------------------------------------
if {![file exists $proj_file]} {
    puts "오류: 프로젝트 파일 없음: $proj_file"
    exit 1
}
open_project $proj_file
file mkdir $rpt_dir

#------------------------------------------------------------------------
# 1단계: 합성 (증분)
#------------------------------------------------------------------------
puts "\n\[1/4\] 합성 (증분 모드)..."

# 소스 변경 감지 후 합성 (변경 없으면 빠르게 스킵)
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

set synth_status [get_property STATUS [get_runs synth_1]]
if {$synth_status ne "synth_design Complete!"} {
    puts "오류: 합성 실패 — $synth_status"
    exit 1
}
puts "\[1/4\] 합성 완료"

#------------------------------------------------------------------------
# 2단계: 구현 + 비트스트림 (한 번에)
#------------------------------------------------------------------------
puts "\n\[2/4\] 구현 + 비트스트림..."

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

if {![file exists $bit_file]} {
    puts "오류: 비트스트림 생성 실패"
    exit 1
}

set bit_size [expr {[file size $bit_file] / 1024}]
puts "\[2/4\] 비트스트림 완료 (${bit_size} KB)"

#------------------------------------------------------------------------
# 3단계: 타이밍 리포트 (최소)
#------------------------------------------------------------------------
puts "\n\[3/4\] 타이밍 확인..."
open_run impl_1

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
puts "Setup WNS: ${wns} ns / Hold WHS: ${whs} ns"

if {$wns < 0} {
    puts "경고: Setup 타이밍 위반!"
    report_timing_summary -file $rpt_dir/timing_fast.rpt
}

#------------------------------------------------------------------------
# 4단계: FPGA 프로그래밍
#------------------------------------------------------------------------
puts "\n\[4/4\] FPGA 프로그래밍..."

open_hw_manager
connect_hw_server -allow_non_jtag

set targets [get_hw_targets]
if {[llength $targets] == 0} {
    puts "오류: JTAG 대상 없음"
    close_hw_manager
    exit 1
}

open_hw_target
set hw_device [lindex [get_hw_devices] 0]
set_property PROGRAM.FILE $bit_file $hw_device
program_hw_devices $hw_device
catch {puts "디바이스 상태: [get_property STATUS $hw_device]"}

close_hw_target
disconnect_hw_server
close_hw_manager

puts "\n============================================"
puts " 빌드 완료: [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
puts " LED 확인하세요."
puts "============================================"
