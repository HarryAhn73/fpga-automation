#============================================================================
# sim_pkt_parser.tcl
# pkt_parser 시뮬레이션 (xsim)
#
# 사용법: vivado -mode batch -nojournal -nolog -source scripts/sim_pkt_parser.tcl
#============================================================================

set proj_dir [file normalize [file dirname [info script]]/..]

puts "============================================"
puts " pkt_parser 시뮬레이션"
puts "============================================"

# 소스 파일 컴파일
exec xvlog -nolog \
    "$proj_dir/src/pkt_parser.v" \
    "$proj_dir/sim/tb_pkt_parser.v"

# 엘라보레이션
exec xelab -nolog -debug typical tb_pkt_parser -s sim_pkt_parser

# 시뮬레이션 실행
exec xsim -nolog sim_pkt_parser -runall
