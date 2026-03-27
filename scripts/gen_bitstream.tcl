#============================================================================
# gen_bitstream.tcl
# 비트스트림 생성 스크립트
#
# 사용법:
#   vivado -mode batch -source scripts/gen_bitstream.tcl
#   또는 Vivado Tcl 콘솔에서: source scripts/gen_bitstream.tcl
#
# 사전 조건: run_impl.tcl 실행 완료
#============================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
set proj_file "$proj_dir/vivado_proj/ax7103_ping.xpr"

puts "============================================"
puts " 비트스트림 생성 시작"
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
# 구현 완료 확인
#------------------------------------------------------------------------
set impl_status [get_property STATUS [get_runs impl_1]]
if {$impl_status ne "route_design Complete!"} {
    puts "오류: 구현이 완료되지 않았습니다. run_impl.tcl을 먼저 실행하세요."
    puts "현재 상태: $impl_status"
    exit 1
}

#------------------------------------------------------------------------
# 비트스트림 생성
#------------------------------------------------------------------------
puts "비트스트림 생성 중... (jobs=4)"
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

#------------------------------------------------------------------------
# 결과 확인
#------------------------------------------------------------------------
set bit_file "$proj_dir/vivado_proj/ax7103_ping.runs/impl_1/top_ping.bit"

if {[file exists $bit_file]} {
    set bit_size [file size $bit_file]
    puts "비트스트림 생성 완료: $bit_file"
    puts "파일 크기: [expr {$bit_size / 1024}] KB"
} else {
    puts "오류: 비트스트림 파일이 생성되지 않았습니다."
    puts "예상 경로: $bit_file"
    exit 1
}

#------------------------------------------------------------------------
# 출력 디렉토리에 복사 (편의용)
#------------------------------------------------------------------------
set output_dir "$proj_dir/output"
file mkdir $output_dir
file copy -force $bit_file $output_dir/top_ping.bit
puts "비트스트림 복사: $output_dir/top_ping.bit"

puts "============================================"
puts " 비트스트림 생성 완료"
puts "============================================"
