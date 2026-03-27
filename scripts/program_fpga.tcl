#============================================================================
# program_fpga.tcl
# FPGA 프로그래밍 스크립트
#
# 사용법:
#   vivado -mode batch -source scripts/program_fpga.tcl
#   또는 Vivado Tcl 콘솔에서: source scripts/program_fpga.tcl
#
# 사전 조건:
#   - gen_bitstream.tcl 실행 완료
#   - AX7103 보드가 JTAG(USB)로 PC에 연결
#   - Vivado hw_server 접근 가능
#============================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
set bit_file "$proj_dir/vivado_proj/ax7103_ping.runs/impl_1/top_ping.bit"

puts "============================================"
puts " FPGA 프로그래밍 시작"
puts "============================================"

#------------------------------------------------------------------------
# 비트스트림 파일 확인
#------------------------------------------------------------------------
if {![file exists $bit_file]} {
    # output 디렉토리 확인
    set alt_bit "$proj_dir/output/top_ping.bit"
    if {[file exists $alt_bit]} {
        set bit_file $alt_bit
    } else {
        puts "오류: 비트스트림 파일이 없습니다."
        puts "  확인 경로 1: $bit_file"
        puts "  확인 경로 2: $alt_bit"
        puts "gen_bitstream.tcl을 먼저 실행하세요."
        exit 1
    }
}
puts "비트스트림: $bit_file"

#------------------------------------------------------------------------
# Hardware Manager 열기
#------------------------------------------------------------------------
open_hw_manager

#------------------------------------------------------------------------
# Hardware Server 연결
#------------------------------------------------------------------------
puts "Hardware Server 연결 중..."
connect_hw_server -allow_non_jtag

#------------------------------------------------------------------------
# Hardware Target 열기
#------------------------------------------------------------------------
puts "Hardware Target 탐색 중..."
set targets [get_hw_targets]
if {[llength $targets] == 0} {
    puts "오류: JTAG 대상을 찾을 수 없습니다."
    puts "  - USB 케이블 연결 상태를 확인하세요."
    puts "  - Vivado JTAG 드라이버 설치를 확인하세요."
    close_hw_manager
    exit 1
}

open_hw_target
puts "연결된 대상: [get_hw_targets]"

#------------------------------------------------------------------------
# 디바이스 확인
#------------------------------------------------------------------------
set hw_device [lindex [get_hw_devices] 0]
puts "감지된 디바이스: $hw_device"

#------------------------------------------------------------------------
# 비트스트림 프로그래밍
#------------------------------------------------------------------------
puts "프로그래밍 중..."
set_property PROGRAM.FILE $bit_file $hw_device
program_hw_devices $hw_device

#------------------------------------------------------------------------
# 프로그래밍 결과 확인
#------------------------------------------------------------------------
puts "프로그래밍 완료"
# STATUS 프로퍼티는 Vivado 버전에 따라 없을 수 있음
catch {puts "디바이스 상태: [get_property STATUS $hw_device]"}

#------------------------------------------------------------------------
# Hardware Manager 종료
#------------------------------------------------------------------------
close_hw_target
disconnect_hw_server
close_hw_manager

puts "============================================"
puts " FPGA 프로그래밍 완료"
puts " LED1(Heartbeat) 점멸을 확인하세요."
puts "============================================"
